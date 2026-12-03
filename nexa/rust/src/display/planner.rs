//! Display Layout & Workspace Evacuation Planner (`planner.rs`)
//!
//! Pure deterministic calculation engine for Windows/macOS style projection modes:
//! - `InternalOnly`: Enables built-in panel at (0,0), evacuates workspaces from externals, disables externals.
//! - `ExternalOnly`: Enables external monitor(s) starting at (0,0), evacuates all internal workspaces to external, disables internal panel.
//! - `Extend`: Arranges internal + external monitors with logical scale/transform offsets.
//! - `Mirror`: Negotiates highest common resolution and mirrors internal onto external(s).
//!
//! Strictly pure Rust — zero shell execution or IPC calls.

use crate::display::config::{DisplayConfigStore, TopologyProfile};
use crate::display::discovery::find_best_common_mirror_mode;
use crate::display::model::{
    DisplayError, EdgeAlignment, ExtendDirection, HardwareSnapshot, LayoutPlan, LidState, Monitor,
    Position, PowerState, ProjectionMode, TargetMonitorConfig, Transform, WorkspaceMigration,
};
use std::collections::HashSet;

/// Generates an atomic `LayoutPlan` given the current hardware snapshot, user config store,
/// and optional explicit mode/direction overrides.
pub fn build_layout_plan(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
    requested_mode: Option<ProjectionMode>,
    requested_direction: Option<ExtendDirection>,
) -> Result<LayoutPlan, DisplayError> {
    let internal = snapshot.internal_monitor();
    let externals = snapshot.external_monitors();

    // 1. Determine effective projection mode considering hardware availability and laptop lid policy
    let (saved_mode, saved_dir) = config.resolve_desired_mode(snapshot);
    let direction = requested_direction.unwrap_or(saved_dir);
    let mut effective_mode = requested_mode.unwrap_or(saved_mode);
    let mut forced_clamshell = false;

    // Clamshell override: If laptop lid is closed and at least one external monitor is connected,
    // automatically force ExternalOnly (macOS / Windows clamshell behavior).
    if snapshot.lid_state == LidState::Closed && !externals.is_empty() {
        let allow_clamshell = match snapshot.power_state {
            PowerState::AcOnline | PowerState::Unknown => config.clamshell_on_ac,
            PowerState::Battery => config.clamshell_on_battery,
        };
        if allow_clamshell {
            effective_mode = ProjectionMode::ExternalOnly;
            forced_clamshell = true;
        }
    }

    // Fallback: If no external monitor is connected, we must use InternalOnly
    if externals.is_empty() {
        effective_mode = ProjectionMode::InternalOnly;
    } else if internal.is_none() {
        // Desktop PC or headless internal panel -> multi-external Extend/ExternalOnly
        if effective_mode == ProjectionMode::InternalOnly {
            effective_mode = ProjectionMode::ExternalOnly;
        }
    }

    // 2. If no explicit mode override was requested and we have a saved 2D TopologyProfile
    //    with custom coordinates/orientations/mirrors for this exact connected EDID set, restore it!
    let topo_key = DisplayConfigStore::compute_topology_key(snapshot);
    let mut plan = if requested_mode.is_none()
        && requested_direction.is_none()
        && !forced_clamshell
        && config
            .topology_profiles
            .get(&topo_key)
            .map(|p| !p.positions.is_empty())
            .unwrap_or(false)
    {
        let profile = config.topology_profiles.get(&topo_key).unwrap();
        plan_from_saved_topology(snapshot, config, profile)
            .or_else(|_| match effective_mode {
                ProjectionMode::InternalOnly => plan_internal_only(snapshot, config),
                ProjectionMode::ExternalOnly => plan_external_only(snapshot, config, direction),
                ProjectionMode::Extend => plan_extend(snapshot, config, direction),
                ProjectionMode::Mirror => plan_mirror(snapshot, config),
            })?
    } else {
        match effective_mode {
            ProjectionMode::InternalOnly => plan_internal_only(snapshot, config)?,
            ProjectionMode::ExternalOnly => plan_external_only(snapshot, config, direction)?,
            ProjectionMode::Extend => plan_extend(snapshot, config, direction)?,
            ProjectionMode::Mirror => plan_mirror(snapshot, config)?,
        }
    };

    plan.xwayland_zero_scaling = config.xwayland_force_zero_scaling;

    // 3. Explicitly disable any lingering "ghost" monitors cached in Hyprland
    for ghost in snapshot
        .monitors
        .iter()
        .filter(|m| m.is_ghost && m.enabled_in_compositor)
    {
        if !plan.disable_configs.iter().any(|d| d.name == ghost.name) {
            plan.disable_configs.push(TargetMonitorConfig::disabled(&ghost.name));
        }
    }

    // 4. Failsafe black-screen guard: Ensure at least one physically connected unmirrored display is enabled.
    let has_live_unmirrored = plan
        .enable_configs
        .iter()
        .any(|c| c.enabled && c.mirror_source.is_none());
    if !has_live_unmirrored {
        if let Some(fallback_mon) = snapshot
            .internal_monitor()
            .or_else(|| snapshot.monitors.iter().find(|m| m.connected_in_drm && !m.is_ghost))
        {
            eprintln!(
                "[NexaDisplay] SAFETY GUARD: Plan had 0 independent monitors. Forcing fallback on {}",
                fallback_mon.name
            );
            plan.disable_configs.retain(|d| d.name != fallback_mon.name);
            plan.enable_configs.retain(|e| e.name != fallback_mon.name);
            let (mode_spec, scale, transform, vrr, bitdepth) =
                resolve_monitor_params(fallback_mon, config);
            plan.enable_configs.push(TargetMonitorConfig {
                name: fallback_mon.name.clone(),
                enabled: true,
                mode_spec,
                position: Position::ORIGIN,
                scale,
                transform,
                mirror_source: None,
                vrr,
                bitdepth,
            });
            plan.primary_monitor = fallback_mon.name.clone();
        }
    }

    normalize_positions(&mut plan.enable_configs);

    // 5. Compute unified workspace migrations (evacuation off disabled/ghost/mirror + affinity restore)
    plan.workspace_migrations = compute_workspace_migrations(
        snapshot,
        config,
        &plan.enable_configs,
        &plan.disable_configs,
        &plan.primary_monitor,
    );

    Ok(plan)
}

