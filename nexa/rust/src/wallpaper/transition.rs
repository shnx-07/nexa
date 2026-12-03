use std::{
    path::Path,
    process::Command,
    time::{SystemTime, UNIX_EPOCH},
};

/// All 40 GPU transitions supported by skwd-paper.
pub const EFFECTS: &[&str] = &[
    "fade",
    "pixelate",
    "iris",
    "glitch",
    "voronoi-shatter",
    "heat-melt",
    "plasma-flow",
    "ink-splash",
    "smoke",
    "chromatic-bloom",
    "inkwell-drop",
    "pixelfade-wave",
    "soft-warp-fade",
    "zoom-blur-pull",
    "mosaic-tumble",
    "crosswarp",
    "morph",
    "circle-crop",
    "colour-distance",
    "crossfade",
    "directional",
    "directional-scaled",
    "glitch-displace",
    "polka-dots-curtain",
    "puzzle-right",
    "crosshatch",
    "directional-wipe",
    "fadecolor",
    "parametric-glitch",
    "perlin",
    "randomsquares",
    "sand-bloom",
    "sand-maelstrom",
    "sand-murmuration",
    "sand-donut",
    "sand-globe",
    "sand-helix",
    "sand-galaxy",
    "sand-mobius",
    "sand-tornado",
];

/// Represents transition CLI configuration for skwd-paper.
#[derive(Debug, Clone)]
pub struct TransitionEffect {
    pub name: &'static str,
    pub args: Vec<String>,
}

pub struct TransitionEngine;

impl Default for TransitionEngine {
    fn default() -> Self {
        Self::new()
    }
}

impl TransitionEngine {
    pub fn new() -> Self {
        Self
    }

    /// Selects a randomized transition effect from the 40 GPU shaders.
    pub fn random_effect(&self) -> TransitionEffect {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.subsec_nanos() as usize)
            .unwrap_or(0);

        let selected = EFFECTS[nanos % EFFECTS.len()];
        self.build_effect(selected, nanos)
    }

    /// Builds command arguments for a specific transition effect.
    pub fn build_effect(&self, name: &str, _seed: usize) -> TransitionEffect {
        let valid_effect = EFFECTS
            .iter()
            .copied()
            .find(|&e| e == name)
            .unwrap_or("fade");

        TransitionEffect {
            name: valid_effect,
            args: vec![
                "--effect".into(),
                valid_effect.to_string(),
                "--duration-ms".into(),
                "950".into(),
            ],
        }
    }
}

/// Returns `(any_rotated_90_270, active_output_names)` for the requested target.
fn inspect_rotation_state(target: &str) -> (bool, Vec<(String, bool)>) {
    let Ok(snap) = crate::display::backend::capture_snapshot_auto() else {
        return (false, Vec::new());
    };

    let active_mons: Vec<(String, bool)> = snap
        .monitors
        .iter()
        .filter(|m| m.enabled_in_compositor && m.connected_in_drm && !m.is_ghost)
        .map(|m| (m.name.clone(), m.transform.is_rotated_90_or_270()))
        .collect();

    if target == "*" {
        let any_rot = active_mons.iter().any(|(_, r)| *r);
        (any_rot, active_mons)
    } else {
        let is_rot = active_mons
            .iter()
            .find(|(n, _)| n == target)
            .map(|(_, r)| *r)
            .unwrap_or(false);
        (is_rot, active_mons)
    }
}

/// Orchestrates wallpaper transitions via `skwd-paper-v2` with per-output isolation
/// and rotated (`90°`/`270°`) monitor crash protection.
pub fn apply_with_handshake(
    target_path: &Path,
    target_kind: &str,
    monitor_target: &str,
    _prev_kind: &str,
    _prev_thumb: Option<&Path>,
    target_thumb: Option<&Path>,
    is_restore: bool,
) -> Result<(), String> {
    let _ = Command::new("pkill").arg("-x").arg("mpvpaper").status();
    let _ = Command::new("pkill").arg("-x").arg("awww-daemon").status();

    let cfg = super::settings::load_settings();
    let effective_monitor = if monitor_target.is_empty() {
        cfg.monitor_target.as_str()
    } else {
        monitor_target
    };
    let target = if effective_monitor.eq_ignore_ascii_case("ALL") || effective_monitor == "*" {
        "*"
    } else {
        effective_monitor
    };

    let (target_has_rotated, active_outputs) = inspect_rotation_state(target);

    // If applying to ALL ("*") when a mix of landscape and rotated (90°/270°) monitors is active,
    // dispatch per-output so landscape monitors enjoy GPU shader transitions while rotated
    // portrait monitors use the safe `wl_shm` static/direct path without Vulkan extent crashes!
    if target == "*" && target_has_rotated && active_outputs.len() > 1 {
        for (out_name, is_rot) in &active_outputs {
            apply_single_target(
                out_name,
                target_path,
                target_kind,
                target_thumb,
                is_restore || *is_rot,
                *is_rot,
                false,
                &cfg,
            )?;
        }
        return Ok(());
    }

    apply_single_target(
        target,
        target_path,
        target_kind,
        target_thumb,
        is_restore || target_has_rotated,
        target_has_rotated,
        target == "*",
        &cfg,
    )
}

