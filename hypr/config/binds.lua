-- ==============================================================================
-- NEXA & HYPRLAND MASTER KEYBINDINGS (binds.lua)
-- ==============================================================================
--
-- HOW TO CUSTOMIZE YOUR KEYBINDINGS:
--
-- 1. CHANGING SHORTCUTS:
--    Simply edit the key name (e.g. change "Return" to "Enter", or "X" to "Print").
--    Hit save, and Hyprland reloads it instantly (no compilation needed).
--
-- 2. ADDING A NEW APPLICATION SHORTCUT:
--    Add a line like:
--      hl.bind(MOD .. " + C", hl.dsp.exec_cmd("google-chrome-stable"))
--
-- 3. UNDERSTANDING 'nexad':
--    'nexad' is the fast Nexa Rust backend tool. It handles heavy operations
--    (instant scratchpads, Quickshell IPC, volume/brightness with 0ms lag).
--    You DO NOT need to touch Rust to change bindings—just change the key here!
-- ==============================================================================

local MOD = "SUPER"

-- Default application definitions (can also be changed in config/variables.lua)
local terminal = TERMINAL or "kitty"
local fileManager = FILE_MANAGER or "dolphin"
local browser = BROWSER or "zen-browser"
local music = MUSIC or "nexatunes"

-- Path to the compiled Nexa Rust backend binary (standard XDG ~/.config/nexa)
local home = os.getenv("HOME") or ""
local config_home = os.getenv("XDG_CONFIG_HOME") or (home .. "/.config")
local nexad = config_home .. "/nexa/rust/target/release/nexad"

local function file_exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
		return true
	end
	return false
end

if not file_exists(nexad) then
	if file_exists(config_home .. "/nexa/bin/nexad") then
		nexad = config_home .. "/nexa/bin/nexad"
	elseif file_exists(home .. "/.local/bin/nexad") then
		nexad = home .. "/.local/bin/nexad"
	elseif file_exists("/usr/local/bin/nexad") then
		nexad = "/usr/local/bin/nexad"
	elseif file_exists("/usr/bin/nexad") then
		nexad = "/usr/bin/nexad"
	end
end

local game_mode_script = config_home .. "/nexa/scripts/nexa-game-mode"

-- ==============================================================================
-- 1. TERMINAL & SCRATCHPAD (SUPER + Return / SUPER + SHIFT + Return)
-- ==============================================================================
-- Normal Tiled Terminal: Opens a regular terminal in current workspace (suppressed if scratchpad is open)
hl.bind(MOD .. " + Return", hl.dsp.exec_cmd(nexad .. " hypr terminal"))

-- Persistent Scratchpad Terminal:
-- Press once: opens/restores terminal in the center with immediate focus.
-- Press again: hides it away and instantly restores focus to previous window.
-- Powered by Rust state machine (zero race-condition timers).
hl.bind(MOD .. " + SHIFT + Return", hl.dsp.exec_cmd(nexad .. " hypr scratchpad terminal"))

-- Quick toggle float for currently active window
hl.bind(MOD .. " + SHIFT + T", hl.dsp.window.float({ action = "toggle" }))

-- ==============================================================================
-- 2. FILE MANAGER & SCRATCHPAD (SUPER + E)
-- ==============================================================================
-- Persistent Scratchpad File Manager (Dolphin):
-- Toggle floating file manager anywhere with instant focus memory.
-- Automatically slides away the terminal scratchpad (mutual exclusion).
hl.bind(MOD .. " + E", hl.dsp.exec_cmd(nexad .. " hypr scratchpad files"))

-- Auto-adopt any external app opened from Dolphin to the regular workspace
local function is_file_manager(cls, icls)
	local c = tostring(cls or ""):lower()
	local ic = tostring(icls or ""):lower()
	return c:find("dolphin") ~= nil
		or c:find("nemo") ~= nil
		or c:find("thunar") ~= nil
		or c:find("nautilus") ~= nil
		or c:find("yazi") ~= nil
		or ic:find("dolphin") ~= nil
		or ic:find("nemo") ~= nil
		or ic:find("thunar") ~= nil
		or ic:find("nautilus") ~= nil
		or ic:find("yazi") ~= nil
