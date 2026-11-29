use super::hypr_command;
use serde::{Deserialize, Serialize};
use std::env;
use std::fs;
use std::path::PathBuf;

fn default_true() -> bool {
    true
}

fn default_scale() -> f64 {
    1.0
}

fn default_preset() -> String {
    "fluid".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Curve {
    pub name: String,
    pub x0: f64,
    pub y0: f64,
    pub x1: f64,
    pub y1: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Leaf {
    pub leaf: String,
    pub enabled: bool,
    pub speed: f64,
    pub bezier: String,
    #[serde(default)]
    pub style: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MotionConfig {
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(rename = "motionScale", default = "default_scale")]
    pub motion_scale: f64,
    #[serde(rename = "reduceMotion", default)]
    pub reduce_motion: bool,
    #[serde(rename = "slowMotion", default)]
    pub slow_motion: bool,
    #[serde(default = "default_preset")]
    pub preset: String,
    #[serde(rename = "hyprAnimationProfile", default = "default_preset")]
    pub hypr_animation_profile: String,
    #[serde(default)]
    pub curves: Vec<Curve>,
    #[serde(default)]
    pub leaves: Vec<Leaf>,
}

impl Default for MotionConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            motion_scale: 1.0,
            reduce_motion: false,
            slow_motion: false,
            preset: "fluid".to_string(),
            hypr_animation_profile: "fluid".to_string(),
            curves: Vec::new(),
            leaves: Vec::new(),
        }
    }
}

pub fn motion_config_path() -> PathBuf {
    if let Ok(home) = env::var("HOME") {
        PathBuf::from(home)
            .join(".config")
            .join("nexa")
            .join("config")
            .join("motion.json")
    } else {
        PathBuf::from("/tmp/motion.json")
    }
}

pub fn hypr_generated_animations_path() -> PathBuf {
    if let Ok(home) = env::var("HOME") {
        PathBuf::from(home)
            .join(".config")
            .join("hypr")
            .join("config")
            .join("animations_generated.lua")
    } else {
        PathBuf::from("/tmp/animations_generated.lua")
    }
}

pub struct ProfileInfo {
    pub id: &'static str,
    pub name: &'static str,
    pub description: &'static str,
}

pub const ALL_PROFILES: &[ProfileInfo] = &[
    ProfileInfo {
        id: "fluid",
        name: "Apple Fluid",
        description: "Natural organic harmonic damping with smooth workspace slide and subtle window pop-in",
    },
    ProfileInfo {
        id: "snappy",
        name: "Crisp Snappy",
        description: "Ultra-fast 180ms transitions designed for maximum responsiveness",
    },
    ProfileInfo {
        id: "bouncy",
        name: "Elastic Bouncy",
        description: "Playful spring physics with elastic recoil overshoot on workspaces and windows",
    },
    ProfileInfo {
        id: "slidefade",
        name: "Modern Slide & Fade",
        description: "Combined translation and opacity crossfade for windows and workspaces",
    },
    ProfileInfo {
        id: "cinematic",
        name: "Cinematic Gentle",
        description: "Velvety smooth, slow deceleration curves for an ultra-luxurious feel",
    },
    ProfileInfo {
        id: "arcade",
        name: "Arcade Pop",
        description: "Punchy, deep scale pop-in transitions with spring rebound",
    },
    ProfileInfo {
        id: "air",
        name: "Air Float",
        description: "Feather-light ethereal float with soft slidefade dynamics",
    },
    ProfileInfo {
        id: "mechanical",
        name: "Mechanical",
        description: "Rigid industrial linear curves with rapid mechanical response",
    },
    ProfileInfo {
        id: "minimal",
        name: "Minimal Fade",
        description: "Zero motion translation; pure opacity cross-fade for minimal distraction",
    },
    ProfileInfo {
        id: "slowmo",
        name: "Slow-Mo (5x)",
        description: "5x slowed-down inspection mode to visually audit curve easing on real windows",
    },
    ProfileInfo {
        id: "off",
        name: "Disabled / Gaming",
        description: "Instantaneous 0ms cut; all animations disabled for minimum latency and maximum FPS",
    },
];

