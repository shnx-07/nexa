//! Central Display Manager (`manager.rs`)
//!
//! The single orchestration point that ties together all display subsystem modules.
//! Consumes `DisplayEvent`s from `events.rs`, computes `LayoutPlan`s via `planner.rs`,
//! validates them in `safety.rs`, and atomically applies them through `backend.rs`.
//!
//! ## Concurrency model
//!
//! - A single `Mutex<()>` (`op_lock`) serializes all plan executions so that
//!   concurrent hotplug events and user CLI requests cannot race against each other.
//! - The shared `HardwareSnapshot` is held under its own `Mutex` so callers can
//!   inspect the last known state without acquiring the heavy op-lock.
//! - The shared `DisplayConfigStore` is held under its own `Mutex` for the same reason.
//!
//! ## Feedback-loop suppression
//!
//! Applying a layout emits `monitoradded`/`monitorremoved` events from Hyprland itself.
//! To prevent those from retriggering the manager, every successful apply sets
//! `suppress_until = Instant::now() + SUPPRESS_WINDOW`. Events that arrive before that
//! deadline are silently discarded. A `ForceRefresh` always bypasses suppression.
//!
//! ## Clamshell persistence policy
//!
//! A clamshell transition (lid closed → ExternalOnly) is triggered automatically and
//! must NOT overwrite the user's saved topology profile. Only explicit `UserModeRequested`
//! events call `record_successful_topology`.

use crate::display::backend;
use crate::display::config::DisplayConfigStore;
use crate::display::events::spawn_event_listener;
use crate::display::model::{
    DisplayError, DisplayEvent, ExtendDirection, HardwareSnapshot, LayoutPlan, LidState,
    ProjectionMode,
};
use crate::display::planner::build_layout_plan;
use crate::display::safety::{
    build_emergency_fallback_plan, select_failsafe_monitor_name, validate_plan,
    verify_applied_state,
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// Persisted rollback state for the 15-second auto-revert watchdog.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PendingRollbackState {
    pub token: String,
    pub created_ms: u64,
    pub baseline_plan: LayoutPlan,
    pub pending_plan: LayoutPlan,
}

/// How long after a successful apply to suppress hotplug feedback events.
const SUPPRESS_WINDOW: Duration = Duration::from_millis(1200);

/// How long to wait for the compositor to settle before verifying applied state.
const SETTLE_DELAY: Duration = Duration::from_millis(350);

/// Maximum number of verify retries after an apply.
const VERIFY_RETRIES: u32 = 3;

// ---------------------------------------------------------------------------
// DisplayManager
// ---------------------------------------------------------------------------

pub struct DisplayManager {
    config_path: PathBuf,
    store: Arc<Mutex<DisplayConfigStore>>,
    snapshot: Arc<Mutex<HardwareSnapshot>>,
    /// Serializes every plan-execution so concurrent events cannot race.
    op_lock: Mutex<()>,
    /// Suppress monitoradded/monitorremoved feedback until this instant.
    suppress_until: Mutex<Instant>,
    /// True if a hotplug/lid/power change occurred while `WlSessionLock` was active
    /// and needs clean reconciliation immediately upon session unlock.
    pending_locked_reconcile: Mutex<bool>,
}

impl DisplayManager {
    /// Creates a new `DisplayManager`, loading persistent config from disk.
    pub fn new(config_path: &Path) -> Result<Arc<Self>, DisplayError> {
        let store = DisplayConfigStore::load_from_path(config_path)?;
        let snapshot = backend::capture_snapshot_auto()?;

        Ok(Arc::new(Self {
            config_path: config_path.to_path_buf(),
            store: Arc::new(Mutex::new(store)),
            snapshot: Arc::new(Mutex::new(snapshot)),
            op_lock: Mutex::new(()),
            suppress_until: Mutex::new(Instant::now()),
            pending_locked_reconcile: Mutex::new(false),
        }))
    }

    // ---------------------------------------------------------------------------
    // Background event loop
    // ---------------------------------------------------------------------------

    /// Spawns the background event-listening threads and begins processing events.
    ///
    /// This method blocks the calling thread indefinitely (intended to be run in its own
    /// `std::thread` or as the daemon main loop). The loop only exits when the event
    /// channel closes, which should not happen under normal operation.
    pub fn run_background_loop(self: Arc<Self>) {
        let rx = spawn_event_listener();

        for event in rx {
            if let Err(e) = self.handle_event(event) {
                eprintln!("[NexaDisplay] Event handling error: {e}");
            }
        }

        eprintln!("[NexaDisplay] Event channel closed; manager shutting down.");
    }