end

hl.on("window.open", function(win)
	local addr = win and win.address and tostring(win.address)
	if not addr then
		return
	end

	-- Fast-path: skip the 50ms timer + full window scan unless the window opened in special:files
	local init_ws = win.workspace and tostring(win.workspace.name or "") or ""
	if init_ws ~= "" and init_ws ~= "special:files" then
		return
	end

	hl.timer(function()
		for _, w in ipairs(hl.get_windows() or {}) do
			if tostring(w.address) == addr then
				local ws = w.workspace and tostring(w.workspace.name or "") or ""
				if ws == "special:files" and not is_file_manager(w.class, w.initial_class or w.initialClass) and tostring(w.class or "") ~= "" then
					hl.dispatch(hl.dsp.window.move({ workspace = "m+0", window = "address:" .. addr }))
					hl.dispatch(hl.dsp.workspace.toggle_special("files"))
					hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
				end
				break
			end
		end
	end, { timeout = 50, type = "oneshot" })
end)

-- Standard application shortcuts
hl.bind(MOD .. " + B", hl.dsp.exec_cmd(browser))
hl.bind(MOD .. " + M", hl.dsp.exec_cmd(nexad .. " hypr scratchpad music"))

-- ==============================================================================
-- 3. NEXA DESKTOP UI & UTILITIES
-- ==============================================================================
-- Controls / Quick Management Center (SUPER + C / SUPER + `)
hl.bind(MOD .. " + C", hl.dsp.exec_cmd(nexad .. " qs controls toggle"))
hl.bind(MOD .. " + grave", hl.dsp.exec_cmd(nexad .. " qs controls toggle"))

-- Settings Hub (SUPER + ,)
hl.bind(MOD .. " + comma", hl.dsp.exec_cmd(nexad .. " qs settings toggleWindow"))

-- Display Projection Switcher OSD (XF86Display / SUPER + ALT + P — keeps SUPER + P pseudo intact)
hl.bind("XF86Display", hl.dsp.exec_cmd("qs -p " .. config_home .. "/nexa/quickshell ipc call displayProjection toggle"))
hl.bind(MOD .. " + ALT + P", hl.dsp.exec_cmd("qs -p " .. config_home .. "/nexa/quickshell ipc call displayProjection toggle"))

-- Workspace Switcher Ribbon (SUPER + TAB / SUPER + SHIFT + TAB — Sideview or Top-to-Down from WM Settings)
hl.bind(MOD .. " + TAB", hl.dsp.exec_cmd(nexad .. " qs workspaceSwitcher next"))
hl.bind(MOD .. " + SHIFT + TAB", hl.dsp.exec_cmd(nexad .. " qs workspaceSwitcher prev"))

-- Full Workspace Manager / Expo Overview (SUPER + SHIFT + W / SUPER + O)
hl.bind(MOD .. " + SHIFT + W", hl.dsp.exec_cmd(nexad .. " qs workspaceManager toggle"))
hl.bind(MOD .. " + O", hl.dsp.exec_cmd(nexad .. " qs workspaceManager toggle"))

-- Dedicated Zero-Latency Game Mode (SUPER + ALT + G)
hl.bind(MOD .. " + ALT + G", hl.dsp.exec_cmd("bash " .. game_mode_script .. " toggle"))

-- Wallpaper Picker & Manager
hl.bind("SUPER + W", hl.dsp.global("nexa:wallpaper"))

-- Dynamic Island Search Palette
hl.bind(MOD .. " + SPACE", hl.dsp.exec_cmd(nexad .. " island search"))

-- Application Launcher (Modal)
hl.bind(MOD .. " + SHIFT + SPACE", hl.dsp.exec_cmd(nexad .. " qs appLauncher toggle"))

-- Screenshot & Snipping Tools
hl.bind(MOD .. " + X", hl.dsp.exec_cmd(nexad .. " screenshot capture"))
hl.bind(MOD .. " + SHIFT + S", hl.dsp.exec_cmd(nexad .. " snipping capture"))

-- Utility Dock & Lock Screen
hl.bind(MOD .. " + SHIFT + D", hl.dsp.global("shnx-shell:utility-dock"))
hl.bind("SUPER + L", hl.dsp.global("nexa:lock"))
hl.bind(MOD .. " + ALT + L", hl.dsp.exec_cmd(nexad .. " qs lockSettings toggle"))

-- Clipboard Manager & Live Keybindings Cheat-Sheet
hl.bind(MOD .. " + V", hl.dsp.exec_cmd(nexad .. " qs clipboard toggle"))
hl.bind(MOD .. " + slash", hl.dsp.exec_cmd(nexad .. " qs keybinds toggle"))

-- ==============================================================================
-- 4. WINDOW MANAGEMENT (Native Hyprland C++ - Instant 0ms)
-- ==============================================================================
-- Close & Kill
hl.bind(MOD .. " + SHIFT + Q", hl.dsp.window.close())
hl.bind(MOD .. " + SHIFT + X", hl.dsp.window.kill())

-- Window State
hl.bind(MOD .. " + F", hl.dsp.window.fullscreen(mode == 1))
hl.bind(MOD .. " + T", hl.dsp.window.float({ action = "toggle" }))
hl.bind(MOD .. " + A", function() hl.dispatch(hl.dsp.window.float({ action = "toggle" })); hl.dispatch(hl.dsp.window.resize({ x = 1000, y = 660, exact = true })); hl.dispatch(hl.dsp.window.center()) end)
hl.bind(MOD .. " + P", hl.dsp.window.pseudo())

-- Mouse Drag & Resize
hl.bind(MOD .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(MOD .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Focus Movement (Arrow keys)
hl.bind(MOD .. " + left", hl.dsp.focus({ direction = "left" }))
hl.bind(MOD .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(MOD .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(MOD .. " + down", hl.dsp.focus({ direction = "down" }))

-- Move Window Position (SHIFT + Arrow keys)
hl.bind(MOD .. " + SHIFT + left", hl.dsp.window.move({ direction = "left" }))
hl.bind(MOD .. " + SHIFT + right", hl.dsp.window.move({ direction = "right" }))
hl.bind(MOD .. " + SHIFT + up", hl.dsp.window.move({ direction = "up" }))
hl.bind(MOD .. " + SHIFT + down", hl.dsp.window.move({ direction = "down" }))

-- ==============================================================================
-- 5. WORKSPACES (1 - 10)
-- ==============================================================================
-- Switch to Workspace (SUPER + 1..0) / Move window to Workspace (SUPER + SHIFT + 1..0)
for workspace = 1, 10 do
	local key = (workspace == 10) and 0 or workspace
	hl.bind(MOD .. " + " .. key, hl.dsp.focus({ workspace = workspace }))
	hl.bind(MOD .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = workspace }))
end

-- Cycle Workspaces (ALT + TAB / ALT + SHIFT + TAB)
hl.bind("ALT + TAB", hl.dsp.focus({ workspace = "e+1" }))
hl.bind("ALT + SHIFT + TAB", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(MOD .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(MOD .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))

-- Magic Special Workspace
hl.bind(MOD .. " + S", hl.dsp.workspace.toggle_special("magic"))

-- ==============================================================================
-- 6. SHOW DESKTOP / TOGGLE MINIMIZE ALL (SUPER + D)
-- ==============================================================================
-- Press once: hides all windows on current workspace to reveal wallpaper.
-- Press again: restores all windows back with original focus intact.
local hidden_desktop_workspace = nil
local hidden_desktop_windows = {}

hl.bind(MOD .. " + D", function()
	local active_ws = hl.get_active_workspace()
	if not active_ws or not active_ws.id then
		return
	end
	local current_ws_id = tostring(active_ws.id)

	-- If already minimized, restore all windows
	if hidden_desktop_workspace == current_ws_id then
		local last_addr = nil
		for _, addr in ipairs(hidden_desktop_windows) do
			hl.dispatch(hl.dsp.window.move({
				workspace = current_ws_id,
				window = "address:" .. tostring(addr),
				silent = true,
			}))
			last_addr = addr
		end
		if last_addr then
			hl.dispatch(hl.dsp.focus({ window = "address:" .. tostring(last_addr) }))
		end
		hidden_desktop_workspace = nil
		hidden_desktop_windows = {}
		return
	end

	-- If a different workspace was minimized, restore it in background first
	if hidden_desktop_workspace ~= nil and #hidden_desktop_windows > 0 then
		for _, addr in ipairs(hidden_desktop_windows) do
			hl.dispatch(hl.dsp.window.move({
				workspace = hidden_desktop_workspace,
				window = "address:" .. tostring(addr),
				silent = true,
			}))
		end
		hidden_desktop_workspace = nil
		hidden_desktop_windows = {}
	end

	-- Minimize current workspace windows to temporary stash workspace 99
	local wins = hl.get_windows() or {}
	local to_hide = {}
	for _, w in ipairs(wins) do
		if w.workspace and tostring(w.workspace.id) == current_ws_id then
			table.insert(to_hide, w.address)
		end
	end

	if #to_hide > 0 then
		hidden_desktop_workspace = current_ws_id
		hidden_desktop_windows = to_hide
		for _, addr in ipairs(to_hide) do
			hl.dispatch(hl.dsp.window.move({
				workspace = "99",
				window = "address:" .. tostring(addr),
				silent = true,
			}))
		end
		hl.dispatch(hl.dsp.focus({ workspace = current_ws_id }))
	end
end)

-- ==============================================================================
-- 7. HARDWARE KEYS & MEDIA CONTROLS
-- ==============================================================================
-- Volume & Mute Keys (repeating = true allows holding keys smoothly without lag)
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(nexad .. " island volume-up"), { locked = true, repeating = true })
hl.bind(MOD .. " + F3", hl.dsp.exec_cmd(nexad .. " island volume-up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(nexad .. " island volume-down"), { locked = true, repeating = true })
hl.bind(MOD .. " + F2", hl.dsp.exec_cmd(nexad .. " island volume-down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(nexad .. " island toggle-mute"), { locked = true, repeating = true })
hl.bind(MOD .. " + F1", hl.dsp.exec_cmd(nexad .. " island toggle-mute"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd(nexad .. " island toggle-mic-mute"), { locked = true, repeating = true })
hl.bind(MOD .. " + F4", hl.dsp.exec_cmd(nexad .. " island toggle-mic-mute"), { locked = true, repeating = true })

-- Display Backlight Brightness
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(nexad .. " island brightness-up"), { locked = true, repeating = true })
hl.bind(MOD .. " + F6", hl.dsp.exec_cmd(nexad .. " island brightness-up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(nexad .. " island brightness-down"), { locked = true, repeating = true })
hl.bind(MOD .. " + F5", hl.dsp.exec_cmd(nexad .. " island brightness-down"), { locked = true, repeating = true })

-- Network / Airplane Mode
hl.bind(MOD .. " + F8", hl.dsp.exec_cmd(nexad .. " island airplane"), { locked = true })
hl.bind("XF86WLAN", hl.dsp.exec_cmd(nexad .. " island airplane"), { locked = true })

-- Media Player Controls (via playerctl)
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- ==============================================================================
-- 8. SYSTEM SESSION & POWER
-- ==============================================================================
hl.bind(MOD .. " + G", hl.dsp.exec_cmd("hyprctl dispatch workspaceopt allgaps toggle"))
hl.bind(MOD .. " + N", hl.dsp.exec_cmd(nexad .. " island control-center"))
hl.bind(MOD .. " + SHIFT + C", hl.dsp.exec_cmd("hyprctl reload"))
hl.bind(MOD .. " + Escape", hl.dsp.exec_cmd(nexad .. " island power"))
hl.bind(MOD .. " + SHIFT + M", hl.dsp.exit())
hl.bind(MOD .. " + SHIFT + P", hl.dsp.exec_cmd("systemctl poweroff"))
hl.bind(MOD .. " + SHIFT + R", hl.dsp.exec_cmd("systemctl reboot"))
