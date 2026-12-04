use serde::{Deserialize, Serialize};
use std::{
    env, fs,
    path::PathBuf,
    process::{Command, Stdio},
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

#[derive(Debug, Serialize)]
struct RecorderResponse {
    success: bool,
    action: &'static str,

    recording: bool,
    paused: bool,

    pid: Option<u32>,
    path: Option<String>,
    monitor: Option<String>,

    elapsed: u64,

    message: String,
}

#[derive(Debug, Serialize, Deserialize)]
struct RecorderState {
    pid: u32,
    path: String,
    #[serde(default)]
    monitor: Option<String>,

    started_at: u64,

    paused: bool,
    paused_at: Option<u64>,

    total_paused: u64,
}

// ============================================================
// JSON
// ============================================================

fn print_json<T: Serialize>(value: &T) {
    match serde_json::to_string(value) {
        Ok(json) => {
            println!("{json}");
        }

        Err(error) => {
            eprintln!("Failed to serialize recorder response: {error}");
        }
    }
}

// ============================================================
// PATHS
// ============================================================

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct RecorderUserConfig {
    framerate: u32,
    framerate_mode: String,
    quality: String,
    rate_control: String,
    max_resolution: String,
    codec: String,
    encoder: String,
    show_cursor: bool,
    color_range: String,
    keyframe_interval: u32,
    container: String,
    save_dir: String,
    audio_codec: String,
    audio_bitrate: u32,
}

impl Default for RecorderUserConfig {
    fn default() -> Self {
        Self {
            framerate: 60,
            framerate_mode: "cfr".to_string(),
            quality: "very_high".to_string(),
            rate_control: "quality".to_string(),
            max_resolution: "native".to_string(),
            codec: "h264".to_string(),
            encoder: "gpu".to_string(),
            show_cursor: true,
            color_range: "limited".to_string(),
            keyframe_interval: 2,
            container: "mp4".to_string(),
            save_dir: String::new(),
            audio_codec: "opus".to_string(),
            audio_bitrate: 0,
        }
    }
}

fn load_user_config() -> RecorderUserConfig {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    let cfg_path = PathBuf::from(home).join(".config/nexa/config/recorder.json");
    let Ok(content) = fs::read_to_string(cfg_path) else {
        return RecorderUserConfig::default();
    };
    serde_json::from_str(&content).unwrap_or_default()
}

fn expand_home_dir(raw: &str) -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    let trimmed = raw.trim();
    if trimmed == "~" {
        PathBuf::from(home)
    } else if let Some(rest) = trimmed.strip_prefix("~/") {
        PathBuf::from(home).join(rest)
    } else {
        PathBuf::from(trimmed)
    }
}

fn recordings_dir(cfg: &RecorderUserConfig) -> PathBuf {
    if !cfg.save_dir.trim().is_empty() {
        return expand_home_dir(&cfg.save_dir);
    }
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home).join("Videos").join("Recordings")
}