/// Computes deterministic workspace migrations across all 7 multimonitor scenarios:
/// 1. Evacuates regular workspaces (`id > 0`) from disabled, unplugged/ghost, or mirror-replica monitors.
/// 2. Restores `workspace_affinity` (`ws_id -> home_edid`) when a monitor reconnects in Extend mode.
pub fn compute_workspace_migrations(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
    enable_configs: &[TargetMonitorConfig],
    disable_configs: &[TargetMonitorConfig],
    primary_monitor: &str,
) -> Vec<WorkspaceMigration> {
    let independent_enabled: HashSet<&str> = enable_configs
        .iter()
        .filter(|c| c.enabled && c.mirror_source.is_none())
        .map(|c| c.name.as_str())
        .collect();

    if independent_enabled.is_empty() {
        return Vec::new();
    }

    let fallback_target = if independent_enabled.contains(primary_monitor) {
        primary_monitor
    } else {
        enable_configs
            .iter()
            .find(|c| c.enabled && c.mirror_source.is_none())
            .map(|c| c.name.as_str())
            .unwrap_or(primary_monitor)
    };

    let disabled_names: HashSet<&str> = disable_configs.iter().map(|d| d.name.as_str()).collect();
    let mut migrations = Vec::new();
    let mut handled_ws = HashSet::new();

    // Pass 1: Evacuate workspaces off disabled, mirrored, or ghost/missing monitors
    for ws in &snapshot.workspaces {
        if ws.id <= 0 {
            // Special scratchpads (`special:terminal`, `special:files`, `special:magic`) follow focus automatically
            continue;
        }
        let on_invalid = disabled_names.contains(ws.monitor_name.as_str())
            || !independent_enabled.contains(ws.monitor_name.as_str());
        if on_invalid && ws.monitor_name != fallback_target {
            migrations.push(WorkspaceMigration {
                workspace_id: ws.id,
                from_monitor: ws.monitor_name.clone(),
                to_monitor: fallback_target.to_string(),
            });
            handled_ws.insert(ws.id);
        }
    }

    // Also rescue active_workspace_id on retiring monitors even if `workspaces` list omitted an empty slot
    for mon in &snapshot.monitors {
        if !independent_enabled.contains(mon.name.as_str()) {
            if let Some(active_id) = mon.active_workspace_id {
                if active_id > 0 && !handled_ws.contains(&active_id) && mon.name != fallback_target {
                    migrations.push(WorkspaceMigration {
                        workspace_id: active_id,
                        from_monitor: mon.name.clone(),
                        to_monitor: fallback_target.to_string(),
                    });
                    handled_ws.insert(active_id);
                }
            }
        }
    }

    // Pass 2: Restore workspace home-monitor affinity when multiple independent monitors are active
    if independent_enabled.len() > 1 {
        for (&ws_id, home_key) in &config.workspace_affinity {
            if ws_id <= 0 || handled_ws.contains(&ws_id) {
                continue;
            }
            if let Some(home_mon) = snapshot.monitors.iter().find(|m| {
                independent_enabled.contains(m.name.as_str())
                    && (m.identity.edid_hash == *home_key
                        || m.identity.mon_id(&m.name) == *home_key
                        || m.name == *home_key)
            }) {
                if let Some(cur_ws) = snapshot.workspaces.iter().find(|w| w.id == ws_id) {
                    if cur_ws.monitor_name != home_mon.name {
                        migrations.push(WorkspaceMigration {
                            workspace_id: ws_id,
                            from_monitor: cur_ws.monitor_name.clone(),
                            to_monitor: home_mon.name.clone(),
                        });
                        handled_ws.insert(ws_id);
                    }
                }
            }
        }
    }

    migrations
}

