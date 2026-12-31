#![allow(unused_imports, dead_code)]

pub mod backend;
pub mod config;
pub mod discovery;
pub mod dpi;
pub mod events;
pub mod identity;
pub mod manager;
pub mod math;
pub mod model;
pub mod persistence;
pub mod planner;
pub mod safety;
pub mod settle;

pub use backend::*;
pub use config::*;
pub use discovery::*;
pub use dpi::*;
pub use events::*;
pub use identity::*;
pub use manager::*;
pub use math::*;
pub use model::*;
pub use persistence::*;
pub use planner::*;
pub use safety::*;
pub use settle::*;

use serde_json::{Value, json};
use std::path::PathBuf;
use std::sync::Arc;

/// Entry point for `nexad display <args>`.
pub fn run_cli(args: &[String]) -> i32 {
    let mut rest: Vec<&str> = args.iter().map(String::as_str).collect();
    if rest.first() == Some(&"display") {
        rest.remove(0);
    }

    let json_output = rest.iter().any(|a| *a == "--json");
    let pretty = rest.iter().any(|a| *a == "--pretty");
    let require_confirm = rest.iter().any(|a| *a == "--require-confirm" || *a == "--confirm");
    rest.retain(|a| !matches!(*a, "--json" | "--pretty" | "--require-confirm" | "--confirm"));

    let cmd = rest.first().copied().unwrap_or("info");
    let config_path = DisplayConfigStore::default_config_path();

    match cmd {
        "info" | "status" => match capture_info(&config_path) {
            Ok(doc) => {
                if pretty {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&doc).unwrap_or_else(|_| doc.to_string())
                    );
                } else {
                    println!("{doc}");
                }
                0
            }
            Err(e) => {
                if json_output {
                    println!("{}", json!({"error": e.to_string()}));
                } else {
                    eprintln!("[NexaDisplay] Error querying display info: {e}");
                }
                1
            }
        },

        "daemon" => {
            println!("[NexaDisplay] Starting Display Manager Daemon...");
            match DisplayManager::new(&config_path) {
                Ok(mgr) => {
                    mgr.run_background_loop();
                    0
                }
                Err(e) => {
                    eprintln!("[NexaDisplay] Failed to start daemon: {e}");
                    1
                }
            }
        }

        "apply-layout" | "apply-json" => {
            let json_str = match rest.get(1) {
                Some(s) => *s,
                None => {
                    eprintln!("Missing layout JSON payload");
                    return 2;
                }
            };

            match apply_json_layout(&config_path, json_str, require_confirm) {
                Ok(token) => {
                    if json_output {
                        println!(
                            "{}",
                            json!({"status": "ok", "action": "apply-layout", "confirm_token": token})
                        );
                    } else {
                        println!("Layout successfully applied.");
                    }
                    0
                }
                Err(e) => {
                    if json_output {
                        println!("{}", json!({"status": "error", "message": e.to_string()}));
                    } else {
                        eprintln!("Failed to apply layout: {e}");
                    }
                    1
                }
            }
        }

        "mode" | "apply" | "set-mode" => {
            let mode_str = match rest.get(1) {
                Some(m) => *m,
                None => {
                    eprintln!(
                        "Usage: nexad display mode <extend|mirror|internal-only|external-only> [right|left|above|below] OR nexad display apply <layout_json> [--require-confirm]"
                    );
                    return 2;
                }
            };

            if mode_str.starts_with('[') || mode_str.starts_with('{') {
                return match apply_json_layout(&config_path, mode_str, require_confirm) {
                    Ok(token) => {
                        if json_output {
                            println!(
                                "{}",
                                json!({"status": "ok", "action": "apply-layout", "confirm_token": token})
                            );
                        } else {
                            println!("Layout successfully applied.");
                        }
                        0
                    }
                    Err(e) => {
                        if json_output {
                            println!("{}", json!({"status": "error", "message": e.to_string()}));
                        } else {
                            eprintln!("Failed to apply layout: {e}");
                        }
                        1
                    }
                };
            }

            let mode = match mode_str.to_lowercase().as_str() {
                "extend" => ProjectionMode::Extend,
                "mirror" => ProjectionMode::Mirror,
                "internal-only" | "internal" => ProjectionMode::InternalOnly,
                "external-only" | "external" | "clamshell" => ProjectionMode::ExternalOnly,
                other => {
                    eprintln!(
                        "Unknown projection mode: {other}. Options: extend, mirror, internal-only, external-only"
                    );
                    return 2;
                }
            };

            let direction = rest.get(2).and_then(|d| match d.to_lowercase().as_str() {
                "left" => Some(ExtendDirection::Left),
                "right" => Some(ExtendDirection::Right),
                "above" => Some(ExtendDirection::Above),
                "below" => Some(ExtendDirection::Below),
                _ => None,
            });

            match DisplayManager::new(&config_path) {
                Ok(mgr) => match mgr.apply_mode(mode, direction) {
                    Ok(()) => {
                        if json_output {
                            println!("{}", json!({"status": "ok", "mode": mode.to_string()}));
                        } else {
                            println!("Successfully applied projection mode: {mode}");
                        }
                        0
                    }
                    Err(e) => {
                        if json_output {
                            println!("{}", json!({"status": "error", "message": e.to_string()}));
                        } else {
                            eprintln!("Failed to apply mode {mode}: {e}");
                        }
                        1
                    }
                },
                Err(e) => {
                    eprintln!("Failed to initialize display manager: {e}");
                    1
                }
            }
        }

        "autoscale" | "auto" => {
            let force_dpi = rest.iter().any(|a| *a == "--no-profile");
            match DisplayManager::new(&config_path) {
                Ok(mgr) => match mgr.autoscale(force_dpi) {
                    Ok(()) => {
                        if json_output {
                            println!("{}", json!({"status": "ok", "action": "autoscale"}));
                        } else {
                            println!("Physical DPI autoscale completed successfully.");
                        }
                        0
                    }
                    Err(e) => {
                        if json_output {
                            println!("{}", json!({"status": "error", "message": e.to_string()}));
                        } else {
                            eprintln!("Autoscale failed: {e}");
                        }
                        1
                    }
                },
                Err(e) => {
                    eprintln!("Failed to initialize display manager: {e}");
                    1
                }
            }
        }

        "settle" | "drift" => {
            let check_only = rest.iter().any(|a| *a == "--check");
            let store = DisplayConfigStore::load_from_path(&config_path).unwrap_or_default();
            let mut intended = std::collections::HashMap::new();
            for (id, pref) in &store.monitor_preferences {
                if let Some(spec) = &pref.preferred_mode_spec {
                    intended.insert(id.clone(), spec.clone());
                }
            }
            match settle::settle_modes(&intended, &[], 6, check_only) {
                Ok(settled) => {
                    if check_only {
                        if settled {
                            if json_output {
                                println!("{}", json!({"status": "settled", "drift": false}));
                            } else {
                                println!("Modes settled: all outputs at native capability.");
                            }
                            0
                        } else {
                            if json_output {
                                println!("{}", json!({"status": "drift", "drift": true}));
                            } else {
                                eprintln!("Mode drift detected: output running below native capability.");
                            }
                            1
                        }
                    } else {
                        if json_output {
                            println!("{}", json!({"status": "ok", "action": "settle"}));
                        } else {
                            println!("Settle complete: recovered link drift.");
                        }
                        0
                    }
                }
                Err(e) => {
                    eprintln!("Settle error: {e}");
                    1
                }
            }
        }

        "persist" => {
            match backend::capture_snapshot(false) {
                Ok(snapshot) => {
                    let store = DisplayConfigStore::load_from_path(&config_path).unwrap_or_default();
                    match planner::build_layout_plan(&snapshot, &store, None, None) {
                        Ok(plan) => {
                            match persistence::persist_hyprland_layout(&plan, &snapshot) {
                                Ok(updated) => {
                                    let p = persistence::resolve_monitors_lua_path();
                                    if json_output {
                                        println!("{}", json!({"status": "ok", "path": p.to_string_lossy(), "updated": updated}));
                                    } else {
                                        println!("Wrote Hyprland drop-in layout to {} (updated: {})", p.display(), updated);
                                    }
                                    0
                                }
                                Err(e) => {
                                    eprintln!("Failed to write drop-in layout: {e}");
                                    1
                                }
                            }
                        }
                        Err(e) => {
                            eprintln!("Failed to build layout plan: {e}");
                            1
                        }
                    }
                }
                Err(e) => {
                    eprintln!("Failed to capture snapshot: {e}");
                    1
                }
            }
        }

        "scale" => {
            let monitor_name = match rest.get(1) {
                Some(m) => *m,
                None => {
                    eprintln!(
                        "Usage: nexad display scale <monitor_name> <scale_value (e.g. 1.25)>"
                    );
                    return 2;
                }
            };
            let scale_val: f32 = match rest.get(2).and_then(|s| s.parse().ok()) {
                Some(s) if s > 0.0 && s <= 8.0 => s,
                _ => {
                    eprintln!("Invalid scale value (must be between 0.1 and 8.0)");
                    return 2;
                }
            };

            match update_monitor_pref(&config_path, monitor_name, |pref| {
                pref.scale = scale_val;
            }) {
                Ok(()) => {
                    if json_output {
                        println!(
                            "{}",
                            json!({"status": "ok", "monitor": monitor_name, "scale": scale_val})
                        );
                    } else {
                        println!("Set scale for {monitor_name} to {scale_val}");
                    }
                    0
                }
                Err(e) => {
                    eprintln!("Failed to set scale: {e}");
                    1
                }
            }
        }

        "rotate" | "transform" => {
            let monitor_name = match rest.get(1) {
                Some(m) => *m,
                None => {
                    eprintln!("Usage: nexad display rotate <monitor_name> <0|90|180|270>");
                    return 2;
                }
            };
            let rot: u8 = match rest.get(2).copied() {
                Some("0") => 0,
                Some("90") | Some("1") => 1,
                Some("180") | Some("2") => 2,
                Some("270") | Some("3") => 3,
                Some("4") => 4,
                Some("5") => 5,
                Some("6") => 6,
                Some("7") => 7,
                _ => {
                    eprintln!("Invalid rotation. Allowed: 0, 90, 180, 270 (or 0-7)");
                    return 2;
                }
            };

            match update_monitor_pref(&config_path, monitor_name, |pref| {
                pref.transform = Transform::from_u8(rot);
            }) {
                Ok(()) => {
                    if json_output {
                        println!(
                            "{}",
                            json!({"status": "ok", "monitor": monitor_name, "transform": rot})
                        );
                    } else {
                        println!("Set rotation for {monitor_name} to {rot}");
                    }
                    0
                }
                Err(e) => {
                    eprintln!("Failed to set rotation: {e}");
                    1
                }
            }
        }

        "res" | "resolution" => {
            let monitor_name = match rest.get(1) {
                Some(m) => *m,
                None => {
                    eprintln!(
                        "Usage: nexad display res <monitor_name> <mode_spec (e.g. 1920x1080@60.00 or preferred)>"
                    );
                    return 2;
                }
            };
            let mode_spec = match rest.get(2) {
                Some(s) => s.to_string(),
                None => {
                    eprintln!("Missing resolution spec (e.g. 1920x1080@60.00)");
                    return 2;
                }
            };

            match update_monitor_pref(&config_path, monitor_name, |pref| {
                pref.preferred_mode_spec = if mode_spec == "preferred" || mode_spec == "auto" {
                    None
                } else {
                    Some(mode_spec.clone())
                };
            }) {
                Ok(()) => {
                    if json_output {
                        println!(
                            "{}",
                            json!({"status": "ok", "monitor": monitor_name, "mode": mode_spec})
                        );
                    } else {
                        println!("Set resolution for {monitor_name} to {mode_spec}");
                    }
                    0
                }
                Err(e) => {
                    eprintln!("Failed to set resolution: {e}");
                    1
                }
            }
        }

        "confirm" | "keep" => match manager::confirm_pending_changes(&config_path) {
            Ok(confirmed) => {
                if json_output {
                    println!("{}", json!({"status": "ok", "confirmed": confirmed}));
                } else {
                    println!("Display changes confirmed (had_pending={confirmed}).");
                }
                0
            }
            Err(e) => {
                eprintln!("Failed to confirm display changes: {e}");
                1
            }
        },

        "revert-pending" => match manager::revert_pending_changes(&config_path) {
            Ok(reverted) => {
                if json_output {
                    println!("{}", json!({"status": "ok", "reverted": reverted}));
                } else {
                    println!("Reverted pending display changes (had_pending={reverted}).");
                }
                0
            }
            Err(e) => {
                eprintln!("Failed to revert pending display changes: {e}");
                1
            }
        },

        "internal-watchdog" => {
            if let Some(token) = rest.get(1) {
                let secs: u64 = rest.get(2).and_then(|s| s.parse().ok()).unwrap_or(15);
                manager::run_rollback_watchdog(token, secs);
            }
            0
        }

        "identify" => {
            let home = std::env::var("HOME").unwrap_or_else(|_| "/home/shnx".to_string());
            let qs_path = format!("{home}/.config/nexa/quickshell");
            let status = std::process::Command::new("qs")
                .args(["-p", &qs_path, "ipc", "call", "displayIdentify", "toggle"])
                .status();
            match status {
                Ok(s) if s.success() => 0,
                _ => 1,
            }
        }

        "xwayland-scale" | "xwayland-zero-scaling" => {
            let val = match rest.get(1).map(|s| s.to_ascii_lowercase()) {
                Some(ref s) if matches!(s.as_str(), "1" | "true" | "on" | "yes") => true,
                Some(ref s) if matches!(s.as_str(), "0" | "false" | "off" | "no") => false,
                _ => {
                    eprintln!("Usage: nexad display xwayland-zero-scaling <on|off>");
                    return 2;
                }
            };
            let mut store = DisplayConfigStore::load_from_path(&config_path).unwrap_or_default();
            store.xwayland_force_zero_scaling = val;
            let _ = store.save_to_path(&config_path);
            let xw_bool = if val { "true" } else { "false" };
            if backend::hyprctl_command(&format!(
                "eval hl.config({{ xwayland = {{ force_zero_scaling = {xw_bool} }} }})"
            ))
            .is_err()
            {
                let _ = backend::hyprctl_command(&format!(
                    "keyword xwayland:force_zero_scaling {xw_bool}"
                ));
            }
            if let Ok(snap) = backend::capture_snapshot_auto() {
                if let Ok(plan) = planner::build_layout_plan(&snap, &store, None, None) {
                    let _ = persistence::persist_hyprland_layout(&plan, &snap);
                }
            }
            if json_output {
                println!(
                    "{}",
                    json!({"status": "ok", "xwayland_force_zero_scaling": val})
                );
            } else {
                println!("Set XWayland zero scaling (gaming native resolution) = {val}");
            }
            0
        }

        "emergency" | "revert" | "fallback" => {
            println!("[NexaDisplay] Triggering emergency fallback...");
            match DisplayManager::new(&config_path) {
                Ok(mgr) => {
                    mgr.execute_emergency_fallback();
                    println!("Emergency fallback completed.");
                    0
                }
                Err(e) => {
                    eprintln!("Emergency fallback failed to init manager: {e}");
                    1
                }
            }
        }

        "help" | "--help" | "-h" => {
            println!("Nexa Display Subsystem CLI");
            println!("Usage: nexad display <command> [options]");
            println!();
            println!("Commands:");
            println!(
                "  info, status [--json] [--pretty]   Show current displays, topologies, and modes"
            );
            println!(
                "  daemon                             Run event listener daemon for hotplug/lid"
            );
            println!(
                "  autoscale [--no-profile]           DPI-derived scale pass snapped to integer divisors"
            );
            println!(
                "  settle [--check]                   Recover degraded cold-boot / DP link drift"
            );
            println!(
                "  persist                            Write Hyprland drop-in Lua config from live state"
            );
            println!(
                "  mode <mode> [direction]            Apply projection mode (extend, mirror, internal-only, external-only)"
            );
            println!("  scale <monitor> <value>            Set display scale factor (e.g. 1.25)");
            println!("  rotate <monitor> <0|90|180|270>    Set display rotation");
            println!(
                "  res <monitor> <mode_spec>          Set display resolution (e.g. 1920x1080@60.00)"
            );
            println!(
                "  emergency, revert                  Restore known-good display configuration"
            );
            0
        }

        unknown => {
            eprintln!("Unknown display command: '{unknown}'. Run 'nexad display help' for usage.");
            2
        }
    }
}

