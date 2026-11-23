-- ==============================================================================
-- NEXA Hyprland Dynamic Animations
-- ==============================================================================
-- Animations and easing curves are managed live by the NEXA Rust Backend.
-- Configure or change profiles anytime in: Settings -> Motion & Physics
-- Or via CLI: nexad hypr animations profile <name>
-- ==============================================================================

hl.config({ animations = { enabled = true } })

-- Universal Base Curves (guarantee all leaf references resolve on any profile)
hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("quick", { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })
hl.curve("snap", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
hl.curve("almostLinear", { type = "bezier", points = { { 0.5, 0.5 }, { 0.75, 1 } } })
hl.curve("nexa_fluid", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
hl.curve("nexa_snappy", { type = "bezier", points = { { 0.2, 0.9 }, { 0.1, 1.0 } } })
hl.curve("nexa_bouncy", { type = "bezier", points = { { 0.68, -0.6 }, { 0.32, 1.6 } } })
hl.curve("nexa_slidefade", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })
hl.curve("nexa_gentle", { type = "bezier", points = { { 0.25, 1.0 }, { 0.5, 1.0 } } })
hl.curve("nexa_pop", { type = "bezier", points = { { 0.34, 1.56 }, { 0.64, 1.0 } } })

local function file_exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
		return true
	end
	return false
end

local home = os.getenv("HOME") or ""
local generated = home .. "/.config/hypr/config/animations_generated.lua"

if file_exists(generated) then
	pcall(require, "config.animations_generated")
else
	local nexad = home .. "/.config/nexa/rust/target/release/nexad"
	hl.exec_cmd(nexad .. " hypr animations sync")
end