fn has_binary(name: &str) -> bool {
    Command::new("which")
        .arg(name)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn slurp_to_gsr_region(geom: &str) -> Option<String> {
    // slurp outputs "X,Y WxH"; gpu-screen-recorder expects "WxH+X+Y"
    let (pos, size) = geom.trim().split_once(' ')?;
    let (x, y) = pos.split_once(',')?;
    Some(format!("{size}+{x}+{y}"))
}

fn runtime_dir() -> PathBuf {
    if let Ok(path) = env::var("XDG_RUNTIME_DIR") {
        return PathBuf::from(path).join("nexa");
    }

    env::temp_dir().join("nexa")
}

fn state_path() -> PathBuf {
    runtime_dir().join("recorder.json")
}

fn log_path() -> PathBuf {
    runtime_dir().join("recorder.log")
}

// ============================================================
// TIME
// ============================================================

fn now_seconds() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

fn timestamp() -> String {
    let now = now_seconds();
    crate::core::system::format_timestamp(now as i64)
}

// ============================================================
// ELAPSED
// ============================================================

fn elapsed_time(state: &RecorderState) -> u64 {
    let end = if state.paused {
        state.paused_at.unwrap_or_else(now_seconds)
    } else {
        now_seconds()
    };

    end.saturating_sub(state.started_at)
        .saturating_sub(state.total_paused)
}

// ============================================================
// STATE
// ============================================================

fn load_state() -> Option<RecorderState> {
    let content = fs::read_to_string(state_path()).ok()?;

    serde_json::from_str(&content).ok()
}

fn save_state(state: &RecorderState) -> Result<(), String> {
    let json = serde_json::to_string(state)
        .map_err(|error| format!("Failed to serialize recorder state: {error}"))?;
    crate::core::fs_utils::atomic_write(state_path(), json)
}

fn clear_state() {
    let _ = fs::remove_file(state_path());
}

// ============================================================
// PROCESS
// ============================================================

fn process_alive(pid: u32) -> bool {
    unsafe { libc::kill(pid as libc::pid_t, 0) == 0 }
}

fn send_signal(signal: &str, pid: u32) -> Result<(), String> {
    let sig = match signal {
        "-STOP" | "STOP" | "SIGSTOP" => libc::SIGSTOP,
        "-CONT" | "CONT" | "SIGCONT" => libc::SIGCONT,
        "-INT" | "INT" | "SIGINT" => libc::SIGINT,
        "-TERM" | "TERM" | "SIGTERM" => libc::SIGTERM,
        _ => libc::SIGINT,
    };
    let res = unsafe { libc::kill(pid as libc::pid_t, sig) };
    if res == 0 {
        Ok(())
    } else {
        Err(format!("Signal {signal} to pid {pid} failed: {}", std::io::Error::last_os_error()))
    }
}

fn active_state() -> Option<RecorderState> {
    let state = load_state()?;

    if process_alive(state.pid) {
        Some(state)
    } else {
        clear_state();
        None
    }
}

// ============================================================
// RESPONSE HELPERS
// ============================================================

fn state_response(action: &'static str, state: &RecorderState, message: String) {
    print_json(&RecorderResponse {
        success: true,
        action,

        recording: true,
        paused: state.paused,

        pid: Some(state.pid),

        path: Some(state.path.clone()),
        monitor: state.monitor.clone(),

        elapsed: elapsed_time(state),

        message,
    });
}

/// Resolves the target Wayland output name for screen recording / capture via Hyprland UNIX socket.
/// Ensures `wf-recorder` NEVER stalls on stdin asking which output to capture on multimonitor setups!
pub fn resolve_target_monitor(requested: Option<&str>) -> Option<String> {
    if let Some(req) = requested {
        let trimmed = req.trim();
        if trimmed.eq_ignore_ascii_case("all") || trimmed == "*" {
            return None;
        }
        if !trimmed.is_empty()
            && !trimmed.eq_ignore_ascii_case("focused")
            && !trimmed.eq_ignore_ascii_case("active")
        {
            return Some(trimmed.to_string());
        }
    }

    if let Ok(raw) = crate::display::backend::hyprctl_command("j/monitors") {
        if let Ok(arr) = serde_json::from_str::<Vec<serde_json::Value>>(&raw) {
            if let Some(focused) = arr
                .iter()
                .find(|m| m.get("focused").and_then(|v| v.as_bool()) == Some(true))
                .and_then(|m| m.get("name").and_then(|v| v.as_str()))
            {
                return Some(focused.to_string());
            }
            if let Some(first_active) = arr
                .iter()
                .find(|m| m.get("disabled").and_then(|v| v.as_bool()) != Some(true))
                .and_then(|m| m.get("name").and_then(|v| v.as_str()))
            {
                return Some(first_active.to_string());
            }
        }
    }

    None
}

// ============================================================
// START
// ============================================================

pub fn start() {
    start_with_options(None, None);
}

pub fn start_with_options(requested_monitor: Option<&str>, region: Option<&str>) {
    if let Some(state) = active_state() {
        print_json(&RecorderResponse {
            success: false,
            action: "start",

            recording: true,
            paused: state.paused,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: "Screen recording is already active".to_string(),
        });

        return;
    }

    let cfg = load_user_config();
    let directory = recordings_dir(&cfg);

    if let Err(error) = fs::create_dir_all(&directory) {
        print_json(&RecorderResponse {
            success: false,
            action: "start",

            recording: false,
            paused: false,

            pid: None,
            path: None,
            monitor: None,

            elapsed: 0,

            message: format!("Failed to create recording directory: {error}"),
        });

        return;
    }

    if let Err(error) = fs::create_dir_all(runtime_dir()) {
        print_json(&RecorderResponse {
            success: false,
            action: "start",

            recording: false,
            paused: false,

            pid: None,
            path: None,
            monitor: None,

            elapsed: 0,

            message: format!("Failed to create recorder runtime directory: {error}"),
        });

        return;
    }

    let resolved_region = if region == Some("slurp") {
        match Command::new("slurp").output() {
            Ok(out) if out.status.success() => {
                let g = String::from_utf8_lossy(&out.stdout).trim().to_string();
                if g.is_empty() {
                    print_json(&RecorderResponse {
                        success: false,
                        action: "start",
                        recording: false,
                        paused: false,
                        pid: None,
                        path: None,
                        monitor: None,
                        elapsed: 0,
                        message: "Region selection cancelled".to_string(),
                    });
                    return;
                }
                Some(g)
            }
            _ => {
                print_json(&RecorderResponse {
                    success: false,
                    action: "start",
                    recording: false,
                    paused: false,
                    pid: None,
                    path: None,
                    monitor: None,
                    elapsed: 0,
                    message: "Recording region selection cancelled".to_string(),
                });
                return;
            }
        }
    } else {
        region.map(String::from)
    };

    let resolved_monitor = if resolved_region.is_none() {
        resolve_target_monitor(requested_monitor)
    } else {
        None
    };

    let ext = match cfg.container.as_str() {
        "mkv" | "webm" => cfg.container.as_str(),
        _ => "mp4",
    };

    let filename = if let Some(ref mon) = resolved_monitor {
        format!("Recording_{}_{}.{}", mon, timestamp(), ext)
    } else {
        format!("Recording_{}.{}", timestamp(), ext)
    };

    let path = directory.join(filename);

    let stdout = fs::File::create(log_path());

    let stderr = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(log_path());

    let stdout = stdout.map(Stdio::from).unwrap_or_else(|_| Stdio::null());

    let stderr = stderr.map(Stdio::from).unwrap_or_else(|_| Stdio::null());

    let use_wf_for_compat = ext == "webm" || (cfg.encoder == "cpu" && cfg.codec == "hevc");

    let child = if !use_wf_for_compat && has_binary("gpu-screen-recorder") {
        let mut cmd = Command::new("gpu-screen-recorder");
        if let Some(ref geom) = resolved_region {
            if let Some(gsr_region) = slurp_to_gsr_region(geom) {
                cmd.arg("-w").arg("region").arg("-region").arg(gsr_region);
            } else {
                cmd.arg("-w").arg("screen");
            }
        } else if let Some(ref mon) = resolved_monitor {
            cmd.arg("-w").arg(mon);
        } else {
            cmd.arg("-w").arg("screen");
        }

        let res_arg = match cfg.max_resolution.as_str() {
            "1080p" => "1920x1080",
            "1440p" => "2560x1440",
            "4k" | "4K" => "3840x2160",
            _ => "0x0",
        };
        cmd.arg("-s").arg(res_arg);

        let fps = cfg.framerate.clamp(15, 240);
        let fmode = match cfg.framerate_mode.as_str() {
            "vfr" => "vfr",
            _ => "cfr",
        };
        cmd.arg("-f").arg(fps.to_string()).arg("-fm").arg(fmode);

        let mut codec = match cfg.codec.as_str() {
            "hevc" => "hevc",
            _ => "h264",
        };
        let encoder = match cfg.encoder.as_str() {
            "cpu" => "cpu",
            _ => "gpu",
        };
        if encoder == "cpu" {
            codec = "h264";
        }
        cmd.arg("-k").arg(codec);

        if cfg.rate_control == "constant" {
            let kbps = match cfg.quality.as_str() {
                "medium" => "6000",
                "high" => "12000",
                "ultra" => "35000",
                _ => "20000",
            };
            cmd.arg("-bm").arg("cbr").arg("-q").arg(kbps);
        } else {
            let qual = match cfg.quality.as_str() {
                "medium" | "high" | "very_high" | "ultra" => cfg.quality.as_str(),
                _ => "very_high",
            };
            cmd.arg("-bm").arg("qp").arg("-q").arg(qual);
        }

        let cursor = if cfg.show_cursor { "yes" } else { "no" };
        let color_range = match cfg.color_range.as_str() {
            "full" => "full",
            _ => "limited",
        };
        let keyint = cfg.keyframe_interval.clamp(1, 10);
        let acodec = match cfg.audio_codec.as_str() {
            "aac" => "aac",
            _ => "opus",
        };

        cmd.arg("-cursor")
            .arg(cursor)
            .arg("-c")
            .arg(ext)
            .arg("-ac")
            .arg(acodec);

        if cfg.audio_bitrate > 0 {
            cmd.arg("-ab").arg(cfg.audio_bitrate.to_string());
        }

        cmd.arg("-a")
            .arg("default_output")
            .arg("-cr")
            .arg(color_range)
            .arg("-keyint")
            .arg(keyint.to_string())
            .arg("-encoder")
            .arg(encoder)
            .arg("-fallback-cpu-encoding")
            .arg("yes")
            .arg("-v")
            .arg("no")
            .arg("-o")
            .arg(&path)
            .stdin(Stdio::null())
            .stdout(stdout)
            .stderr(stderr)
            .spawn()
    } else {
        let mut cmd = Command::new("wf-recorder");
        if let Some(ref geom) = resolved_region {
            cmd.arg("-g").arg(geom);
        } else if let Some(ref mon) = resolved_monitor {
            cmd.arg("-o").arg(mon);
        }
        let fps = cfg.framerate.clamp(15, 240);
        cmd.arg("-r").arg(fps.to_string());
        if cfg.framerate_mode != "vfr" {
            cmd.arg("-D");
        }
        if ext == "webm" {
            cmd.arg("-c")
                .arg("libvpx-vp9")
                .arg("-p")
                .arg("deadline=realtime")
                .arg("-p")
                .arg("cpu-used=4")
                .arg("-C")
                .arg("libopus");
        } else {
            let vcodec = match (cfg.encoder.as_str(), cfg.codec.as_str()) {
                ("cpu", "hevc") => "libx265",
                ("cpu", _) => "libx264",
                (_, "hevc") => "hevc_vaapi",
                _ => "h264_vaapi",
            };
            let acodec = if cfg.audio_codec == "aac" { "aac" } else { "libopus" };
            cmd.arg("-c").arg(vcodec).arg("-C").arg(acodec);
        }
        if cfg.audio_bitrate > 0 {
            cmd.arg("-P").arg(format!("b={}k", cfg.audio_bitrate));
        }
        cmd.arg("-a")
            .arg("-f")
            .arg(&path)
            .stdin(Stdio::null())
            .stdout(stdout)
            .stderr(stderr)
            .spawn()
    };

    let child = match child {
        Ok(child) => child,

        Err(error) => {
            print_json(&RecorderResponse {
                success: false,
                action: "start",

                recording: false,
                paused: false,

                pid: None,
                path: None,
                monitor: None,

                elapsed: 0,

                message: format!("Failed to start wf-recorder: {error}"),
            });

            return;
        }
    };

    let state = RecorderState {
        pid: child.id(),

        path: path.to_string_lossy().to_string(),
        monitor: resolved_monitor.clone(),

        started_at: now_seconds(),

        paused: false,

        paused_at: None,

        total_paused: 0,
    };

    if let Err(error) = save_state(&state) {
        let _ = send_signal("-INT", state.pid);

        print_json(&RecorderResponse {
            success: false,
            action: "start",

            recording: false,
            paused: false,

            pid: None,
            path: None,
            monitor: None,

            elapsed: 0,

            message: error,
        });

        return;
    }

    let msg = if let Some(ref mon) = resolved_monitor {
        format!("Screen recording started on {mon}")
    } else {
        "Screen recording started".to_string()
    };
    state_response("start", &state, msg);
}

// ============================================================
// PAUSE
// ============================================================

pub fn pause() {
    let Some(mut state) = active_state() else {
        print_json(&RecorderResponse {
            success: false,
            action: "pause",

            recording: false,
            paused: false,

            pid: None,
            path: None,
            monitor: None,

            elapsed: 0,

            message: "No active screen recording".to_string(),
        });

        return;
    };

    if state.paused {
        print_json(&RecorderResponse {
            success: false,
            action: "pause",

            recording: true,
            paused: true,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: "Screen recording is already paused".to_string(),
        });

        return;
    }

    if let Err(error) = send_signal("-STOP", state.pid) {
        print_json(&RecorderResponse {
            success: false,
            action: "pause",

            recording: true,
            paused: false,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: error,
        });

        return;
    }

    state.paused = true;

    state.paused_at = Some(now_seconds());

    if let Err(error) = save_state(&state) {
        let _ = send_signal("-CONT", state.pid);

        print_json(&RecorderResponse {
            success: false,
            action: "pause",

            recording: true,
            paused: false,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: error,
        });

        return;
    }

    state_response("pause", &state, "Screen recording paused".to_string());
}

// ============================================================
// RESUME
// ============================================================

pub fn resume() {
    let Some(mut state) = active_state() else {
        print_json(&RecorderResponse {
            success: false,
            action: "resume",

            recording: false,
            paused: false,

            pid: None,
            path: None,
            monitor: None,

            elapsed: 0,

            message: "No active screen recording".to_string(),
        });

        return;
    };

    if !state.paused {
        print_json(&RecorderResponse {
            success: false,
            action: "resume",

            recording: true,
            paused: false,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: "Screen recording is already running".to_string(),
        });

        return;
    }

    let now = now_seconds();

    if let Some(paused_at) = state.paused_at {
        state.total_paused = state
            .total_paused
            .saturating_add(now.saturating_sub(paused_at));
    }

    if let Err(error) = send_signal("-CONT", state.pid) {
        print_json(&RecorderResponse {
            success: false,
            action: "resume",

            recording: true,
            paused: true,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: error,
        });

        return;
    }

    state.paused = false;

    state.paused_at = None;

    if let Err(error) = save_state(&state) {
        print_json(&RecorderResponse {
            success: false,
            action: "resume",

            recording: true,
            paused: false,

            pid: Some(state.pid),

            path: Some(state.path.clone()),
            monitor: state.monitor.clone(),

            elapsed: elapsed_time(&state),

            message: error,
        });

        return;
    }

    state_response("resume", &state, "Screen recording resumed".to_string());
}

// ============================================================
// STOP
// ============================================================

pub fn stop() {
    let Some(state) = active_state() else {
        print_json(&RecorderResponse {
            success: false,
            action: "stop",

            recording: false,
            paused: false,

            pid: None,
            path: None,
            monitor: None,

            elapsed: 0,

            message: "No active screen recording".to_string(),
        });

        return;
    };

    let elapsed = elapsed_time(&state);

    // A stopped process must be continued before SIGINT can
    // finalize wf-recorder cleanly.
    if state.paused {
        let _ = send_signal("-CONT", state.pid);

        thread::sleep(Duration::from_millis(80));
    }

    match send_signal("-INT", state.pid) {
        Ok(()) => {
            for _ in 0..30 {
                if !process_alive(state.pid) {
                    break;
                }

                thread::sleep(Duration::from_millis(100));
            }

            clear_state();

            print_json(&RecorderResponse {
                success: true,
                action: "stop",

                recording: false,
                paused: false,

                pid: None,

                path: Some(state.path.clone()),
                monitor: state.monitor.clone(),

                elapsed,

                message: "Screen recording stopped".to_string(),
            });
        }

        Err(error) => {
            print_json(&RecorderResponse {
                success: false,
                action: "stop",

                recording: true,
                paused: state.paused,

                pid: Some(state.pid),

                path: Some(state.path.clone()),
                monitor: state.monitor.clone(),

                elapsed,

                message: error,
            });
        }
    }
}

// ============================================================
// STATUS
// ============================================================

pub fn status_json() -> serde_json::Value {
    match active_state() {
        Some(state) => serde_json::json!({
            "success": true,
            "action": "status",
            "recording": true,
            "paused": state.paused,
            "pid": state.pid,
            "path": state.path,
            "monitor": state.monitor,
            "elapsed": elapsed_time(&state),
            "message": if state.paused { "Screen recording is paused" } else { "Screen recording is active" }
        }),
        None => serde_json::json!({
            "success": true,
            "action": "status",
            "recording": false,
            "paused": false,
            "pid": null,
            "path": null,
            "monitor": null,
            "elapsed": 0,
            "message": "Screen recorder is idle"
        }),
    }
}

pub fn status() {
    match active_state() {
        Some(state) => {
            state_response(
                "status",
                &state,
                if state.paused {
                    "Screen recording is paused"
                } else {
                    "Screen recording is active"
                }
                .to_string(),
            );
        }

        None => {
            print_json(&RecorderResponse {
                success: true,
                action: "status",

                recording: false,
                paused: false,

                pid: None,
                path: None,
                monitor: None,

                elapsed: 0,

                message: "Screen recorder is idle".to_string(),
            });
        }
    }
}

// ============================================================
// TOGGLE
// ============================================================

pub fn toggle() {
    toggle_with_options(None, None);
}

pub fn toggle_with_options(monitor: Option<&str>, region: Option<&str>) {
    if active_state().is_some() {
        stop();
    } else {
        start_with_options(monitor, region);
    }
}
