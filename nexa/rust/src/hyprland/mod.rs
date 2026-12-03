pub mod animations;
pub mod autostart;
pub mod binds;
pub mod decorations;
pub mod idle;
pub mod rules;

use std::env;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::Command;
use std::thread;
use std::time::Duration;

/// Resolves the Hyprland UNIX domain command socket path.
/// `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock`
pub fn get_socket_path() -> Option<PathBuf> {
    let runtime_dir = env::var("XDG_RUNTIME_DIR").ok()?;
    let his = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let path = PathBuf::from(runtime_dir).join("hypr").join(his).join(".socket.sock");
    if path.exists() {
        Some(path)
    } else {
        None
    }
}

/// Resolves the Hyprland UNIX domain real-time event socket path.
/// `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock`
pub fn get_event_socket_path() -> Option<PathBuf> {
    let runtime_dir = env::var("XDG_RUNTIME_DIR").ok()?;
    let his = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let path = PathBuf::from(runtime_dir).join("hypr").join(his).join(".socket2.sock");
    if path.exists() {
        Some(path)
    } else {
        None
    }
}

/// Dispatches a command to Hyprland via direct UNIX socket (sub-millisecond)
/// with graceful fallback to `hyprctl`.
pub fn hypr_command(cmd: &str) -> Result<String, String> {
    if let Some(socket_path) = get_socket_path() {
        if let Ok(mut stream) = UnixStream::connect(&socket_path) {
            if stream.write_all(cmd.as_bytes()).is_ok() {
                let mut response = String::new();
                if stream.read_to_string(&mut response).is_ok() {
                    return Ok(response.trim().to_string());
                }
            }
        }
    }

    // Fallback to hyprctl process invocation
    let parts: Vec<&str> = cmd.splitn(2, ' ').collect();
    let mut command = Command::new("hyprctl");
    for part in parts {
        command.arg(part);
    }

    let output = command
        .output()
        .map_err(|e| format!("Failed to execute hyprctl fallback: {e}"))?;

    if !output.status.success() {
        let err = String::from_utf8_lossy(&output.stderr);
        return Err(format!("Hyprland command failed: {err}"));
    }

    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}

/// Dispatches a dispatcher action to Hyprland (e.g. `dispatch focuswindow address:0x...`)
pub fn dispatch(action: &str) -> Result<(), String> {
    let cmd = format!("dispatch {action}");
    let resp = hypr_command(&cmd)?;
    if resp != "ok" && !resp.is_empty() && !resp.contains("ok") {
        // Some dispatches return "ok" or empty string on success
        eprintln!("[NEXA Hypr] dispatch '{action}' response: {resp}");
    }
    Ok(())
}

/// Queries JSON data from Hyprland via direct socket (`j/<cmd>`) or `hyprctl -j <cmd>`.
pub fn query_json<T: for<'de> serde::Deserialize<'de>>(section: &str) -> Result<T, String> {
    if let Some(socket_path) = get_socket_path() {
        if let Ok(mut stream) = UnixStream::connect(&socket_path) {
            let query = format!("j/{section}");
            if stream.write_all(query.as_bytes()).is_ok() {
                let mut response = String::new();
                if stream.read_to_string(&mut response).is_ok() {
                    if let Ok(val) = serde_json::from_str::<T>(&response) {
                        return Ok(val);
                    }
                }
            }
        }
    }

    // Fallback to hyprctl -j
    let output = Command::new("hyprctl")
        .args(["-j", section])
        .output()
        .map_err(|e| format!("Failed to run hyprctl -j {section}: {e}"))?;

    if !output.status.success() {
        return Err(format!("hyprctl -j {section} exited with error"));
    }

    serde_json::from_slice(&output.stdout)
        .map_err(|e| format!("Failed to parse hyprctl JSON for {section}: {e}"))
}

