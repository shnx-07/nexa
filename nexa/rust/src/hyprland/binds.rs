use super::{dispatch, query_json};
use serde::{Deserialize, Serialize};
use std::env;
use std::fs::{self, File, OpenOptions};
use std::path::PathBuf;
use std::thread;
use std::time::Duration;

#[derive(Debug, Deserialize, Clone)]
pub struct HyprClientRef {
    pub address: String,
    pub class: String,
    pub title: String,
    pub workspace: WorkspaceRef,
    #[serde(default)]
    pub floating: bool,
    #[serde(default)]
    pub at: Vec<i32>,
    #[serde(default)]
    pub size: Vec<i32>,
}

#[derive(Debug, Deserialize, Clone, Default)]
pub struct WorkspaceRef {
    #[serde(default)]
    pub id: i32,
    #[serde(default)]
    pub name: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct ActiveWindowRef {
    pub address: String,
    #[serde(default)]
    pub workspace: Option<WorkspaceRef>,
}

#[derive(Debug, Deserialize, Default)]
pub struct CursorPosRef {
    #[serde(default)]
    pub x: i32,
    #[serde(default)]
    pub y: i32,
}

fn default_scale() -> f64 {
    1.0
}

#[derive(Debug, Deserialize, Default, Clone)]
pub struct MonitorRef {
    pub id: i32,
    pub name: String,
    #[serde(default)]
    pub x: i32,
    #[serde(default)]
    pub y: i32,
    #[serde(default)]
    pub width: i32,
    #[serde(default)]
    pub height: i32,
    #[serde(default = "default_scale")]
    pub scale: f64,
    #[serde(default)]
    pub transform: u8,
    #[serde(default)]
    pub focused: bool,
    #[serde(rename = "specialWorkspace", default)]
    pub special_workspace: Option<WorkspaceRef>,
    /// The regular workspace underneath any visible special workspace.
    #[serde(rename = "activeWorkspace", default)]
    pub active_workspace: Option<WorkspaceRef>,
}

impl MonitorRef {
    /// Returns logical dimensions after dividing by display scale and
    /// swapping axes for 90°/270° rotated (including flipped) transforms.
    pub fn logical_size(&self) -> (i32, i32) {
        let safe_scale = if self.scale.is_finite() && self.scale > 0.0 {
            self.scale
        } else {
            1.0
        };
        let lw = (self.width as f64 / safe_scale).round() as i32;
        let lh = (self.height as f64 / safe_scale).round() as i32;
        if self.transform & 1 != 0 {
            (lh.max(1), lw.max(1))
        } else {
            (lw.max(1), lh.max(1))
        }
    }
}

#[derive(Debug, Serialize, Deserialize, Default)]
#[serde(default)]
struct ScratchpadState {
    last_active_terminal: Option<String>,
    last_active_files: Option<String>,
    last_active_music: Option<String>,
    last_cursor_terminal: Option<(i32, i32)>,
    last_cursor_files: Option<(i32, i32)>,
    last_cursor_music: Option<(i32, i32)>,
    /// Which scratchpad we opened and have not yet restored focus for.
    active_kind: Option<String>,
    /// Address of the window that *owns* each scratchpad (kitty / the file manager / music player).
    /// Anything else that shows up in the special workspace is not part of the scratchpad.
    window_terminal: Option<String>,
    window_files: Option<String>,
    window_music: Option<String>,
    /// Last focused monitor logical (width, height) each scratchpad was fitted to.
    last_size_terminal: Option<(i32, i32)>,
    last_size_files: Option<(i32, i32)>,
    last_size_music: Option<(i32, i32)>,
}

fn runtime_file(name: &str) -> PathBuf {
    if let Ok(runtime) = env::var("XDG_RUNTIME_DIR") {
        PathBuf::from(runtime).join(name)
    } else {
        PathBuf::from("/tmp").join(name)
    }
}

fn state_path() -> PathBuf {
    runtime_file("nexa_scratchpad.json")
}

fn lock_path() -> PathBuf {
    runtime_file("nexa_scratchpad.lock")
}

fn load_state() -> ScratchpadState {
    let p = state_path();
    if let Ok(bytes) = fs::read(&p) {
        serde_json::from_slice(&bytes).unwrap_or_default()
    } else {
        ScratchpadState::default()
    }
}

fn save_state(state: &ScratchpadState) {
    let p = state_path();
    if let Ok(data) = serde_json::to_vec_pretty(state) {
        let _ = fs::write(p, data);
    }
}

fn debug(msg: &str) {
    if env::var_os("NEXA_DEBUG").is_some() {
        eprintln!("[nexa scratchpad] {msg}");
    }
}

// ---------------------------------------------------------------------------
// Locking
//
// Every operation that reads/modifies scratchpad state or spawns a window
// holds this lock, so two key presses (or a keypress and the event daemon)
// can never interleave. The lock is released when the returned File is dropped
// (or automatically by the OS if the process dies).
// ---------------------------------------------------------------------------

fn open_lock_file() -> Option<File> {
    OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(lock_path())
        .ok()
}

/// Non-blocking: returns None if another toggle is already running.
/// Used by key presses so that extra presses during a toggle are dropped.
fn try_acquire_lock() -> Option<File> {
    let f = open_lock_file()?;
    f.try_lock().ok().map(|_| f)
}

/// Blocking: waits for any in-progress toggle to finish.
/// Used by the event daemon so it never interleaves with a toggle.
fn acquire_lock_blocking() -> Option<File> {
    let f = open_lock_file()?;
    f.lock().ok().map(|_| f)
}

/// Mutable access to the (previous window, previous cursor) slots for one scratchpad kind.
fn slots<'a>(
    s: &'a mut ScratchpadState,
    kind: &str,
) -> Option<(&'a mut Option<String>, &'a mut Option<(i32, i32)>)> {
    match kind {
        "terminal" => Some((&mut s.last_active_terminal, &mut s.last_cursor_terminal)),
        "files" => Some((&mut s.last_active_files, &mut s.last_cursor_files)),
        "music" => Some((&mut s.last_active_music, &mut s.last_cursor_music)),
        _ => None,
    }
}