#[allow(clippy::too_many_arguments)]
fn apply_single_target(
    target: &str,
    target_path: &Path,
    target_kind: &str,
    target_thumb: Option<&Path>,
    skip_shader_transition: bool,
    is_rotated_portrait: bool,
    replace_all: bool,
    cfg: &super::settings::WallpaperSettings,
) -> Result<(), String> {
    let fill_mode = match cfg.fill_mode.as_str() {
        "fill" | "fit" | "stretch" | "center" | "tile" | "span" => cfg.fill_mode.as_str(),
        _ => "fill",
    };
    let mute_str = if cfg.video_mute { "true" } else { "false" };
    let vol_norm = cfg.video_volume.min(100).to_string();
    let idle_str = cfg.idle_pause_seconds.to_string();

    let mut cmd = Command::new("skwd-paper-v2");
    cmd.arg("apply");
    cmd.arg(target);
    cmd.arg(target_path);

    match target_kind {
        "image" => {
            cmd.args(["--kind", "static"]);
        }
        "gif" | "video" => {
            cmd.args(["--kind", "video"]);
        }
        "we" => {
            cmd.args(["--kind", "we"]);
        }
        _ => {}
    }

    // CRITICAL MULTIMONITOR FIX:
    // Only pass `--replace-all` when targeting `*` (all screens)!
    // Passing `--replace-all` on a single output (e.g. `HDMI-A-1`) stops all other monitors' wallpapers!
    if replace_all {
        cmd.arg("--replace-all");
    }

    let no_transition = skip_shader_transition
        || cfg.transition_duration_ms == 0
        || cfg.transition_effect.eq_ignore_ascii_case("none");

    if no_transition {
        cmd.args([
            "--fill-mode",
            fill_mode,
            "--mute",
            mute_str,
            "--volume",
            &vol_norm,
            "--idle-seconds",
            &idle_str,
        ]);
    } else {
        let engine = TransitionEngine::new();
        let chosen_effect = if cfg.transition_effect.eq_ignore_ascii_case("random")
            || cfg.transition_effect.is_empty()
        {
            engine.random_effect().name
        } else {
            engine.build_effect(&cfg.transition_effect, 0).name
        };
        let dur_str = cfg.transition_duration_ms.clamp(50, 10_000).to_string();

        cmd.args([
            "--effect",
            chosen_effect,
            "--duration-ms",
            &dur_str,
            "--fill-mode",
            fill_mode,
            "--mute",
            mute_str,
            "--volume",
            &vol_norm,
            "--idle-seconds",
            &idle_str,
        ]);
    }

    let status = cmd
        .status()
        .map_err(|e| format!("Failed to run skwd-paper-v2: {e}"))?;

    if !status.success() {
        // Safe fallback: if a video/shader wallpaper failed on a rotated 90°/270° monitor,
        // fall back to rendering its static frame via `skwd-wall-still` (`wl_shm`) so it never crashes!
        let (fb_path, fb_kind) = if is_rotated_portrait && target_kind != "image" {
            if let Some(thumb) = target_thumb.filter(|p| p.exists()) {
                (thumb, "static")
            } else {
                (target_path, "static")
            }
        } else {
            (
                target_path,
                match target_kind {
                    "gif" | "video" => "video",
                    "we" => "we",
                    _ => "static",
                },
            )
        };

        let mut fallback = Command::new("skwd-paper-v2");
        fallback
            .arg("apply")
            .arg(target)
            .arg(fb_path)
            .args(["--kind", fb_kind, "--fill-mode", fill_mode, "--mute", mute_str]);
        let _ = fallback.status();
    }

    Ok(())
}