    // ---------------------------------------------------------------------------
    // Event handling
    // ---------------------------------------------------------------------------

    /// Routes a single `DisplayEvent` to the correct handler.
    ///
    /// `HotplugChanged`, `LidChanged`, and `PowerChanged` may be suppressed during the
    /// post-apply quiet window. `ForceRefresh` and `UserModeRequested` always proceed.
    pub fn handle_event(&self, event: DisplayEvent) -> Result<(), DisplayError> {
        match &event {
            // ForceRefresh always bypasses suppression (snapshot reconciliation at startup
            // and after config reload).
            DisplayEvent::ForceRefresh => {
                return self.reconcile_from_hardware(false);
            }

            // User explicitly requested a mode change → always proceed, always persist.
            DisplayEvent::UserModeRequested { mode, direction } => {
                return self.apply_mode(*mode, *direction);
            }

            // Session lock transitions:
            // When unlocking (`locked == false`), immediately apply any deferred hotplug reconciliation!
            DisplayEvent::SessionLockChanged(locked) => {
                if let Ok(mut snap) = self.snapshot.lock() {
                    snap.session_locked = *locked;
                }
                if !locked {
                    let should_reconcile = self
                        .pending_locked_reconcile
                        .lock()
                        .map(|mut flag| {
                            let was = *flag;
                            *flag = false;
                            was
                        })
                        .unwrap_or(false);
                    if should_reconcile {
                        eprintln!(
                            "[NexaDisplay] Session unlocked — reconciling deferred hotplug topology."
                        );
                        return self.reconcile_from_hardware(false);
                    }
                }
                return Ok(());
            }

            // All other events (HotplugChanged, LidChanged, PowerChanged) may be suppressed.
            _ => {}
        }

        // Check suppression window.
        let suppress_until = *self.suppress_until.lock().unwrap();
        if Instant::now() < suppress_until {
            return Ok(());
        }

        // Detect lid-close to set the clamshell flag so we don't persist the auto-mode.
        let is_clamshell = matches!(&event, DisplayEvent::LidChanged(LidState::Closed));

        // Re-read hardware and reconcile.
        self.reconcile_from_hardware(is_clamshell)
    }

    // ---------------------------------------------------------------------------
    // Core execution lifecycle
    // ---------------------------------------------------------------------------

    /// Re-reads hardware state from Hyprland + sysfs, then computes and applies the
    /// correct layout plan according to the current config and hardware topology.
    ///
    /// Set `is_clamshell` to `true` when the trigger was an automatic lid-close event;
    /// that prevents the resulting mode from being persisted to the topology profile.
    fn reconcile_from_hardware(&self, is_clamshell: bool) -> Result<(), DisplayError> {
        // 1. Always read live session lock state + fresh hardware snapshot
        let session_locked = backend::is_session_locked();
        let snapshot = backend::capture_snapshot(session_locked)?;

        if let Ok(mut guard) = self.snapshot.lock() {
            *guard = snapshot.clone();
        }

        // 2. LOCK-SESSION HOTPLUG / HOT-UNPLUG CRASH PROTECTION:
        //    While `WlSessionLock` is active:
        //    - NEVER run full topology rearrangements, `display.json` writes, or wallpaper restarts.
        //    - Queue `pending_locked_reconcile = true` so unlock reconciles cleanly.
        //    - CRITICAL FAILSAFE: If hot-unplugging left ZERO active independent displays
        //      (e.g. dock unplugged while locked in Clamshell / ExternalOnly mode),
        //      immediately revive the internal/fallback display so `WlSessionLock` keeps a live surface!
        if session_locked {
            if let Ok(mut pending) = self.pending_locked_reconcile.lock() {
                *pending = true;
            }

            let active_independent = snapshot
                .monitors
                .iter()
                .filter(|m| {
                    m.enabled_in_compositor
                        && m.connected_in_drm
                        && !m.is_ghost
                        && m.mirror_of.is_none()
                })
                .count();

            if active_independent == 0 {
                eprintln!(
                    "[NexaDisplay] LOCKED FAILSAFE: 0 active displays after hot-unplug while locked! Reviving fallback display..."
                );
                let _guard = self.op_lock.lock().unwrap();
                let rescue = build_emergency_fallback_plan(Some(&snapshot));
                {
                    let mut sup = self.suppress_until.lock().unwrap();
                    *sup = Instant::now() + SUPPRESS_WINDOW;
                }
                let _ = backend::apply_layout_plan_with_options(&rescue, false, false);
            } else {
                eprintln!(
                    "[NexaDisplay] Session is locked ({active_independent} active output(s)); deferring full hotplug layout until unlock."
                );
            }
            return Ok(());
        }

        // 3. Reload store from disk in case UI updated preferences/topologies since daemon started
        if let Ok(fresh_store) = DisplayConfigStore::load_from_path(&self.config_path) {
            if let Ok(mut s) = self.store.lock() {
                *s = fresh_store;
            }
        }

        // 4. Build layout plan
        let (plan, direction) = {
            let store = self.store.lock().unwrap();
            let dir = store.resolve_desired_mode(&snapshot).1;
            let plan = build_layout_plan(&snapshot, &store, None, None)?;
            (plan, dir)
        };
        let mode = plan.mode;

        // 5. Validate and execute (auto-reconcile does NOT overwrite user's saved TopologyProfile)
        self.execute_plan_internal(plan, &snapshot, mode, direction, false)?;

        // 6. Recover any USB-C / DisplayPort link-training mode drift after hotplug
        let intended: HashMap<String, String> = {
            let store = self.store.lock().unwrap();
            let mut map = HashMap::new();
            for m in &snapshot.monitors {
                if let Some(pref) = store.preference_for_monitor(m) {
                    if let Some(ref spec) = pref.preferred_mode_spec {
                        map.insert(m.name.clone(), spec.clone());
                    }
                }
            }
            map
        };
        let _ = crate::display::settle::settle_modes(&intended, &[], 2, false);
        let _ = is_clamshell;
        Ok(())
    }

