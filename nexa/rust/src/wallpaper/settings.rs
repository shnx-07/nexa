use serde::{Deserialize, Serialize};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WallpaperSettings {
    #[serde(default = "default_fill_mode")]
    pub fill_mode: String, // "fill", "fit", "stretch", "center", "tile", "span"
    #[serde(default = "default_transition_effect")]
    pub transition_effect: String, // "random", "none", or specific skwd-paper effect
    #[serde(default = "default_transition_duration_ms")]
    pub transition_duration_ms: u32,
    #[serde(default = "default_monitor_target")]
    pub monitor_target: String, // "*" or monitor name e.g. "eDP-1"
    #[serde(default = "default_video_mute")]
    pub video_mute: bool,
    #[serde(default = "default_video_volume")]
    pub video_volume: u32, // 0..=100
    #[serde(default)]
    pub idle_pause_seconds: u32, // 0 = disabled, or 30, 60, 120, 300
    #[serde(default = "default_auto_theme")]
    pub auto_theme: bool,
    /// Multi-monitor Matugen theme policy:
    /// - `"primary"` (default): only wallpaper changes on Primary / All Screens regenerate system colors
    /// - `"last_changed"`: every wallpaper change regenerates system colors
    /// - `"off"`: disable automatic Matugen extraction
    #[serde(default = "default_matugen_policy")]
    pub matugen_monitor_policy: String,
    #[serde(default = "default_recursive_scan")]
    pub recursive_scan: bool,
    #[serde(default = "default_sort")]
    pub default_sort: String, // "Newest", "Oldest", "Name", "Size"
    #[serde(default = "default_close_on_apply")]
    pub close_on_apply: bool,
    #[serde(default = "default_jump_to_active")]
    pub jump_to_active_on_open: bool,
}

fn default_fill_mode() -> String {
    "fill".to_string()
}
fn default_transition_effect() -> String {
    "random".to_string()
}
fn default_transition_duration_ms() -> u32 {
    950
}
fn default_monitor_target() -> String {
    "*".to_string()
}
fn default_video_mute() -> bool {
    true
}
fn default_video_volume() -> u32 {
    50
}
fn default_auto_theme() -> bool {
    true
}
fn default_matugen_policy() -> String {
    "primary".to_string()
}
fn default_recursive_scan() -> bool {
    true
}
fn default_sort() -> String {
    "Newest".to_string()
}
fn default_close_on_apply() -> bool {
    true
}
fn default_jump_to_active() -> bool {
    true
}

impl Default for WallpaperSettings {
    fn default() -> Self {
        Self {
            fill_mode: default_fill_mode(),
            transition_effect: default_transition_effect(),
            transition_duration_ms: default_transition_duration_ms(),
            monitor_target: default_monitor_target(),
            video_mute: default_video_mute(),
            video_volume: default_video_volume(),
            idle_pause_seconds: 0,
            auto_theme: default_auto_theme(),
            matugen_monitor_policy: default_matugen_policy(),
            recursive_scan: default_recursive_scan(),
            default_sort: default_sort(),
            close_on_apply: default_close_on_apply(),
            jump_to_active_on_open: default_jump_to_active(),
        }
    }
}

pub fn settings_path() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| String::from("."));
    PathBuf::from(home)
        .join(".config")
        .join("nexa")
        .join("config")
        .join("wallpaper_settings.json")
}

pub fn load_settings() -> WallpaperSettings {
    let path = settings_path();
    if let Ok(raw) = fs::read_to_string(&path) {
        if let Ok(cfg) = serde_json::from_str::<WallpaperSettings>(&raw) {
            return cfg;
        }
    }
    WallpaperSettings::default()
}

pub fn save_settings(cfg: &WallpaperSettings) -> Result<(), String> {
    let path = settings_path();
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let json = serde_json::to_string_pretty(cfg)
        .map_err(|e| format!("Failed to serialize wallpaper settings: {e}"))?;
    crate::core::fs_utils::atomic_write(&path, json)
}