/// Reconstructs an exact 2D `LayoutPlan` from a saved `TopologyProfile`.
fn plan_from_saved_topology(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
    profile: &TopologyProfile,
) -> Result<LayoutPlan, DisplayError> {
    let mut enable_configs = Vec::new();
    let mut disable_configs = Vec::new();
    let mut primary_monitor = String::new();

    let connected: Vec<&Monitor> = snapshot
        .monitors
        .iter()
        .filter(|m| m.connected_in_drm && !m.is_ghost)
        .collect();

    if connected.is_empty() {
        return Err(DisplayError::NoActiveMonitorsLeft);
    }

    for mon in &connected {
        let mkey = DisplayConfigStore::stable_monitor_key(mon);
        if profile.disabled_edids.contains(&mkey) {
            disable_configs.push(TargetMonitorConfig::disabled(&mon.name));
            continue;
        }

        let (mode_spec, scale, pref_transform, vrr, bitdepth) =
            resolve_monitor_params(mon, config);
        let transform = profile
            .transforms
            .get(&mkey)
            .copied()
            .unwrap_or(pref_transform);
        let pos = profile
            .positions
            .get(&mkey)
            .copied()
            .unwrap_or(mon.position);

        let mirror_source = profile.mirrors.get(&mkey).and_then(|src_key| {
            connected
                .iter()
                .find(|cand| DisplayConfigStore::stable_monitor_key(cand) == *src_key)
                .map(|cand| cand.name.clone())
        });

        if profile.primary_edid.as_deref() == Some(mkey.as_str()) {
            primary_monitor = mon.name.clone();
        } else if primary_monitor.is_empty() && pos == Position::ORIGIN && mirror_source.is_none() {
            primary_monitor = mon.name.clone();
        }

        enable_configs.push(TargetMonitorConfig {
            name: mon.name.clone(),
            enabled: true,
            mode_spec,
            position: pos,
            scale,
            transform,
            mirror_source,
            vrr,
            bitdepth,
        });
    }

    if enable_configs.iter().all(|c| c.mirror_source.is_some()) {
        return Err(DisplayError::NoActiveMonitorsLeft);
    }

    normalize_positions(&mut enable_configs);

    if primary_monitor.is_empty() {
        primary_monitor = enable_configs
            .iter()
            .find(|c| c.mirror_source.is_none() && c.position == Position::ORIGIN)
            .or_else(|| enable_configs.iter().find(|c| c.mirror_source.is_none()))
            .map(|c| c.name.clone())
            .ok_or(DisplayError::NoActiveMonitorsLeft)?;
    }

    let has_external_enabled = connected.iter().any(|m| {
        m.connector_type == crate::display::model::ConnectorType::External
            && enable_configs.iter().any(|e| e.name == m.name)
    });

    Ok(LayoutPlan {
        mode: profile.mode,
        primary_monitor,
        enable_configs,
        workspace_migrations: Vec::new(),
        disable_configs,
        hold_lid_inhibit: has_external_enabled,
        xwayland_zero_scaling: config.xwayland_force_zero_scaling,
    })
}

