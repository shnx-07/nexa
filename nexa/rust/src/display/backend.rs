//! Compositor I/O & Execution Backend (`backend.rs`)
//!
//! The sole module permitted to interact with Hyprland IPC, run shell commands,
//! read sysfs/DRM status, and trigger wallpaper/bar refreshes.
//! Implements atomic plan execution order:
//! 1. Enable/position target outputs so geometry exists.
//! 2. Evacuate workspaces from retiring outputs to active outputs.
//! 3. Disable retiring outputs.
//! 4. Ping UI daemons (waybar, hyprpaper/swww).

use crate::display::discovery::{RawDrmConnector, build_snapshot};
use crate::display::model::{DisplayError, HardwareSnapshot, LayoutPlan};
use std::fs;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::process::Command;
use std::sync::Mutex;
use std::time::Duration;

/// IPC socket read/write timeout to prevent indefinite hangs.
const IPC_TIMEOUT: Duration = Duration::from_secs(5);

/// Native D-Bus `org.freedesktop.login1.Manager.Inhibit("handle-lid-switch")` guard.
/// Dropping the `OwnedFd` automatically releases the inhibitor lock in `systemd-logind`
/// with zero `systemd-inhibit` or `sleep infinity` child processes.
static LID_INHIBIT_GUARD: Mutex<Option<(zbus::Connection, zbus::zvariant::OwnedFd)>> =
    Mutex::new(None);

/// Returns `true` if the Nexa Wayland session lock (`WlSessionLock`) is currently active.
pub fn is_session_locked() -> bool {
    crate::desktop::lock::lock_flag_path().exists()
}

/// Executes a raw command against Hyprland's IPC socket (`$HYPRLAND_INSTANCE_SIGNATURE`),
/// with fallback to `hyprctl` CLI binary if socket is unreachable.
pub fn hyprctl_command(cmd: &str) -> Result<String, DisplayError> {
    let signature = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok();

    if let Some(sig) = signature {
        let runtime_dir =
            std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/run/user/1000".to_string());
        let socket_path = Path::new(&runtime_dir)
            .join("hypr")
            .join(sig)
            .join(".socket.sock");

        if let Ok(mut stream) = UnixStream::connect(&socket_path) {
            let _ = stream.set_read_timeout(Some(IPC_TIMEOUT));
            let _ = stream.set_write_timeout(Some(IPC_TIMEOUT));

            if stream.write_all(cmd.as_bytes()).is_ok() {
                let _ = stream.flush();
                let mut response = String::new();
                if stream.read_to_string(&mut response).is_ok() {
                    let trimmed = response.trim();
                    if !trimmed.is_empty()
                        && !trimmed.starts_with('[')
                        && !trimmed.starts_with('{')
                        && !trimmed.eq_ignore_ascii_case("ok")
                    {
                        return Err(DisplayError::IpcError(format!(
                            "Hyprland rejected command '{}': {}",
                            cmd, trimmed
                        )));
                    }
                    return Ok(response);
                }
            }
        }
    }

    // Fallback: Run `hyprctl` CLI binary
    let mut cli_args: Vec<&str> = Vec::new();
    let is_json = cmd.starts_with("j/");
    let stripped = if is_json { &cmd[2..] } else { cmd };

    for part in stripped.split_whitespace() {
        cli_args.push(part);
    }
    if is_json {
        cli_args.push("-j");
    }

    match Command::new("hyprctl").args(&cli_args).output() {
        Ok(out) if out.status.success() => {
            Ok(String::from_utf8_lossy(&out.stdout).to_string())
        }
        Ok(out) => Err(DisplayError::IpcError(format!(
            "hyprctl exited with {}: {}",
            out.status,
            String::from_utf8_lossy(&out.stderr)
        ))),
        Err(e) => Err(DisplayError::IpcError(format!(
            "Failed to execute hyprctl command '{}': {}",
            cmd, e
        ))),
    }
}

/// Queries raw monitor JSON from Hyprland (`hyprctl monitors all -j`).
pub fn query_monitors_json() -> Result<String, DisplayError> {
    hyprctl_command("j/monitors all")
}

/// Queries raw workspace JSON from Hyprland (`hyprctl workspaces -j`).
pub fn query_workspaces_json() -> Result<String, DisplayError> {
    hyprctl_command("j/workspaces")
}