/// Lists connected monitor names via native Hyprland IPC snapshot (zero shell/hyprctl spawn).
pub fn list_monitors() -> Vec<String> {
    if let Ok(snap) = crate::display::backend::capture_snapshot_auto() {
        let names: Vec<String> = snap
            .monitors
            .into_iter()
            .filter(|m| m.connected_in_drm && !m.is_ghost)
            .map(|m| m.name)
            .collect();
        if !names.is_empty() {
            return names;
        }
    }

    let mut names = Vec::new();
    if let Ok(out) = Command::new("hyprctl").args(["monitors", "-j"]).output() {
        if let Ok(arr) = serde_json::from_slice::<Vec<serde_json::Value>>(&out.stdout) {
            for m in arr {
                if let Some(n) = m.get("name").and_then(|v| v.as_str()) {
                    if !n.is_empty() && !names.iter().any(|x| x == n) {
                        names.push(n.to_string());
                    }
                }
            }
        }
    }
    names
}

/// Lists immediate subfolders inside `~/Pictures/Wallpapers` for quick folder switching.
pub fn list_wallpaper_folders() -> Vec<(String, String)> {
    let base = super::list::wallpaper_dir();
    let mut out = Vec::new();
    out.push(("All Wallpapers".to_string(), base.display().to_string()));

    if let Ok(entries) = fs::read_dir(&base) {
        let mut subs = Vec::new();
        for entry in entries.flatten() {
            let p = entry.path();
            if p.is_dir() {
                let name = entry.file_name().to_string_lossy().to_string();
                if !name.starts_with('.') && name != "thumbs" && name != "proxies" {
                    subs.push((name, p.display().to_string()));
                }
            }
        }
        subs.sort_by(|a, b| a.0.to_lowercase().cmp(&b.0.to_lowercase()));
        out.extend(subs);
    }
    out
}

fn dir_size_bytes(dir: &Path) -> (usize, u64) {
    if !dir.exists() {
        return (0, 0);
    }
    let mut count = 0usize;
    let mut bytes = 0u64;
    for entry in walkdir::WalkDir::new(dir).max_depth(3).into_iter().flatten() {
        if entry.path().is_file() {
            count += 1;
            bytes += entry.metadata().map(|m| m.len()).unwrap_or(0);
        }
    }
    (count, bytes)
}

pub fn cache_stats_json() -> serde_json::Value {
    let home = env::var("HOME").unwrap_or_else(|_| String::from("."));
    let cache_root = PathBuf::from(&home).join(".cache/nexa/wallpapers");
    let (thumb_count, total_bytes) = dir_size_bytes(&cache_root);
    let formatted = super::list::format_size(total_bytes);

    serde_json::json!({
        "cached_files": thumb_count,
        "cache_bytes": total_bytes,
        "cache_formatted": formatted,
    })
}

pub fn clear_cache() -> Result<(), String> {
    let home = env::var("HOME").unwrap_or_else(|_| String::from("."));
    let cache_root = PathBuf::from(&home).join(".cache/nexa/wallpapers");
    if cache_root.exists() {
        let _ = fs::remove_dir_all(&cache_root);
    }
    let _ = fs::create_dir_all(super::list::thumb_cache_dir());
    let _ = fs::create_dir_all(super::list::proxy_cache_dir());
    super::list::clear_index_cache();
    Ok(())
}