/// Resolves mode specification, scale, transform, VRR, and bitdepth for a monitor.
fn resolve_monitor_params(
    monitor: &Monitor,
    config: &DisplayConfigStore,
) -> (String, f32, Transform, u8, u8) {
    let best_default_mode = if config.prefer_highest_refresh {
        monitor.highest_refresh_mode().or(monitor.preferred_mode)
    } else {
        monitor.preferred_mode.or_else(|| monitor.highest_refresh_mode())
    };

    let (raw_w, raw_h) = best_default_mode
        .or(monitor.current_mode)
        .map(|m| (m.width, m.height))
        .unwrap_or((1920, 1080));

    if let Some(pref) = config.preference_for_monitor(monitor) {
        let mode_spec = pref
            .preferred_mode_spec
            .clone()
            .or_else(|| best_default_mode.map(|m| m.to_hyprland_mode()))
            .unwrap_or_else(|| "preferred".to_string());
        let (spec_w, spec_h) = parse_spec_wh(&mode_spec).unwrap_or((raw_w, raw_h));
        let raw_scale = if pref.scale <= 0.0 { 1.0 } else { pref.scale };
        let snapped_scale = crate::display::math::snap_scale(spec_w, spec_h, raw_scale);
        let bitdepth = if pref.bitdepth == 10 { 10 } else { 8 };
        return (
            mode_spec,
            snapped_scale,
            pref.transform,
            pref.vrr.min(2),
            bitdepth,
        );
    }

    let mode_spec = best_default_mode
        .map(|m| m.to_hyprland_mode())
        .unwrap_or_else(|| "preferred".to_string());

    let is_vm = crate::display::dpi::is_vm_guest();
    let auto_scale = crate::display::dpi::autoscale_for_monitor(
        &monitor.name,
        raw_w,
        raw_h,
        monitor.physical_width,
        is_vm,
    );

    (
        mode_spec,
        auto_scale,
        monitor.transform,
        u8::from(monitor.vrr),
        8,
    )
}

fn parse_spec_wh(spec: &str) -> Option<(u32, u32)> {
    let wh = spec.split('@').next()?;
    let mut parts = wh.splitn(2, 'x');
    let w: u32 = parts.next()?.trim().parse().ok()?;
    let h: u32 = parts.next()?.trim().parse().ok()?;
    if w > 0 && h > 0 { Some((w, h)) } else { None }
}

/// Calculates logical dimensions (width, height) of a monitor for a planned scale and transform.
///
/// The `mode_spec` parameter (e.g. `"2560x1440@144.00"`) takes highest priority.
/// If it is provided and parseable we use those dimensions, which avoids gaps or overlaps
/// in Extend mode when a user has saved a non-preferred resolution override.
fn planned_logical_size(monitor: &Monitor, scale: f32, transform: Transform) -> (i32, i32) {
    // Try to parse an explicit WxH[@Hz] string so saved mode specs are honoured.
    fn parse_mode_spec_dimensions(spec: &str) -> Option<(u32, u32)> {
        // Accepts "WxH" or "WxH@Hz"
        let wh = spec.split('@').next()?;
        let mut parts = wh.splitn(2, 'x');
        let w: u32 = parts.next()?.trim().parse().ok()?;
        let h: u32 = parts.next()?.trim().parse().ok()?;
        if w > 0 && h > 0 { Some((w, h)) } else { None }
    }

    let (raw_w, raw_h) = match monitor.preferred_mode.or(monitor.current_mode) {
        Some(m) => (m.width, m.height),
        None => (1920, 1080),
    };

    let (oriented_w, oriented_h) = if transform.is_rotated_90_or_270() {
        (raw_h, raw_w)
    } else {
        (raw_w, raw_h)
    };

    let safe_scale = if scale <= 0.0 { 1.0 } else { scale };
    let logical_w = ((oriented_w as f32) / safe_scale).round() as i32;
    let logical_h = ((oriented_h as f32) / safe_scale).round() as i32;
    (logical_w.max(1), logical_h.max(1))
}