/// Scans `/sys/class/drm/` to discover physical connector status and EDID hashes.
pub fn scan_drm_connectors() -> Vec<RawDrmConnector> {
    let mut connectors = Vec::new();
    let drm_dir = Path::new("/sys/class/drm");

    let Ok(entries) = fs::read_dir(drm_dir) else {
        return connectors;
    };

    for entry in entries.flatten() {
        let file_name = entry.file_name();
        let name_str = file_name.to_string_lossy();

        // Looking for entries like "card0-eDP-1", "card0-HDMI-A-1", "card0-DP-2", etc.
        // We split on the first '-' to strip the card prefix.
        // Then we must skip sub-connector components like "card0-eDP-1-edp",
        // "card0-DP-1-dp", "card0-HDMI-A-1-1". These entries have a trailing
        // '-' segment that begins with a known sub-component suffix (edp, dp, 1..9).
        // Strategy: a valid top-level connector name matches one of these patterns:
        //   eDP-N   LVDS-N  DSI-N  DP-N  HDMI-A-N  HDMI-B-N  VGA-N  DVI-*-N
        // Sub-components carry an extra '-<suffix>' beyond the numeric index.
        // We detect them by checking whether, after removing the card prefix and the
        // connector-type prefix (including its '-'), what remains after the last '-'
        // is NOT purely numeric (HDMI-A-1 is fine; HDMI-A-1-1 is a sub-component).
        if let Some((_, connector_name)) = name_str.split_once('-') {
            // Skip if this is a sub-component of a connector.
            // A sub-component always has a trailing '-<non-numeric>' or '-<extra-index>' segment
            // beyond the standard "TYPE-N" or "TYPE-A-N" pattern.
            // We use a simple heuristic: count '-' separators.
            // Valid connectors: eDP-1 (1 dash), DP-1 (1 dash), HDMI-A-1 (2 dashes), VGA-1 (1 dash).
            // Sub-components: eDP-1-edp (2 dashes for eDP), DP-1-dp (2 dashes for DP),
            //                 HDMI-A-1-1 (3 dashes).
            // So the rule is: skip connectors whose last '-' segment is NOT the known numeric index
            // AND the connector is not one of the multi-dash top-level types (HDMI-A, DVI-I, DVI-D, DVI-A).
            if is_drm_subcomponent(connector_name) {
                continue;
            }

            let path = entry.path();
            let status_path = path.join("status");
            let connected = match fs::read_to_string(&status_path) {
                Ok(content) => content.trim().eq_ignore_ascii_case("connected"),
                Err(_) => false,
            };

            let edid_path = path.join("edid");
            let edid_hash = match fs::read(edid_path) {
                Ok(bytes) if !bytes.is_empty() => {
                    // Use FNV-1a (64-bit) — a stable, version-independent hash.
                    // std::collections::hash_map::DefaultHasher is explicitly NOT stable
                    // across Rust compiler versions, which would orphan saved monitor profiles.
                    let hash = fnv1a_64(&bytes);
                    format!("{:016x}", hash)
                }
                _ => String::new(),
            };

            connectors.push(RawDrmConnector {
                name: connector_name.to_string(),
                connected,
                edid_hash,
            });
        }
    }

    connectors
}

/// Reads kernel ACPI lid state from `/proc/acpi/button/lid/*/state`.
pub fn read_lid_state_raw() -> Option<String> {
    let lid_dir = Path::new("/proc/acpi/button/lid");
    let entries = fs::read_dir(lid_dir).ok()?;
    for entry in entries.flatten() {
        let state_file = entry.path().join("state");
        if let Ok(content) = fs::read_to_string(&state_file) {
            return Some(content);
        }
    }
    None
}

/// Reads power supply AC online status from `/sys/class/power_supply/AC*/online`.
pub fn read_ac_online_raw() -> Option<String> {
    let ps_dir = Path::new("/sys/class/power_supply");
    let entries = fs::read_dir(ps_dir).ok()?;
    for entry in entries.flatten() {
        let path = entry.path();
        let name = path.file_name()?.to_string_lossy().to_lowercase();
        if name.starts_with("ac") || name.contains("adapter") || name.contains("mains") {
            let online_file = path.join("online");
            if let Ok(content) = fs::read_to_string(&online_file) {
                return Some(content);
            }
        }
    }
    None
}

/// Captures a full `HardwareSnapshot` by querying Hyprland IPC and kernel sysfs.
pub fn capture_snapshot(session_locked: bool) -> Result<HardwareSnapshot, DisplayError> {
    let monitors_json = query_monitors_json()?;
    let workspaces_json = query_workspaces_json()?;
    let drm_connectors = scan_drm_connectors();
    let lid_raw = read_lid_state_raw();
    let ac_raw = read_ac_online_raw();
    let timestamp_ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64;

    build_snapshot(
        &monitors_json,
        &workspaces_json,
        &drm_connectors,
        lid_raw.as_deref(),
        ac_raw.as_deref(),
        session_locked,
        timestamp_ms,
    )
}