    /// Handles an explicit user-requested mode change.
    ///
    /// Differs from `reconcile_from_hardware` in that:
    /// - The requested mode is passed directly (bypasses `resolve_desired_mode`).
    /// - On success, the topology is persisted to the config file.
    pub fn apply_mode(
        &self,
        mode: ProjectionMode,
        direction: Option<ExtendDirection>,
    ) -> Result<(), DisplayError> {
        let session_locked = self
            .snapshot
            .lock()
            .map(|s| s.session_locked)
            .unwrap_or(false);
        let snapshot = backend::capture_snapshot(session_locked)?;

        if let Ok(mut guard) = self.snapshot.lock() {
            *guard = snapshot.clone();
        }

        let resolved_direction = direction.unwrap_or_else(|| {
            self.store
                .lock()
                .map(|s| s.default_extend_direction)
                .unwrap_or_default()
        });

        let plan = {
            let store = self.store.lock().unwrap();
            build_layout_plan(&snapshot, &store, Some(mode), Some(resolved_direction))?
        };

        // User-initiated → always persist.
        self.execute_plan_internal(plan, &snapshot, mode, resolved_direction, true)
    }

    /// Redoes physical DPI autoscale across all displays.
    /// If `force_dpi` is true, clears any previous manual scale override for currently connected displays.
    pub fn autoscale(&self, force_dpi: bool) -> Result<(), DisplayError> {
        let snapshot = backend::capture_snapshot(false)?;
        if force_dpi {
            let mut store = self.store.lock().unwrap();
            for m in &snapshot.monitors {
                let id = m.identity.mon_id(&m.name);
                store.monitor_preferences.remove(&id);
                if !m.identity.edid_hash.is_empty() {
                    store.monitor_preferences.remove(&m.identity.edid_hash);
                }
            }
            let _ = store.save_to_path(&self.config_path);
        }

        let (mode, dir) = {
            let store = self.store.lock().unwrap();
            store.resolve_desired_mode(&snapshot)
        };

        self.apply_mode(mode, Some(dir))
    }

