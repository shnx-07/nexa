use futures_lite::StreamExt;
use serde::{Deserialize, Serialize};
use std::env;
use std::fs;
use std::os::fd::AsRawFd;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use wayland_client::{
    Connection, Dispatch, QueueHandle,
    protocol::{wl_registry, wl_seat},
};
use wayland_protocols::ext::idle_notify::v1::client::{
    ext_idle_notification_v1, ext_idle_notifier_v1,
};

use crate::hyprland::autostart::{is_running_exact, is_running_pattern, spawn_detached};

static RELOAD_FLAG: AtomicBool = AtomicBool::new(false);
static ENGINE_STARTED: AtomicBool = AtomicBool::new(false);

extern "C" fn sigusr1_handler(_sig: libc::c_int) {
    RELOAD_FLAG.store(true, Ordering::SeqCst);
}

pub fn request_reload() {
    RELOAD_FLAG.store(true, Ordering::SeqCst);
}

#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct PowerConfig {
    #[serde(default = "default_screen_off_battery")]
    pub screen_off_battery: u32,
    #[serde(default = "default_screen_off_ac")]
    pub screen_off_ac: u32,
    #[serde(default = "default_lock_battery")]
    pub lock_battery: u32,
    #[serde(default = "default_lock_ac")]
    pub lock_ac: u32,
    #[serde(default = "default_sleep_battery")]
    pub sleep_battery: u32,
    #[serde(default = "default_sleep_ac")]
    pub sleep_ac: u32,
    #[serde(default = "default_battery_saver_enabled")]
    pub battery_saver_enabled: bool,
    #[serde(default = "default_battery_saver_threshold")]
    pub battery_saver_threshold: u32,
    #[serde(default = "default_low_battery_alerts")]
    pub low_battery_alerts: bool,
    #[serde(default = "default_warning_percent")]
    pub warning_percent: u32,
    #[serde(default = "default_critical_percent")]
    pub critical_percent: u32,

    // Extended Native Rust Power & Sleep Options
    #[serde(default = "default_dim_enabled")]
    pub dim_enabled: bool,
    #[serde(default = "default_dim_percent")]
    pub dim_percent: u32,
    #[serde(default = "default_lock_on_sleep")]
    pub lock_on_sleep: bool,
    #[serde(default = "default_sleep_mode")]
    pub sleep_mode: String,
    #[serde(default = "default_lid_battery")]
    pub lid_battery: String,
    #[serde(default = "default_lid_ac")]
    pub lid_ac: String,
    #[serde(default = "default_media_inhibit")]
    pub media_inhibit: bool,
    #[serde(default)]
    pub stay_awake: bool,
    #[serde(default)]
    pub stay_awake_until: u64,
}

fn default_screen_off_battery() -> u32 {
    300
}
fn default_screen_off_ac() -> u32 {
    600
}
fn default_lock_battery() -> u32 {
    180
}
fn default_lock_ac() -> u32 {
    300
}
fn default_sleep_battery() -> u32 {
    900
}
fn default_sleep_ac() -> u32 {
    1800
}
fn default_battery_saver_enabled() -> bool {
    true
}
fn default_battery_saver_threshold() -> u32 {
    20
}
fn default_low_battery_alerts() -> bool {
    true
}
fn default_warning_percent() -> u32 {
    25
}
fn default_critical_percent() -> u32 {
    10
}
fn default_dim_enabled() -> bool {
    true
}
fn default_dim_percent() -> u32 {
    10
}
fn default_lock_on_sleep() -> bool {
    true
}
fn default_sleep_mode() -> String {
    "suspend".to_string()
}
fn default_lid_battery() -> String {
    "sleep".to_string()
}
fn default_lid_ac() -> String {
    "clamshell".to_string()
}
fn default_media_inhibit() -> bool {
    true
}

