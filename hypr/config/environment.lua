-- Environment Variables
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QS_ICON_THEME", "breeze-dark")
hl.env("QS_NO_RELOAD_POPUP", "1")
hl.env("QML_IMPORT_PATH", (os.getenv("HOME") or "") .. "/.config/nexa/quickshell")
hl.env("QT_STYLE_OVERRIDE", "kvantum")

-- Native Wayland & Memory-Efficient Rendering for Electron, Mozilla & GTK
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("SDL_VIDEODRIVER", "wayland")
hl.env("CLUTTER_BACKEND", "wayland")

-- CPU / GPU & Memory Cache Optimizations for AMD Ryzen & Radeon
hl.env("LIBVA_DRIVER_NAME", "radeonsi")
hl.env("VDPAU_DRIVER", "radeonsi")
hl.env("mesa_glthread", "true")
hl.env("QS_LOG", "warn")
hl.env("MALLOC_CHECK_", "0")