/// Modifies a monitor preference and re-applies the current layout plan.
fn update_monitor_pref<F>(
    config_path: &std::path::Path,
    monitor_name: &str,
    mutate: F,
) -> Result<(), DisplayError>
where
    F: FnOnce(&mut SavedMonitorPreference),
{
    let mut store = DisplayConfigStore::load_from_path(config_path).unwrap_or_default();
    let snapshot = backend::capture_snapshot(false)?;

    let target_mon = snapshot
        .monitors
        .iter()
        .find(|m| m.name == monitor_name)
        .ok_or_else(|| {
            DisplayError::DiscoveryError(format!("Monitor '{monitor_name}' not found"))
        })?;

    let (raw_w, raw_h) = target_mon
        .preferred_mode
        .or(target_mon.current_mode)
        .map(|m| (m.width, m.height))
        .unwrap_or((1920, 1080));

    let key = if !target_mon.identity.edid_hash.is_empty() {
        target_mon.identity.edid_hash.clone()
    } else {
        target_mon.name.clone()
    };

    let mut pref = store
        .monitor_preferences
        .get(&key)
        .cloned()
        .unwrap_or_else(|| SavedMonitorPreference::from_monitor(target_mon));

    mutate(&mut pref);
    // Snap scale to Hyprland's exact integer divisor
    pref.scale = math::snap_scale(raw_w, raw_h, pref.scale);

    let id = target_mon.identity.mon_id(&target_mon.name);
    store.monitor_preferences.insert(id, pref.clone());
    store.monitor_preferences.insert(key, pref);
    store.save_to_path(config_path)?;

    // Re-apply using current mode
    let mgr = DisplayManager::new(config_path)?;
    let (current_mode, dir) = store.resolve_desired_mode(&snapshot);
    mgr.apply_mode(current_mode, Some(dir))
}