/// Same as `planned_logical_size` but also accepts an optional saved mode spec string
/// (e.g. `"2560x1440@144.00"`) that takes priority over the monitor's preferred/current mode.
///
/// Call this variant from layout builders that have access to the config store to prevent
/// geometry gaps or overlaps when the user has saved a custom resolution.
fn planned_logical_size_with_spec(
    monitor: &Monitor,
    scale: f32,
    transform: Transform,
    mode_spec: Option<&str>,
) -> (i32, i32) {
    fn parse_wh(spec: &str) -> Option<(u32, u32)> {
        let wh = spec.split('@').next()?;
        let mut parts = wh.splitn(2, 'x');
        let w: u32 = parts.next()?.trim().parse().ok()?;
        let h: u32 = parts.next()?.trim().parse().ok()?;
        if w > 0 && h > 0 { Some((w, h)) } else { None }
    }

    // If a non-keyword mode_spec was provided and is parseable, use its dimensions.
    let (raw_w, raw_h) = if let Some(spec) = mode_spec {
        if let Some((w, h)) = parse_wh(spec) {
            (w, h)
        } else {
            // "preferred" / "highres" / unparseable keyword — fall back to monitor struct
            match monitor.preferred_mode.or(monitor.current_mode) {
                Some(m) => (m.width, m.height),
                None => (1920, 1080),
            }
        }
    } else {
        match monitor.preferred_mode.or(monitor.current_mode) {
            Some(m) => (m.width, m.height),
            None => (1920, 1080),
        }
    };

    let (oriented_w, oriented_h) = if transform.is_rotated_90_or_270() {
        (raw_h, raw_w)
    } else {
        (raw_w, raw_h)
    };

    let safe_scale = if scale <= 0.0 { 1.0 } else { scale };
    let logical_w = ((oriented_w as f32) / safe_scale).round() as i32;
    let logical_h = ((oriented_h as f32) / safe_scale).round() as i32;
    (logical_w.max(1), logical_h.max(1))
}

/// 1. INTERNAL ONLY:
/// - Anchor internal panel at `0x0`.
/// - Evacuate all workspaces from external monitors back to internal panel.
/// - Disable all external monitors.
fn plan_internal_only(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
) -> Result<LayoutPlan, DisplayError> {
    let internal = snapshot
        .internal_monitor()
        .ok_or(DisplayError::InternalMonitorNotFound)?;

    let (mode_spec, scale, transform, vrr, bitdepth) = resolve_monitor_params(internal, config);

    let enable_configs = vec![TargetMonitorConfig {
        name: internal.name.clone(),
        enabled: true,
        mode_spec,
        position: Position::ORIGIN,
        scale,
        transform,
        mirror_source: None,
        vrr,
        bitdepth,
    }];

    let mut disable_configs = Vec::new();
    for ext in snapshot.external_monitors() {
        disable_configs.push(TargetMonitorConfig::disabled(&ext.name));
    }

    Ok(LayoutPlan {
        mode: ProjectionMode::InternalOnly,
        primary_monitor: internal.name.clone(),
        enable_configs,
        workspace_migrations: Vec::new(),
        disable_configs,
        hold_lid_inhibit: false,
        xwayland_zero_scaling: config.xwayland_force_zero_scaling,
    })
}

