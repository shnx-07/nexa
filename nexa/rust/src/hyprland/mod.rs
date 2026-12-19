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
        "keybinds" => match load_keybinds() {
            Ok(list) => {
                if let Ok(json) = serde_json::to_string(&list) {
                    println!("{json}");
                } else {
                    println!("[]");
                }
            }
            Err(e) => {
                eprintln!("{e}");
                println!("[]");
            }
        },
        other => {
            eprintln!("Unknown hypr subcommand: {other}");
        }
    }
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct KeybindEntry {
    pub category: String,
    pub keys: String,
    pub action: String,
}

fn clean_section_title(raw: &str) -> String {
    let trimmed = raw.trim().trim_start_matches('-').trim();
    // Strip leading numbering like "1. " or "3. "
    let without_num = if let Some(dot_pos) = trimmed.find(". ") {
        if trimmed[..dot_pos].chars().all(|c| c.is_ascii_digit()) {
            &trimmed[dot_pos + 2..]
        } else {
            trimmed
        }
    } else {
        trimmed
    };
    // Strip trailing "(...)"
    let base = without_num
        .split('(')
        .next()
        .unwrap_or(without_num)
        .trim();
    // Title-case nicely
    base.split_whitespace()
        .map(|w| {
            if w == "&" || w == "/" {
                w.to_string()
            } else if w.eq_ignore_ascii_case("NEXA") || w.eq_ignore_ascii_case("UI") {
                w.to_uppercase()
            } else {
                let mut ch = w.chars();
                match ch.next() {
                    Some(first) => {
                        format!("{}{}", first.to_uppercase(), ch.as_str().to_lowercase())
                    }
                    None => String::new(),
                }
            }
        })
        .collect::<Vec<_>>()
        .join(" ")
}

fn humanize_key_combo(raw_lhs: &str) -> String {
    let cleaned = raw_lhs
        .replace("MOD", "\"SUPER\"")
        .replace("..", "")
        .replace('"', "");
    cleaned
        .split('+')
        .map(|p| match p.trim() {
            "SUPER" => "Super",
            "SHIFT" => "Shift",
            "ALT" => "Alt",
            "CTRL" | "CONTROL" => "Ctrl",
            "SPACE" | "space" => "Space",
            "TAB" | "Tab" => "Tab",
            "Return" => "Return",
            "Escape" => "Esc",
            "comma" => ",",
            "slash" => "/",
            "period" => ".",
            "grave" => "`",
            "left" => "←",
            "right" => "→",
            "up" => "↑",
            "down" => "↓",
            "mouse:272" => "Left Drag",
            "mouse:273" => "Right Drag",
            "mouse_down" => "Scroll Down",
            "mouse_up" => "Scroll Up",
            other => other,
        })
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" + ")
}