    /// Core execution pipeline: validate → acquire op-lock → apply → verify → persist.
    fn execute_plan_internal(
        &self,
        plan: LayoutPlan,
        snapshot: &HardwareSnapshot,
        mode: ProjectionMode,
        direction: ExtendDirection,
        persist_profile: bool,
    ) -> Result<(), DisplayError> {
        // Step 1: Pre-flight validation (pure, no I/O)
        validate_plan(&plan, snapshot)?;

        // Step 2: Acquire op-lock — serialise execution, prevent concurrent races
        let _guard = self.op_lock.lock().unwrap();

        // Step 3: Lid inhibition
        backend::set_lid_inhibit_active(plan.hold_lid_inhibit);

        // Step 4: Set suppression window BEFORE applying so immediate socket2 events are suppressed
        {
            let mut sup = self.suppress_until.lock().unwrap();
            *sup = Instant::now() + SUPPRESS_WINDOW;
        }

        // Step 5: Apply the layout
        backend::apply_layout_plan(&plan)?;

        // Step 6: Wait for compositor to settle, then verify applied state with retry
        let post_snapshot = match self.verify_with_retry(snapshot.session_locked, &plan, VERIFY_RETRIES) {
            Ok(s) => s,
            Err(verify_err) => {
                eprintln!("[NexaDisplay] Post-apply verification failed ({verify_err}); triggering emergency fallback!");
                self.execute_emergency_fallback_unlocked();
                return Err(verify_err);
            }
        };

        if let Ok(mut guard) = self.snapshot.lock() {
            *guard = post_snapshot.clone();
        }

        // Step 7: Persist topology ONLY for explicit user requests (never on clamshell/hotplug auto-triggers)
        if persist_profile && !post_snapshot.session_locked {
            let mut store = self.store.lock().unwrap();
            store.record_successful_topology(&post_snapshot, mode, direction);
            if let Err(e) = store.save_to_path(&self.config_path) {
                eprintln!("[NexaDisplay] Failed to persist config: {e}");
            }
        }

        eprintln!(
            "[NexaDisplay] Applied mode={mode} direction={direction:?} persist={persist_profile}"
        );
        Ok(())
    }

    /// Waits for the compositor to settle, then verifies the applied state.
    /// Retries up to `max_retries` times with a fixed `SETTLE_DELAY` between attempts.
    fn verify_with_retry(
        &self,
        session_locked: bool,
        plan: &LayoutPlan,
        max_retries: u32,
    ) -> Result<HardwareSnapshot, DisplayError> {
        let mut last_err = DisplayError::IpcError("verify never ran".into());

        for attempt in 0..=max_retries {
            std::thread::sleep(SETTLE_DELAY);

            match backend::capture_snapshot(session_locked) {
                Ok(snap) => match verify_applied_state(&snap, plan) {
                    Ok(()) => return Ok(snap),
                    Err(e) => {
                        eprintln!(
                            "[NexaDisplay] Verify attempt {}/{max_retries} failed: {e}",
                            attempt + 1
                        );
                        last_err = e;
                    }
                },
                Err(e) => {
                    eprintln!(
                        "[NexaDisplay] Snapshot attempt {}/{max_retries} failed: {e}",
                        attempt + 1
                    );
                    last_err = e;
                }
            }
        }

        Err(last_err)
    }

    // ---------------------------------------------------------------------------
    // Emergency fallback
    // ---------------------------------------------------------------------------

    /// Executes the emergency fallback plan in a best-effort manner.
    pub fn execute_emergency_fallback(&self) {
        let _guard = self.op_lock.lock().ok();
        self.execute_emergency_fallback_unlocked();
    }

    fn execute_emergency_fallback_unlocked(&self) {
        let locked = backend::is_session_locked();
        let snapshot = backend::capture_snapshot(locked).ok();
        let fallback_plan = build_emergency_fallback_plan(snapshot.as_ref());

        eprintln!(
            "[NexaDisplay] Executing emergency fallback plan on '{}'…",
            fallback_plan.primary_monitor
        );

        backend::set_lid_inhibit_active(false);

        if let Err(e) = backend::apply_layout_plan_with_options(&fallback_plan, !locked, !locked) {
            let drm_names: Vec<String> = backend::scan_drm_connectors()
                .into_iter()
                .filter(|c| c.connected)
                .map(|c| c.name)
                .collect();
            let rescue_name = select_failsafe_monitor_name(snapshot.as_ref(), &drm_names);
            eprintln!(
                "[NexaDisplay] Emergency apply failed ({e}); forcing direct enable on '{rescue_name}'…"
            );

            let _ = backend::hyprctl_command(&format!(
                r#"eval hl.monitor({{ output = "{rescue_name}", disabled = false, mode = "preferred", position = "0x0", scale = 1.0, transform = 0 }})"#,
            ));
            let _ = backend::hyprctl_command(&format!(
                "keyword monitor {rescue_name},preferred,0x0,1"
            ));
        }

        if let Ok(mut sup) = self.suppress_until.lock() {
            *sup = Instant::now();
        }
    }