pub fn print_profiles() {
    println!("\nAvailable NEXA Hyprland Animation Profiles:\n");
    for p in ALL_PROFILES {
        println!("  • {:<14} {:<24} {}", p.id, format!("({})", p.name), p.description);
    }
    println!("\nUsage: nexad hypr animations profile <name>\n");
}

pub fn load_motion_config() -> MotionConfig {
    let p = motion_config_path();
    if let Ok(bytes) = fs::read(&p) {
        if let Ok(cfg) = serde_json::from_slice::<MotionConfig>(&bytes) {
            return cfg;
        }
    }
    MotionConfig::default()
}

pub fn save_motion_config(cfg: &MotionConfig) -> Result<(), String> {
    let p = motion_config_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let json = serde_json::to_string_pretty(cfg)
        .map_err(|e| format!("Failed to serialize motion config: {e}"))?;
    fs::write(&p, json).map_err(|e| format!("Failed to write motion config: {e}"))?;
    Ok(())
}

/// Returns the Lua snippet for a named animation profile.
fn profile_script(name: &str) -> Result<&'static str, String> {
    let script = match name {
        "fluid" | "apple" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_fluid", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 5.0, bezier = "nexa_fluid", style = "slide" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 5.0, bezier = "nexa_fluid", style = "slide" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 5.0, bezier = "nexa_fluid", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 4.2, bezier = "nexa_fluid", style = "popin 85%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 4.2, bezier = "nexa_fluid", style = "popin 85%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 3.5, bezier = "nexa_fluid", style = "popin 85%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 4.5, bezier = "nexa_fluid" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4.5, bezier = "nexa_fluid", style = "slidevert" })
            hl.animation({ leaf = "layers", enabled = true, speed = 4.0, bezier = "nexa_fluid", style = "popin 90%" })
            hl.animation({ leaf = "fade", enabled = true, speed = 3.5, bezier = "nexa_fluid" })
            hl.animation({ leaf = "border", enabled = true, speed = 4.0, bezier = "nexa_fluid" })
            "#
        }
        "bouncy" | "elastic" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_bouncy", { type = "bezier", points = { { 0.68, -0.6 }, { 0.32, 1.6 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 6.5, bezier = "nexa_bouncy", style = "slide" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 6.5, bezier = "nexa_bouncy", style = "slide" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 6.5, bezier = "nexa_bouncy", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 5.5, bezier = "nexa_bouncy", style = "popin 72%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 5.5, bezier = "nexa_bouncy", style = "popin 72%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 4.5, bezier = "nexa_bouncy", style = "popin 72%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 5.5, bezier = "nexa_bouncy" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 5.5, bezier = "nexa_bouncy", style = "slidevert" })
            hl.animation({ leaf = "layers", enabled = true, speed = 5.0, bezier = "nexa_bouncy", style = "popin 80%" })
            hl.animation({ leaf = "fade", enabled = true, speed = 4.0, bezier = "nexa_bouncy" })
            hl.animation({ leaf = "border", enabled = true, speed = 5.0, bezier = "nexa_bouncy" })
            "#
        }
        "snappy" | "fast" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_snappy", { type = "bezier", points = { { 0.2, 0.9 }, { 0.1, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 2.4, bezier = "nexa_snappy", style = "slide" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.4, bezier = "nexa_snappy", style = "slide" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.4, bezier = "nexa_snappy", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 2.2, bezier = "nexa_snappy", style = "popin 90%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.2, bezier = "nexa_snappy", style = "popin 90%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.8, bezier = "nexa_snappy", style = "popin 90%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.5, bezier = "nexa_snappy" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 2.4, bezier = "nexa_snappy", style = "slidevert" })
            hl.animation({ leaf = "layers", enabled = true, speed = 2.0, bezier = "nexa_snappy", style = "popin 95%" })
            hl.animation({ leaf = "fade", enabled = true, speed = 1.8, bezier = "nexa_snappy" })
            hl.animation({ leaf = "border", enabled = true, speed = 2.0, bezier = "nexa_snappy" })
            "#
        }
        "slidefade" | "fade-slide" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_slidefade", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 4.8, bezier = "nexa_slidefade", style = "slidefade 20%" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 4.8, bezier = "nexa_slidefade", style = "slidefade 20%" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 4.8, bezier = "nexa_slidefade", style = "slidefade 20%" })
            hl.animation({ leaf = "windows", enabled = true, speed = 3.2, bezier = "nexa_slidefade", style = "slide" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.2, bezier = "nexa_slidefade", style = "slide" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.4, bezier = "nexa_slidefade", style = "slide" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 4.5, bezier = "nexa_slidefade" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4.5, bezier = "nexa_slidefade", style = "slidefadevert 25%" })
            hl.animation({ leaf = "layers", enabled = true, speed = 3.5, bezier = "nexa_slidefade", style = "slide" })
            hl.animation({ leaf = "fade", enabled = true, speed = 3.0, bezier = "nexa_slidefade" })
            hl.animation({ leaf = "border", enabled = true, speed = 3.5, bezier = "nexa_slidefade" })
            "#
        }
        "cinematic" | "gentle" | "smooth" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_gentle", { type = "bezier", points = { { 0.25, 1.0 }, { 0.5, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 7.5, bezier = "nexa_gentle", style = "slide" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 7.5, bezier = "nexa_gentle", style = "slide" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 7.5, bezier = "nexa_gentle", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 6.2, bezier = "nexa_gentle", style = "popin 80%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 6.2, bezier = "nexa_gentle", style = "popin 80%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 5.0, bezier = "nexa_gentle", style = "popin 80%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 6.5, bezier = "nexa_gentle" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 6.5, bezier = "nexa_gentle", style = "slidevert" })
            hl.animation({ leaf = "layers", enabled = true, speed = 5.5, bezier = "nexa_gentle", style = "popin 85%" })
            hl.animation({ leaf = "fade", enabled = true, speed = 5.0, bezier = "nexa_gentle" })
            hl.animation({ leaf = "border", enabled = true, speed = 5.5, bezier = "nexa_gentle" })
            "#
        }
        "arcade" | "pop" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_pop", { type = "bezier", points = { { 0.34, 1.56 }, { 0.64, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 4.5, bezier = "nexa_pop", style = "slide" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 4.5, bezier = "nexa_pop", style = "slide" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 4.5, bezier = "nexa_pop", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 4.2, bezier = "nexa_pop", style = "popin 50%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 4.2, bezier = "nexa_pop", style = "popin 50%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 3.2, bezier = "nexa_pop", style = "popin 50%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 4.5, bezier = "nexa_pop" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4.2, bezier = "nexa_pop", style = "slidevert" })
            hl.animation({ leaf = "layers", enabled = true, speed = 3.8, bezier = "nexa_pop", style = "popin 65%" })
            hl.animation({ leaf = "fade", enabled = true, speed = 3.0, bezier = "nexa_pop" })
            hl.animation({ leaf = "border", enabled = true, speed = 4.0, bezier = "nexa_pop" })
            "#
        }
        "air" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_air", { type = "bezier", points = { { 0.15, 1.15 }, { 0.35, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 5.5, bezier = "nexa_air", style = "slidefade 30%" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 5.5, bezier = "nexa_air", style = "slidefade 30%" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 5.5, bezier = "nexa_air", style = "slidefade 30%" })
            hl.animation({ leaf = "windows", enabled = true, speed = 4.0, bezier = "nexa_air", style = "popin 92%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 4.0, bezier = "nexa_air", style = "popin 92%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 3.0, bezier = "nexa_air", style = "popin 92%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 4.5, bezier = "nexa_air" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4.5, bezier = "nexa_air", style = "slidefadevert 30%" })
            hl.animation({ leaf = "layers", enabled = true, speed = 3.8, bezier = "nexa_air", style = "fade" })
            hl.animation({ leaf = "fade", enabled = true, speed = 3.5, bezier = "nexa_air" })
            hl.animation({ leaf = "border", enabled = true, speed = 4.0, bezier = "nexa_air" })
            "#
        }
        "mechanical" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_mech", { type = "bezier", points = { { 0.0, 0.0 }, { 0.2, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 2.0, bezier = "nexa_mech", style = "slide" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.0, bezier = "nexa_mech", style = "slide" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.0, bezier = "nexa_mech", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 1.8, bezier = "nexa_mech", style = "popin 95%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 1.8, bezier = "nexa_mech", style = "popin 95%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.5, bezier = "nexa_mech", style = "popin 95%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.0, bezier = "nexa_mech" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 2.0, bezier = "nexa_mech", style = "slidevert" })
            hl.animation({ leaf = "layers", enabled = true, speed = 1.8, bezier = "nexa_mech", style = "slide" })
            hl.animation({ leaf = "fade", enabled = true, speed = 1.5, bezier = "nexa_mech" })
            hl.animation({ leaf = "border", enabled = true, speed = 1.8, bezier = "nexa_mech" })
            "#
        }
        "minimal" | "fade" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_linear", { type = "bezier", points = { { 0.0, 0.0 }, { 1.0, 1.0 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 3.5, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "workspacesIn", enabled = true, speed = 3.5, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "workspacesOut", enabled = true, speed = 3.5, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "windows", enabled = true, speed = 3.0, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.0, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.5, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.5, bezier = "nexa_linear" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 3.5, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "layers", enabled = true, speed = 2.8, bezier = "nexa_linear", style = "fade" })
            hl.animation({ leaf = "fade", enabled = true, speed = 2.8, bezier = "nexa_linear" })
            hl.animation({ leaf = "border", enabled = true, speed = 3.0, bezier = "nexa_linear" })
            "#
        }
        "slowmo" => {
            r#"
            hl.config({ animations = { enabled = true } })
            hl.curve("nexa_slowmo", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
            hl.animation({ leaf = "workspaces", enabled = true, speed = 25.0, bezier = "nexa_slowmo", style = "slide" })
            hl.animation({ leaf = "windows", enabled = true, speed = 20.0, bezier = "nexa_slowmo", style = "popin 85%" })
            hl.animation({ leaf = "windowsIn", enabled = true, speed = 20.0, bezier = "nexa_slowmo", style = "popin 85%" })
            hl.animation({ leaf = "windowsOut", enabled = true, speed = 18.0, bezier = "nexa_slowmo", style = "popin 85%" })
            hl.animation({ leaf = "windowsMove", enabled = true, speed = 22.0, bezier = "nexa_slowmo" })
            hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 20.0, bezier = "nexa_slowmo", style = "slidevert" })
            hl.animation({ leaf = "fade", enabled = true, speed = 18.0, bezier = "nexa_slowmo" })
            "#
        }
        "game" | "off" => {
            r#"
            hl.config({ animations = { enabled = false } })
            "#
        }
        other => return Err(format!("Unknown animation profile: '{other}'. Run 'nexad hypr animations list' to view available profiles.")),
    };
    Ok(script)
}