/// Helper that produces the structured info JSON consumed by Quickshell.
fn capture_info(config_path: &std::path::Path) -> Result<Value, DisplayError> {
    let store = DisplayConfigStore::load_from_path(config_path).unwrap_or_default();
    let snapshot = backend::capture_snapshot_auto()?;
    let (saved_mode, direction) = store.resolve_desired_mode(&snapshot);
    let any_mirror_live = snapshot
        .monitors
        .iter()
        .any(|m| m.enabled_in_compositor && m.mirror_of.is_some());
    let has_int_live = snapshot.monitors.iter().any(|m| {
        m.enabled_in_compositor && m.connector_type == ConnectorType::Internal
    });
    let has_ext_live = snapshot.monitors.iter().any(|m| {
        m.enabled_in_compositor && m.connector_type == ConnectorType::External
    });
    let current_mode = if any_mirror_live {
        ProjectionMode::Mirror
    } else if has_int_live && has_ext_live {
        ProjectionMode::Extend
    } else if has_ext_live {
        ProjectionMode::ExternalOnly
    } else if has_int_live {
        ProjectionMode::InternalOnly
    } else {
        saved_mode
    };
    let topo_key = DisplayConfigStore::compute_topology_key(&snapshot);
    let saved_profile = store.topology_profiles.get(&topo_key);
    let wallpaper_cfg = crate::wallpaper::settings::load_settings();
    let (global_wp, _) = crate::wallpaper::apply::get_current_desktop();

    let displays: Vec<Value> = snapshot
        .monitors
        .iter()
        .map(|m| {
            let pref = store.preference_for_monitor(m);
            let vrr_mode = pref.map(|p| p.vrr).unwrap_or(u8::from(m.vrr));
            let bitdepth = pref.map(|p| p.bitdepth).unwrap_or(8);
            let resolved_wallpaper = store
                .resolve_wallpaper_for_monitor(m, Some(&global_wp));
            let available_modes: Vec<String> = m
                .available_modes
                .iter()
                .map(|mode| mode.to_hyprland_mode())
                .collect();
            json!({
                "name": m.name,
                "mon_id": m.identity.mon_id(&m.name),
                "id_mm": m.identity.id_mm(),
                "make": m.identity.make,
                "model": m.identity.model,
                "serial": m.identity.serial,
                "edid_hash": m.identity.edid_hash,
                "connector_type": match m.connector_type {
                    ConnectorType::Internal => "internal",
                    ConnectorType::External => "external",
                    ConnectorType::Virtual => "virtual",
                },
                "connected": m.connected_in_drm,
                "enabled": m.enabled_in_compositor,
                "is_ghost": m.is_ghost,
                "physical_width": m.physical_width,
                "physical_height": m.physical_height,
                "vrr": m.vrr || vrr_mode > 0,
                "vrr_mode": vrr_mode,
                "bitdepth": bitdepth,
                "dpi": (m.calculate_dpi().round() as u32),
                "valid_scales": m.valid_ladder(),
                "current_mode": m.current_mode.as_ref().map(|cm| json!({
                    "width": cm.width,
                    "height": cm.height,
                    "refresh_hz": cm.refresh_hz(),
                    "formatted": cm.to_hyprland_mode(),
                })),
                "preferred_mode": m.preferred_mode.as_ref().map(|pm| pm.to_hyprland_mode()),
                "max_refresh_mode": m.highest_refresh_mode().map(|hm| hm.to_hyprland_mode()),
                "available_modes": available_modes,
                "position": {
                    "x": m.position.x,
                    "y": m.position.y,
                },
                "scale": m.scale,
                "transform": m.transform as u8,
                "active_workspace_id": m.active_workspace_id,
                "mirror_of": m.mirror_of,
                "wallpaper": resolved_wallpaper,
            })
        })
        .collect();

    let externals = snapshot.external_monitors();
    let internals = snapshot.internal_monitor();
    let has_externals = !externals.is_empty();

    let modes = vec![
        json!({
            "mode": "internal-only",
            "label": "Internal Only",
            "available": internals.is_some(),
            "current": current_mode == ProjectionMode::InternalOnly,
        }),
        json!({
            "mode": "external-only",
            "label": "External Only",
            "available": has_externals,
            "current": current_mode == ProjectionMode::ExternalOnly,
        }),
        json!({
            "mode": "extend",
            "label": "Extend Desktop",
            "available": has_externals && (internals.is_some() || externals.len() > 1),
            "current": current_mode == ProjectionMode::Extend,
            "direction": match direction {
                ExtendDirection::Right => "right",
                ExtendDirection::Left => "left",
                ExtendDirection::Above => "above",
                ExtendDirection::Below => "below",
            },
        }),
        json!({
            "mode": "mirror",
            "label": "Duplicate / Mirror",
            "available": has_externals && (internals.is_some() || externals.len() > 1),
            "current": current_mode == ProjectionMode::Mirror,
        }),
    ];

    let primary_name = saved_profile
        .and_then(|prof| prof.primary_edid.as_ref())
        .and_then(|pedid| {
            snapshot.monitors.iter().find(|m| {
                m.enabled_in_compositor
                    && (m.identity.edid_hash == *pedid || m.identity.mon_id(&m.name) == *pedid)
            })
        })
        .or_else(|| {
            snapshot.monitors.iter().find(|m| {
                m.enabled_in_compositor && m.position == Position::ORIGIN && m.mirror_of.is_none()
            })
        })
        .or_else(|| snapshot.monitors.iter().find(|m| m.enabled_in_compositor))
        .map(|m| m.name.clone())
        .unwrap_or_default();

    Ok(json!({
        "current_mode": match current_mode {
            ProjectionMode::InternalOnly => "internal-only",
            ProjectionMode::ExternalOnly => "external-only",
            ProjectionMode::Extend => "extend",
            ProjectionMode::Mirror => "mirror",
        },
        "connected_count": snapshot.monitors.iter().filter(|m| m.connected_in_drm && !m.is_ghost).count(),
        "active_count": snapshot.monitors.iter().filter(|m| m.enabled_in_compositor).count(),
        "internal_count": if internals.is_some() { 1 } else { 0 },
        "external_count": externals.len(),
        "is_locked": snapshot.session_locked,
        "lid_closed": snapshot.lid_state == LidState::Closed,
        "lid_state": match snapshot.lid_state {
            LidState::Open => "open",
            LidState::Closed => "closed",
            LidState::Unknown => "unknown",
        },
        "power_state": match snapshot.power_state {
            PowerState::AcOnline => "ac",
            PowerState::Battery => "battery",
            PowerState::Unknown => "unknown",
        },
        "primary": primary_name,
        "primary_name": primary_name,
        "xwayland_force_zero_scaling": store.xwayland_force_zero_scaling,
        "prefer_highest_refresh": store.prefer_highest_refresh,
        "matugen_policy": wallpaper_cfg.matugen_monitor_policy,
        "projection_modes": modes,
        "displays": displays,
        "wallpapers": store.wallpapers,
    }))
}

