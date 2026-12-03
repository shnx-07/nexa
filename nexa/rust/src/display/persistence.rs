//! Compositor Drop-in Persistence & Lua Generator (`persistence.rs`)
//!
//! Writes atomic, durable drop-in monitor configurations directly to Hyprland's
//! configuration directory (`~/.config/hypr/monitors_generated.lua` or `monitors.lua`).
//!
//! Features:
//! - Exact Lua `hl.monitor()` syntax for Hyprland's native engine.
//! - Broadcasts `hl.env("GDK_SCALE", ...)` for GTK/XWayland scaling.
//! - Emits catch-all fallback: `hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1, supports_hdr = -1 })`.
//! - Uses `replace_if_changed` atomic writes to prevent infinite Hyprland reload loops.
//! - Honors `monitors_user.lua` so user overrides always win.

use crate::display::dpi::calculate_gdk_scale;
use crate::display::model::{HardwareSnapshot, LayoutPlan};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

/// Replaces target file ONLY if content has changed.
/// Returns true if the file was updated, false if identical.
pub fn replace_if_changed(target_path: &Path, content: &str) -> std::io::Result<bool> {
    if let Ok(existing) = fs::read_to_string(target_path) {
        if existing == content {
            return Ok(false);
        }
    }

    if let Some(parent) = target_path.parent() {
        fs::create_dir_all(parent)?;
    }

    let temp_path = target_path.with_extension(format!("tmp_{}", std::process::id()));
    {
        let mut file = fs::File::create(&temp_path)?;
        file.write_all(content.as_bytes())?;
        file.sync_all()?;
    }

    fs::rename(&temp_path, target_path)?;
    Ok(true)
}

/// Resolves standard path for the generated Hyprland monitors Lua file.
/// Prioritizes `~/.config/hypr/config/monitors_generated.lua` to match `config/monitors.lua`.
pub fn resolve_monitors_lua_path() -> PathBuf {
    if let Ok(p) = std::env::var("NEXA_HYPR_MONITORS_LUA") {
        if !p.trim().is_empty() {
            return PathBuf::from(p);
        }
    }

    if let Ok(home) = std::env::var("HOME") {
        let std_hypr = PathBuf::from(&home).join(".config/hypr/config/monitors_generated.lua");
        if std_hypr.parent().map(|p| p.exists()).unwrap_or(false) {
            return std_hypr;
        }
        let nexa_hypr =
            PathBuf::from(&home).join(".config/nexa/hypr/config/monitors_generated.lua");
        if nexa_hypr.parent().map(|p| p.exists()).unwrap_or(false) {
            return nexa_hypr;
        }
        return PathBuf::from(&home).join(".config/hypr/monitors_generated.lua");
    }

    PathBuf::from("/tmp/monitors_generated.lua")
}

/// Generates Lua code for Hyprland from a live layout plan or hardware snapshot.
pub fn generate_hyprland_lua(plan: &LayoutPlan, _snapshot: &HardwareSnapshot) -> String {
    let mut lua = String::new();

    lua.push_str("-- ============================================================\n");
    lua.push_str("-- Managed by Nexa Display Subsystem. DO NOT EDIT DIRECTLY.\n");
    lua.push_str("-- User overrides belong in ~/.config/hypr/config/monitors_user.lua\n");
    lua.push_str("-- ============================================================\n\n");

    let mut active_scales = Vec::new();

    // 1. Configured & Enabled Outputs
    for cfg in &plan.enable_configs {
        active_scales.push(cfg.scale);

        let mode_str = if cfg.mode_spec.is_empty() {
            "highrr".to_string()
        } else {
            cfg.mode_spec.clone()
        };

        let mut fields = vec![
            format!("    output = \"{}\"", cfg.name),
            format!("    mode = \"{}\"", mode_str),
            format!("    position = \"{}\"", cfg.position.to_hyprland_pos()),
            format!("    scale = {}", cfg.scale),
            format!("    transform = {}", cfg.transform as u8),
            format!("    vrr = {}", cfg.vrr.min(2)),
        ];

        if cfg.bitdepth == 10 {
            fields.push("    bitdepth = 10".to_string());
        }

        if let Some(ref src) = cfg.mirror_source {
            if !src.is_empty() {
                fields.push(format!("    mirror = \"{}\"", src));
            }
        }

        lua.push_str("hl.monitor({\n");
        lua.push_str(&fields.join(",\n"));
        lua.push_str("\n})\n\n");
    }

    // 2. Disabled Outputs
    for cfg in &plan.disable_configs {
        lua.push_str(&format!(
            "hl.monitor({{\n    output = \"{}\",\n    disabled = true\n}})\n\n",
            cfg.name
        ));
    }

    // 3. Gaming XWayland Native Pixel Accuracy + Toolkit & Cursor Scaling
    lua.push_str("-- Gaming XWayland zero-scaling & toolkit/cursor synchronization\n");
    lua.push_str(&format!(
        "hl.config({{\n    xwayland = {{\n        force_zero_scaling = {}\n    }}\n}})\n",
        if plan.xwayland_zero_scaling { "true" } else { "false" }
    ));

    let gdk = calculate_gdk_scale(&active_scales);
    let max_scale = active_scales
        .iter()
        .copied()
        .fold(1.0_f32, f32::max);
    let cursor_px = ((24.0 * max_scale).round() as u32).clamp(24, 72);
    lua.push_str(&format!("hl.env(\"GDK_SCALE\", \"{}\")\n", gdk));
    lua.push_str(&format!("hl.env(\"XCURSOR_SIZE\", \"{}\")\n", cursor_px));
    lua.push_str(&format!("hl.env(\"HYPRCURSOR_SIZE\", \"{}\")\n\n", cursor_px));

    // 4. Hotplug Catch-All Fallback
    lua.push_str("-- Safe hotplug catch-all: unconfigured displays come up at preferred mode\n");
    lua.push_str("hl.monitor({\n    output = \"\",\n    mode = \"preferred\",\n    position = \"auto\",\n    scale = 1,\n    supports_hdr = -1\n})\n");

    lua
}

/// Persists the active layout plan to Hyprland's drop-in Lua configuration.
pub fn persist_hyprland_layout(
    plan: &LayoutPlan,
    snapshot: &HardwareSnapshot,
) -> Result<bool, std::io::Error> {
    let path = resolve_monitors_lua_path();
    let content = generate_hyprland_lua(plan, snapshot);
    replace_if_changed(&path, &content)
}