impl Default for PowerConfig {
    fn default() -> Self {
        Self {
            screen_off_battery: default_screen_off_battery(),
            screen_off_ac: default_screen_off_ac(),
            lock_battery: default_lock_battery(),
            lock_ac: default_lock_ac(),
            sleep_battery: default_sleep_battery(),
            sleep_ac: default_sleep_ac(),
            battery_saver_enabled: default_battery_saver_enabled(),
            battery_saver_threshold: default_battery_saver_threshold(),
            low_battery_alerts: default_low_battery_alerts(),
            warning_percent: default_warning_percent(),
            critical_percent: default_critical_percent(),
            dim_enabled: default_dim_enabled(),
            dim_percent: default_dim_percent(),
            lock_on_sleep: default_lock_on_sleep(),
            sleep_mode: default_sleep_mode(),
            lid_battery: default_lid_battery(),
            lid_ac: default_lid_ac(),
            media_inhibit: default_media_inhibit(),
            stay_awake: false,
            stay_awake_until: 0,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct SleepCapabilities {
    pub can_suspend: bool,
    pub can_hibernate: bool,
    pub can_suspend_then_hibernate: bool,
    pub has_lid_switch: bool,
    pub has_backlight: bool,
}

#[derive(Debug, Default)]
struct IdleRuntimeState {
    did_dim: bool,
    did_screen_off: bool,
    clamshell_disabled_output: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum IdleStage {
    Dim,
    ScreenOff,
    Lock,
    Sleep,
}

pub fn now_unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub fn is_stay_awake_active(cfg: &PowerConfig) -> bool {
    if !cfg.stay_awake {
        return false;
    }
    if cfg.stay_awake_until == 0 {
        return true;
    }
    now_unix_secs() < cfg.stay_awake_until
}

pub fn get_config_path() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| "/home/shnx".to_string());
    PathBuf::from(home).join(".config/nexa/config/power.json")
}

pub fn get_nexad_bin() -> String {
    let home = env::var("HOME").unwrap_or_else(|_| "/home/shnx".to_string());
    let path = PathBuf::from(home).join(".config/nexa/rust/target/release/nexad");
    if path.exists() {
        path.to_string_lossy().to_string()
    } else {
        "nexad".to_string()
    }
}

/// Loads PowerConfig from disk or returns defaults.
pub fn load_config() -> PowerConfig {
    let path = get_config_path();
    if let Ok(content) = fs::read_to_string(&path) {
        if let Ok(mut cfg) = serde_json::from_str::<PowerConfig>(&content) {
            if cfg.stay_awake && cfg.stay_awake_until > 0 && now_unix_secs() >= cfg.stay_awake_until {
                cfg.stay_awake = false;
                cfg.stay_awake_until = 0;
                let _ = save_config(&cfg);
            }
            return cfg;
        }
    }
    PowerConfig::default()
}

/// Atomically saves PowerConfig to disk via temp file rename.
pub fn save_config(cfg: &PowerConfig) -> Result<(), String> {
    let path = get_config_path();
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp_path = path.with_extension("json.tmp");
    let json = serde_json::to_string_pretty(cfg)
        .map_err(|e| format!("Failed to serialize power config: {e}"))?;
    fs::write(&tmp_path, json)
        .map_err(|e| format!("Failed to write temp power config {tmp_path:?}: {e}"))?;
    fs::rename(&tmp_path, &path)
        .map_err(|e| format!("Failed to atomically commit power config {path:?}: {e}"))
}

/// Detects whether system is running on Battery or AC directly via Linux sysfs.
pub fn is_on_battery() -> bool {
    let ps_dir = Path::new("/sys/class/power_supply");
    if ps_dir.is_dir() {
        if let Ok(entries) = fs::read_dir(ps_dir) {
            let mut found_ac = false;
            let mut ac_online = false;
            let mut found_battery = false;
            let mut battery_discharging = false;

            for entry in entries.flatten() {
                let path = entry.path();
                let name = entry.file_name().to_string_lossy().to_string();
                let type_path = path.join("type");
                let supply_type = fs::read_to_string(&type_path)
                    .unwrap_or_default()
                    .trim()
                    .to_string();

                if supply_type == "Mains" || name.starts_with("AC") || name.starts_with("ADP") {
                    found_ac = true;
                    let online_path = path.join("online");
                    if let Ok(val) = fs::read_to_string(&online_path) {
                        if val.trim() == "1" {
                            ac_online = true;
                        }
                    }
                } else if supply_type == "Battery" || name.starts_with("BAT") {
                    found_battery = true;
                    let status_path = path.join("status");
                    if let Ok(st) = fs::read_to_string(&status_path) {
                        if st.trim().eq_ignore_ascii_case("discharging") {
                            battery_discharging = true;
                        }
                    }
                }
            }

            if found_battery {
                if battery_discharging {
                    return true;
                }
                if found_ac {
                    return !ac_online;
                }
            }
        }
    }

    if let Ok(output) = Command::new("upower").arg("-d").output() {
        let text = String::from_utf8_lossy(&output.stdout);
        for line in text.lines() {
            if line.contains("on-battery:") && line.contains("yes") {
                return true;
            }
        }
    }

    false
}

/// Ensures any legacy `hypridle` process is terminated so it cannot conflict with `nexad`.
pub fn kill_legacy_hypridle() {
    if is_running_exact("hypridle") {
        let _ = Command::new("pkill")
            .args(["-TERM", "-x", "hypridle"])
            .output();
        thread::sleep(Duration::from_millis(40));
        if is_running_exact("hypridle") {
            let _ = Command::new("pkill")
                .args(["-KILL", "-x", "hypridle"])
                .output();
        }
    }
}

fn has_disk_swap() -> bool {
    if let Ok(swaps) = fs::read_to_string("/proc/swaps") {
        for line in swaps.lines().skip(1) {
            let first = line.split_whitespace().next().unwrap_or("");
            if !first.is_empty() && !first.contains("zram") {
                return true;
            }
        }
    }
    false
}

pub fn check_sleep_capabilities() -> SleepCapabilities {
    let disk_swap = has_disk_swap();
    let (mut can_suspend, mut can_hib, mut can_s2h) = (true, false, false);

    let dbus_res: Result<(bool, bool, bool), zbus::Error> = async_io::block_on(async {
        let conn = zbus::Connection::system().await?;
        let proxy = zbus::Proxy::new(
            &conn,
            "org.freedesktop.login1",
            "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager",
        )
        .await?;
        let s: String = proxy.call("CanSuspend", &()).await.unwrap_or_else(|_| "yes".into());
        let h: String = proxy.call("CanHibernate", &()).await.unwrap_or_else(|_| "no".into());
        let sh: String = proxy
            .call("CanSuspendThenHibernate", &())
            .await
            .unwrap_or_else(|_| "no".into());
        Ok((s == "yes", h == "yes", sh == "yes"))
    });

    if let Ok((s, h, sh)) = dbus_res {
        can_suspend = s;
        can_hib = h && disk_swap;
        can_s2h = sh && disk_swap;
    }

    let has_lid_switch = find_lid_state_path().is_some();
    let has_backlight = Path::new("/sys/class/backlight")
        .read_dir()
        .map(|mut d| d.next().is_some())
        .unwrap_or(false);

    SleepCapabilities {
        can_suspend,
        can_hibernate: can_hib,
        can_suspend_then_hibernate: can_s2h,
        has_lid_switch,
        has_backlight,
    }
}

fn read_current_brightness_pct() -> Option<u32> {
    let bl_dir = Path::new("/sys/class/backlight");
    let entries = fs::read_dir(bl_dir).ok()?;
    for entry in entries.flatten() {
        let p = entry.path();
        let cur: u64 = fs::read_to_string(p.join("brightness"))
            .ok()?
            .trim()
            .parse()
            .ok()?;
        let max: u64 = fs::read_to_string(p.join("max_brightness"))
            .ok()?
            .trim()
            .parse()
            .ok()?;
        if max > 0 {
            return Some(((cur * 100) / max) as u32);
        }
    }
    None
}

fn has_logind_block_inhibitor(target: &str) -> bool {
    let res: Result<bool, zbus::Error> = async_io::block_on(async {
        let conn = zbus::Connection::system().await?;
        let proxy = zbus::Proxy::new(
            &conn,
            "org.freedesktop.login1",
            "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager",
        )
        .await?;
        let list: Vec<(String, String, String, String, u32, u32)> =
            proxy.call("ListInhibitors", &()).await?;
        for (what, who, _why, mode, _uid, _pid) in list {
            if mode == "block"
                && who != "NEXA Power"
                && what.split(':').any(|w| w.trim() == target)
            {
                return Ok(true);
            }
        }
        Ok(false)
    });
    res.unwrap_or(false)
}

fn is_media_playing() -> bool {
    if let Ok(out) = Command::new("playerctl").args(["-a", "status"]).output() {
        let txt = String::from_utf8_lossy(&out.stdout);
        return txt.lines().any(|l| l.trim().eq_ignore_ascii_case("Playing"));
    }
    false
}

fn is_idle_inhibited(cfg: &PowerConfig) -> bool {
    if is_stay_awake_active(cfg) {
        return true;
    }
    if has_logind_block_inhibitor("idle") {
        return true;
    }
    if cfg.media_inhibit && is_media_playing() {
        return true;
    }
    false
}

fn is_sleep_inhibited(cfg: &PowerConfig) -> bool {
    if is_stay_awake_active(cfg) {
        return true;
    }
    if has_logind_block_inhibitor("sleep") || has_logind_block_inhibitor("idle") {
        return true;
    }
    if cfg.media_inhibit && is_media_playing() {
        return true;
    }
    false
}

fn ensure_wayland_env() {
    if env::var("XDG_RUNTIME_DIR").is_err() {
        let uid = unsafe { libc::getuid() };
        let runtime = format!("/run/user/{uid}");
        if Path::new(&runtime).is_dir() {
            unsafe {
                env::set_var("XDG_RUNTIME_DIR", &runtime);
            }
        }
    }
    if env::var("WAYLAND_DISPLAY").is_err() {
        if let Ok(rt) = env::var("XDG_RUNTIME_DIR") {
            if let Ok(entries) = fs::read_dir(&rt) {
                for entry in entries.flatten() {
                    let name = entry.file_name().to_string_lossy().to_string();
                    if name.starts_with("wayland-") && !name.ends_with(".lock") {
                        unsafe {
                            env::set_var("WAYLAND_DISPLAY", &name);
                        }
                        break;
                    }
                }
            }
        }
    }
}

fn trigger_lock_if_unlocked() {
    if !crate::desktop::lock::lock_flag_path().exists() {
        let _ = crate::desktop::lock::trigger_lock();
    }
}

fn execute_sleep_action(cfg: &PowerConfig) {
    if cfg.lock_on_sleep && !crate::desktop::lock::lock_flag_path().exists() {
        let _ = crate::desktop::lock::trigger_lock();
        thread::sleep(Duration::from_millis(300));
    }

    let caps = check_sleep_capabilities();
    let subcmd = match cfg.sleep_mode.as_str() {
        "hibernate" if caps.can_hibernate => "hibernate",
        "suspend-then-hibernate" if caps.can_suspend_then_hibernate => "suspend-then-hibernate",
        _ => "suspend",
    };

    let _ = Command::new("systemctl").arg(subcmd).status();
}

fn restore_display_and_brightness(rt: &Arc<Mutex<IdleRuntimeState>>) {
    let (need_dpms, need_bl) = {
        if let Ok(mut st) = rt.lock() {
            let dpms = st.did_screen_off;
            let bl = st.did_dim || st.did_screen_off;
            st.did_dim = false;
            st.did_screen_off = false;
            (dpms, bl)
        } else {
            (true, false)
        }
    };

    if need_dpms {
        let _ = Command::new("hyprctl")
            .args(["dispatch", "dpms", "on"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    if need_bl {
        let _ = Command::new("brightnessctl")
            .arg("-r")
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// WAYLAND `ext-idle-notify-v1` CLIENT ENGINE
// ─────────────────────────────────────────────────────────────────────────────

struct WaylandIdleClient {
    seat: Option<wl_seat::WlSeat>,
    notifier: Option<ext_idle_notifier_v1::ExtIdleNotifierV1>,
    notifications: Vec<ext_idle_notification_v1::ExtIdleNotificationV1>,
    runtime: Arc<Mutex<IdleRuntimeState>>,
}

impl WaylandIdleClient {
    fn clear_notifications(&mut self) {
        for n in self.notifications.drain(..) {
            n.destroy();
        }
    }

    fn arm_timers(&mut self, qh: &QueueHandle<Self>, cfg: &PowerConfig, on_battery: bool) {
        self.clear_notifications();

        if is_stay_awake_active(cfg) {
            restore_display_and_brightness(&self.runtime);
            println!("[NEXA Idle Engine] Stay Awake active — all idle timers paused.");
            return;
        }

        let (Some(seat), Some(notifier)) = (&self.seat, &self.notifier) else {
            return;
        };

        let (screen_off, lock_sec, sleep_sec) = if on_battery {
            (cfg.screen_off_battery, cfg.lock_battery, cfg.sleep_battery)
        } else {
            (cfg.screen_off_ac, cfg.lock_ac, cfg.sleep_ac)
        };

        // Stage 1: Smart Pre-Off Dimming
        if screen_off > 15 && cfg.dim_enabled {
            let dim_sec = if screen_off > 45 {
                screen_off - 20
            } else {
                screen_off / 2
            };
            let n = notifier.get_idle_notification(dim_sec * 1000, seat, qh, IdleStage::Dim);
            self.notifications.push(n);
        }

        // Stage 2: Screen Light / DPMS Off (0 = Never)
        if screen_off > 0 {
            let n =
                notifier.get_idle_notification(screen_off * 1000, seat, qh, IdleStage::ScreenOff);
            self.notifications.push(n);
        }

        // Stage 3: Inactivity Screen Lock (0 = Never)
        if lock_sec > 0 {
            let n = notifier.get_idle_notification(lock_sec * 1000, seat, qh, IdleStage::Lock);
            self.notifications.push(n);
        }

        // Stage 4: System Sleep / Suspend (0 = Never)
        if sleep_sec > 0 {
            let n = notifier.get_idle_notification(sleep_sec * 1000, seat, qh, IdleStage::Sleep);
            self.notifications.push(n);
        }

        println!(
            "[NEXA Idle Engine] Armed [{}] timers -> screen_off={}s, lock={}s, sleep={}s (dim={})",
            if on_battery { "Battery" } else { "AC" },
            screen_off,
            lock_sec,
            sleep_sec,
            cfg.dim_enabled && screen_off > 15
        );
    }
}

impl Dispatch<wl_registry::WlRegistry, ()> for WaylandIdleClient {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global {
            name,
            interface,
            version,
        } = event
        {
            match interface.as_str() {
                "wl_seat" if state.seat.is_none() => {
                    let seat = registry.bind::<wl_seat::WlSeat, _, _>(name, version.min(5), qh, ());
                    state.seat = Some(seat);
                }
                "ext_idle_notifier_v1" if state.notifier.is_none() => {
                    let notifier = registry
                        .bind::<ext_idle_notifier_v1::ExtIdleNotifierV1, _, _>(
                            name,
                            version.min(1),
                            qh,
                            (),
                        );
                    state.notifier = Some(notifier);
                }
                _ => {}
            }
        }
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for WaylandIdleClient {
    fn event(
        _: &mut Self,
        _: &wl_seat::WlSeat,
        _: wl_seat::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ext_idle_notifier_v1::ExtIdleNotifierV1, ()> for WaylandIdleClient {
    fn event(
        _: &mut Self,
        _: &ext_idle_notifier_v1::ExtIdleNotifierV1,
        _: ext_idle_notifier_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ext_idle_notification_v1::ExtIdleNotificationV1, IdleStage> for WaylandIdleClient {
    fn event(
        state: &mut Self,
        _: &ext_idle_notification_v1::ExtIdleNotificationV1,
        event: ext_idle_notification_v1::Event,
        stage: &IdleStage,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let rt = Arc::clone(&state.runtime);
        let stage = *stage;

        match event {
            ext_idle_notification_v1::Event::Idled => {
                thread::spawn(move || {
                    let cfg = load_config();
                    match stage {
                        IdleStage::Dim => {
                            if is_idle_inhibited(&cfg) {
                                return;
                            }
                            let target_pct = cfg.dim_percent.clamp(2, 50);
                            if let Some(cur_pct) = read_current_brightness_pct() {
                                if cur_pct <= target_pct {
                                    return;
                                }
                            }
                            if Command::new("brightnessctl")
                                .args(["-s", "set", &format!("{target_pct}%")])
                                .stdout(Stdio::null())
                                .stderr(Stdio::null())
                                .status()
                                .map(|s| s.success())
                                .unwrap_or(false)
                            {
                                if let Ok(mut st) = rt.lock() {
                                    st.did_dim = true;
                                }
                            }
                        }
                        IdleStage::ScreenOff => {
                            if is_idle_inhibited(&cfg) {
                                return;
                            }
                            let already_saved = rt.lock().map(|s| s.did_dim).unwrap_or(false);
                            if already_saved {
                                let _ = Command::new("brightnessctl")
                                    .args(["set", "0"])
                                    .stdout(Stdio::null())
                                    .stderr(Stdio::null())
                                    .status();
                            } else {
                                let _ = Command::new("brightnessctl")
                                    .args(["-s", "set", "0"])
                                    .stdout(Stdio::null())
                                    .stderr(Stdio::null())
                                    .status();
                            }
                            let _ = Command::new("hyprctl")
                                .args(["dispatch", "dpms", "off"])
                                .stdout(Stdio::null())
                                .stderr(Stdio::null())
                                .status();
                            if let Ok(mut st) = rt.lock() {
                                st.did_screen_off = true;
                            }
                        }
                        IdleStage::Lock => {
                            if is_idle_inhibited(&cfg) {
                                return;
                            }
                            trigger_lock_if_unlocked();
                        }
                        IdleStage::Sleep => {
                            if is_sleep_inhibited(&cfg) {
                                return;
                            }
                            execute_sleep_action(&cfg);
                        }
                    }
                });
            }
            ext_idle_notification_v1::Event::Resumed => {
                thread::spawn(move || match stage {
                    IdleStage::Dim => {
                        let should_restore = if let Ok(mut st) = rt.lock() {
                            if st.did_dim && !st.did_screen_off {
                                st.did_dim = false;
                                true
                            } else {
                                false
                            }
                        } else {
                            false
                        };
                        if should_restore {
                            let _ = Command::new("brightnessctl")
                                .arg("-r")
                                .stdout(Stdio::null())
                                .stderr(Stdio::null())
                                .status();
                        }
                    }
                    IdleStage::ScreenOff => {
                        restore_display_and_brightness(&rt);
                    }
                    IdleStage::Lock | IdleStage::Sleep => {}
                });
            }
            _ => {}
        }
    }
}

fn run_wayland_loop(runtime: Arc<Mutex<IdleRuntimeState>>) {
    loop {
        ensure_wayland_env();
        let conn = match Connection::connect_to_env() {
            Ok(c) => c,
            Err(e) => {
                eprintln!("[NEXA Idle Engine] Waiting for Wayland compositor: {e}");
                thread::sleep(Duration::from_secs(2));
                continue;
            }
        };

        let mut event_queue = conn.new_event_queue();
        let qh = event_queue.handle();
        let display = conn.display();
        let _registry = display.get_registry(&qh, ());

        let mut client = WaylandIdleClient {
            seat: None,
            notifier: None,
            notifications: Vec::new(),
            runtime: Arc::clone(&runtime),
        };

        if let Err(e) = event_queue.roundtrip(&mut client) {
            eprintln!("[NEXA Idle Engine] Wayland roundtrip failed: {e}");
            thread::sleep(Duration::from_secs(2));
            continue;
        }

        if client.seat.is_none() || client.notifier.is_none() {
            eprintln!(
                "[NEXA Idle Engine] Compositor missing wl_seat or ext_idle_notifier_v1; retrying..."
            );
            thread::sleep(Duration::from_secs(3));
            continue;
        }

        let cfg_path = get_config_path();
        let mut last_mtime = fs::metadata(&cfg_path).and_then(|m| m.modified()).ok();
        let mut last_on_battery = is_on_battery();
        let mut current_cfg = load_config();
        let mut last_stay_awake = is_stay_awake_active(&current_cfg);

        RELOAD_FLAG.store(false, Ordering::SeqCst);
        client.arm_timers(&qh, &current_cfg, last_on_battery);
        let _ = conn.flush();

        loop {
            if let Err(e) = event_queue.dispatch_pending(&mut client) {
                eprintln!("[NEXA Idle Engine] Wayland dispatch error: {e}");
                break;
            }
            let _ = conn.flush();

            // Check hot-reload triggers: SIGUSR1 / explicit reload / power.json mtime / AC-Battery / StayAwake expiry
            let cur_mtime = fs::metadata(&cfg_path).and_then(|m| m.modified()).ok();
            let cur_on_battery = is_on_battery();
            let flag_triggered = RELOAD_FLAG.swap(false, Ordering::SeqCst);
            let stay_awake_now = is_stay_awake_active(&current_cfg);

            if flag_triggered
                || cur_mtime != last_mtime
                || cur_on_battery != last_on_battery
                || stay_awake_now != last_stay_awake
            {
                last_mtime = cur_mtime;
                last_on_battery = cur_on_battery;
                current_cfg = load_config();
                last_stay_awake = is_stay_awake_active(&current_cfg);

                client.arm_timers(&qh, &current_cfg, last_on_battery);
                let _ = conn.flush();
            }

            if let Some(guard) = conn.prepare_read() {
                let fd = guard.connection_fd().as_raw_fd();
                let mut pfd = libc::pollfd {
                    fd,
                    events: libc::POLLIN,
                    revents: 0,
                };
                let ret = unsafe { libc::poll(&mut pfd, 1, 500) };
                if ret > 0 && (pfd.revents & libc::POLLIN) != 0 {
                    if let Err(e) = guard.read() {
                        eprintln!("[NEXA Idle Engine] Wayland socket closed: {e}");
                        break;
                    }
                }
            }

            if let Err(e) = event_queue.dispatch_pending(&mut client) {
                eprintln!("[NEXA Idle Engine] Wayland dispatch error: {e}");
                break;
            }
        }

        thread::sleep(Duration::from_secs(1));
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// LOGIND D-BUS LIFECYCLE (`PrepareForSleep` + LID INHIBITOR FD)
// ─────────────────────────────────────────────────────────────────────────────

fn run_logind_dbus_loop(runtime: Arc<Mutex<IdleRuntimeState>>) {
    loop {
        let res: Result<(), zbus::Error> = async_io::block_on(async {
            let conn = zbus::Connection::system().await?;
            let proxy = zbus::Proxy::new(
                &conn,
                "org.freedesktop.login1",
                "/org/freedesktop/login1",
                "org.freedesktop.login1.Manager",
            )
            .await?;

            // Hold `handle-lid-switch` inhibitor FD so `nexad` manages AC vs Battery lid policy
            let _lid_inhibit_fd: Option<zbus::zvariant::OwnedFd> = proxy
                .call(
                    "Inhibit",
                    &(
                        "handle-lid-switch",
                        "NEXA Power",
                        "Managed by NEXA Native Rust Power Engine",
                        "block",
                    ),
                )
                .await
                .ok();

            if _lid_inhibit_fd.is_some() {
                println!("[NEXA Idle Engine] Acquired logind lid-switch inhibitor lock.");
            }

            let mut sleep_stream = proxy.receive_signal("PrepareForSleep").await?;
            while let Some(msg) = sleep_stream.next().await {
                if let Ok(going_to_sleep) = msg.body().deserialize::<bool>() {
                    if going_to_sleep {
                        let cfg = load_config();
                        if cfg.lock_on_sleep {
                            trigger_lock_if_unlocked();
                        }
                    } else {
                        // System woke from suspend — force DPMS on, restore brightness, reset timers
                        let _ = Command::new("hyprctl")
                            .args(["dispatch", "dpms", "on"])
                            .stdout(Stdio::null())
                            .stderr(Stdio::null())
                            .status();
                        restore_display_and_brightness(&runtime);
                        request_reload();
                    }
                }
            }
            Ok(())
        });

        if let Err(e) = res {
            eprintln!("[NEXA Idle Engine] logind D-Bus watcher error: {e}; retrying in 3s...");
        }
        thread::sleep(Duration::from_secs(3));
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// LID SWITCH & CLAMSHELL MONITOR
// ─────────────────────────────────────────────────────────────────────────────

fn find_lid_state_path() -> Option<PathBuf> {
    let base = Path::new("/proc/acpi/button/lid");
    if let Ok(entries) = fs::read_dir(base) {
        for entry in entries.flatten() {
            let state_file = entry.path().join("state");
            if state_file.exists() {
                return Some(state_file);
            }
        }
    }
    None
}

fn read_lid_closed(path: &Path) -> Option<bool> {
    let txt = fs::read_to_string(path).ok()?;
    if txt.contains("closed") {
        Some(true)
    } else if txt.contains("open") {
        Some(false)
    } else {
        None
    }
}

/// Inspects `hyprctl monitors -j` and returns `(internal_panel_name, external_monitor_count)`.
fn inspect_hypr_monitors() -> (Option<String>, usize) {
    let Ok(out) = Command::new("hyprctl").args(["monitors", "-j"]).output() else {
        return (None, 0);
    };
    let Ok(arr) = serde_json::from_slice::<Vec<serde_json::Value>>(&out.stdout) else {
        return (None, 0);
    };

    let mut internal: Option<String> = None;
    let mut external_count = 0usize;

    for mon in arr {
        if let Some(name) = mon.get("name").and_then(|v| v.as_str()) {
            if name.starts_with("eDP") || name.starts_with("LVDS") || name.starts_with("DSI") {
                internal = Some(name.to_string());
            } else {
                external_count += 1;
            }
        }
    }

    (internal, external_count)
}

fn run_lid_watcher_loop(runtime: Arc<Mutex<IdleRuntimeState>>) {
    let Some(lid_path) = find_lid_state_path() else {
        return;
    };

    let mut last_closed = read_lid_closed(&lid_path);

    loop {
        thread::sleep(Duration::from_millis(500));
        let Some(closed) = read_lid_closed(&lid_path) else {
            continue;
        };

        if last_closed == Some(closed) {
            continue;
        }
        last_closed = Some(closed);

        if closed {
            let cfg = load_config();
            let on_bat = is_on_battery();
            let policy = if on_bat {
                cfg.lid_battery.as_str()
            } else {
                cfg.lid_ac.as_str()
            };

            println!(
                "[NEXA Lid Watcher] Lid closed (source={}, policy={})",
                if on_bat { "Battery" } else { "AC" },
                policy
            );

            match policy {
                "sleep" => {
                    execute_sleep_action(&cfg);
                }
                "lock" => {
                    trigger_lock_if_unlocked();
                    let _ = Command::new("hyprctl")
                        .args(["dispatch", "dpms", "off"])
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .status();
                }
                "clamshell" => {
                    let (internal_panel, ext_count) = inspect_hypr_monitors();
                    if ext_count > 0 {
                        if let Some(ref panel) = internal_panel {
                            if let Ok(mut st) = runtime.lock() {
                                st.clamshell_disabled_output = Some(panel.clone());
                            }
                        }
                        if let Err(e) = crate::display::handle_clamshell_lid_transition(true) {
                            eprintln!("[NEXA Lid Watcher] Display manager clamshell fallback ({e})");
                            if let Some(panel) = internal_panel {
                                let _ = Command::new("hyprctl")
                                    .args(["keyword", "monitor", &format!("{panel},disable")])
                                    .stdout(Stdio::null())
                                    .stderr(Stdio::null())
                                    .status();
                            }
                        }
                    } else {
                        // Safe thermal fallback when no external monitor is attached
                        execute_sleep_action(&cfg);
                    }
                }
                "ignore" | _ => {}
            }
        } else {
            println!("[NEXA Lid Watcher] Lid opened — restoring saved 2D display layout.");
            let disabled_panel = runtime
                .lock()
                .ok()
                .and_then(|mut s| s.clamshell_disabled_output.take());

            if disabled_panel.is_some() {
                if let Err(e) = crate::display::handle_clamshell_lid_transition(false) {
                    eprintln!("[NEXA Lid Watcher] Display manager restore fallback ({e})");
                    if let Some(panel) = disabled_panel {
                        let _ = Command::new("hyprctl")
                            .args(["keyword", "monitor", &format!("{panel},preferred,auto,1")])
                            .stdout(Stdio::null())
                            .stderr(Stdio::null())
                            .status();
                    }
                }
            }

            let _ = Command::new("hyprctl")
                .args(["dispatch", "dpms", "on"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
            restore_display_and_brightness(&runtime);
            request_reload();
        }
    }
}

/// Starts the Native Rust Idle, Sleep & Lid background threads inside `nexad power watch`.
pub fn spawn_idle_engine() {
    if ENGINE_STARTED.swap(true, Ordering::SeqCst) {
        request_reload();
        return;
    }

    unsafe {
        libc::signal(libc::SIGUSR1, sigusr1_handler as *const () as libc::sighandler_t);
    }

    kill_legacy_hypridle();

    let runtime = Arc::new(Mutex::new(IdleRuntimeState::default()));

    let rt_wayland = Arc::clone(&runtime);
    thread::spawn(move || {
        run_wayland_loop(rt_wayland);
    });

    let rt_dbus = Arc::clone(&runtime);
    thread::spawn(move || {
        run_logind_dbus_loop(rt_dbus);
    });

    let rt_lid = Arc::clone(&runtime);
    thread::spawn(move || {
        run_lid_watcher_loop(rt_lid);
    });
}

// ─────────────────────────────────────────────────────────────────────────────
// PUBLIC DAEMON SYNC & CLI API
// ─────────────────────────────────────────────────────────────────────────────

/// Signals the running `nexad power watch` daemon to hot-reload timers in memory,
/// or spawns it if not running. Also kills any legacy `hypridle`.
pub fn sync_idle() -> Result<(), String> {
    kill_legacy_hypridle();
    request_reload();

    if is_running_pattern("nexad.*power.*watch") || is_running_pattern("nexad.*battery.*watch") {
        let _ = Command::new("pkill")
            .args(["-USR1", "-f", "nexad.*power.*watch"])
            .output();
        let _ = Command::new("pkill")
            .args(["-USR1", "-f", "nexad.*battery.*watch"])
            .output();
    } else {
        let nexad = get_nexad_bin();
        spawn_detached(&nexad, &["power", "watch"], &[])?;
    }

    Ok(())
}

/// Returns current PowerConfig enriched with live hardware capabilities & daemon status.
pub fn get_config_json() -> Result<String, String> {
    let cfg = load_config();
    let caps = check_sleep_capabilities();
    let daemon_running =
        is_running_pattern("nexad.*power.*watch") || is_running_pattern("nexad.*battery.*watch");

    let mut val = serde_json::to_value(&cfg)
        .map_err(|e| format!("Failed to serialize power config: {e}"))?;

    if let Some(obj) = val.as_object_mut() {
        obj.insert("engine".into(), serde_json::json!("rust-native"));
        obj.insert("daemon_running".into(), serde_json::json!(daemon_running));
        obj.insert(
            "stay_awake_active".into(),
            serde_json::json!(is_stay_awake_active(&cfg)),
        );
        obj.insert(
            "can_suspend".into(),
            serde_json::json!(caps.can_suspend),
        );
        obj.insert(
            "can_hibernate".into(),
            serde_json::json!(caps.can_hibernate),
        );
        obj.insert(
            "can_suspend_then_hibernate".into(),
            serde_json::json!(caps.can_suspend_then_hibernate),
        );
        obj.insert(
            "has_lid_switch".into(),
            serde_json::json!(caps.has_lid_switch),
        );
    }

    serde_json::to_string_pretty(&val)
        .map_err(|e| format!("Failed to encode power config JSON: {e}"))
}

/// Updates PowerConfig from a JSON string and hot-reloads the native Rust idle engine.
pub fn set_config_json(json_str: &str) -> Result<(), String> {
    let mut cfg: PowerConfig = serde_json::from_str(json_str)
        .map_err(|e| format!("Failed to parse JSON power config: {e}"))?;

    cfg.dim_percent = cfg.dim_percent.clamp(2, 50);
    cfg.warning_percent = cfg.warning_percent.clamp(5, 95);
    cfg.critical_percent = cfg.critical_percent.clamp(2, cfg.warning_percent);

    save_config(&cfg)?;
    sync_idle()?;
    Ok(())
}

/// Prints diagnostic status of native Rust idle & sleep management.
pub fn print_status() {
    let cfg = load_config();
    let on_battery = is_on_battery();
    let caps = check_sleep_capabilities();
    let daemon_running =
        is_running_pattern("nexad.*power.*watch") || is_running_pattern("nexad.*battery.*watch");
    let hypridle_running = is_running_exact("hypridle");

    println!("\nNEXA Native Rust Idle, Sleep & Lid Engine Status:\n");
    println!(
        "  • Engine Backend:       Native Rust (Wayland ext-idle-notify-v1 + logind D-Bus)"
    );
    println!(
        "  • Power Daemon:         {}",
        if daemon_running {
            "Running (Active)"
        } else {
            "Stopped"
        }
    );
    println!(
        "  • Legacy hypridle:      {}",
        if hypridle_running {
            "WARNING: Running"
        } else {
            "Disabled (Clean)"
        }
    );
    println!(
        "  • Active Power Source:  {}",
        if on_battery { "Battery" } else { "AC Power" }
    );
    println!(
        "  • Stay Awake Override:  {}",
        if is_stay_awake_active(&cfg) {
            "ACTIVE (Timers Paused)"
        } else {
            "Off"
        }
    );
    println!(
        "  • Screen Off Timeout:   {}s (Smart Dim: {}, {}%)",
        if on_battery {
            cfg.screen_off_battery
        } else {
            cfg.screen_off_ac
        },
        if cfg.dim_enabled { "On" } else { "Off" },
        cfg.dim_percent
    );
    println!(
        "  • Lock Timeout:         {}s (Lock on Sleep: {})",
        if on_battery {
            cfg.lock_battery
        } else {
            cfg.lock_ac
        },
        cfg.lock_on_sleep
    );
    println!(
        "  • Sleep Timeout:        {}s (Mode: {}, Hibernate Supported: {})",
        if on_battery {
            cfg.sleep_battery
        } else {
            cfg.sleep_ac
        },
        cfg.sleep_mode,
        caps.can_hibernate
    );
    println!(
        "  • Lid Close Policy:     Battery='{}' | AC='{}'",
        cfg.lid_battery, cfg.lid_ac
    );
    println!(
        "  • Media Inhibitor:      {}",
        if cfg.media_inhibit {
            "Enabled"
        } else {
            "Disabled"
        }
    );
    println!(
        "  • Safe Mode Threshold:  {} ({}%)\n",
        if cfg.battery_saver_enabled {
            "Enabled"
        } else {
            "Disabled"
        },
        cfg.battery_saver_threshold
    );
}

/// CLI entry point for `nexad hypr idle <subcommand>`
pub fn handle_command(args: &[String]) {
    let sub = args.first().map(String::as_str).unwrap_or("status");
    match sub {
        "sync" => {
            if let Err(e) = sync_idle() {
                eprintln!("[NEXA Idle Sync Error]: {e}");
            }
        }
        "get" => match get_config_json() {
            Ok(json) => println!("{json}"),
            Err(e) => eprintln!("[NEXA Idle Get Error]: {e}"),
        },
        "set" => {
            if let Some(json_str) = args.get(1) {
                if let Err(e) = set_config_json(json_str) {
                    eprintln!("[NEXA Idle Set Error]: {e}");
                } else {
                    println!("{{\"success\":true}}");
                }
            } else {
                eprintln!("Usage: nexad hypr idle set '<json>'");
            }
        }
        "stay-awake" => {
            let mut cfg = load_config();
            let mode = args.get(1).map(String::as_str).unwrap_or("toggle");
            match mode {
                "on" | "indefinite" | "true" => {
                    cfg.stay_awake = true;
                    cfg.stay_awake_until = 0;
                }
                "30m" => {
                    cfg.stay_awake = true;
                    cfg.stay_awake_until = now_unix_secs() + 1800;
                }
                "1h" => {
                    cfg.stay_awake = true;
                    cfg.stay_awake_until = now_unix_secs() + 3600;
                }
                "2h" => {
                    cfg.stay_awake = true;
                    cfg.stay_awake_until = now_unix_secs() + 7200;
                }
                "off" | "false" => {
                    cfg.stay_awake = false;
                    cfg.stay_awake_until = 0;
                }
                _ => {
                    let next = !is_stay_awake_active(&cfg);
                    cfg.stay_awake = next;
                    cfg.stay_awake_until = 0;
                }
            }
            if let Err(e) = save_config(&cfg).and_then(|_| sync_idle()) {
                eprintln!("[NEXA StayAwake Error]: {e}");
            } else {
                println!(
                    "{{\"stay_awake\":{},\"stay_awake_until\":{}}}",
                    cfg.stay_awake, cfg.stay_awake_until
                );
            }
        }
        "status" => {
            print_status();
        }
        other => {
            eprintln!(
                "Unknown idle subcommand: '{other}'. Use 'sync', 'get', 'set', 'stay-awake', or 'status'."
            );
        }
    }
}