/// Mutable access to the "owner window" slot for one scratchpad kind.
fn window_slot<'a>(s: &'a mut ScratchpadState, kind: &str) -> Option<&'a mut Option<String>> {
    match kind {
        "terminal" => Some(&mut s.window_terminal),
        "files" => Some(&mut s.window_files),
        "music" => Some(&mut s.window_music),
        _ => None,
    }
}

/// Mutable access to the last fitted monitor logical size for one scratchpad kind.
fn last_size_slot<'a>(
    s: &'a mut ScratchpadState,
    kind: &str,
) -> Option<&'a mut Option<(i32, i32)>> {
    match kind {
        "terminal" => Some(&mut s.last_size_terminal),
        "files" => Some(&mut s.last_size_files),
        "music" => Some(&mut s.last_size_music),
        _ => None,
    }
}

/// Makes sure the state knows which window owns the scratchpad `kind`.
/// Keeps the recorded owner if it is still alive in the special workspace,
/// otherwise adopts the first window found there.
fn claim_scratchpad_window(
    state: &mut ScratchpadState,
    kind: &str,
    target_ws: &str,
    clients: &[HyprClientRef],
) {
    let Some(slot) = window_slot(state, kind) else {
        return;
    };
    let still_there = slot.as_ref().map_or(false, |a| {
        clients
            .iter()
            .any(|c| &c.address == a && c.workspace.name == target_ws)
    });
    if !still_there {
        *slot = clients
            .iter()
            .find(|c| c.workspace.name == target_ws)
            .map(|c| c.address.clone());
    }
}

/// Address of the window that owns the scratchpad, falling back to the first
/// window in the special workspace.
fn owner_address(kind: &str, target_ws: &str) -> Option<String> {
    let mut state = load_state();
    let owner = window_slot(&mut state, kind).and_then(|s| s.clone());
    let clients: Vec<HyprClientRef> = query_json("clients").unwrap_or_default();

    if let Some(o) = owner {
        if clients
            .iter()
            .any(|c| c.address == o && c.workspace.name == target_ws)
        {
            return Some(o);
        }
    }
    clients
        .into_iter()
        .find(|c| c.workspace.name == target_ws)
        .map(|c| c.address)
}

fn focused_monitor() -> Option<MonitorRef> {
    query_json::<Vec<MonitorRef>>("monitors").ok().and_then(|ms| {
        ms.iter()
            .find(|m| m.focused)
            .cloned()
            .or_else(|| ms.first().cloned())
    })
}