/// Applies a named animation profile to Hyprland on the fly via Lua `eval`.
pub fn set_profile(name: &str) -> Result<(), String> {
    let script = profile_script(name)?;

    let clean_script: String = script
        .lines()
        .map(|l| l.trim())
        .filter(|l| !l.is_empty())
        .collect::<Vec<&str>>()
        .join("; ");

    let cmd = format!("eval {clean_script}");
    let resp = hypr_command(&cmd)?;
    if resp != "ok" && !resp.is_empty() {
        eprintln!("[NEXA Animations] eval response: {resp}");
    } else {
        println!("[NEXA Animations] Applied profile: {name}");
    }

    // Update motion.json
    let mut cfg = load_motion_config();
    cfg.hypr_animation_profile = name.to_string();
    cfg.preset = name.to_string();
    if name == "off" || name == "game" {
        cfg.enabled = false;
    } else {
        cfg.enabled = true;
    }
    let _ = save_motion_config(&cfg);
    let _ = persist_animations_lua(&cfg);

    Ok(())
}

/// Applies a single cubic Bezier curve dynamically to Hyprland
pub fn apply_curve(name: &str, x0: f64, y0: f64, x1: f64, y1: f64) -> Result<(), String> {
    let script = format!(
        "hl.curve(\"{name}\", {{ type = \"bezier\", points = {{ {{ {x0:.3}, {y0:.3} }}, {{ {x1:.3}, {y1:.3} }} }} }})"
    );
    let cmd = format!("eval {script}");
    let resp = hypr_command(&cmd)?;
    if resp != "ok" && !resp.is_empty() {
        eprintln!("[NEXA Animations] eval response: {resp}");
    }

    // Persist to motion.json
    let mut cfg = load_motion_config();
    if let Some(pos) = cfg.curves.iter().position(|c| c.name == name) {
        cfg.curves[pos] = Curve { name: name.to_string(), x0, y0, x1, y1 };
    } else {
        cfg.curves.push(Curve { name: name.to_string(), x0, y0, x1, y1 });
    }
    let _ = save_motion_config(&cfg);
    let _ = persist_animations_lua(&cfg);
    Ok(())
}

