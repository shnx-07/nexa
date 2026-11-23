//! Link Training Drift Recovery & Settle Engine (`settle.rs`)
//!
//! Cold boots, docking stations, and post-suspend resume often probe displays while
//! the physical DisplayPort AUX or HDMI link is still negotiating bandwidth.
//! During this transient link-training window, the panel advertises only fallback modes
//! (e.g. 800x600@60Hz or 1024x768).
//!
//! Hyprland resolves "preferred" or "highrr" against that degraded mode list and NEVER
//! re-evaluates once full link bandwidth is established. The monitor remains permanently
//! stuck at 800x600 until the user logs out or unplugs the cable.
//!
//! This module detects resolution drift and re-asserts native capabilities via a bounded
//! retry loop (`settle_modes`).

use crate::display::backend::{capture_snapshot, hyprctl_command};
use crate::display::model::{DisplayError, DisplayMode};
use std::collections::HashMap;
use std::thread;
use std::time::Duration;

/// An output that is currently running below its true hardware capability or user intent.
#[derive(Debug, Clone)]
pub struct ModeDrift {
    pub output_name: String,
    pub current_spec: String,
    pub target_mode: String,
    pub reason: String,
}

/// Detects whether any active connected monitor is running at a degraded resolution or refresh rate.
pub fn detect_mode_drift(
    intended_modes: &HashMap<String, String>,
    pinned_outputs: &[String],
) -> Result<Vec<ModeDrift>, DisplayError> {
    let snapshot = capture_snapshot(false)?;
    let mut drifts = Vec::new();

    for monitor in &snapshot.monitors {
        // Skip disabled monitors, mirrors, and user-pinned outputs
        if !monitor.enabled_in_compositor || monitor.mirror_of.is_some() {
            continue;
        }
        if pinned_outputs.contains(&monitor.name) {
            continue;
        }

        let Some(current) = monitor.current_mode else {
            continue;
        };

        // Determine intended mode: explicit map, or fallback to native max
        let wanted = intended_modes
            .get(&monitor.name)
            .cloned()
            .unwrap_or_else(|| "preferred".to_string());

        // Find advertised maximum capabilities from hardware
        let max_mode = monitor
            .available_modes
            .iter()
            .max_by_key(|m| (m.pixels(), (m.refresh_hz() * 100.0) as u64));

        let current_pixels = current.pixels();
        let current_spec = current.to_hyprland_mode();

        if wanted == "preferred" || wanted == "highrr" {
            if let Some(best) = max_mode {
                let pixel_deficit = best.pixels() > current_pixels;
                let refresh_deficit = (best.refresh_hz() - current.refresh_hz()) > 1.0;

                if pixel_deficit || refresh_deficit {
                    drifts.push(ModeDrift {
                        output_name: monitor.name.clone(),
                        current_spec,
                        target_mode: best.to_hyprland_mode(),
                        reason: format!(
                            "Active mode {} below hardware panel native {}",
                            current.to_hyprland_mode(),
                            best.to_hyprland_mode()
                        ),
                    });
                }
            }
        } else {
            // Explicit target mode requested
            if !current_spec.starts_with(&wanted) {
                // Verify the panel now actually advertises the requested resolution
                let has_target = monitor.available_modes.iter().any(|m| {
                    m.to_hyprland_mode().starts_with(&wanted)
                        || format!("{}x{}", m.width, m.height) == wanted
                });

                if has_target {
                    drifts.push(ModeDrift {
                        output_name: monitor.name.clone(),
                        current_spec,
                        target_mode: wanted.clone(),
                        reason: format!("Active mode differs from saved target {}", wanted),
                    });
                }
            }
        }
    }

    Ok(drifts)
}

/// Bounded retry loop to re-assert target modes until link training settles.
/// Returns Ok(true) if all outputs settled, Ok(false) if drift remains after max retries.
pub fn settle_modes(
    intended_modes: &HashMap<String, String>,
    pinned_outputs: &[String],
    max_retries: u32,
    check_only: bool,
) -> Result<bool, DisplayError> {
    for attempt in 1..=max_retries {
        let drifts = detect_mode_drift(intended_modes, pinned_outputs)?;
        if drifts.is_empty() {
            return Ok(true);
        }

        if check_only {
            return Ok(false);
        }

        for drift in drifts {
            eprintln!(
                "[NexaDisplay] Recovering link drift on {}: re-asserting {} (attempt {}/{})",
                drift.output_name, drift.target_mode, attempt, max_retries
            );

            // Dispatch keyword monitor override
            let cmd = format!(
                "keyword monitor {},{},auto,auto",
                drift.output_name, drift.target_mode
            );
            let _ = hyprctl_command(&cmd);
        }

        if attempt < max_retries {
            thread::sleep(Duration::from_millis(1500));
        }
    }

    let final_check = detect_mode_drift(intended_modes, pinned_outputs)?;
    Ok(final_check.is_empty())
}