/// Reads an app variable (e.g. `TERMINAL`, `FILE_MANAGER`, `MUSIC`) from the
/// environment first, then `~/.config/hypr/config/variables.lua`, falling back
/// to `default`.
fn get_hypr_app_var(var_name: &str, default: &str) -> String {
    if let Ok(val) = env::var(var_name) {
        if !val.trim().is_empty() {
            return val.trim().to_string();
        }
    }
    let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
    let var_file = PathBuf::from(home).join(".config/hypr/config/variables.lua");
    if let Ok(content) = fs::read_to_string(var_file) {
        for line in content.lines() {
            let line = line.trim();
            if let Some(rest) = line.strip_prefix(var_name) {
                let rest = rest.trim_start();
                if let Some(after_eq) = rest.strip_prefix('=') {
                    let value_part = after_eq.split("--").next().unwrap_or("");
                    let app = value_part.trim().trim_matches('"').trim_matches('\'');
                    if !app.is_empty() {
                        return app.to_string();
                    }
                }
            }
        }
    }
    default.to_string()
}

fn focused_logical_size() -> (i32, i32) {
    focused_monitor()
        .filter(|m| m.width > 0 && m.height > 0)
        .map(|m| m.logical_size())
        .unwrap_or((1920, 1080))
}

fn target_dimensions_for_size(kind: &str, mon_w: i32, mon_h: i32) -> (i32, i32) {
    let (rw, rh) = match kind {
        "terminal" => (0.55, 0.52),
        "music" => (0.662, 0.785),
        _ => (0.55, 0.55),
    };
    let w = ((mon_w as f64 * rw).round() as i32).clamp(1, mon_w.max(1));
    let h = ((mon_h as f64 * rh).round() as i32).clamp(1, mon_h.max(1));
    (w, h)
}

fn client_needs_refit(
    client: &HyprClientRef,
    target_w: i32,
    target_h: i32,
    mon_w: i32,
    mon_h: i32,
    last_monitor_size: Option<(i32, i32)>,
) -> bool {
    if !client.floating {
        return true;
    }
    if last_monitor_size != Some((mon_w, mon_h)) {
        return true;
    }
    if client.size.len() != 2 {
        return false;
    }
    let (cw, ch) = (client.size[0], client.size[1]);
    if cw <= 0 || ch <= 0 {
        return false;
    }
    let overflows = cw > mon_w || ch > mon_h;
    let orientation_mismatch = (cw > ch && target_h > target_w) || (ch > cw && target_w > target_h);
    overflows || orientation_mismatch
}

fn get_monitor_center() -> (i32, i32) {
    focused_monitor()
        .filter(|m| m.width > 0 && m.height > 0)
        .map(|m| {
            let (lw, lh) = m.logical_size();
            (m.x + lw / 2, m.y + lh / 2)
        })
        .unwrap_or((960, 540))
}

/// True only if the special workspace is currently shown on a monitor.
/// Deliberately does NOT consult `activewindow`: it can lag or stay stale
/// after a special workspace is hidden.
pub fn is_special_workspace_open(kind: &str) -> bool {
    let target = format!("special:{kind}");
    match query_json::<Vec<MonitorRef>>("monitors") {
        Ok(monitors) => monitors.iter().any(|m| {
            m.special_workspace
                .as_ref()
                .map_or(false, |sw| sw.name == target)
        }),
        Err(_) => false,
    }
}

/// True if any special workspace is currently shown on any monitor.
fn any_special_open() -> bool {
    match query_json::<Vec<MonitorRef>>("monitors") {
        Ok(monitors) => monitors.iter().any(|m| {
            m.special_workspace
                .as_ref()
                .map_or(false, |sw| !sw.name.is_empty())
        }),
        Err(_) => false,
    }
}

/// True if either the terminal, files, or music scratchpad is currently active on screen.
pub fn is_scratchpad_active() -> bool {
    is_special_workspace_open("terminal")
        || is_special_workspace_open("files")
        || is_special_workspace_open("music")
}