/// Applies live audio mute & volume changes to running video wallpapers via `skwd-paper-v2 audio`.
pub fn apply_live_audio(mute: bool, volume: u32) {
    let vol_norm = volume.min(100).to_string();
    let _ = Command::new("skwd-paper-v2")
        .args([
            "audio",
            "*",
            "--mute",
            if mute { "true" } else { "false" },
            "--volume",
            &vol_norm,
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

pub fn control_playback(action: &str) {
    let sub = if action.eq_ignore_ascii_case("pause") {
        "pause"
    } else {
        "resume"
    };
    let _ = Command::new("skwd-paper-v2")
        .arg(sub)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

pub fn get_enriched_settings_json() -> String {
    let cfg = load_settings();
    let monitors = list_monitors();
    let folders: Vec<serde_json::Value> = list_wallpaper_folders()
        .into_iter()
        .map(|(label, path)| serde_json::json!({ "label": label, "path": path }))
        .collect();
    let cache = cache_stats_json();

    let mut val = serde_json::to_value(&cfg).unwrap_or_else(|_| serde_json::json!({}));
    if let Some(obj) = val.as_object_mut() {
        obj.insert("monitors".into(), serde_json::json!(monitors));
        obj.insert("folders".into(), serde_json::json!(folders));
        obj.insert("cache".into(), cache);
        obj.insert("effects".into(), serde_json::json!(super::transition::EFFECTS));
    }
    serde_json::to_string_pretty(&val).unwrap_or_else(|_| "{}".to_string())
}

pub fn handle_settings_cli(args: &[String]) {
    let sub = args.first().map(String::as_str).unwrap_or("get");
    match sub {
        "get" | "status" => {
            println!("{}", get_enriched_settings_json());
        }
        "set" => {
            let Some(raw) = args.get(1) else {
                eprintln!("Usage: nexad wallpaper settings set '<json>'");
                return;
            };
            let prev = load_settings();
            match serde_json::from_str::<WallpaperSettings>(raw) {
                Ok(mut next) => {
                    next.video_volume = next.video_volume.min(100);
                    next.transition_duration_ms = next.transition_duration_ms.min(10_000);
                    if let Err(e) = save_settings(&next) {
                        eprintln!("Failed to save wallpaper settings: {e}");
                        return;
                    }
                    // Apply live audio immediately if mute/volume changed
                    if next.video_mute != prev.video_mute || next.video_volume != prev.video_volume {
                        apply_live_audio(next.video_mute, next.video_volume);
                    }
                    // Re-apply current desktop wallpaper if fill_mode, monitor_target, or idle_pause_seconds changed
                    if next.fill_mode != prev.fill_mode
                        || next.monitor_target != prev.monitor_target
                        || next.idle_pause_seconds != prev.idle_pause_seconds
                    {
                        let (cur_wp, _) = super::apply::get_current_desktop();
                        if !cur_wp.is_empty() {
                            let _ = super::apply::apply_desktop(
                                &cur_wp,
                                Some(&next.monitor_target),
                                true,
                                true,
                            );
                        }
                    }
                    println!("{}", get_enriched_settings_json());
                }
                Err(e) => eprintln!("Invalid wallpaper settings JSON: {e}"),
            }
        }
        "playback" => {
            let act = args.get(1).map(String::as_str).unwrap_or("resume");
            control_playback(act);
            println!("{{\"success\":true,\"action\":\"{act}\"}}");
        }
        "clear-cache" => {
            if let Err(e) = clear_cache() {
                eprintln!("Failed to clear wallpaper cache: {e}");
            } else {
                println!("{}", get_enriched_settings_json());
            }
        }
        "build-thumbs" => {
            super::list::spawn_background_thumb_builder(None);
            println!("{{\"success\":true,\"started\":true}}");
        }
        "test-transition" => {
            let (cur_wp, _) = super::apply::get_current_desktop();
            if !cur_wp.is_empty() {
                let settings = load_settings();
                let _ = super::apply::apply_desktop_force(
                    &cur_wp,
                    Some(&settings.monitor_target),
                    false,
                    true,
                );
            }
            println!("{{\"success\":true}}");
        }
        "set-matugen-policy" => {
            let policy = match args.get(1).map(|s| s.to_ascii_lowercase()) {
                Some(ref p) if matches!(p.as_str(), "primary" | "last_changed" | "off") => {
                    p.clone()
                }
                _ => {
                    eprintln!("Usage: nexad wallpaper settings set-matugen-policy <primary|last_changed|off>");
                    return;
                }
            };
            let mut cfg = load_settings();
            cfg.matugen_monitor_policy = policy.clone();
            if policy == "off" {
                cfg.auto_theme = false;
            } else {
                cfg.auto_theme = true;
            }
            if let Err(e) = save_settings(&cfg) {
                eprintln!("Failed to save matugen policy: {e}");
            } else {
                println!("{{\"success\":true,\"matugen_monitor_policy\":\"{policy}\"}}");
            }
        }
        other => {
            eprintln!("Unknown wallpaper settings subcommand: {other}");
        }
    }
}
