use std::process::Command;

// ============================================================
// NEXA POWER BACKEND
// ============================================================
//
// Commands:
//
// nexad power lock
// nexad power suspend
// nexad power logout
// nexad power reboot
// nexad power shutdown
//
// QML should only call nexad.
// Actual system actions stay here.
// ============================================================

fn run_command(program: &str, args: &[&str]) -> Result<(), String> {
    let status = Command::new(program)
        .args(args)
        .status()
        .map_err(|error| format!("Failed to run {}: {}", program, error))?;

    if status.success() {
        Ok(())
    } else {
        Err(format!("{} exited with status {}", program, status))
    }
}

// ============================================================
// LOCK
// ============================================================

fn lock() -> Result<(), String> {
    crate::desktop::lock::trigger_lock()
}

// ============================================================
// SUSPEND
// ============================================================

fn suspend() -> Result<(), String> {
    let _ = crate::state::sync_from_system();
    run_command("systemctl", &["suspend"])
}

// ============================================================
// LOGOUT
// ============================================================

fn logout() -> Result<(), String> {
    let _ = crate::state::sync_from_system();
    run_command("hyprctl", &["dispatch", "exit"])
}

// ============================================================
// REBOOT
// ============================================================

fn reboot() -> Result<(), String> {
    let _ = crate::state::sync_from_system();
    run_command("systemctl", &["reboot"])
}

// ============================================================
// SHUTDOWN
// ============================================================

fn shutdown() -> Result<(), String> {
    let _ = crate::state::sync_from_system();
    run_command("systemctl", &["poweroff"])
}

// ============================================================
// PROFILE
// ============================================================

pub fn set_profile(profile: &str) -> Result<(), String> {
    let normalized = match profile.to_lowercase().as_str() {
        "power-saver" | "powersave" | "saver" => "power-saver",
        "performance" | "perf" => "performance",
        _ => "balanced",
    };

    let _ = crate::state::update_state(|s| {
        s.power_profile = normalized.to_string();
        crate::core::state::recompute_power_saver(s);
    });

    if run_command("powerprofilesctl", &["set", normalized]).is_ok() {
        return Ok(());
    }

    let gov = match normalized {
        "power-saver" => "powersave",
        "performance" => "performance",
        _ => "schedutil",
    };

    if run_command("cpupower", &["frequency-set", "-g", gov]).is_ok() {
        return Ok(());
    }

    if let Ok(entries) = std::fs::read_dir("/sys/devices/system/cpu") {
        for entry in entries.flatten() {
            let gov_file = entry.path().join("cpufreq/scaling_governor");
            if gov_file.exists() {
                let _ = std::fs::write(gov_file, gov);
            }
        }
    }

    Ok(())
}

// ============================================================
// COMMAND HANDLER
// ============================================================

pub fn handle(args: &[String]) -> Result<(), String> {
    if args.is_empty() {
        return Err("Missing power action".to_string());
    }

    match args[0].as_str() {
        "status" | "info" => {
            let state = crate::state::load_state();
            let bat = crate::hardware::battery::status().ok();
            let json = serde_json::json!({
                "power_saver_mode": state.power_saver_mode,
                "power_saver_active": state.power_saver_active,
                "power_profile": state.power_profile,
                "dynamic_optics_reduction": state.dynamic_optics_reduction,
                "on_battery": state.on_battery,
                "battery_percentage": state.battery_percentage,
                "battery_charging": state.battery_charging,
                "battery": bat,
            });
            println!("{}", json);
            Ok(())
        }

        "saver" | "powersaver" => {
            if args.len() < 2 || args[1] == "get" || args[1] == "status" {
                let s = crate::state::load_state();
                let json = serde_json::json!({
                    "mode": s.power_saver_mode,
                    "active": s.power_saver_active,
                    "optics_reduction": s.dynamic_optics_reduction
                });
                println!("{}", json);
                return Ok(());
            }

            let arg_lower = args[1].to_lowercase();
            let mode = match arg_lower.as_str() {
                "auto" => "auto".to_string(),
                "on" | "enabled" | "always" | "true" => "enabled".to_string(),
                "off" | "disabled" | "never" | "false" => "disabled".to_string(),
                "toggle" => {
                    let cur = crate::state::load_state().power_saver_mode;
                    if cur == "enabled" { "disabled".to_string() } else if cur == "disabled" { "auto".to_string() } else { "enabled".to_string() }
                }
                m => m.to_string(),
            };

            let updated = crate::state::update_state(|s| {
                s.power_saver_mode = mode;
                crate::core::state::recompute_power_saver(s);
            })?;

            println!(
                r#"{{"mode":"{}","active":{}}}"#,
                updated.power_saver_mode, updated.power_saver_active
            );
            Ok(())
        }

        "optics" => {
            if args.len() < 2 || args[1] == "get" || args[1] == "status" {
                let s = crate::state::load_state();
                println!(r#"{{"dynamic_optics_reduction":{}}}"#, s.dynamic_optics_reduction);
                return Ok(());
            }

            let updated = crate::state::update_state(|s| {
                match args[1].to_lowercase().as_str() {
                    "toggle" => s.dynamic_optics_reduction = !s.dynamic_optics_reduction,
                    "on" | "true" | "1" | "enable" => s.dynamic_optics_reduction = true,
                    "off" | "false" | "0" | "disable" => s.dynamic_optics_reduction = false,
                    _ => {}
                }
            })?;
            println!(r#"{{"dynamic_optics_reduction":{}}}"#, updated.dynamic_optics_reduction);
            Ok(())
        }

        "watch" | "daemon" => crate::hardware::battery::handle(&["watch".to_string()]),

        "profile" => {
            if args.len() < 2 || args[1] == "get" || args[1] == "status" {
                let s = crate::state::load_state();
                println!("{}", s.power_profile);
                return Ok(());
            }
            set_profile(&args[1])
        }

        "lock" => lock(),

        "suspend" => suspend(),

        "logout" => logout(),

        "reboot" => reboot(),

        "shutdown" => shutdown(),

        action => Err(format!("Unknown power action: {}", action)),
    }
}