/// Applies a single leaf animation override dynamically to Hyprland
pub fn apply_leaf(leaf: &str, enabled: bool, speed: f64, bezier: &str, style: Option<&str>) -> Result<(), String> {
    let style_part = match style {
        Some(s) if !s.is_empty() => format!(", style = \"{s}\""),
        _ => String::new(),
    };
    let script = format!(
        "hl.animation({{ leaf = \"{leaf}\", enabled = {enabled}, speed = {speed:.1}, bezier = \"{bezier}\"{style_part} }})"
    );
    let cmd = format!("eval {script}");
    let resp = hypr_command(&cmd)?;
    if resp != "ok" && !resp.is_empty() {
        eprintln!("[NEXA Animations] eval response: {resp}");
    }

    // Persist to motion.json
    let mut cfg = load_motion_config();
    let next = Leaf {
        leaf: leaf.to_string(),
        enabled,
        speed,
        bezier: bezier.to_string(),
        style: style.map(str::to_string),
    };
    if let Some(pos) = cfg.leaves.iter().position(|l| l.leaf == leaf) {
        cfg.leaves[pos] = next;
    } else {
        cfg.leaves.push(next);
    }
    let _ = save_motion_config(&cfg);
    let _ = persist_animations_lua(&cfg);
    Ok(())
}