    // ---------------------------------------------------------------------------
    // Inspection helpers (for CLI / IPC query commands)
    // ---------------------------------------------------------------------------

    /// Returns a clone of the last known `HardwareSnapshot`.
    pub fn last_snapshot(&self) -> HardwareSnapshot {
        self.snapshot.lock().map(|s| s.clone()).unwrap_or_default()
    }

    /// Returns the current resolved `(ProjectionMode, ExtendDirection)` for the active topology.
    pub fn current_mode(&self) -> (ProjectionMode, ExtendDirection) {
        let snap = self.last_snapshot();
        self.store
            .lock()
            .map(|s| s.resolve_desired_mode(&snap))
            .unwrap_or_default()
    }

    /// Returns `true` if the display manager is currently suppressing feedback events.
    pub fn is_suppressing(&self) -> bool {
        self.suppress_until
            .lock()
            .map(|t| Instant::now() < *t)
            .unwrap_or(false)
    }
}

// ---------------------------------------------------------------------------
// 15-Second Backend Auto-Revert Watchdog & Clamshell Lid Coordination
// ---------------------------------------------------------------------------

/// Captures a live `LayoutPlan` representing the current active Hyprland monitor state
/// so an unconfirmed mode/layout change can be rolled back cleanly even on black screen.
pub fn capture_baseline_plan_from_snapshot(
    snapshot: &HardwareSnapshot,
    store: &DisplayConfigStore,
) -> LayoutPlan {
    let mut enable_configs = Vec::new();
    let mut disable_configs = Vec::new();
    let mut primary_monitor = String::new();

    for m in &snapshot.monitors {
        if !m.connected_in_drm || m.is_ghost {
            continue;
        }
        if m.enabled_in_compositor {
            let pref = store.preference_for_monitor(m);
            let mode_spec = m
                .current_mode
                .or(m.preferred_mode)
                .map(|cm| cm.to_hyprland_mode())
                .unwrap_or_else(|| "preferred".to_string());
            let vrr = pref.map(|p| p.vrr).unwrap_or(u8::from(m.vrr));
            let bitdepth = pref.map(|p| p.bitdepth).unwrap_or(8);
            if primary_monitor.is_empty()
                || (m.position == crate::display::model::Position::ORIGIN && m.mirror_of.is_none())
            {
                primary_monitor = m.name.clone();
            }
            enable_configs.push(crate::display::model::TargetMonitorConfig {
                name: m.name.clone(),
                enabled: true,
                mode_spec,
                position: m.position,
                scale: if m.scale <= 0.0 { 1.0 } else { m.scale },
                transform: m.transform,
                mirror_source: m.mirror_of.clone(),
                vrr,
                bitdepth,
            });
        } else {
            disable_configs.push(crate::display::model::TargetMonitorConfig::disabled(&m.name));
        }
    }

    crate::display::planner::normalize_positions(&mut enable_configs);
    if primary_monitor.is_empty() {
        primary_monitor = enable_configs
            .first()
            .map(|c| c.name.clone())
            .unwrap_or_else(|| select_failsafe_monitor_name(Some(snapshot), &[]));
    }

    LayoutPlan {
        mode: ProjectionMode::Extend,
        primary_monitor,
        enable_configs,
        workspace_migrations: Vec::new(),
        disable_configs,
        hold_lid_inhibit: !snapshot.external_monitors().is_empty(),
        xwayland_zero_scaling: store.xwayland_force_zero_scaling,
    }
}

/// Arms the 15-second Rust rollback watchdog by writing `display_rollback.json` and spawning
/// a detached `nexad display internal-watchdog <token> <secs>` process.
pub fn arm_rollback_watchdog(
    baseline_plan: LayoutPlan,
    pending_plan: LayoutPlan,
    timeout_secs: u64,
) -> Result<String, DisplayError> {
    let created_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64;
    let token = format!("{created_ms}_{}", std::process::id());
    let state = PendingRollbackState {
        token: token.clone(),
        created_ms,
        baseline_plan,
        pending_plan,
    };

    let path = DisplayConfigStore::rollback_state_path();
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let payload = serde_json::to_string_pretty(&state)
        .map_err(|e| DisplayError::ConfigIoError(format!("Rollback serialize error: {e}")))?;
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, payload)
        .and_then(|_| fs::rename(&tmp, &path))
        .map_err(|e| DisplayError::ConfigIoError(format!("Rollback write error: {e}")))?;

    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_str) = exe.to_str() {
            let secs_str = timeout_secs.to_string();
            let _ = crate::hyprland::autostart::spawn_detached(
                exe_str,
                &["display", "internal-watchdog", &token, &secs_str],
                &[],
            );
        }
    }

    Ok(token)
}

