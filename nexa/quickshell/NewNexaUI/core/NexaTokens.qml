pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    // ============================================================
    // SYSTEM BINARIES & PATHS
    // ============================================================
    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    // ============================================================
    // CORNER RADII (Dynamically watched from shapes.json & island.json)
    // ============================================================
    property int windowRounding: 10
    property int nexaRounding: 14
    property int islandRounding: 14
    property int windowBorderSize: 0
    property bool windowGlow: true
    property real windowDim: 0.0

    // Dynamic Island Event Source Triggers
    property bool islandSourceMedia: true
    property bool islandSourceOsd: true
    property bool islandSourceNotifications: true
    property bool islandSourceScreenshots: true
    property bool islandSourceBluetooth: true
    property bool islandSourcePower: true
    property bool islandSourceTimers: true

    // Dynamic Island Live Dimensions
    property int islandTargetWidth: 170

    readonly property int radiusXs: root.nexaRounding === 0 ? 0 : 4
    readonly property int radiusSm: root.nexaRounding === 0 ? 0 : Math.max(4, Math.round(root.nexaRounding * 0.55))
    readonly property int radiusMd: root.nexaRounding === 0 ? 0 : Math.max(6, Math.round(root.nexaRounding * 0.85))
    readonly property int radiusLg: root.nexaRounding
    readonly property int radiusXl: root.nexaRounding === 0 ? 0 : Math.max(16, Math.round(root.nexaRounding * 1.5))
    readonly property int radius2Xl: root.nexaRounding === 0 ? 0 : Math.max(20, Math.round(root.nexaRounding * 2.0))
    readonly property int radiusPill: root.nexaRounding === 0 ? 0 : 9999

    function setIslandRounding(val) {
        root.islandRounding = val
        root._persistIslandConfig()
    }

    function setIslandSource(key, val) {
        if (key === "media") root.islandSourceMedia = val
        else if (key === "osd") root.islandSourceOsd = val
        else if (key === "notifications") root.islandSourceNotifications = val
        else if (key === "screenshots") root.islandSourceScreenshots = val
        else if (key === "bluetooth") root.islandSourceBluetooth = val
        else if (key === "power") root.islandSourcePower = val
        else if (key === "timers") root.islandSourceTimers = val
        root._persistIslandConfig()
    }

    function _persistIslandConfig() {
        const cfg = {
            "rounding": root.islandRounding,
            "sources": {
                "media": root.islandSourceMedia,
                "osd": root.islandSourceOsd,
                "notifications": root.islandSourceNotifications,
                "screenshots": root.islandSourceScreenshots,
                "bluetooth": root.islandSourceBluetooth,
                "power": root.islandSourcePower,
                "timers": root.islandSourceTimers
            }
        }
        const json = JSON.stringify(cfg, null, 2)
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$HOME/.config/nexa/config" && printf "%s" "$1" > "$HOME/.config/nexa/config/island.json"',
            "_", json
        ])
    }

    function saveDecorations(winRound, nexaRound, border, glow, dim) {
        if (winRound !== undefined) root.windowRounding = winRound
        if (nexaRound !== undefined) root.nexaRounding = nexaRound
        if (border !== undefined) root.windowBorderSize = border
        if (glow !== undefined) root.windowGlow = glow
        if (dim !== undefined) root.windowDim = dim

        let existing = {}
        try {
            existing = JSON.parse(root._shapesWatcher.text() || "{}")
        } catch (e) {}

        existing.rounding = root.windowRounding
        existing.nexa_rounding = root.nexaRounding
        existing.border_size = root.windowBorderSize
        existing.shadow_enabled = root.windowGlow
        existing.dim_strength = root.windowDim

        const json = JSON.stringify(existing, null, 2)
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$HOME/.config/nexa/config" && printf "%s" "$1" > "$HOME/.config/nexa/config/shapes.json" && "$2" hypr decorations set --rounding "$3" --border "$4" --nexa-rounding "$5"',
            "sh", json,
            Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad",
            root.windowRounding.toString(),
            root.windowBorderSize.toString(),
            root.nexaRounding.toString()
        ])
    }

    property FileView _shapesWatcher: FileView {
        path: Quickshell.env("HOME") + "/.config/nexa/config/shapes.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text())
                if (data) {
                    if (data.rounding !== undefined) root.windowRounding = data.rounding
                    if (data.nexa_rounding !== undefined) root.nexaRounding = data.nexa_rounding
                    else if (data.rounding !== undefined) root.nexaRounding = data.rounding
                    if (data.border_size !== undefined) {
                        root.windowBorderSize = data.border_size
                        root.borderThin = Math.max(1, data.border_size)
                    }
                    if (data.shadow_enabled !== undefined) root.windowGlow = data.shadow_enabled
                    if (data.dim_strength !== undefined) root.windowDim = data.dim_strength
                }
            } catch (e) {}
        }
    }

    property FileView _islandWatcher: FileView {
        path: Quickshell.env("HOME") + "/.config/nexa/config/island.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text())
                if (data) {
                    if (data.rounding !== undefined) root.islandRounding = data.rounding
                    if (data.sources) {
                        if (data.sources.media !== undefined) root.islandSourceMedia = !!data.sources.media
                        if (data.sources.osd !== undefined) root.islandSourceOsd = !!data.sources.osd
                        if (data.sources.notifications !== undefined) root.islandSourceNotifications = !!data.sources.notifications
                        if (data.sources.screenshots !== undefined) root.islandSourceScreenshots = !!data.sources.screenshots
                        if (data.sources.bluetooth !== undefined) root.islandSourceBluetooth = !!data.sources.bluetooth
                        if (data.sources.power !== undefined) root.islandSourcePower = !!data.sources.power
                        if (data.sources.timers !== undefined) root.islandSourceTimers = !!data.sources.timers
                    }
                }
            } catch (e) {}
        }
    }

    // ============================================================
    // SPACING SCALE (8pt Grid System)
    // ============================================================
    readonly property int spacing2Xs: 2
    readonly property int spacingXs: 4
    readonly property int spacingSm: 8
    readonly property int spacingMd: 12
    readonly property int spacingLg: 16
    readonly property int spacingXl: 24
    readonly property int spacing2Xl: 32

    // ============================================================
    // CONTROL SIZES
    // ============================================================
    readonly property int controlHeightXs: 24
    readonly property int controlHeightSm: 28
    readonly property int controlHeightMd: 36
    readonly property int controlHeightLg: 44
    readonly property int indicatorWidth: 18
    readonly property int indicatorHeight: 3
    readonly property int iconXs: 12
    readonly property int iconSm: 14
    readonly property int iconMd: 16
    readonly property int iconLg: 20
    readonly property real opacityFull: 1.0
    readonly property real opacityDisabled: 0.38

    // ============================================================
    // BORDER & BUTTON STYLING (Live configurable & persisted)
    // ============================================================
    property int borderThin: 1
    property int borderMedium: 2
    property int borderThick: 3
    property real borderOpacity: 0.50
    property int buttonRadius: -1
    property int buttonBorderWidth: 1
    property string sliderStyle: "bold" // "bold", "slim", "pill", "minimal"

    // ============================================================
    // ISLAND GEOMETRY SCALE (Dynamic Island sizing)
    // ============================================================
    readonly property int barHeight: 44
    property int islandCompactHeight: 28
    property int islandCompactWidth: 170
    property int islandExpandedWidth: 420
    property int islandExpandedMinHeight: 120
    property int islandBorderWidth: 1

    // ============================================================
    // SHELL SHADOWS & ELEVATION
    // ============================================================
    property bool shellShadowsEnabled: true
    property int shellShadowRange: 20
    property real shellShadowOpacity: 0.35

    // ============================================================
    // ELEVATION LEVELS
    // ============================================================
    readonly property int elevation0: 0
    readonly property int elevation1: 1
    readonly property int elevation2: 2
    readonly property int elevation3: 3
    readonly property int elevation4: 4

    // ============================================================
    // UI CONFIG WATCHER (~/.config/nexa/config/ui.json)
    // ============================================================
    property FileView _uiWatcher: FileView {
        path: Quickshell.env("HOME") + "/.config/nexa/config/ui.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text())
                if (data) {
                    if (data.shell_border_size !== undefined) root.borderThin = data.shell_border_size
                    if (data.border_opacity !== undefined) root.borderOpacity = data.border_opacity
                    if (data.button_radius !== undefined) root.buttonRadius = data.button_radius
                    if (data.button_border_width !== undefined) root.buttonBorderWidth = data.button_border_width
                    if (data.slider_style !== undefined) root.sliderStyle = data.slider_style
                    if (data.island_compact_width !== undefined) root.islandCompactWidth = data.island_compact_width
                    if (data.island_compact_height !== undefined) root.islandCompactHeight = data.island_compact_height
                    if (data.island_expanded_width !== undefined) root.islandExpandedWidth = data.island_expanded_width
                    if (data.island_border_width !== undefined) root.islandBorderWidth = data.island_border_width
                    if (data.shell_shadows_enabled !== undefined) root.shellShadowsEnabled = data.shell_shadows_enabled
                    if (data.shell_shadow_range !== undefined) root.shellShadowRange = data.shell_shadow_range
                    if (data.shell_shadow_opacity !== undefined) root.shellShadowOpacity = data.shell_shadow_opacity
                }
            } catch (e) {}
        }
    }
}