fn infer_action_label(rhs: &str, last_comment: &str) -> String {
    let r = rhs.trim();
    let lower = r.to_lowercase();

    if lower.contains("hypr terminal") {
        return "Open Tiled Terminal".to_string();
    }
    if lower.contains("scratchpad terminal") {
        return "Toggle Floating Scratchpad Terminal".to_string();
    }
    if lower.contains("scratchpad files") {
        return "Toggle Scratchpad File Manager".to_string();
    }
    if lower.contains("scratchpad music") {
        return "Toggle Scratchpad Music Player (NexaTunes)".to_string();
    }
    if lower.contains("exec_cmd(browser)") {
        return "Launch Web Browser".to_string();
    }
    if lower.contains("qs controls toggle") {
        return "Toggle Controls & Quick Management Hub".to_string();
    }
    if lower.contains("qs settings") {
        return "Open Unified NEXA Settings Hub".to_string();
    }
    if lower.contains("displayprojection") {
        return "Toggle Display Projection Switcher OSD".to_string();
    }
    if lower.contains("workspacemanager") {
        return "Toggle Workspace Manager / Exposé".to_string();
    }
    if lower.contains("game_mode_script") || lower.contains("game-mode") {
        return "Toggle Zero-Latency Game Mode".to_string();
    }
    if lower.contains("nexa:wallpaper") {
        return "Toggle 3D Wallpaper Picker".to_string();
    }
    if lower.contains("island search") {
        return "Open Dynamic Island Omnibar Search".to_string();
    }
    if lower.contains("applauncher") {
        return "Toggle Application Launcher Grid".to_string();
    }
    if lower.contains("screenshot capture") {
        return "Instant Screenshot Capture".to_string();
    }
    if lower.contains("snipping capture") {
        return "Interactive Snipping & NexaShot Studio".to_string();
    }
    if lower.contains("utility-dock") || lower.contains("nexa:dock") || lower.contains("qs dock") {
        return "Toggle Desktop Dock".to_string();
    }
    if lower.contains("nexa:lock") {
        return "Lock Screen".to_string();
    }
    if lower.contains("locksettings") {
        return "Open Lock Screen & Theme Settings".to_string();
    }
    if lower.contains("qs clipboard") {
        return "Toggle Clipboard History Manager".to_string();
    }
    if lower.contains("qs keybinds") {
        return "Toggle Live Keybindings Cheat-Sheet".to_string();
    }
    if lower.contains("window.close") {
        return "Close Active Window".to_string();
    }
    if lower.contains("window.kill") {
        return "Force-Kill Active Window".to_string();
    }
    if lower.contains("window.fullscreen") {
        return "Toggle Fullscreen".to_string();
    }
    if lower.contains("window.resize") && lower.contains("window.float") {
        return "Toggle Float, Resize (1000×660) & Center".to_string();
    }
    if lower.contains("window.float") {
        return "Toggle Floating Window".to_string();
    }
    if lower.contains("window.pseudo") {
        return "Toggle Pseudotile Window".to_string();
    }
    if lower.contains("window.drag") {
        return "Drag Window with Mouse".to_string();
    }
    if lower.contains("window.resize") {
        return "Resize Window with Mouse".to_string();
    }
    if lower.contains("direction = \"left\"") {
        return if lower.contains("window.move") {
            "Move Window Left".to_string()
        } else {
            "Focus Window Left".to_string()
        };
    }
    if lower.contains("direction = \"right\"") {
        return if lower.contains("window.move") {
            "Move Window Right".to_string()
        } else {
            "Focus Window Right".to_string()
        };
    }
    if lower.contains("direction = \"up\"") {
        return if lower.contains("window.move") {
            "Move Window Up".to_string()
        } else {
            "Focus Window Up".to_string()
        };
    }
    if lower.contains("direction = \"down\"") {
        return if lower.contains("window.move") {
            "Move Window Down".to_string()
        } else {
            "Focus Window Down".to_string()
        };
    }
    if lower.contains("workspace = \"e+1\"") {
        return "Next Occupied Workspace".to_string();
    }
    if lower.contains("workspace = \"e-1\"") {
        return "Previous Occupied Workspace".to_string();
    }
    if lower.contains("toggle_special(\"magic\")") {
        return "Toggle Magic Special Workspace".to_string();
    }
    if lower.contains("volume-up") {
        return "Volume Up (+5% Island OSD)".to_string();
    }
    if lower.contains("volume-down") {
        return "Volume Down (-5% Island OSD)".to_string();
    }
    if lower.contains("toggle-mic-mute") {
        return "Toggle Microphone Mute".to_string();
    }
    if lower.contains("toggle-mute") {
        return "Toggle Audio Output Mute".to_string();
    }
    if lower.contains("brightness-up") {
        return "Brightness Up (+5% Island OSD)".to_string();
    }
    if lower.contains("brightness-down") {
        return "Brightness Down (-5% Island OSD)".to_string();
    }
    if lower.contains("island airplane") {
        return "Toggle Airplane Mode".to_string();
    }
    if lower.contains("playerctl next") {
        return "Next Media Track".to_string();
    }
    if lower.contains("playerctl previous") {
        return "Previous Media Track".to_string();
    }
    if lower.contains("playerctl play-pause") {
        return "Play / Pause Media".to_string();
    }
    if lower.contains("allgaps toggle") {
        return "Toggle Workspace Gaps".to_string();
    }
    if lower.contains("island control-center") {
        return "Toggle Dynamic Island Control Center".to_string();
    }
    if lower.contains("hyprctl reload") {
        return "Hot-Reload Hyprland Config".to_string();
    }
    if lower.contains("island power") {
        return "Open Dynamic Island Power Menu".to_string();
    }
    if lower.contains("hl.dsp.exit") {
        return "Exit Hyprland Session".to_string();
    }
    if lower.contains("systemctl poweroff") {
        return "System Power Off".to_string();
    }
    if lower.contains("systemctl reboot") {
        return "System Reboot".to_string();
    }

    if !last_comment.is_empty() {
        let clean = last_comment
            .split('(')
            .next()
            .unwrap_or(last_comment)
            .trim()
            .trim_end_matches(':')
            .to_string();
        if !clean.is_empty() {
            return clean;
        }
    }

    r.chars().take(60).collect()
}