/// Confirms a pending display change, disarming the 15s watchdog and persisting cold-boot Lua.
pub fn confirm_pending_changes(config_path: &Path) -> Result<bool, DisplayError> {
    let path = DisplayConfigStore::rollback_state_path();
    if !path.exists() {
        return Ok(false);
    }
    let raw = fs::read_to_string(&path).ok();
    let _ = fs::remove_file(&path);

    if let Some(txt) = raw {
        if let Ok(state) = serde_json::from_str::<PendingRollbackState>(&txt) {
            if let Ok(snap) = backend::capture_snapshot_auto() {
                let _ = crate::display::persistence::persist_hyprland_layout(
                    &state.pending_plan,
                    &snap,
                );
                let mut store = DisplayConfigStore::load_from_path(config_path).unwrap_or_default();
                store.record_custom_plan(&snap, &state.pending_plan);
                let _ = store.save_to_path(config_path);
            }
        }
    }
    Ok(true)
}

/// Immediately reverts an unconfirmed display change back to its pre-apply baseline.
pub fn revert_pending_changes(config_path: &Path) -> Result<bool, DisplayError> {
    let path = DisplayConfigStore::rollback_state_path();
    if !path.exists() {
        return Ok(false);
    }
    let raw = fs::read_to_string(&path)
        .map_err(|e| DisplayError::ConfigIoError(format!("Failed reading rollback state: {e}")))?;
    let _ = fs::remove_file(&path);

    let state: PendingRollbackState = serde_json::from_str(&raw)
        .map_err(|e| DisplayError::ConfigParseError(format!("Invalid rollback state: {e}")))?;

    backend::apply_layout_plan(&state.baseline_plan)?;
    if let Ok(snap) = backend::capture_snapshot_auto() {
        let mut store = DisplayConfigStore::load_from_path(config_path).unwrap_or_default();
        store.record_custom_plan(&snap, &state.baseline_plan);
        let _ = store.save_to_path(config_path);
    }
    Ok(true)
}

/// Background 15-second watchdog executed by `nexad display internal-watchdog <token> <secs>`.
/// Automatically reverts the display layout if the user could not confirm (e.g. black screen).
pub fn run_rollback_watchdog(token: &str, timeout_secs: u64) {
    let path = DisplayConfigStore::rollback_state_path();
    let steps = (timeout_secs.clamp(3, 60) * 4) as usize;

    for _ in 0..steps {
        std::thread::sleep(Duration::from_millis(250));
        let Ok(raw) = fs::read_to_string(&path) else {
            // Confirmed or manually reverted!
            return;
        };
        let Ok(state) = serde_json::from_str::<PendingRollbackState>(&raw) else {
            return;
        };
        if state.token != token {
            // Superseded by a newer apply request!
            return;
        }
    }

    // Timeout expired with matching unconfirmed token -> auto-revert!
    let Ok(raw) = fs::read_to_string(&path) else {
        return;
    };
    let Ok(state) = serde_json::from_str::<PendingRollbackState>(&raw) else {
        return;
    };
    if state.token != token {
        return;
    }

    let _ = fs::remove_file(&path);
    eprintln!(
        "[NexaDisplay] 15s confirmation timeout expired (token={token}) — automatically reverting to safe baseline!"
    );
    if let Err(e) = backend::apply_layout_plan(&state.baseline_plan) {
        eprintln!("[NexaDisplay] Baseline rollback failed ({e}); running emergency fallback!");
        let config_path = DisplayConfigStore::default_config_path();
        if let Ok(mgr) = DisplayManager::new(&config_path) {
            mgr.execute_emergency_fallback();
        }
    }
}

/// Coordinated clamshell lid handler invoked by `hyprland/idle.rs` so lid-close evacuates
/// workspaces safely and lid-open restores the exact saved 2D layout, scale, and rotation.
pub fn handle_clamshell_lid_transition(closed: bool) -> Result<(), DisplayError> {
    let config_path = DisplayConfigStore::default_config_path();
    let mgr = DisplayManager::new(&config_path)?;
    mgr.handle_event(DisplayEvent::LidChanged(if closed {
        LidState::Closed
    } else {
        LidState::Open
    }))
}
