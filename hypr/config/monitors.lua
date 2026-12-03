-- ============================================================
-- NEXA HYPRLAND MONITOR SUBSYSTEM (Modern Dynamic Architecture)
-- Pure hardware-derived management with physical DPI autoscale,
-- link training drift recovery, and user-override isolation.
-- ============================================================

local function optional(mod)
	local ok, err = pcall(require, mod)
	if not ok and not tostring(err):find("module '" .. mod .. "' not found") then
		print("[NexaHypr] Error loading " .. mod .. ": " .. tostring(err))
	end
	return ok
end

-- ── 1. Load Nexa Generated Drop-in Layout (if exists) ────────
-- Regenerated automatically by `nexad display persist` / `autoscale`.
local has_generated = optional("config.monitors_generated")

-- ── 2. Fallback when no generated config exists yet ──────────
if not has_generated then
	-- Catch-all for monitors: safe preferred mode at scale 1
	hl.monitor({
		output = "",
		mode = "preferred",
		position = "auto",
		scale = 1,
		supports_hdr = -1,
	})
end

-- ── 3. Load User Manual Overrides ───────────────────────────
-- Custom hand-written rules in ~/.config/hypr/config/monitors_user.lua
-- always win and are never overwritten.
optional("config.monitors_user")

-- ── 4. Dynamic Hotplug & Link Training Lifecycle ────────────
-- Managed 100% natively in Rust by `nexad display daemon` over Hyprland's
-- `.socket2.sock` event stream (with trailing-edge debounce, lock-screen
-- hotplug/unplug crash protection, 2D topology memory, workspace evacuation,
-- and per-monitor wallpaper restoration). Zero shell scripts on hotplug.
