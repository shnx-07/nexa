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

/// Inspects `skwd-paper-v2 status` to see if an active wildcard (`"*"`) assignment
/// is blocking per-monitor `apply` calls. Returns `Some((path, kind))` if found.
fn active_wildcard_source() -> Option<(String, String)> {
    let out = Command::new("skwd-paper-v2").arg("status").output().ok()?;
    if !out.status.success() {
        return None;
    }
    let val: serde_json::Value = serde_json::from_slice(&out.stdout).ok()?;
    let assignments = val.get("result")?.get("assignments")?.as_array()?;
    for a in assignments {
        let outputs = a.get("outputs")?.as_array()?;
        let is_wild = outputs.iter().any(|o| o.as_str() == Some("*"));
        if is_wild {
            let src = a.get("source")?;
            let path = src.get("path")?.as_str()?.to_string();
            let kind = src.get("kind").and_then(|k| k.as_str()).unwrap_or("static").to_string();
            return Some((path, kind));
        }
    }
    None
}

/// Orchestrates wallpaper transitions via `skwd-paper-v2` with per-output isolation,
/// wildcard-to-per-monitor auto-split, and rotated (`90°`/`270°`) monitor crash protection.
pub fn apply_with_handshake(
    target_path: &Path,
    target_kind: &str,
    monitor_target: &str,
    prev_kind: &str,
    prev_thumb: Option<&Path>,
    target_thumb: Option<&Path>,
    is_restore: bool,
) -> Result<(), String> {
    apply_with_handshake_opts(
        target_path,
        target_kind,
        monitor_target,
        prev_kind,
        prev_thumb,
        target_thumb,
        is_restore,
        None,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn apply_with_handshake_opts(
    target_path: &Path,
    target_kind: &str,
    monitor_target: &str,
    _prev_kind: &str,
    _prev_thumb: Option<&Path>,
    target_thumb: Option<&Path>,
    is_restore: bool,
    replace_all_override: Option<bool>,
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
        for (idx, (out_name, is_rot)) in active_outputs.iter().enumerate() {
            apply_single_target(
                out_name,
                target_path,
                target_kind,
                target_thumb,
                is_restore || *is_rot,
                *is_rot,
                idx == 0,
                &cfg,
            )?;
        }
        return Ok(());
    }

    // CRITICAL SKWD-PAPER-V2 FIX:
    // `skwd-paper-v2` rejects per-monitor `apply` when an active wildcard (`*`) assignment exists
    // (`apply_rejected: an active wildcard assignment requires replace_all`).
    // Split the wildcard cleanly into explicit per-monitor assignments first so the other
    // monitor keeps its wallpaper untouched while `target` receives the new wallpaper!
    let mut replace_all = replace_all_override.unwrap_or(target == "*");
    if target != "*" && replace_all_override.is_none() {
        if let Some((wild_path, wild_kind)) = active_wildcard_source() {
            let others: Vec<&(String, bool)> = active_outputs
                .iter()
                .filter(|(name, _)| name != target)
                .collect();
            if others.is_empty() {
                replace_all = true;
            } else {
                let wild_skwd_kind = match wild_kind.as_str() {
                    "video" => "video",
                    "we" => "we",
                    _ => "image",
                };
                for (idx, (other_name, other_rot)) in others.iter().enumerate() {
                    let _ = apply_single_target(
                        other_name,
                        Path::new(&wild_path),
                        wild_skwd_kind,
                        None,
                        true,
                        *other_rot,
                        idx == 0,
                        &cfg,
                    );
                }
                replace_all = false;
            }
        }
    }

    apply_single_target(
        target,
        target_path,
        target_kind,
        target_thumb,
        is_restore || target_has_rotated,
        target_has_rotated,
        replace_all,
        &cfg,
    )
}

fn run_skwd_with_busy_retry(args: &[String]) -> Result<bool, String> {
    for attempt in 0..8 {
        let out = Command::new("skwd-paper-v2")
            .args(args)
            .output()
            .map_err(|e| format!("Failed to run skwd-paper-v2: {e}"))?;

        if out.status.success() {
            return Ok(true);
        }

        let stdout = String::from_utf8_lossy(&out.stdout);
        let stderr = String::from_utf8_lossy(&out.stderr);
        let is_busy = stdout.contains("Paper apply is in progress")
            || stderr.contains("Paper apply is in progress")
            || stdout.contains("\"code\": \"busy\"")
            || stdout.contains("\"code\":\"busy\"");

        if is_busy && attempt < 7 {
            std::thread::sleep(std::time::Duration::from_millis(250));
            continue;
        }
        return Ok(false);
    }
    Ok(false)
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

    let mut args = vec![
        "apply".to_string(),
        target.to_string(),
        target_path.to_string_lossy().to_string(),
    ];

    match target_kind {
        "image" => args.extend(["--kind".to_string(), "static".to_string()]),
        "gif" | "video" => args.extend(["--kind".to_string(), "video".to_string()]),
        "we" => args.extend(["--kind".to_string(), "we".to_string()]),
        _ => {}
    }

    // CRITICAL MULTIMONITOR FIX:
    // Only pass `--replace-all` when targeting `*` (all screens) or splitting an active wildcard!
    if replace_all {
        args.push("--replace-all".to_string());
    }

    let no_transition = skip_shader_transition
        || cfg.transition_duration_ms == 0
        || cfg.transition_effect.eq_ignore_ascii_case("none");

    if !no_transition {
        let engine = TransitionEngine::new();
        let chosen_effect = if cfg.transition_effect.eq_ignore_ascii_case("random")
            || cfg.transition_effect.is_empty()
        {
            engine.random_effect().name
        } else {
            engine.build_effect(&cfg.transition_effect, 0).name
        };
        let dur_str = cfg.transition_duration_ms.clamp(50, 10_000).to_string();
        args.extend([
            "--effect".to_string(),
            chosen_effect.to_string(),
            "--duration-ms".to_string(),
            dur_str,
        ]);
    }

    args.extend([
        "--fill-mode".to_string(),
        fill_mode.to_string(),
        "--mute".to_string(),
        mute_str.to_string(),
        "--volume".to_string(),
        vol_norm,
        "--idle-seconds".to_string(),
        idle_str,
    ]);

    if !run_skwd_with_busy_retry(&args)? {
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

        let mut fb_args = vec![
            "apply".to_string(),
            target.to_string(),
            fb_path.to_string_lossy().to_string(),
            "--kind".to_string(),
            fb_kind.to_string(),
            "--fill-mode".to_string(),
            fill_mode.to_string(),
            "--mute".to_string(),
            mute_str.to_string(),
        ];
        if replace_all {
            fb_args.push("--replace-all".to_string());
        }
        let _ = run_skwd_with_busy_retry(&fb_args);
    }

    Ok(())
}