fn deserialize_vrr<'de, D>(deserializer: D) -> Result<u8, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::Deserialize;
    #[derive(serde::Deserialize)]
    #[serde(untagged)]
    enum BoolOrU8 {
        Bool(bool),
        Num(u8),
    }
    match BoolOrU8::deserialize(deserializer)? {
        BoolOrU8::Bool(b) => Ok(u8::from(b)),
        BoolOrU8::Num(n) => Ok(n.min(2)),
    }
}

fn default_bitdepth_spec() -> u8 {
    8
}

#[derive(Debug, Clone, serde::Deserialize)]
struct InputMonitorSpec {
    pub name: String,
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(default)]
    pub mode: String,
    #[serde(default = "default_one_f32")]
    pub scale: f32,
    #[serde(default)]
    pub x: i32,
    #[serde(default)]
    pub y: i32,
    #[serde(default)]
    pub transform: u8,
    #[serde(default, deserialize_with = "deserialize_vrr")]
    pub vrr: u8,
    #[serde(default = "default_bitdepth_spec")]
    pub bitdepth: u8,
    #[serde(default)]
    pub mirror: String,
    #[serde(default)]
    pub primary: bool,
    #[serde(default)]
    pub xwayland_zero_scaling: Option<bool>,
}

fn default_true() -> bool {
    true
}
fn default_one_f32() -> f32 {
    1.0
}