/// Handles standard terminal launch (SUPER + Return). Instant execution with zero lag.
/// If either scratchpad (SUPER + SHIFT + RETURN or SUPER + E) is visible on screen, do nothing.
pub fn handle_normal_terminal() -> Result<(), String> {
    if is_scratchpad_active() {
        debug("Ignoring normal terminal launch because scratchpad (terminal/files) is open on screen");
        return Ok(());
    }

    let term = env::var("TERMINAL").unwrap_or_else(|_| "kitty".to_string());
    dispatch(&format!(r#"hl.dsp.exec_cmd("{term}")"#))
}

/// Polls until a client exists in the given workspace, or the timeout passes.
fn wait_for_client(target_ws: &str, timeout_ms: u64) -> bool {
    let steps = timeout_ms / 25;
    for _ in 0..steps {
        if let Ok(clients) = query_json::<Vec<HyprClientRef>>("clients") {
            if clients.iter().any(|c| c.workspace.name == target_ws) {
                return true;
            }
        }
        thread::sleep(Duration::from_millis(25));
    }
    false
}

/// Polls until the window `addr` lives on a regular (non-special) workspace.
fn wait_until_on_regular_workspace(addr: &str, timeout_ms: u64) -> Option<HyprClientRef> {
    let steps = timeout_ms / 25;
    for _ in 0..steps {
        if let Ok(clients) = query_json::<Vec<HyprClientRef>>("clients") {
            if let Some(c) = clients.into_iter().find(|c| c.address == addr) {
                if !c.workspace.name.starts_with("special:") {
                    return Some(c);
                }
            }
        }
        thread::sleep(Duration::from_millis(25));
    }
    None
}

/// Polls until the special workspace `kind` is (or is not) shown on a monitor.
fn wait_for_special(kind: &str, want_open: bool, timeout_ms: u64) -> bool {
    let steps = timeout_ms / 20;
    for _ in 0..steps {
        if is_special_workspace_open(kind) == want_open {
            return true;
        }
        thread::sleep(Duration::from_millis(20));
    }
    false
}

fn find_client_address(target_ws: &str) -> Option<String> {
    query_json::<Vec<HyprClientRef>>("clients")
        .ok()
        .and_then(|cs| {
            cs.into_iter()
                .find(|c| c.workspace.name == target_ws)
                .map(|c| c.address)
        })
}

fn active_address() -> Option<String> {
    query_json::<ActiveWindowRef>("activewindow")
        .ok()
        .map(|a| a.address)
}

/// Focuses a window and verifies that Hyprland actually applied it.
/// Only call this once the window's workspace is already on screen,
/// otherwise the focus dispatch itself can flip the special workspace.
fn focus_window(addr: &str) -> bool {
    for attempt in 0..4 {
        let _ = dispatch(&format!(r#"hl.dsp.focus({{ window = "address:{addr}" }})"#));
        thread::sleep(Duration::from_millis(40));
        if active_address().as_deref() == Some(addr) {
            debug(&format!("focus ok on attempt {attempt}"));
            return true;
        }
    }
    debug("focus did not stick");
    false
}

/// Toggles `no_focus` on a scratchpad window so Hyprland's layer-unmap `refocus()`
/// cannot accidentally pull a hidden special workspace back onto the screen.
fn set_scratchpad_nofocus(addr: &str, no_focus: bool) {
    let val = if no_focus { "true" } else { "false" };
    let _ = dispatch(&format!(
        r#"hl.dsp.window.set_prop({{ window = "address:{addr}", prop = "no_focus", value = "{val}" }})"#,
    ));
}

/// Moves focus to the scratchpad's own window once it is on screen.
fn focus_scratchpad(kind: &str, target_ws: &str) {
    // Park the cursor over the (centered) scratchpad so follow_mouse
    // does not hand focus back to the window underneath.
    let (cx, cy) = get_monitor_center();
    let _ = dispatch(&format!(r#"hl.dsp.cursor.move({{ x = {cx}, y = {cy} }})"#));

    if let Some(addr) = owner_address(kind, target_ws).or_else(|| find_client_address(target_ws)) {
        set_scratchpad_nofocus(&addr, false);
        focus_window(&addr);
    } else {
        debug("no client found to focus");
    }
}

fn lua_escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"")
}

/// Restores focus (and cursor) to the window that was active before the scratchpad
/// opened. Safe to call repeatedly: it consumes the saved state, so a second call is a no-op.
/// `force_kind` is used by the explicit hide path; the daemon passes None.
///
/// Callers must already hold the scratchpad lock.
fn restore_previous(force_kind: Option<&str>) {
    let mut state = load_state();

    let kind = match (force_kind, state.active_kind.clone()) {
        (Some(k), _) => k.to_string(),
        (None, Some(k)) => k,
        (None, None) => return,
    };

    // If some scratchpad is on screen again (e.g. switching between them), do nothing.
    if force_kind.is_none() && any_special_open() {
        return;
    }

    let (prev_addr, prev_cursor) = match slots(&mut state, &kind) {
        Some((a, c)) => (a.take(), c.take()),
        None => (None, None),
    };
    state.active_kind = None;
    save_state(&state);

    if let Some((cx, cy)) = prev_cursor {
        let _ = dispatch(&format!(r#"hl.dsp.cursor.move({{ x = {cx}, y = {cy} }})"#));
    }

    if let Some(addr) = prev_addr.filter(|a| !a.is_empty()) {
        let still_valid = query_json::<Vec<HyprClientRef>>("clients")
            .map(|cs| {
                cs.iter()
                    .any(|c| c.address == addr && !c.workspace.name.starts_with("special:"))
            })
            .unwrap_or(false);
        if still_valid {
            focus_window(&addr);
        } else {
            debug("previous window is gone; leaving focus to Hyprland");
        }
    }
}

/// Called by the event daemon when a special workspace has just closed
/// (`activespecial>>,MONITOR`). This covers closing the scratchpad window,
/// which empties and auto-hides the special workspace without going through
/// `toggle_scratchpad`.
///
/// Takes a blocking lock so it cannot interleave with an in-progress toggle.
/// NOTE: do not call this from the same thread that is inside `toggle_scratchpad`.
pub fn restore_focus_after_scratchpad_closed() {
    thread::sleep(Duration::from_millis(50));
    let Some(_guard) = acquire_lock_blocking() else {
        debug("could not acquire lock for focus restore");
        return;
    };
    restore_previous(None);
}

// ---------------------------------------------------------------------------
// Stray windows (e.g. a text editor opened from the file manager)
// ---------------------------------------------------------------------------

/// Windows of the same class as the scratchpad owner (file manager dialogs such as
/// Properties, Rename, copy progress) must stay inside the scratchpad.
/// Extra classes can be kept via NEXA_FILES_KEEP_CLASSES="class1,class2".
fn is_helper_window(stray_class: &str, owner_class: &str) -> bool {
    if stray_class.eq_ignore_ascii_case(owner_class) {
        return true;
    }
    if let Ok(list) = env::var("NEXA_FILES_KEEP_CLASSES") {
        return list
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .any(|k| k.eq_ignore_ascii_case(stray_class));
    }
    false
}

/// Called by the event daemon on `openwindow>>ADDRESS,WORKSPACE,CLASS,TITLE`.
/// Pass the raw payload after `>>`. If the new window landed inside the files
/// scratchpad but is not the file manager itself, it is moved to the regular
/// workspace underneath, the scratchpad is hidden, and the new window gets focus.
///
/// Takes a blocking lock, so a cold launch in progress finishes first (and the
/// file manager's own window is recognised as the owner).
pub fn handle_window_opened(event_data: &str) {
    let raw = event_data.split(',').next().unwrap_or("").trim();
    if raw.is_empty() {
        return;
    }
    let addr = if raw.starts_with("0x") {
        raw.to_string()
    } else {
        format!("0x{raw}")
    };

    // Let Hyprland finish placing the window.
    thread::sleep(Duration::from_millis(60));

    let Some(_guard) = acquire_lock_blocking() else {
        debug("could not acquire lock for new window handling");
        return;
    };
    adopt_stray_window(&addr);
}

/// Callers must already hold the scratchpad lock.
fn adopt_stray_window(addr: &str) {
    let target_ws = "special:files";

    let clients: Vec<HyprClientRef> = query_json("clients").unwrap_or_default();
    let Some(stray) = clients.iter().find(|c| c.address == addr) else {
        return;
    };
    if stray.workspace.name != target_ws {
        return;
    }

    let mut state = load_state();
    let owner_addr = match state.window_files.clone() {
        Some(o) => o,
        None => {
            if let Some(owner) = clients
                .iter()
                .find(|c| c.workspace.name == target_ws && c.address != addr)
            {
                state.window_files = Some(owner.address.clone());
                save_state(&state);
                owner.address.clone()
            } else {
                debug("no known owner for the files scratchpad; leaving new window alone");
                return;
            }
        }
    };
    if owner_addr == addr {
        return;
    }
    let Some(owner) = clients
        .iter()
        .find(|c| c.address == owner_addr && c.workspace.name == target_ws)
    else {
        debug("files scratchpad owner is gone; leaving new window alone");
        return;
    };
    if is_helper_window(&stray.class, &owner.class) {
        debug(&format!(
            "keeping helper window '{}' inside the scratchpad",
            stray.class
        ));
        return;
    }

    // Destination: the regular workspace that sits underneath the special one.
    let dest = focused_monitor()
        .and_then(|m| m.active_workspace)
        .map(|w| w.id)
        .filter(|&id| id > 0)
        .unwrap_or(1);

    debug(&format!(
        "moving stray window {} ({}) out of the scratchpad to workspace {dest}",
        addr, stray.class
    ));

    let was_open = is_special_workspace_open("files");

    if let Err(e) = dispatch(&format!(
        r#"hl.dsp.window.move({{ workspace = {dest}, follow = false, window = "address:{addr}" }})"#
    )) {
        debug(&format!("move failed: {e:?}"));
        return;
    }

    if wait_until_on_regular_workspace(addr, 600).is_none() {
        debug("window did not leave the special workspace");
        return;
    }

    // Scratchpad was hidden already: the window is simply out now, nothing else to do.
    if !was_open {
        return;
    }

    // We are deliberately NOT returning focus to the previous window, so drop the
    // saved restore target. The close event from our own hide then becomes a no-op.
    if state.active_kind.as_deref() == Some("files") {
        state.active_kind = None;
    }
    state.last_active_files = None;
    state.last_cursor_files = None;
    save_state(&state);

    // Hide the scratchpad so the new window is visible straight away.
    let _ = dispatch(r#"hl.dsp.workspace.toggle_special("files")"#);
    wait_for_special("files", false, 800);

    // Park the cursor on the new window so follow_mouse does not steal focus,
    // then focus it.
    if let Some(c) = wait_until_on_regular_workspace(addr, 400) {
        if c.at.len() == 2 && c.size.len() == 2 && c.size[0] > 0 && c.size[1] > 0 {
            let cx = c.at[0] + c.size[0] / 2;
            let cy = c.at[1] + c.size[1] / 2;
            let _ = dispatch(&format!(r#"hl.dsp.cursor.move({{ x = {cx}, y = {cy} }})"#));
        }
    }
    focus_window(addr);
}

/// Public entry point. Serialized with a non-blocking file lock: if another
/// toggle is already running (including a cold launch waiting for the window
/// to map), this keypress is ignored. That guarantees at most one scratchpad
/// window gets spawned.
pub fn toggle_scratchpad(kind: &str) -> Result<(), String> {
    let Some(_guard) = try_acquire_lock() else {
        debug("another scratchpad toggle is in progress; ignoring keypress");
        return Ok(());
    };
    toggle_scratchpad_inner(kind)
    // _guard dropped here -> lock released
}

fn toggle_scratchpad_inner(kind: &str) -> Result<(), String> {
    let is_open = is_special_workspace_open(kind);
    debug(&format!("kind={kind} is_open={is_open}"));

    if is_open {
        // HIDE
        let target_ws = format!("special:{kind}");
        let hide_addr = owner_address(kind, &target_ws).or_else(|| find_client_address(&target_ws));
        dispatch(&format!(r#"hl.dsp.workspace.toggle_special("{kind}")"#))?;
        wait_for_special(kind, false, 800);
        if let Some(ref addr) = hide_addr {
            set_scratchpad_nofocus(addr, true);
        }
        restore_previous(Some(kind));
        return Ok(());
    }

    // OPEN
    let mut state = load_state();
    let all_scratchpads = ["terminal", "files", "music"];
    let other_open = all_scratchpads
        .iter()
        .find(|&&k| k != kind && is_special_workspace_open(k))
        .copied();

    // Work out which window/cursor to return to later.
    // If another scratchpad is open, the active window is inside it, so inherit its saved target.
    let (prev_addr, prev_cursor) = if let Some(other_kind) = other_open {
        match slots(&mut state, other_kind) {
            Some((a, c)) => (a.take(), c.take()),
            None => (None, None),
        }
    } else {
        let addr = query_json::<ActiveWindowRef>("activewindow")
            .ok()
            .and_then(|a| {
                let ws = a.workspace.map(|w| w.name).unwrap_or_default();
                if !ws.starts_with("special:") && !a.address.is_empty() {
                    Some(a.address)
                } else {
                    None
                }
            });
        let cur = query_json::<CursorPosRef>("cursorpos")
            .ok()
            .map(|c| (c.x, c.y));
        (addr, cur)
    };

    if let Some((a, c)) = slots(&mut state, kind) {
        *a = prev_addr;
        *c = prev_cursor;
    }
    // Clear active_kind so the daemon ignores the close event of the other scratchpad.
    state.active_kind = None;
    save_state(&state);

    if let Some(other_kind) = other_open {
        let other_ws = format!("special:{other_kind}");
        let other_addr = owner_address(other_kind, &other_ws).or_else(|| find_client_address(&other_ws));
        let _ = dispatch(&format!(r#"hl.dsp.workspace.toggle_special("{other_kind}")"#));
        wait_for_special(other_kind, false, 800);
        if let Some(ref addr) = other_addr {
            set_scratchpad_nofocus(addr, true);
        }
    }

    let target_ws = format!("special:{kind}");
    let clients: Vec<HyprClientRef> = query_json("clients").unwrap_or_default();

    // Identify the window that actually belongs to this scratchpad.
    claim_scratchpad_window(&mut state, kind, &target_ws, &clients);
    let owner_addr = window_slot(&mut state, kind).and_then(|s| s.clone());
    let existing = owner_addr
        .as_ref()
        .and_then(|a| clients.iter().find(|c| &c.address == a))
        .cloned();
    debug(&format!("existing_client={}", existing.is_some()));

    let (mon_w, mon_h) = focused_logical_size();
    let refit_addr = if let Some(client) = existing {
        // Ensure floating geometry and re-fit when untiled, when the focused
        // monitor's logical size changed (including landscape <-> landscape),
        // when overflowing logical bounds, or when orientation mismatches.
        let (w, h) = target_dimensions_for_size(kind, mon_w, mon_h);
        let last_size = last_size_slot(&mut state, kind).and_then(|s| *s);
        if client_needs_refit(&client, w, h, mon_w, mon_h, last_size) {
            let addr = &client.address;
            if !client.floating {
                let _ = dispatch(&format!(r#"hl.dsp.window.float({{ window = "address:{addr}" }})"#));
            }
            let _ = dispatch(&format!(
                r#"hl.dsp.window.resize({{ x = {w}, y = {h}, relative = false, window = "address:{addr}" }})"#
            ));
            let _ = dispatch(&format!(r#"hl.dsp.window.center({{ window = "address:{addr}" }})"#));
            if let Some(slot) = last_size_slot(&mut state, kind) {
                *slot = Some((mon_w, mon_h));
            }
            Some(client.address.clone())
        } else {
            None
        }
    } else {
        // COLD LAUNCH: start silently in the special workspace with floating geometry,
        // then wait until the window has mapped. The lock is held for the whole wait,
        // so a second keypress cannot spawn a duplicate.
        let (w, h) = target_dimensions_for_size(kind, mon_w, mon_h);
        let command_to_run = match kind {
            "terminal" => {
                let term = get_hypr_app_var("TERMINAL", "kitty");
                format!("[workspace special:terminal silent; float; size {w} {h}; center] {term}")
            }
            "files" => {
                let fm = get_hypr_app_var("FILE_MANAGER", "dolphin");
                format!("[workspace special:files silent; float; size {w} {h}; center] {fm}")
            }
            "music" => {
                let music = get_hypr_app_var("MUSIC", "spotify");
                format!("[workspace special:music silent; float; size {w} {h}; center] {music}")
            }
            other => format!("[workspace special:{other} silent; float; size {w} {h}; center] {other}"),
        };

        let _ = super::hypr_command(&format!(
            r#"eval hl.exec_cmd("{}")"#,
            lua_escape(&command_to_run)
        ))?;

        if !wait_for_client(&target_ws, 5000) {
            return Err(format!("timed out waiting for a window in {target_ws}"));
        }
        // Let the window finish its first configure and apply its rules.
        thread::sleep(Duration::from_millis(60));
        debug("client mapped");

        // Record the freshly mapped window as the owner of this scratchpad.
        let fresh: Vec<HyprClientRef> = query_json("clients").unwrap_or_default();
        claim_scratchpad_window(&mut state, kind, &target_ws, &fresh);
        if let Some(slot) = last_size_slot(&mut state, kind) {
            *slot = Some((mon_w, mon_h));
        }
        None
    };

    // Mark this scratchpad as the one to restore focus from, then show it.
    state.active_kind = Some(kind.to_string());
    save_state(&state);

    dispatch(&format!(r#"hl.dsp.workspace.toggle_special("{kind}")"#))?;

    // Only focus after Hyprland reports the special workspace on screen.
    // Focusing earlier is what made the workspace flip back.
    if !wait_for_special(kind, true, 1500) {
        state.active_kind = None;
        save_state(&state);
        return Err(format!("{target_ws} did not become visible"));
    }

    if let Some(ref addr) = refit_addr {
        let _ = dispatch(&format!(r#"hl.dsp.window.center({{ window = "address:{addr}" }})"#));
    }

    focus_scratchpad(kind, &target_ws);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn monitor(width: i32, height: i32, scale: f64, transform: u8) -> MonitorRef {
        MonitorRef {
            id: 0,
            name: "test".to_string(),
            x: 0,
            y: 0,
            width,
            height,
            scale,
            transform,
            focused: true,
            special_workspace: None,
            active_workspace: None,
        }
    }

    fn client(floating: bool, size: Vec<i32>) -> HyprClientRef {
        HyprClientRef {
            address: "0xabc".to_string(),
            class: "kitty".to_string(),
            title: "kitty".to_string(),
            workspace: WorkspaceRef {
                id: -98,
                name: "special:terminal".to_string(),
            },
            floating,
            at: vec![0, 0],
            size,
        }
    }

    #[test]
    fn logical_size_handles_scale_and_transform() {
        assert_eq!(monitor(1920, 1080, 1.0, 0).logical_size(), (1920, 1080));
        assert_eq!(monitor(1920, 1080, 1.5, 0).logical_size(), (1280, 720));
        assert_eq!(monitor(2560, 1440, 1.0, 1).logical_size(), (1440, 2560));
        assert_eq!(monitor(2560, 1440, 1.0, 2).logical_size(), (2560, 1440));
        assert_eq!(monitor(2560, 1440, 1.0, 3).logical_size(), (1440, 2560));
        assert_eq!(monitor(2560, 1440, 1.0, 5).logical_size(), (1440, 2560));
        assert_eq!(monitor(1920, 1080, 0.0, 0).logical_size(), (1920, 1080));
        assert_eq!(monitor(1920, 1080, f64::NAN, 0).logical_size(), (1920, 1080));
    }

    #[test]
    fn monitor_ref_serde_defaults_scale_and_transform() {
        let minimal: MonitorRef =
            serde_json::from_str(r#"{"id":0,"name":"eDP-1","width":1920,"height":1080}"#).unwrap();
        assert_eq!(minimal.scale, 1.0);
        assert_eq!(minimal.transform, 0);
        assert_eq!(minimal.logical_size(), (1920, 1080));

        let rotated: MonitorRef = serde_json::from_str(
            r#"{"id":1,"name":"HDMI-A-1","width":2560,"height":1440,"scale":1.25,"transform":3}"#,
        )
        .unwrap();
        assert_eq!(rotated.logical_size(), (1152, 2048));
    }

    #[test]
    fn target_dimensions_fit_logical_bounds() {
        assert_eq!(target_dimensions_for_size("terminal", 1920, 1080), (1056, 562));
        assert_eq!(target_dimensions_for_size("music", 1920, 1080), (1271, 848));
        assert_eq!(target_dimensions_for_size("files", 1920, 1080), (1056, 594));

        assert_eq!(target_dimensions_for_size("terminal", 1440, 2560), (792, 1331));
        assert_eq!(target_dimensions_for_size("music", 1440, 2560), (953, 2010));
        assert_eq!(target_dimensions_for_size("files", 1440, 2560), (792, 1408));

        assert_eq!(target_dimensions_for_size("music", 1280, 720), (847, 565));
    }

    #[test]
    fn client_refit_detects_untiled_monitor_change_overflow_and_orientation_mismatch() {
        // Untiled always refits.
        assert!(client_needs_refit(
            &client(false, vec![792, 1331]),
            792,
            1331,
            1440,
            2560,
            Some((1440, 2560)),
        ));
        // Unknown previous monitor size refits immediately.
        assert!(client_needs_refit(
            &client(true, vec![1408, 792]),
            1056,
            594,
            1920,
            1080,
            None,
        ));
        // Moving between landscape monitors (2560x1440 <-> 1920x1080) refits files/terminal.
        assert!(client_needs_refit(
            &client(true, vec![1408, 792]),
            1056,
            594,
            1920,
            1080,
            Some((2560, 1440)),
        ));
        assert!(client_needs_refit(
            &client(true, vec![1056, 562]),
            1408,
            749,
            2560,
            1440,
            Some((1920, 1080)),
        ));
        // Scale change (100% -> 150%) refits even within the same orientation.
        assert!(client_needs_refit(
            &client(true, vec![1056, 562]),
            704,
            374,
            1280,
            720,
            Some((1920, 1080)),
        ));
        // Music sized for landscape overflows portrait width.
        assert!(client_needs_refit(
            &client(true, vec![1695, 1130]),
            953,
            2010,
            1440,
            2560,
            Some((1440, 2560)),
        ));
        // Terminal sized for landscape fits width but mismatches portrait orientation.
        assert!(client_needs_refit(
            &client(true, vec![1408, 749]),
            792,
            1331,
            1440,
            2560,
            Some((1440, 2560)),
        ));
        // Portrait window reopened on landscape mismatches orientation.
        assert!(client_needs_refit(
            &client(true, vec![792, 1331]),
            1408,
            749,
            2560,
            1440,
            Some((2560, 1440)),
        ));
        // Same monitor logical size, same orientation, manually resized within bounds stays untouched.
        assert!(!client_needs_refit(
            &client(true, vec![900, 1500]),
            792,
            1331,
            1440,
            2560,
            Some((1440, 2560)),
        ));
        assert!(!client_needs_refit(
            &client(true, vec![1100, 620]),
            1056,
            562,
            1920,
            1080,
            Some((1920, 1080)),
        ));
    }
}