/// Toggles 5x slow-motion inspection mode via Hyprland IPC
pub fn toggle_slowmo(enable: Option<bool>) -> Result<bool, String> {
    let mut cfg = load_motion_config();
    let target = match enable {
        Some(val) => val,
        None => !cfg.slow_motion,
    };
    cfg.slow_motion = target;

    if target {
        let _ = set_profile("slowmo");
    } else {
        let profile = if !cfg.hypr_animation_profile.is_empty() && cfg.hypr_animation_profile != "slowmo" {
            cfg.hypr_animation_profile.clone()
        } else {
            "fluid".to_string()
        };
        let _ = set_profile(&profile);
    }

    let _ = save_motion_config(&cfg);
    Ok(target)
}

/// Atomically persists current animation settings to Hyprland Lua drop-in:
/// `~/.config/hypr/config/animations_generated.lua`
pub fn persist_animations_lua(cfg: &MotionConfig) -> Result<(), String> {
    let target = hypr_generated_animations_path();
    let mut lua = String::new();
    lua.push_str("-- ==============================================================================\n");
    lua.push_str("-- AUTO-GENERATED BY NEXAD - DO NOT EDIT MANUALLY\n");
    lua.push_str("-- ==============================================================================\n\n");

    let anim_enabled = cfg.enabled && !cfg.reduce_motion;
    lua.push_str(&format!("hl.config({{ animations = {{ enabled = {anim_enabled} }} }})\n\n"));

    // Base curves required for standard resolution
    lua.push_str("-- Base Universal Curves\n");
    lua.push_str("hl.curve(\"easeOutQuint\", { type = \"bezier\", points = { { 0.23, 1 }, { 0.32, 1 } } })\n");
    lua.push_str("hl.curve(\"quick\", { type = \"bezier\", points = { { 0.15, 0 }, { 0.1, 1 } } })\n");
    lua.push_str("hl.curve(\"snap\", { type = \"bezier\", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })\n");
    lua.push_str("hl.curve(\"almostLinear\", { type = \"bezier\", points = { { 0.5, 0.5 }, { 0.75, 1 } } })\n");
    lua.push_str("hl.curve(\"nexa_fluid\", { type = \"bezier\", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })\n");
    lua.push_str("hl.curve(\"nexa_snappy\", { type = \"bezier\", points = { { 0.2, 0.9 }, { 0.1, 1.0 } } })\n");
    lua.push_str("hl.curve(\"nexa_bouncy\", { type = \"bezier\", points = { { 0.68, -0.6 }, { 0.32, 1.6 } } })\n");
    lua.push_str("hl.curve(\"nexa_slidefade\", { type = \"bezier\", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })\n");
    lua.push_str("hl.curve(\"nexa_gentle\", { type = \"bezier\", points = { { 0.25, 1.0 }, { 0.5, 1.0 } } })\n");
    lua.push_str("hl.curve(\"nexa_pop\", { type = \"bezier\", points = { { 0.34, 1.56 }, { 0.64, 1.0 } } })\n\n");

    // Active Compositor Animation Profile
    if let Ok(prof_script) = profile_script(&cfg.hypr_animation_profile) {
        lua.push_str(&format!("-- Active Profile: {}\n", cfg.hypr_animation_profile));
        for line in prof_script.lines() {
            let trimmed = line.trim();
            if !trimmed.is_empty() {
                lua.push_str(trimmed);
                lua.push('\n');
            }
        }
        lua.push('\n');
    }

    // User Custom Curves
    if !cfg.curves.is_empty() {
        lua.push_str("-- User Defined Custom Curves\n");
        for c in &cfg.curves {
            lua.push_str(&format!(
                "hl.curve(\"{}\", {{ type = \"bezier\", points = {{ {{ {:.3}, {:.3} }}, {{ {:.3}, {:.3} }} }} }})\n",
                c.name, c.x0, c.y0, c.x1, c.y1
            ));
        }
        lua.push('\n');
    }

    // Leaves
    if !cfg.leaves.is_empty() {
        lua.push_str("-- Granular Per-Leaf Overrides\n");
        for l in &cfg.leaves {
            let style_str = match &l.style {
                Some(s) if !s.is_empty() => format!(", style = \"{s}\""),
                _ => String::new(),
            };
            lua.push_str(&format!(
                "hl.animation({{ leaf = \"{}\", enabled = {}, speed = {:.1}, bezier = \"{}\"{} }})\n",
                l.leaf, l.enabled, l.speed, l.bezier, style_str
            ));
        }
    }

    let _ = crate::display::persistence::replace_if_changed(&target, &lua)
        .map_err(|e| format!("Failed to write {}: {e}", target.display()))?;

    Ok(())
}

/// Reads active configuration and synchronizes compositor state.
pub fn sync_motion_config() -> Result<(), String> {
    let cfg = load_motion_config();

    if !cfg.enabled || cfg.reduce_motion {
        let _ = set_profile("off");
        return Ok(());
    }

    if cfg.slow_motion {
        let _ = set_profile("slowmo");
        return Ok(());
    }

    let profile = if !cfg.hypr_animation_profile.is_empty() {
        cfg.hypr_animation_profile.clone()
    } else {
        "fluid".to_string()
    };

    set_profile(&profile)?;

    // Replay custom curves and leaves
    for c in &cfg.curves {
        let _ = apply_curve(&c.name, c.x0, c.y0, c.x1, c.y1);
    }
    for l in &cfg.leaves {
        let _ = apply_leaf(&l.leaf, l.enabled, l.speed, &l.bezier, l.style.as_deref());
    }

    let _ = persist_animations_lua(&cfg);
    Ok(())
}

/// Outputs current animation system status in JSON
pub fn status_json() -> String {
    let cfg = load_motion_config();
    serde_json::to_string_pretty(&cfg).unwrap_or_else(|_| "{}".to_string())
}
