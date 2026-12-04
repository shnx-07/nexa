//! Persistent Display Configuration & Profile Storage (`config.rs`)
//!
//! Manages saving and loading display profiles keyed by deterministic EDID hashes
//! rather than volatile connector names (such as `DP-1` vs `DP-2` on USB-C docks).
//! Uses atomic temp-file writes to prevent corrupted JSON state.
//! Prohibited from storing temporary hardware glitches as permanent truth.

use crate::display::model::{
    DisplayError, EdgeAlignment, ExtendDirection, HardwareSnapshot, LayoutPlan, Monitor, Position,
    ProjectionMode, Transform,
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

fn default_bitdepth_8() -> u8 {
    8
}

fn default_true_bool() -> bool {
    true
}

/// User-saved preferences for a specific physical monitor (matched via EDID hash).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SavedMonitorPreference {
    pub edid_hash: String,
    pub make: String,
    pub model: String,
    /// Optional explicit mode override (e.g., "2560x1440@144.00"), or None for "preferred"
    pub preferred_mode_spec: Option<String>,
    pub scale: f32,
    pub transform: Transform,
    /// Variable Refresh Rate: 0 = Off, 1 = On, 2 = Fullscreen Games Only
    #[serde(default)]
    pub vrr: u8,
    /// Color bit depth: 8 (default) or 10
    #[serde(default = "default_bitdepth_8")]
    pub bitdepth: u8,
}

impl SavedMonitorPreference {
    pub fn from_monitor(m: &Monitor) -> Self {
        Self {
            edid_hash: m.identity.edid_hash.clone(),
            make: m.identity.make.clone(),
            model: m.identity.model.clone(),
            preferred_mode_spec: m.current_mode.map(|mode| mode.to_hyprland_mode()),
            scale: if m.scale <= 0.0 { 1.0 } else { m.scale },
            transform: m.transform,
            vrr: u8::from(m.vrr),
            bitdepth: 8,
        }
    }
}

/// A saved multi-monitor topology profile keyed by the sorted combination of connected EDIDs.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TopologyProfile {
    /// Deterministic topology key (e.g., sorted EDID hashes joined by '+')
    pub topology_key: String,
    /// The Windows/macOS projection mode chosen by the user when this combination was active
    pub mode: ProjectionMode,
    /// Direction used when in `Extend` mode
    pub extend_direction: ExtendDirection,
    /// Preferred primary external monitor EDID hash (when multiple externals exist)
    pub preferred_external_edid: Option<String>,
    /// Designated primary monitor EDID hash anchored at (0, 0)
    #[serde(default)]
    pub primary_edid: Option<String>,
    /// Exact 2D logical coordinates per monitor (keyed by edid_hash or mon_id)
    #[serde(default)]
    pub positions: HashMap<String, Position>,
    /// Exact per-topology orientation per monitor (keyed by edid_hash or mon_id)
    #[serde(default)]
    pub transforms: HashMap<String, Transform>,
    /// Per-topology mirror mappings (replica_key -> source_key)
    #[serde(default)]
    pub mirrors: HashMap<String, String>,
    /// Monitors explicitly disabled by the user in this multi-monitor arrangement
    #[serde(default)]
    pub disabled_edids: Vec<String>,
}

