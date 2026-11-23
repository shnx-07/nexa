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

-- ── 4. Dynamic Hotplug & Link Training Event Hooks ──────────
local function on_display_change()
	-- Trigger Nexa's production autoscale & drift settle engine, then restore wallpaper
	local cmd = "sleep 0.5 && (command -v nexad >/dev/null 2>&1 && nexad display autoscale || true) && (command -v nexad >/dev/null 2>&1 && nexad wallpaper restore || true)"
	hl.exec_cmd(cmd)
end

hl.on("monitor.added", on_display_change)
hl.on("monitor.removed", on_display_change)