pub fn parse_binds_lua_str(content: &str) -> Vec<KeybindEntry> {
    let mut entries = Vec::new();
    let mut current_category = "General".to_string();
    let mut last_comment = String::new();
    let lines: Vec<&str> = content.lines().collect();

    for i in 0..lines.len() {
        let line = lines[i].trim();
        if line.is_empty() {
            last_comment.clear();
            continue;
        }

        // Section divider header: -- === ... followed by -- N. TITLE
        if line.starts_with("-- ===") {
            if let Some(next_line) = lines.get(i + 1) {
                let nl = next_line.trim();
                if nl.starts_with("--") && !nl.starts_with("-- ===") {
                    let title = clean_section_title(nl);
                    if !title.is_empty()
                        && !title.to_lowercase().contains("master keybindings")
                        && !title.to_lowercase().contains("how to customize")
                    {
                        current_category = title;
                    }
                }
            }
            last_comment.clear();
            continue;
        }

        if let Some(c) = line.strip_prefix("--") {
            let trimmed_c = c.trim();
            if !trimmed_c.starts_with("===") && !trimmed_c.is_empty() && last_comment.is_empty() {
                last_comment = trimmed_c.to_string();
            }
            continue;
        }

        // Workspace loop special case
        if line.starts_with("for workspace = 1, 10") {
            entries.push(KeybindEntry {
                category: current_category.clone(),
                keys: "Super + 1..0".to_string(),
                action: "Switch to Workspace 1–10".to_string(),
            });
            entries.push(KeybindEntry {
                category: current_category.clone(),
                keys: "Super + Shift + 1..0".to_string(),
                action: "Move Active Window to Workspace 1–10".to_string(),
            });
            last_comment.clear();
            continue;
        }

        if let Some(rest) = line.strip_prefix("hl.bind(") {
            // Skip internal loop variable bindings `.. key`
            if rest.contains(".. key") {
                continue;
            }
            if let Some(comma_idx) = rest.find(',') {
                let raw_lhs = &rest[..comma_idx];
                let raw_rhs = &rest[comma_idx + 1..];
                let keys = humanize_key_combo(raw_lhs);
                let action = if raw_rhs.trim_start().starts_with("function()")
                    && current_category.to_lowercase().contains("show desktop")
                {
                    "Show Desktop (Minimize / Restore All Windows)".to_string()
                } else {
                    infer_action_label(raw_rhs, &last_comment)
                };

                if !keys.is_empty() {
                    entries.push(KeybindEntry {
                        category: current_category.clone(),
                        keys,
                        action,
                    });
                }
            }
            last_comment.clear();
        }
    }

    entries
}

pub fn load_keybinds() -> Result<Vec<KeybindEntry>, String> {
    let home = env::var("HOME").unwrap_or_else(|_| "/home/shnx".to_string());
    let config_home = env::var("XDG_CONFIG_HOME").unwrap_or_else(|_| format!("{home}/.config"));
    let path = PathBuf::from(config_home)
        .join("hypr")
        .join("config")
        .join("binds.lua");
    let content = std::fs::read_to_string(&path)
        .map_err(|e| format!("Failed to read {}: {e}", path.display()))?;
    Ok(parse_binds_lua_str(&content))
}

#[cfg(test)]
mod keybind_tests {
    use super::*;

    #[test]
    fn parses_binds_lua_sample() {
        let sample = r#"
-- ==============================================================================
-- 3. NEXA DESKTOP UI & UTILITIES
-- ==============================================================================
hl.bind(MOD .. " + SPACE", hl.dsp.exec_cmd(nexad .. " island search"))
hl.bind(MOD .. " + comma", hl.dsp.exec_cmd(nexad .. " qs settings toggleWindow"))
for workspace = 1, 10 do
    local key = (workspace == 10) and 0 or workspace
    hl.bind(MOD .. " + " .. key, hl.dsp.focus({ workspace = workspace }))
end
"#;
        let parsed = parse_binds_lua_str(sample);
        assert_eq!(parsed.len(), 4);
        assert_eq!(parsed[0].category, "NEXA Desktop UI & Utilities");
        assert_eq!(parsed[0].keys, "Super + Space");
        assert_eq!(parsed[1].keys, "Super + ,");
        assert_eq!(parsed[2].keys, "Super + 1..0");
    }
}