/// Root persistent configuration structure stored on disk (`~/.config/nexa/display.json`).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DisplayConfigStore {
    pub version: u32,
    /// Default projection mode when a brand-new, unseen external display is plugged in.
    pub default_hotplug_mode: ProjectionMode,
    pub default_extend_direction: ExtendDirection,
    #[serde(default)]
    pub edge_alignment: EdgeAlignment,
    /// Whether closing the laptop lid on AC power should automatically switch to `ExternalOnly`
    pub clamshell_on_ac: bool,
    /// Whether closing the laptop lid on battery should also switch to `ExternalOnly`
    pub clamshell_on_battery: bool,
    /// Automatically prefer highest refresh rate at native resolution for newly seen panels
    #[serde(default = "default_true_bool")]
    pub prefer_highest_refresh: bool,
    /// Force unscaled XWayland so fullscreen games see true native pixel resolution
    #[serde(default = "default_true_bool")]
    pub xwayland_force_zero_scaling: bool,
    /// Per-monitor saved scale/resolution/rotation/VRR/bitdepth indexed by `edid_hash` / `mon_id`
    pub monitor_preferences: HashMap<String, SavedMonitorPreference>,
    /// Per-topology saved projection mode & 2D coordinates indexed by `topology_key`
    pub topology_profiles: HashMap<String, TopologyProfile>,
    /// Per-monitor wallpaper paths indexed by `edid_hash` (plus `"default"` fallback key)
    pub wallpapers: HashMap<String, String>,
    /// Optional workspace -> home monitor `edid_hash` affinity (workspaces 1..=10)
    #[serde(default)]
    pub workspace_affinity: HashMap<i32, String>,
}

impl Default for DisplayConfigStore {
    fn default() -> Self {
        Self {
            version: 2,
            default_hotplug_mode: ProjectionMode::Extend,
            default_extend_direction: ExtendDirection::Right,
            edge_alignment: EdgeAlignment::Top,
            clamshell_on_ac: true,
            clamshell_on_battery: true,
            prefer_highest_refresh: true,
            xwayland_force_zero_scaling: true,
            monitor_preferences: HashMap::new(),
            topology_profiles: HashMap::new(),
            wallpapers: HashMap::new(),
            workspace_affinity: HashMap::new(),
        }
    }
}

impl DisplayConfigStore {
    /// Returns the default configuration file path (`~/.config/nexa/config/display.json`).
    pub fn default_config_path() -> PathBuf {
        if let Ok(xdg) = std::env::var("XDG_CONFIG_HOME") {
            if !xdg.trim().is_empty() {
                return PathBuf::from(xdg)
                    .join("nexa")
                    .join("config")
                    .join("display.json");
            }
        }
        if let Ok(home) = std::env::var("HOME") {
            return PathBuf::from(home)
                .join(".config")
                .join("nexa")
                .join("config")
                .join("display.json");
        }
        PathBuf::from("/tmp/nexa_display.json")
    }

    /// Returns the volatile runtime recovery path (`/run/user/<uid>/nexa_display_last_good.json`).
    pub fn runtime_recovery_path() -> PathBuf {
        if let Ok(runtime_dir) = std::env::var("XDG_RUNTIME_DIR") {
            if !runtime_dir.trim().is_empty() {
                return PathBuf::from(runtime_dir).join("nexa_display_last_good.json");
            }
        }
        PathBuf::from("/tmp/nexa_display_last_good.json")
    }

    /// Returns the pending 15-second confirmation rollback file path.
    pub fn rollback_state_path() -> PathBuf {
        crate::desktop::lock::runtime_dir().join("display_rollback.json")
    }

    /// Stable lookup key for a monitor (`edid_hash` preferred, fallback `mon_id`).
    pub fn stable_monitor_key(monitor: &Monitor) -> String {
        if !monitor.identity.edid_hash.is_empty() {
            monitor.identity.edid_hash.clone()
        } else {
            monitor.identity.mon_id(&monitor.name)
        }
    }