/// Listens to Hyprland's real-time event socket (.socket2.sock).
pub fn run_daemon() -> Result<(), String> {
    loop {
        let socket_path = match get_event_socket_path() {
            Some(p) => p,
            None => {
                thread::sleep(Duration::from_secs(1));
                continue;
            }
        };

        let stream = match UnixStream::connect(&socket_path) {
            Ok(s) => s,
            Err(e) => {
                eprintln!("[NEXA Hypr Daemon] Failed to connect to .socket2.sock: {e}; retrying in 1s...");
                thread::sleep(Duration::from_secs(1));
                continue;
            }
        };

        println!("[NEXA Hypr Daemon] Listening for window & workspace events on {:?}...", socket_path);
        let reader = BufReader::new(stream);

        for line in reader.lines() {
            if let Ok(l) = line {
                if let Some((event, data)) = l.trim().split_once(">>") {
                    match event {
                        "openwindow" => {
                            // Fast-path: `openwindow>>ADDRESS,WORKSPACE,CLASS,TITLE`
                            // Only spawn a worker thread if the window opened in `special:files`
                            let ws_field = data.split(',').nth(1).unwrap_or("").trim();
                            if ws_field.is_empty() || ws_field == "special:files" {
                                let data = data.to_string();
                                std::thread::spawn(move || binds::handle_window_opened(&data));
                            }
                        }
                        "activespecial" => {
                            if data.starts_with(',') {
                                std::thread::spawn(|| binds::restore_focus_after_scratchpad_closed());
                            }
                        }
                        _ => {}
                    }
                }
            }
        }

        thread::sleep(Duration::from_millis(500));
    }
}