fn parse_mode_dims(spec: &str) -> Option<(u32, u32)> {
    let wh = spec.split('@').next()?;
    let mut parts = wh.splitn(2, 'x');
    let w: u32 = parts.next()?.trim().parse().ok()?;
    let h: u32 = parts.next()?.trim().parse().ok()?;
    if w > 0 && h > 0 { Some((w, h)) } else { None }
}

fn apply_json_layout(
    config_path: &std::path::Path,
    json_str: &str,
    require_confirm: bool,
) -> Result<Option<String>, DisplayError> {
    let specs: Vec<InputMonitorSpec> = serde_json::from_str(json_str)
        .map_err(|e| DisplayError::ConfigParseError(format!("Invalid layout JSON: {e}")))?;

    let mut store = DisplayConfigStore::load_from_path(config_path).unwrap_or_default();
    let snapshot = backend::capture_snapshot_auto()?;
    let baseline_plan = manager::capture_baseline_plan_from_snapshot(&snapshot, &store);

    let mut enable_configs = Vec::new();
    let mut disable_configs = Vec::new();
    let mut explicit_primary = String::new();
    let mut origin_primary = String::new();

    for spec in specs {
        if let Some(xw) = spec.xwayland_zero_scaling {
            store.xwayland_force_zero_scaling = xw;
        }

        let matching_mon = snapshot.monitors.iter().find(|m| m.name == spec.name);
        let fallback_dims = matching_mon
            .and_then(|m| m.preferred_mode.or(m.current_mode))
            .map(|m| (m.width, m.height))
            .unwrap_or((1920, 1080));
        let (raw_w, raw_h) = parse_mode_dims(&spec.mode).unwrap_or(fallback_dims);

        let snapped_scale = math::snap_scale(raw_w, raw_h, spec.scale);
        let mirror_source = if spec.mirror.is_empty() || spec.mirror == "none" {
            None
        } else {
            Some(spec.mirror.clone())
        };
        let bitdepth = if spec.bitdepth == 10 { 10 } else { 8 };

        if spec.enabled {
            if spec.primary && mirror_source.is_none() {
                explicit_primary = spec.name.clone();
            }
            if origin_primary.is_empty() && spec.x == 0 && spec.y == 0 && mirror_source.is_none() {
                origin_primary = spec.name.clone();
            }

            enable_configs.push(TargetMonitorConfig {
                name: spec.name.clone(),
                enabled: true,
                mode_spec: if spec.mode.is_empty() {
                    "highrr".to_string()
                } else {
                    spec.mode.clone()
                },
                position: Position::new(spec.x, spec.y),
                scale: snapped_scale,
                transform: Transform::from_u8(spec.transform),
                mirror_source: mirror_source.clone(),
                vrr: spec.vrr.min(2),
                bitdepth,
            });
        } else {
            disable_configs.push(TargetMonitorConfig::disabled(&spec.name));
        }

        // Save per-monitor preference (only overwrite mode/scale if not a mirror replica)
        if let Some(mon) = matching_mon {
            if mirror_source.is_none() {
                let pref = SavedMonitorPreference {
                    edid_hash: mon.identity.edid_hash.clone(),
                    make: mon.identity.make.clone(),
                    model: mon.identity.model.clone(),
                    preferred_mode_spec: if spec.mode.is_empty() || spec.mode == "preferred" {
                        None
                    } else {
                        Some(spec.mode.clone())
                    },
                    scale: snapped_scale,
                    transform: Transform::from_u8(spec.transform),
                    vrr: spec.vrr.min(2),
                    bitdepth,
                };
                let id = mon.identity.mon_id(&mon.name);
                store.monitor_preferences.insert(id, pref.clone());
                if !mon.identity.edid_hash.is_empty() {
                    store
                        .monitor_preferences
                        .insert(mon.identity.edid_hash.clone(), pref);
                }
            }
        }
    }

    // Normalize coordinates so bounding box top-left sits at (0, 0) (prevents negative XWayland bugs)
    planner::normalize_positions(&mut enable_configs);

    let primary_monitor = if !explicit_primary.is_empty() {
        explicit_primary
    } else if !origin_primary.is_empty() {
        origin_primary
    } else {
        enable_configs
            .iter()
            .find(|c| c.mirror_source.is_none())
            .map(|c| c.name.clone())
            .unwrap_or_else(|| safety::select_failsafe_monitor_name(Some(&snapshot), &[]))
    };

    // Infer projection mode & lid inhibit state accurately
    let any_mirror = enable_configs.iter().any(|c| c.mirror_source.is_some());
    let has_internal_enabled = enable_configs
        .iter()
        .any(|c| ConnectorType::from_name(&c.name) == ConnectorType::Internal);
    let has_external_enabled = enable_configs
        .iter()
        .any(|c| ConnectorType::from_name(&c.name) == ConnectorType::External);

    let inferred_mode = if any_mirror {
        ProjectionMode::Mirror
    } else if has_internal_enabled && has_external_enabled {
        ProjectionMode::Extend
    } else if has_external_enabled {
        ProjectionMode::ExternalOnly
    } else {
        ProjectionMode::InternalOnly
    };

    let workspace_migrations = planner::compute_workspace_migrations(
        &snapshot,
        &store,
        &enable_configs,
        &disable_configs,
        &primary_monitor,
    );

    let plan = LayoutPlan {
        mode: inferred_mode,
        primary_monitor,
        enable_configs,
        workspace_migrations,
        disable_configs,
        hold_lid_inhibit: has_external_enabled,
        xwayland_zero_scaling: store.xwayland_force_zero_scaling,
    };

    safety::validate_plan(&plan, &snapshot)?;

    // Arm 15-second Rust rollback watchdog BEFORE applying if confirmation is required!
    let confirm_token = if require_confirm {
        Some(manager::arm_rollback_watchdog(
            baseline_plan.clone(),
            plan.clone(),
            15,
        )?)
    } else {
        None
    };

    backend::set_lid_inhibit_active(plan.hold_lid_inhibit);
    // Defer writing cold-boot `monitors_generated.lua` until confirmed when `require_confirm` is true!
    backend::apply_layout_plan_with_options(&plan, !require_confirm, true)?;

    // Post-apply sanity verification: if 0 monitors ended up active, immediately restore baseline!
    std::thread::sleep(std::time::Duration::from_millis(250));
    if let Ok(post_snap) = backend::capture_snapshot_auto() {
        if let Err(verify_err) = safety::verify_applied_state(&post_snap, &plan) {
            eprintln!("[NexaDisplay] Post-apply verification failed ({verify_err}); reverting immediately!");
            let _ = backend::apply_layout_plan(&baseline_plan);
            return Err(verify_err);
        }
        store.record_custom_plan(&post_snap, &plan);
    } else {
        store.record_custom_plan(&snapshot, &plan);
    }

    let _ = store.save_to_path(config_path);
    Ok(confirm_token)
}