    /// Loads the configuration from disk, returning `Default` if the file does not exist yet.
    ///
    /// If the file exists but contains malformed JSON, it is renamed to `<path>.bak` for
    /// diagnostics and `Default` is returned. This prevents a corrupted config file from
    /// crashing daemon startup.
    pub fn load_from_path(path: &Path) -> Result<Self, DisplayError> {
        if !path.exists() {
            return Ok(Self::default());
        }

        let raw = fs::read_to_string(path).map_err(|e| {
            DisplayError::ConfigIoError(format!("Failed to read {}: {}", path.display(), e))
        })?;

        match serde_json::from_str::<Self>(&raw) {
            Ok(config) => Ok(config),
            Err(parse_err) => {
                // Rename the malformed file so the user can inspect it later.
                let bak_path = path.with_extension("json.bak");
                if let Err(rename_err) = fs::rename(path, &bak_path) {
                    eprintln!(
                        "[NexaDisplay] Malformed config at {} and failed to rename to {}: {} (parse: {})",
                        path.display(),
                        bak_path.display(),
                        rename_err,
                        parse_err,
                    );
                } else {
                    eprintln!(
                        "[NexaDisplay] Malformed config at {} ({}). Backed up to {}. Starting with defaults.",
                        path.display(),
                        parse_err,
                        bak_path.display(),
                    );
                }
                // Fall back to defaults so the daemon can start cleanly.
                Ok(Self::default())
            }
        }
    }