/// Entry point for `nexad hypr <subcommand>` CLI
pub fn handle_command(args: &[String]) {
    if args.is_empty() {
        eprintln!("Usage: nexad hypr [daemon|scratchpad|terminal|rules|animations|decorations|autostart|idle] ...");
        return;
    }

    match args[0].as_str() {
        "idle" => {
            idle::handle_command(&args[1..]);
        }
        "daemon" => {
            if let Err(e) = run_daemon() {
                eprintln!("[NEXA Hypr Daemon Error]: {e}");
            }
        }
        "scratchpad" => {
            if args.len() < 2 {
                eprintln!("Usage: nexad hypr scratchpad <terminal|files>");
                return;
            }
            if let Err(e) = binds::toggle_scratchpad(&args[1]) {
                eprintln!("[NEXA Hypr Error]: {e}");
            }
        }
        "terminal" => {
            if let Err(e) = binds::handle_normal_terminal() {
                eprintln!("[NEXA Hypr Error]: {e}");
            }
        }
        "rules" => {
            let sub = args.get(1).map(String::as_str).unwrap_or("sync");
            match sub {
                "sync" => {
                    if let Err(e) = rules::sync_rules() {
                        eprintln!("[NEXA Rules Sync Error]: {e}");
                    }
                }
                "list" => {
                    rules::print_rules_summary();
                }
                other => {
                    eprintln!("Unknown rules subcommand: '{other}'. Use 'sync' or 'list'.");
                }
            }
        }
        "animations" => {
            if args.len() < 2 {
                eprintln!("Usage: nexad hypr animations <profile <name> | sync | list | curve ... | leaf ... | slowmo ... | persist | status>");
                return;
            }
            match args[1].as_str() {
                "list" => {
                    animations::print_profiles();
                }
                "profile" => {
                    let profile_name = args.get(2).map(String::as_str).unwrap_or("fluid");
                    if let Err(e) = animations::set_profile(profile_name) {
                        eprintln!("[NEXA Animations Error]: {e}");
                    }
                }
                "curve" => {
                    if args.len() < 7 {
                        eprintln!("Usage: nexad hypr animations curve <name> <x0> <y0> <x1> <y1>");
                        return;
                    }
                    let name = &args[2];
                    let x0: f64 = args[3].parse().unwrap_or(0.25);
                    let y0: f64 = args[4].parse().unwrap_or(0.1);
                    let x1: f64 = args[5].parse().unwrap_or(0.25);
                    let y1: f64 = args[6].parse().unwrap_or(1.0);
                    if let Err(e) = animations::apply_curve(name, x0, y0, x1, y1) {
                        eprintln!("[NEXA Curve Error]: {e}");
                    }
                }
                "leaf" => {
                    if args.len() < 6 {
                        eprintln!("Usage: nexad hypr animations leaf <leaf> <enabled> <speed> <bezier> [style]");
                        return;
                    }
                    let leaf = &args[2];
                    let enabled: bool = args[3].parse().unwrap_or(true);
                    let speed: f64 = args[4].parse().unwrap_or(4.0);
                    let bezier = &args[5];
                    let style = args.get(6).map(String::as_str);
                    if let Err(e) = animations::apply_leaf(leaf, enabled, speed, bezier, style) {
                        eprintln!("[NEXA Leaf Error]: {e}");
                    }
                }
                "slowmo" => {
                    let target = args.get(2).map(|s| s == "true" || s == "1");
                    match animations::toggle_slowmo(target) {
                        Ok(st) => println!("[NEXA Animations] Slowmo active: {st}"),
                        Err(e) => eprintln!("[NEXA Slowmo Error]: {e}"),
                    }
                }
                "persist" => {
                    let cfg = animations::load_motion_config();
                    if let Err(e) = animations::persist_animations_lua(&cfg) {
                        eprintln!("[NEXA Persist Error]: {e}");
                    } else {
                        println!("[NEXA Animations] Persisted animations_generated.lua");
                    }
                }
                "status" => {
                    println!("{}", animations::status_json());
                }
                "sync" => {
                    if let Err(e) = animations::sync_motion_config() {
                        eprintln!("[NEXA Animations Sync Error]: {e}");
                    }
                }
                other => eprintln!("Unknown animation subcommand: {other}"),
            }
        }
        "decorations" => {
            let sub = args.get(1).map(String::as_str).unwrap_or("sync");
            match sub {
                "sync" => {
                    if let Err(e) = decorations::sync_decorations() {
                        eprintln!("[NEXA Decorations Sync Error]: {e}");
                    }
                }
                "status" | "list" => {
                    decorations::print_status();
                }
                "set" => {
                    let mut rounding = None;
                    let mut border = None;
                    let mut nexa_rounding = None;
                    let mut shadow = None;
                    let mut shadow_range = None;
                    let mut dim_inactive = None;
                    let mut dim_strength = None;

                    let mut i = 2;
                    while i < args.len() {
                        match args[i].as_str() {
                            "--rounding" => {
                                if let Some(val) = args.get(i + 1) {
                                    rounding = val.parse::<i32>().ok();
                                    i += 1;
                                }
                            }
                            "--border" => {
                                if let Some(val) = args.get(i + 1) {
                                    border = val.parse::<i32>().ok();
                                    i += 1;
                                }
                            }
                            "--nexa-rounding" => {
                                if let Some(val) = args.get(i + 1) {
                                    nexa_rounding = val.parse::<i32>().ok();
                                    i += 1;
                                }
                            }
                            "--shadow" => {
                                if let Some(val) = args.get(i + 1) {
                                    shadow = match val.to_lowercase().as_str() {
                                        "true" | "1" | "on" => Some(true),
                                        "false" | "0" | "off" => Some(false),
                                        _ => None,
                                    };
                                    i += 1;
                                }
                            }
                            "--shadow-range" => {
                                if let Some(val) = args.get(i + 1) {
                                    shadow_range = val.parse::<i32>().ok();
                                    i += 1;
                                }
                            }
                            "--dim" => {
                                if let Some(val) = args.get(i + 1) {
                                    dim_strength = val.parse::<f64>().ok();
                                    i += 1;
                                }
                            }
                            "--dim-inactive" => {
                                if let Some(val) = args.get(i + 1) {
                                    dim_inactive = match val.to_lowercase().as_str() {
                                        "true" | "1" | "on" => Some(true),
                                        "false" | "0" | "off" => Some(false),
                                        _ => None,
                                    };
                                    i += 1;
                                }
                            }
                            _ => {}
                        }
                        i += 1;
                    }

                    if let Err(e) = decorations::set_decoration(
                        rounding,
                        border,
                        nexa_rounding,
                        shadow,
                        shadow_range,
                        dim_inactive,
                        dim_strength,
                    ) {
                        eprintln!("[NEXA Decorations Set Error]: {e}");
                    }
                }
                other => {
                    eprintln!("Unknown decorations subcommand: '{other}'. Use 'sync', 'set', or 'status'.");
                }
            }
        }
        "autostart" => {
            let sub = args.get(1).map(String::as_str).unwrap_or("status");
            match sub {
                "run" | "start" => {
                    if let Err(e) = autostart::run_autostart() {
                        eprintln!("[NEXA Autostart Error]: {e}");
                    }
                }
                "status" | "list" => {
                    autostart::print_status();
                }
                other => {
                    eprintln!("Unknown autostart subcommand: '{other}'. Use 'run' or 'status'.");
                }
            }
        }
        other => {
            eprintln!("Unknown hypr subcommand: {other}");
        }
    }
}
