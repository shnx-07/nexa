-- ============================================================
-- WORKSPACE RULES
-- ============================================================

-- Persistent workspaces 1 through 5 on whichever monitor is currently active
for i = 1, (NUM_WORKSPACES or 5) do
	hl.workspace_rule({
		workspace = tostring(i),
		persistent = true,
		default = (i == 1),
	})
end

-- ============================================================
-- WORKSPACE TRANSITION ANIMATIONS
-- ============================================================
-- Workspace transition leaves (slide vs slidevert) are managed live by
-- NEXA Settings -> Window Manager -> Hyprland (WORKSPACE SWITCHER) and
-- persisted in ~/.config/hypr/config/animations_generated.lua via nexad.
local function read_wm_switcher_orientation()
	local home = os.getenv("HOME") or ""
	local f = io.open(home .. "/.config/nexa/config/window-manager.json", "r")
	if not f then
		return WORKSPACE_ORIENTATION or "horizontal"
	end
	local txt = f:read("*a") or ""
	f:close()
	if txt:find('"workspaceSyncSlide"%s*:%s*false') then
		return nil
	end
	if txt:find('"workspaceSwitcherView"%s*:%s*"vertical"') then
		return "vertical"
	end
	return "horizontal"
end

local ws_orient = read_wm_switcher_orientation()
if ws_orient == "vertical" and hl.animation then
	hl.animation({ leaf = "workspaces", enabled = true, speed = 2.8, bezier = "nexa_snappy", style = "slidevert" })
	hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.8, bezier = "nexa_snappy", style = "slidevert" })
	hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.8, bezier = "nexa_snappy", style = "slidevert" })
elseif ws_orient == "horizontal" and hl.animation then
	hl.animation({ leaf = "workspaces", enabled = true, speed = 2.8, bezier = "nexa_snappy", style = "slide" })
	hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.8, bezier = "nexa_snappy", style = "slide" })
	hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.8, bezier = "nexa_snappy", style = "slide" })
end