/// Captures a `HardwareSnapshot`, automatically reading live lock-screen status.
pub fn capture_snapshot_auto() -> Result<HardwareSnapshot, DisplayError> {
    capture_snapshot(is_session_locked())
}

/// Executes an atomic `LayoutPlan` against Hyprland via IPC dispatch.
pub fn apply_layout_plan(plan: &LayoutPlan) -> Result<(), DisplayError> {
    let locked = is_session_locked();
    apply_layout_plan_with_options(plan, !locked, !locked)
}

/// Executes an atomic `LayoutPlan` with explicit persistence and wallpaper sync controls.
/// When `session_locked` is active (e.g. emergency 0-screen rescue on hot-unplug),
/// `persist_lua` and `sync_wallpapers` are set to `false` so `WlSessionLock` is undisturbed.
pub fn apply_layout_plan_with_options(
    plan: &LayoutPlan,
    persist_lua: bool,
    sync_wallpapers: bool,
) -> Result<(), DisplayError> {
    // Phase 1: Enable & position target outputs so target coordinate space exists
    for cfg in &plan.enable_configs {
        let lua_cmd = cfg.to_hyprland_lua_eval();
        if let Err(e) = hyprctl_command(&lua_cmd) {
            let rule = cfg.to_hyprland_rule();
            let legacy_cmd = format!("keyword monitor {}", rule);
            let _ = hyprctl_command(&legacy_cmd).map_err(|_| DisplayError::ExecutionFailed {
                step: format!("Enable monitor {}", cfg.name),
                reason: e.to_string(),
            })?;
        }
    }

    // Phase 2: Evacuate/restore workspaces before disabling retiring outputs
    for mig in &plan.workspace_migrations {
        if mig.workspace_id <= 0 {
            continue;
        }
        let lua_cmd = format!(
            r#"eval hl.dispatch(hl.dsp.workspace.move({{ workspace = {}, monitor = "{}" }}))"#,
            mig.workspace_id, mig.to_monitor
        );
        if hyprctl_command(&lua_cmd).is_err() {
            let legacy_cmd = format!(
                "dispatch moveworkspacetomonitor {} {}",
                mig.workspace_id, mig.to_monitor
            );
            let _ = hyprctl_command(&legacy_cmd);
        }
    }

    // Phase 3: Disable retiring outputs
    for cfg in &plan.disable_configs {
        let lua_cmd = cfg.to_hyprland_lua_eval();
        if let Err(e) = hyprctl_command(&lua_cmd) {
            let rule = cfg.to_hyprland_rule();
            let legacy_cmd = format!("keyword monitor {}", rule);
            let _ = hyprctl_command(&legacy_cmd).map_err(|_| DisplayError::ExecutionFailed {
                step: format!("Disable monitor {}", cfg.name),
                reason: e.to_string(),
            })?;
        }
    }

    // Phase 4: Focus primary monitor (skip while locked so lock surface focus isn't disturbed)
    if !is_session_locked() && !plan.primary_monitor.is_empty() {
        let lua_focus = format!(
            r#"eval hl.dispatch(hl.dsp.focus({{ monitor = "{}" }}))"#,
            plan.primary_monitor
        );
        if hyprctl_command(&lua_focus).is_err() {
            let legacy_focus = format!("dispatch focusmonitor {}", plan.primary_monitor);
            let _ = hyprctl_command(&legacy_focus);
        }
    }

    // Phase 5: Synchronize XWayland gaming native scaling, GDK_SCALE & cursor size
    let active_scales: Vec<f32> = plan
        .enable_configs
        .iter()
        .filter(|c| c.enabled && c.mirror_source.is_none())
        .map(|c| c.scale)
        .collect();
    let gdk = crate::display::dpi::calculate_gdk_scale(&active_scales);
    let max_scale = active_scales.iter().copied().fold(1.0_f32, f32::max);
    let cursor_px = ((24.0 * max_scale).round() as u32).clamp(24, 72);

    let xw_bool = if plan.xwayland_zero_scaling { "true" } else { "false" };
    if hyprctl_command(&format!(
        "eval hl.config({{ xwayland = {{ force_zero_scaling = {xw_bool} }} }})"
    ))
    .is_err()
    {
        let _ = hyprctl_command(&format!("keyword xwayland:force_zero_scaling {xw_bool}"));
    }

    let _ = hyprctl_command(&format!(r#"eval hl.env("GDK_SCALE", "{}")"#, gdk));
    let _ = hyprctl_command(&format!(r#"eval hl.env("XCURSOR_SIZE", "{}")"#, cursor_px));
    let _ = hyprctl_command(&format!(
        r#"eval hl.env("HYPRCURSOR_SIZE", "{}")"#,
        cursor_px
    ));

    // Phase 6: Synchronize per-monitor wallpapers in pure Rust (only when session is unlocked)
    if sync_wallpapers && !is_session_locked() {
        refresh_ui_daemons();
    }

    // Phase 7: Persist drop-in Lua config for Hyprland cold-boot durability
    if persist_lua && !is_session_locked() {
        if let Ok(snap) = capture_snapshot(false) {
            let _ = crate::display::persistence::persist_hyprland_layout(plan, &snap);
        }
    }

    Ok(())
}

/// Synchronizes active desktop wallpaper surfaces (`skwd-paper-v2`) after a monitor layout change.
/// Pure Rust in-process call — zero `pkill waybar/hyprpaper/swww-daemon` shell leftovers.
pub fn refresh_ui_daemons() {
    if is_session_locked() {
        return;
    }
    if let Err(e) = crate::wallpaper::restore_desktop() {
        eprintln!("[NexaDisplay] Wallpaper post-layout sync notice: {e}");
    }
}

/// Manages `systemd-logind` `handle-lid-switch` inhibition natively via `zbus` `OwnedFd`.
/// Zero external `systemd-inhibit` or `sleep infinity` child processes.
pub fn set_lid_inhibit_active(hold: bool) {
    let Ok(mut guard) = LID_INHIBIT_GUARD.lock() else {
        return;
    };

    if hold {
        if guard.is_some() {
            return;
        }
        let acquired: Result<(zbus::Connection, zbus::zvariant::OwnedFd), zbus::Error> =
            async_io::block_on(async {
                let conn = zbus::Connection::system().await?;
                let proxy = zbus::Proxy::new(
                    &conn,
                    "org.freedesktop.login1",
                    "/org/freedesktop/login1",
                    "org.freedesktop.login1.Manager",
                )
                .await?;
                let fd: zbus::zvariant::OwnedFd = proxy
                    .call(
                        "Inhibit",
                        &(
                            "handle-lid-switch",
                            "NexaDisplay",
                            "External display active in Clamshell mode",
                            "block",
                        ),
                    )
                    .await?;
                Ok((conn, fd))
            });

        match acquired {
            Ok(pair) => {
                *guard = Some(pair);
            }
            Err(e) => {
                eprintln!("[NexaDisplay] Native D-Bus lid inhibitor notice: {e}");
            }
        }
    } else {
        // Dropping the OwnedFd immediately closes the file descriptor and releases the logind lock.
        let _ = guard.take();
    }
}

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

/// Returns `true` if `connector_name` (already stripped of the `cardN-` prefix)
/// is a DRM sub-component rather than a top-level connector.
///
/// Top-level connectors:
///   eDP-N, LVDS-N, DSI-N, VGA-N, DP-N, HDMI-A-N, HDMI-B-N, DVI-I-N, DVI-D-N, DVI-A-N
///
/// Sub-components always have an additional segment after the numeric index:
///   eDP-1-edp, DP-1-dp, HDMI-A-1-1, etc.
fn is_drm_subcomponent(name: &str) -> bool {
    // Multi-segment connector types that are NOT sub-components:
    // HDMI-A-N, HDMI-B-N, DVI-I-N, DVI-D-N, DVI-A-N
    // These have exactly 2 dashes. A sub-component would have 3+.
    let dash_count = name.chars().filter(|&c| c == '-').count();

    if name.starts_with("HDMI-A-")
        || name.starts_with("HDMI-B-")
        || name.starts_with("DVI-I-")
        || name.starts_with("DVI-D-")
        || name.starts_with("DVI-A-")
    {
        // Valid top-level multi-dash connectors have exactly 2 dashes.
        // A sub-component of these would have 3+ dashes.
        return dash_count > 2;
    }

    // All other connectors (eDP-N, DP-N, VGA-N, etc.) are top-level with exactly 1 dash.
    // Any extra dash means it's a sub-component.
    dash_count > 1
}

/// FNV-1a 64-bit hash — stable across all Rust compiler versions.
///
/// Unlike `std::collections::hash_map::DefaultHasher`, FNV-1a produces the same
/// output regardless of which Rust version compiled the binary.
fn fnv1a_64(bytes: &[u8]) -> u64 {
    const FNV_OFFSET: u64 = 14695981039346656037;
    const FNV_PRIME: u64 = 1099511628211;

    let mut hash = FNV_OFFSET;
    for &byte in bytes {
        hash ^= byte as u64;
        hash = hash.wrapping_mul(FNV_PRIME);
    }
    hash
}
