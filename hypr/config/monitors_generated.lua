-- ============================================================
-- Managed by Nexa Display Subsystem. DO NOT EDIT DIRECTLY.
-- User overrides belong in ~/.config/hypr/config/monitors_user.lua
-- ============================================================

hl.monitor({
    output = "eDP-1",
    mode = "1920x1080@60.00",
    position = "0x0",
    scale = 1,
    transform = 0,
    vrr = 0
})

-- Gaming XWayland zero-scaling & toolkit/cursor synchronization
hl.config({
    xwayland = {
        force_zero_scaling = true
    }
})
hl.env("GDK_SCALE", "1")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- Safe hotplug catch-all: unconfigured displays come up at preferred mode
hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = 1,
    supports_hdr = -1
})
