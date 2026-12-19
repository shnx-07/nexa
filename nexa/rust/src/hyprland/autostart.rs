use std::env;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

/// Checks if a process is already running by exact binary name.
pub fn is_running_exact(name: &str) -> bool {
    Command::new("pgrep")
        .args(["-x", name])
        .output()
        .map(|o| o.status.success() && !o.stdout.is_empty())
        .unwrap_or(false)
}

/// Checks if a process is already running matching a command-line pattern.
pub fn is_running_pattern(pattern: &str) -> bool {
    Command::new("pgrep")
        .args(["-f", pattern])
        .output()
        .map(|o| o.status.success() && !o.stdout.is_empty())
        .unwrap_or(false)
}

/// Spawns a background detached daemon.
pub fn spawn_detached(binary: &str, args: &[&str], envs: &[(&str, &str)]) -> Result<(), String> {
    use std::os::unix::process::CommandExt;
    let mut cmd = Command::new(binary);
    cmd.args(args);
    for (k, v) in envs {
        cmd.env(k, v);
    }
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    cmd.process_group(0);

    cmd.spawn()
        .map_err(|e| format!("Failed to spawn {binary}: {e}"))?;
    Ok(())
}

/// Runs the complete, staged boot sequence for the Nexa desktop session.
pub fn run_autostart() -> Result<(), String> {
    println!("[NEXA Autostart] Initiating staged desktop boot sequence...");

    let home = env::var("HOME").unwrap_or_else(|_| String::from("/home/shnx"));

    // ── STAGE 1: Polkit Authentication & Hyprland Plugins ────────────────────
    println!("[NEXA Autostart] Stage 1: Initializing polkit & plugins...");
    let _ = spawn_detached("systemctl", &["--user", "start", "plasma-polkit-agent.service"], &[]);

    let _ = Command::new("hyprpm")
        .arg("reload")
        .status();

    // ── STAGE 2: Primary Visual Shell & Wallpaper ─────────────────────────────
    println!("[NEXA Autostart] Stage 2: Spawning QuickShell desktop & restoring wallpaper...");

    let nexad_bin = format!("{home}/.config/nexa/rust/target/release/nexad");
    if !is_running_pattern("nexad daemon") {
        let _ = spawn_detached(&nexad_bin, &["daemon"], &[]);
    }

    let qs_dir = format!("{home}/.config/nexa/quickshell");
    let shell_path = format!("{qs_dir}/shell.qml");
    if !is_running_exact("quickshell") {
        let envs = [
            ("QS_ICON_THEME", "breeze-dark"),
            ("QS_NO_RELOAD_POPUP", "1"),
            ("QT_IMAGEIO_MAXALLOC", "1024"),
            ("QML_DISABLE_DISK_CACHE", "0"),
            ("QSG_RENDER_LOOP", "threaded"),
            ("QML_IMPORT_PATH", qs_dir.as_str()),
        ];
        if let Err(e) = spawn_detached("quickshell", &["-p", &shell_path], &envs) {
            eprintln!("[NEXA Autostart] Error spawning QuickShell: {e}");
        }
    } else {
        println!("[NEXA Autostart] QuickShell already running, skipping duplicate spawn.");
    }

    // Wallpaper restore
    let _ = Command::new(&nexad_bin)
        .args(["wallpaper", "restore"])
        .status();

    // ── STAGE 3: Background Daemons (Staggered by 300ms) ──────────────────────
    thread::sleep(Duration::from_millis(300));
    println!("[NEXA Autostart] Stage 3: Launching background utilities...");

    // playerctld daemon
    if !is_running_exact("playerctld") {
        let _ = spawn_detached("playerctld", &["daemon"], &[]);
    }

    // Clipboard history daemon with sensitive secret & credential guard
    if !is_running_pattern("clipboard.*store-text") {
        let _ = spawn_detached(
            "wl-paste",
            &["--type", "text", "--watch", &nexad_bin, "clipboard", "store-text"],
            &[],
        );
        let _ = spawn_detached(
            "wl-paste",
            &["--type", "image", "--watch", &nexad_bin, "clipboard", "store-image"],
            &[],
        );
    }

    // Ensure legacy hypridle is stopped (replaced by native Rust idle engine inside `nexad power watch`)
    crate::hyprland::idle::kill_legacy_hypridle();

    // Native power, idle, lid & battery daemon
    if !is_running_pattern("nexad.*power.*watch") && !is_running_pattern("nexad.*battery.*watch") {
        let _ = spawn_detached(&nexad_bin, &["power", "watch"], &[]);
    }

    // Native multimonitor display hotplug, topology, workspace & lock-guard daemon
    if !is_running_pattern("nexad.*display.*daemon") {
        let _ = spawn_detached(&nexad_bin, &["display", "daemon"], &[]);
    }

    // Native network & bluetooth watcher
    if !is_running_pattern("nexad.*network.*watch") {
        let _ = spawn_detached(&nexad_bin, &["network", "watch"], &[]);
    }

    // Native system hardware performance monitor
    if !is_running_pattern("nexad.*system.*monitor.*watch") {
        let _ = spawn_detached(&nexad_bin, &["system", "monitor", "watch"], &[]);
    }

    // Native Hyprland event socket daemon (window tracking & scratchpad focus restore)
    if !is_running_pattern("nexad.*hypr.*daemon") {
        let _ = spawn_detached(&nexad_bin, &["hypr", "daemon"], &[]);
    }

    println!("[NEXA Autostart] Staged boot sequence completed successfully.");
    Ok(())
}

/// Prints a diagnostic health report of all autostart services.
pub fn print_status() {
    println!("\nNEXA Desktop Autostart & Daemons Status:\n");

    let qs_running = is_running_exact("quickshell");
    let polkit_active = Command::new("systemctl")
        .args(["--user", "is-active", "plasma-polkit-agent.service"])
        .output()
        .map(|o| o.status.success() && String::from_utf8_lossy(&o.stdout).trim() == "active")
        .unwrap_or(false);
    let playerctld_running = is_running_exact("playerctld");
    let cliphist_running = is_running_pattern("store-text") || is_running_pattern("cliphist store");
    let power_daemon_running = is_running_pattern("nexad.*power.*watch") || is_running_pattern("nexad.*battery.*watch");
    let display_daemon_running = is_running_pattern("nexad.*display.*daemon");
    let wallpaper_running = is_running_exact("skwd-paper") || is_running_exact("skwd-paper-v2");

    println!("  • QuickShell UI:      {}", if qs_running { "Running (Active)" } else { "Stopped" });
    println!("  • Polkit Agent:       {}", if polkit_active { "Active (systemd)" } else { "Inactive" });
    println!("  • Display Daemon:     {}", if display_daemon_running { "Running (Native Rust)" } else { "Stopped" });
    println!("  • Wallpaper Engine:   {}", if wallpaper_running { "Active (skwd-paper-v2)" } else { "Standby / Restored" });
    println!("  • Media (playerctld): {}", if playerctld_running { "Running" } else { "Stopped" });
    println!("  • Clipboard History:  {}", if cliphist_running { "Running (cliphist)" } else { "Stopped" });
    println!("  • Idle & Power Engine:{}", if power_daemon_running { "Running (Native Rust)" } else { "Stopped" });
    println!("\nUsage:");
    println!("  nexad hypr autostart run     (Execute staged boot sequence)");
    println!("  nexad hypr autostart status  (Check daemon health)\n");
}