    /// Saves the configuration to disk using an atomic write-then-rename pattern
    /// so a power loss or crash never leaves a half-written config file.
    pub fn save_to_path(&self, path: &Path) -> Result<(), DisplayError> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|e| {
                DisplayError::ConfigIoError(format!(
                    "Failed to create config directory {}: {}",
                    parent.display(),
                    e
                ))
            })?;
        }

        let serialized = serde_json::to_string_pretty(self).map_err(|e| {
            DisplayError::ConfigIoError(format!("Failed to serialize config: {}", e))
        })?;

        let tmp_path = path.with_extension("json.tmp");
        {
            let mut file = fs::File::create(&tmp_path).map_err(|e| {
                DisplayError::ConfigIoError(format!(
                    "Failed to create temp file {}: {}",
                    tmp_path.display(),
                    e
                ))
            })?;
            file.write_all(serialized.as_bytes()).map_err(|e| {
                DisplayError::ConfigIoError(format!("Failed to write temp config: {}", e))
            })?;
            file.sync_all().map_err(|e| {
                DisplayError::ConfigIoError(format!("Failed to fsync temp config: {}", e))
            })?;
        }

        fs::rename(&tmp_path, path).map_err(|e| {
            DisplayError::ConfigIoError(format!(
                "Failed to atomically rename {} to {}: {}",
                tmp_path.display(),
                path.display(),
                e
            ))
        })?;

        Ok(())
    }

    /// Computes a deterministic topology key from all physically connected non-ghost monitors.
    pub fn compute_topology_key(snapshot: &HardwareSnapshot) -> String {
        let mut hashes: Vec<String> = snapshot
            .monitors
            .iter()
            .filter(|m| m.connected_in_drm && !m.is_ghost)
            .map(|m| {
                if m.identity.edid_hash.is_empty() {
                    m.name.clone()
                } else {
                    m.identity.edid_hash.clone()
                }
            })
            .collect();

        hashes.sort();
        hashes.dedup();
        hashes.join("+")
    }

    /// Resolves the desired `ProjectionMode` and `ExtendDirection` for the current hardware snapshot.
    pub fn resolve_desired_mode(
        &self,
        snapshot: &HardwareSnapshot,
    ) -> (ProjectionMode, ExtendDirection) {
        let externals = snapshot.external_monitors();
        if externals.is_empty() {
            return (ProjectionMode::InternalOnly, self.default_extend_direction);
        }

        let key = Self::compute_topology_key(snapshot);
        if let Some(profile) = self.topology_profiles.get(&key) {
            return (profile.mode, profile.extend_direction);
        }

        (self.default_hotplug_mode, self.default_extend_direction)
    }

    /// Records a verified, successfully applied user mode choice into the persistent store.
    ///
    /// # Mirror mode protection
    /// In Mirror mode, Hyprland negotiates the highest *common* resolution between internal
    /// and external monitors, which is typically lower than the external monitor's native
    /// preferred resolution. Saving that negotiated mode as the external monitor's permanent
    /// preference would permanently cap it at the wrong resolution in all future non-Mirror modes.
    /// Therefore monitor preferences are **not** updated when `mode == ProjectionMode::Mirror`.
    pub fn record_successful_topology(
        &mut self,
        snapshot: &HardwareSnapshot,
        mode: ProjectionMode,
        direction: ExtendDirection,
    ) {
        // Never persist a broken or empty hardware state
        let connected_count = snapshot
            .monitors
            .iter()
            .filter(|m| m.connected_in_drm && !m.is_ghost)
            .count();
        if connected_count == 0 {
            return;
        }

        // Do NOT save per-monitor preferences in Mirror mode: the current_mode on each
        // monitor reflects the negotiated common resolution, not the monitor's native
        // preferred resolution. Persisting it would corrupt future non-Mirror layouts.
        if mode != ProjectionMode::Mirror {
            for monitor in &snapshot.monitors {
                if monitor.connected_in_drm && !monitor.is_ghost {
                    let mut pref = SavedMonitorPreference::from_monitor(monitor);
                    if let Some(prev) = self.preference_for_monitor(monitor) {
                        pref.vrr = prev.vrr;
                        pref.bitdepth = prev.bitdepth;
                    }
                    let id = monitor.identity.mon_id(&monitor.name);
                    self.monitor_preferences.insert(id, pref.clone());

                    if !monitor.identity.edid_hash.is_empty() {
                        self.monitor_preferences
                            .insert(monitor.identity.edid_hash.clone(), pref);
                    }
                }
            }
        }

        let key = Self::compute_topology_key(snapshot);
        let preferred_external_edid = snapshot
            .external_monitors()
            .first()
            .map(|m| Self::stable_monitor_key(m));

        let mut positions = HashMap::new();
        let mut transforms = HashMap::new();
        let mut mirrors = HashMap::new();
        let mut disabled_edids = Vec::new();
        let mut primary_edid = None;

        for monitor in &snapshot.monitors {
            if !monitor.connected_in_drm || monitor.is_ghost {
                continue;
            }
            let mkey = Self::stable_monitor_key(monitor);
            if monitor.enabled_in_compositor {
                positions.insert(mkey.clone(), monitor.position);
                transforms.insert(mkey.clone(), monitor.transform);
                if monitor.position == Position::ORIGIN && monitor.mirror_of.is_none() {
                    primary_edid = Some(mkey.clone());
                }
                if let Some(ref src_name) = monitor.mirror_of {
                    if let Some(src_mon) = snapshot.monitors.iter().find(|s| &s.name == src_name) {
                        mirrors.insert(mkey.clone(), Self::stable_monitor_key(src_mon));
                    }
                }
            } else {
                disabled_edids.push(mkey);
            }
        }

        // Record workspace -> monitor EDID affinity when in Extend mode
        if mode == ProjectionMode::Extend {
            for ws in &snapshot.workspaces {
                if ws.id > 0 {
                    if let Some(mon) = snapshot.monitors.iter().find(|m| m.name == ws.monitor_name) {
                        self.workspace_affinity
                            .insert(ws.id, Self::stable_monitor_key(mon));
                    }
                }
            }
        }

        self.topology_profiles.insert(
            key.clone(),
            TopologyProfile {
                topology_key: key,
                mode,
                extend_direction: direction,
                preferred_external_edid,
                primary_edid,
                positions,
                transforms,
                mirrors,
                disabled_edids,
            },
        );
    }

    /// Records an explicit custom 2D `LayoutPlan` (e.g. from `DisplaySettings.qml` drag-arrange)
    /// into both `monitor_preferences` and `topology_profiles`.
    pub fn record_custom_plan(&mut self, snapshot: &HardwareSnapshot, plan: &LayoutPlan) {
        let connected_count = snapshot
            .monitors
            .iter()
            .filter(|m| m.connected_in_drm && !m.is_ghost)
            .count();
        if connected_count == 0 {
            return;
        }

        let key = Self::compute_topology_key(snapshot);
        let mut positions = HashMap::new();
        let mut transforms = HashMap::new();
        let mut mirrors = HashMap::new();
        let mut disabled_edids = Vec::new();
        let mut primary_edid = None;

        for cfg in &plan.enable_configs {
            if let Some(mon) = snapshot.monitors.iter().find(|m| m.name == cfg.name) {
                let mkey = Self::stable_monitor_key(mon);
                positions.insert(mkey.clone(), cfg.position);
                transforms.insert(mkey.clone(), cfg.transform);
                if cfg.name == plan.primary_monitor || (cfg.position == Position::ORIGIN && cfg.mirror_source.is_none()) {
                    primary_edid = Some(mkey.clone());
                }
                if let Some(ref src_name) = cfg.mirror_source {
                    if let Some(src_mon) = snapshot.monitors.iter().find(|s| &s.name == src_name) {
                        mirrors.insert(mkey.clone(), Self::stable_monitor_key(src_mon));
                    }
                }
            }
        }

        for cfg in &plan.disable_configs {
            if let Some(mon) = snapshot.monitors.iter().find(|m| m.name == cfg.name) {
                disabled_edids.push(Self::stable_monitor_key(mon));
            }
        }

        let preferred_external_edid = snapshot
            .external_monitors()
            .first()
            .map(|m| Self::stable_monitor_key(m));

        self.topology_profiles.insert(
            key.clone(),
            TopologyProfile {
                topology_key: key,
                mode: plan.mode,
                extend_direction: self.default_extend_direction,
                preferred_external_edid,
                primary_edid,
                positions,
                transforms,
                mirrors,
                disabled_edids,
            },
        );
    }

    /// Resolves the remembered wallpaper path for `monitor`, verifying file existence on disk.
    /// Falls back cleanly to `"default"` wallpaper entry, then `fallback_global`.
    pub fn resolve_wallpaper_for_monitor(
        &self,
        monitor: &Monitor,
        fallback_global: Option<&str>,
    ) -> Option<String> {
        let candidates = [
            monitor.identity.edid_hash.as_str(),
            &monitor.identity.mon_id(&monitor.name),
            monitor.name.as_str(),
            "default",
        ];

        for key in candidates {
            if key.is_empty() {
                continue;
            }
            if let Some(path) = self.wallpapers.get(key) {
                if !path.is_empty() && Path::new(path).exists() {
                    return Some(path.clone());
                }
            }
        }

        if let Some(fb) = fallback_global {
            if !fb.is_empty() && Path::new(fb).exists() {
                return Some(fb.to_string());
            }
        }

        None
    }

    /// Saves a wallpaper assignment for a specific monitor (keyed by EDID hash) or `"default"`.
    pub fn set_monitor_wallpaper(&mut self, monitor: Option<&Monitor>, path: &str) {
        if let Some(mon) = monitor {
            let key = Self::stable_monitor_key(mon);
            self.wallpapers.insert(key, path.to_string());
        } else {
            self.wallpapers.insert("default".to_string(), path.to_string());
        }
    }

    /// Looks up saved scale, transform, and mode spec for a given monitor,
    /// using hardware identity hierarchy (mon_id -> edid_hash -> make|model -> connector).
    pub fn preference_for_monitor(&self, monitor: &Monitor) -> Option<&SavedMonitorPreference> {
        let id = monitor.identity.mon_id(&monitor.name);
        if let Some(pref) = self.monitor_preferences.get(&id) {
            return Some(pref);
        }

        if !monitor.identity.edid_hash.is_empty() {
            if let Some(pref) = self.monitor_preferences.get(&monitor.identity.edid_hash) {
                return Some(pref);
            }
        }

        let id_mm = monitor.identity.id_mm();
        if !id_mm.is_empty() && id_mm != "|" {
            for (k, pref) in &self.monitor_preferences {
                if k.starts_with(&id_mm)
                    || (pref.make == monitor.identity.make && pref.model == monitor.identity.model)
                {
                    return Some(pref);
                }
            }
        }

        self.monitor_preferences.get(&monitor.name)
    }
}