/// 2. EXTERNAL ONLY (Windows "Second screen only" / macOS Clamshell):
fn plan_external_only(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
    direction: ExtendDirection,
) -> Result<LayoutPlan, DisplayError> {
    let externals = snapshot.external_monitors();
    if externals.is_empty() {
        return Err(DisplayError::ExternalMonitorNotFound);
    }

    let primary_ext = externals[0];
    let mut enable_configs = Vec::new();
    let mut cursor_x = 0i32;
    let mut cursor_y = 0i32;

    for (idx, ext) in externals.iter().enumerate() {
        let (mode_spec, scale, transform, vrr, bitdepth) = resolve_monitor_params(ext, config);
        let (w, h) = planned_logical_size_with_spec(ext, scale, transform, Some(&mode_spec));

        let pos = if idx == 0 {
            Position::ORIGIN
        } else {
            match direction {
                ExtendDirection::Right => {
                    let p = Position::new(cursor_x, 0);
                    cursor_x += w;
                    p
                }
                ExtendDirection::Left => {
                    cursor_x -= w;
                    Position::new(cursor_x, 0)
                }
                ExtendDirection::Below => {
                    let p = Position::new(0, cursor_y);
                    cursor_y += h;
                    p
                }
                ExtendDirection::Above => {
                    cursor_y -= h;
                    Position::new(0, cursor_y)
                }
            }
        };

        if idx == 0 {
            cursor_x += w;
            cursor_y += h;
        }

        enable_configs.push(TargetMonitorConfig {
            name: ext.name.clone(),
            enabled: true,
            mode_spec,
            position: pos,
            scale,
            transform,
            mirror_source: None,
            vrr,
            bitdepth,
        });
    }

    let mut disable_configs = Vec::new();
    if let Some(internal) = snapshot.internal_monitor() {
        disable_configs.push(TargetMonitorConfig::disabled(&internal.name));
    }

    normalize_positions(&mut enable_configs);

    Ok(LayoutPlan {
        mode: ProjectionMode::ExternalOnly,
        primary_monitor: primary_ext.name.clone(),
        enable_configs,
        workspace_migrations: Vec::new(),
        disable_configs,
        hold_lid_inhibit: true,
        xwayland_zero_scaling: config.xwayland_force_zero_scaling,
    })
}

/// 3. EXTEND:
/// - Keep internal display enabled and place external display(s) in `direction` (`Right`, `Left`, `Above`, `Below`)
///   with configurable `edge_alignment` (`Top`, `Center`, `Bottom`).
fn plan_extend(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
    direction: ExtendDirection,
) -> Result<LayoutPlan, DisplayError> {
    let Some(internal) = snapshot.internal_monitor() else {
        return plan_external_only(snapshot, config, direction);
    };
    let externals = snapshot.external_monitors();
    if externals.is_empty() {
        return plan_internal_only(snapshot, config);
    }

    let (int_mode, int_scale, int_transform, int_vrr, int_bitdepth) =
        resolve_monitor_params(internal, config);
    let (int_w, int_h) =
        planned_logical_size_with_spec(internal, int_scale, int_transform, Some(&int_mode));

    let mut enable_configs = Vec::new();
    enable_configs.push(TargetMonitorConfig {
        name: internal.name.clone(),
        enabled: true,
        mode_spec: int_mode,
        position: Position::ORIGIN,
        scale: int_scale,
        transform: int_transform,
        mirror_source: None,
        vrr: int_vrr,
        bitdepth: int_bitdepth,
    });

    let mut offset_right = int_w;
    let mut offset_left = 0i32;
    let mut offset_below = int_h;
    let mut offset_above = 0i32;

    for ext in &externals {
        let (ext_mode, ext_scale, ext_transform, ext_vrr, ext_bitdepth) =
            resolve_monitor_params(ext, config);
        let (ext_w, ext_h) =
            planned_logical_size_with_spec(ext, ext_scale, ext_transform, Some(&ext_mode));

        let aligned_y = match config.edge_alignment {
            EdgeAlignment::Top => 0,
            EdgeAlignment::Center => (int_h - ext_h) / 2,
            EdgeAlignment::Bottom => int_h - ext_h,
        };
        let aligned_x = match config.edge_alignment {
            EdgeAlignment::Top => 0,
            EdgeAlignment::Center => (int_w - ext_w) / 2,
            EdgeAlignment::Bottom => int_w - ext_w,
        };

        let pos = match direction {
            ExtendDirection::Right => {
                let p = Position::new(offset_right, aligned_y);
                offset_right += ext_w;
                p
            }
            ExtendDirection::Left => {
                offset_left -= ext_w;
                Position::new(offset_left, aligned_y)
            }
            ExtendDirection::Below => {
                let p = Position::new(aligned_x, offset_below);
                offset_below += ext_h;
                p
            }
            ExtendDirection::Above => {
                offset_above -= ext_h;
                Position::new(aligned_x, offset_above)
            }
        };

        enable_configs.push(TargetMonitorConfig {
            name: ext.name.clone(),
            enabled: true,
            mode_spec: ext_mode,
            position: pos,
            scale: ext_scale,
            transform: ext_transform,
            mirror_source: None,
            vrr: ext_vrr,
            bitdepth: ext_bitdepth,
        });
    }

    normalize_positions(&mut enable_configs);

    Ok(LayoutPlan {
        mode: ProjectionMode::Extend,
        primary_monitor: internal.name.clone(),
        enable_configs,
        workspace_migrations: Vec::new(),
        disable_configs: Vec::new(),
        hold_lid_inhibit: true,
        xwayland_zero_scaling: config.xwayland_force_zero_scaling,
    })
}

/// 4. MIRROR:
/// - Enables primary/internal display at `0x0`.
/// - Configures external display(s) at `0x0` with `mirror, <internal_name>` and matched common resolution.
fn plan_mirror(
    snapshot: &HardwareSnapshot,
    config: &DisplayConfigStore,
) -> Result<LayoutPlan, DisplayError> {
    let internal = snapshot
        .internal_monitor()
        .ok_or(DisplayError::InternalMonitorNotFound)?;
    let externals = snapshot.external_monitors();
    if externals.is_empty() {
        return plan_internal_only(snapshot, config);
    }

    let (int_mode, int_scale, int_transform, int_vrr, int_bitdepth) =
        resolve_monitor_params(internal, config);

    let mut enable_configs = Vec::new();
    enable_configs.push(TargetMonitorConfig {
        name: internal.name.clone(),
        enabled: true,
        mode_spec: int_mode,
        position: Position::ORIGIN,
        scale: int_scale,
        transform: int_transform,
        mirror_source: None,
        vrr: int_vrr,
        bitdepth: int_bitdepth,
    });

    for ext in &externals {
        let mode_spec = find_best_common_mirror_mode(internal, ext)
            .map(|m| m.to_hyprland_mode())
            .or_else(|| ext.preferred_mode.map(|m| m.to_hyprland_mode()))
            .unwrap_or_else(|| "preferred".to_string());

        enable_configs.push(TargetMonitorConfig {
            name: ext.name.clone(),
            enabled: true,
            mode_spec,
            position: Position::ORIGIN,
            scale: 1.0,
            transform: Transform::Normal,
            mirror_source: Some(internal.name.clone()),
            vrr: 0,
            bitdepth: 8,
        });
    }

    Ok(LayoutPlan {
        mode: ProjectionMode::Mirror,
        primary_monitor: internal.name.clone(),
        enable_configs,
        workspace_migrations: Vec::new(),
        disable_configs: Vec::new(),
        hold_lid_inhibit: true,
        xwayland_zero_scaling: config.xwayland_force_zero_scaling,
    })
}

/// Shifts all planned monitor coordinates so the bounding box starts at `(0, 0)` with zero negative coordinates.
pub fn normalize_positions(configs: &mut [TargetMonitorConfig]) {
    let unmirrored: Vec<&TargetMonitorConfig> = configs
        .iter()
        .filter(|c| c.enabled && c.mirror_source.is_none())
        .collect();
    if unmirrored.is_empty() {
        return;
    }

    let min_x = unmirrored.iter().map(|c| c.position.x).min().unwrap_or(0);
    let min_y = unmirrored.iter().map(|c| c.position.y).min().unwrap_or(0);

    for cfg in configs.iter_mut() {
        if !cfg.enabled || cfg.mirror_source.is_some() {
            cfg.position = Position::ORIGIN;
        } else {
            cfg.position.x -= min_x;
            cfg.position.y -= min_y;
        }
    }
}
