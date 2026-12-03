pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // ── 01 POSITION & SCALE ──
    property string position: "top"       // "top", "bottom", "left", "right"
    property bool autohide: false
    property bool floating: true
    property int height: 44
    property real barScale: 1.0           // 1.0 - 1.6

    // ── 02 MOTION ──
    property string motion: "off"         // "off", "stream", "surge", "bolt", "bolt2", "reactor", "quotes"
    property bool driftWhenSilent: false

    // ── 03 FORM ──
    // "island" keeps Nexa Dynamic Island active;
    // "full", "fit", "dock", "notch" hide the Island and use centered launcher + ClockWeatherPopup
    property string form: "island"
    property string gapAnim: "off"
    property int islandWidth: 180
    readonly property bool isIslandMode: form === "island"

    // ── 04 SURFACE ──
    property bool barBorder: true
    property int cornerRadius: 10
    property bool panelTooltipBorder: true
    property bool depth: false
    property bool frost: false

    // ── 05 GAPS ──
    property int gapTop: 0
    property int gapBottom: 0
    property int gapLeft: 0
    property int gapRight: 0

    // ── 06 ACCENT ──
    property bool accentFollowsWallpaper: true
    property string accentSlot: "primary" // "primary", "secondary", "tertiary", "error", "info", "success", "warning", "text"

    // ── 07 PICKERS ──
    property string pickerStyle: "tanzaku" // "tanzaku", "hearthstone", "carousel"

    // ── IDENTITY: MARK & WORKSPACES ──
    property string launcherLogoMode: "text"   // "text" | "icon"
    property string launcherLogoText: "NEXA"
    property string launcherLogoIcon: "󰣇"
    readonly property var launcherLogoTextOptions: ["NEXA", "SYSTEM", "ARCH", "HYPR", "LINUX", "SHELL", "TERM", "ZEN"]
    readonly property var launcherLogoIconOptions: ["󰣇", "󱄅", "󰌽", "󰀻", "󰈺", "󰚌", "󰊠", "󰘳"]

    property string workspaceCountMode: "5"    // "active" | "5" | "10"
    property string workspaceStyle: "dots"     // "dots", "numbers", "devanagari", "roman", "kanji"
    property bool perMonitorWorkspaces: false
    property string multiMonitorMode: "all"    // "all" | "primary"

    // ── LEGACY / COMPONENT VISIBILITY FLAGS (synced with lanes) ──
    property bool showWorkspaces: true
    property bool showTitle: true
    property bool showIsland: true
    property bool showTray: true
    property bool showBattery: true
    property bool showNetwork: true
    property bool showSettings: true
    property bool showPower: true
    property bool showMusic: true

    // ── 3-LANE LAYOUT ──
    readonly property var defaultLanes: ({
        left:   ["launcher", "workspaces", "notifications", "volume", "brightness"],
        center: ["clock"],
        right:  ["music", "battery", "wifi", "bluetooth", "settings", "power"]
    })

    readonly property var widgetCatalog: [
        { id: "launcher",      label: "Launcher",      glyph: "󰀻", desc: "Application launcher mark",  hideable: true },
        { id: "workspaces",    label: "Workspaces",    glyph: "󰖲", desc: "Hyprland workspace strip",   hideable: false },
        { id: "notifications", label: "Notifications", glyph: "󰂚", desc: "Notification center popup",  hideable: true },
        { id: "volume",        label: "Volume",        glyph: "󰕾", desc: "Audio volume & mic popup",   hideable: true },
        { id: "brightness",    label: "Brightness",    glyph: "󰃠", desc: "Display brightness popup",   hideable: true },
        { id: "clock",         label: "Clock",         glyph: "󰥔", desc: "Time, date & weather popup", hideable: true },
        { id: "music",         label: "Now Playing",   glyph: "󰎈", desc: "Media playback popup",       hideable: true },
        { id: "cpu",           label: "CPU",           glyph: "󰍛", desc: "Processor load",             hideable: true },
        { id: "memory",        label: "Memory",        glyph: "󰘚", desc: "RAM usage",                  hideable: true },
        { id: "battery",       label: "Battery",       glyph: "󰁹", desc: "Battery percentage",         hideable: true },
        { id: "wifi",          label: "Network",       glyph: "󰖩", desc: "Wi-Fi status & popup",       hideable: true },
        { id: "bluetooth",     label: "Bluetooth",     glyph: "󰂯", desc: "Bluetooth status & popup",   hideable: true },
        { id: "settings",      label: "Settings",      glyph: "󰒓", desc: "Quick settings trigger",     hideable: true },
        { id: "power",         label: "Power",         glyph: "󰐥", desc: "Session & power menu",       hideable: true }
    ]

    property var lanes: ({
        left:   ["launcher", "workspaces", "notifications", "volume", "brightness"],
        center: ["clock"],
        right:  ["music", "battery", "wifi", "bluetooth", "settings", "power"]
    })

    property var hiddenWidgets: ["cpu", "memory"]

    signal layoutUpdated()

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/bar.json"

    Timer {
        id: saveTimer
        interval: 150
        repeat: false
        onTriggered: root._writeConfig()
    }

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        printErrors: false

        onFileChanged: reload()

        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (!d) return;
                if (d.position !== undefined) root.position = d.position;
                if (d.autohide !== undefined) root.autohide = d.autohide;
                if (d.floating !== undefined) root.floating = d.floating;
                if (d.height !== undefined) root.height = d.height;
                if (d.bar_scale !== undefined) root.barScale = d.bar_scale;
                if (d.motion !== undefined) root.motion = d.motion;
                if (d.drift_when_silent !== undefined) root.driftWhenSilent = d.drift_when_silent;
                if (d.form !== undefined) root.form = d.form;
                if (d.bar_border !== undefined) root.barBorder = d.bar_border;
                if (d.corner_radius !== undefined) root.cornerRadius = d.corner_radius;
                if (d.panel_tooltip_border !== undefined) root.panelTooltipBorder = d.panel_tooltip_border;
                if (d.depth !== undefined) root.depth = d.depth;
                if (d.frost !== undefined) root.frost = d.frost;
                if (d.gap_top !== undefined) root.gapTop = d.gap_top;
                if (d.gap_bottom !== undefined) root.gapBottom = d.gap_bottom;
                if (d.gap_left !== undefined) root.gapLeft = d.gap_left;
                if (d.gap_right !== undefined) root.gapRight = d.gap_right;
                if (d.accent_follows_wallpaper !== undefined) root.accentFollowsWallpaper = d.accent_follows_wallpaper;
                if (d.accent_slot !== undefined) root.accentSlot = d.accent_slot;
                if (d.picker_style !== undefined) root.pickerStyle = d.picker_style;
                if (d.launcher_logo_mode !== undefined) root.launcherLogoMode = d.launcher_logo_mode;
                if (d.launcher_logo_text !== undefined) root.launcherLogoText = d.launcher_logo_text;
                if (d.launcher_logo_icon !== undefined) root.launcherLogoIcon = d.launcher_logo_icon;
                if (d.workspace_count_mode !== undefined) root.workspaceCountMode = d.workspace_count_mode;
                if (d.workspace_style !== undefined) root.workspaceStyle = d.workspace_style;
                if (d.per_monitor_workspaces !== undefined) root.perMonitorWorkspaces = d.per_monitor_workspaces;
                if (d.multi_monitor_mode !== undefined) root.multiMonitorMode = d.multi_monitor_mode;

                if (d.show_workspaces !== undefined) root.showWorkspaces = d.show_workspaces;
                if (d.show_title !== undefined) root.showTitle = d.show_title;
                if (d.show_island !== undefined) root.showIsland = d.show_island;
                if (d.show_tray !== undefined) root.showTray = d.show_tray;
                if (d.show_battery !== undefined) root.showBattery = d.show_battery;
                if (d.show_network !== undefined) root.showNetwork = d.show_network;
                if (d.show_settings !== undefined) root.showSettings = d.show_settings;
                if (d.show_power !== undefined) root.showPower = d.show_power;
                if (d.show_music !== undefined) root.showMusic = d.show_music;

                if (d.lanes && d.lanes.left && d.lanes.center && d.lanes.right) {
                    let l = d.lanes.left.filter(id => id !== "title");
                    let c = d.lanes.center.filter(id => id !== "title");
                    let r = d.lanes.right.filter(id => id !== "title");
                    const hidden = Array.isArray(d.hidden_widgets) ? d.hidden_widgets : [];
                    const hasWidget = (id) => l.indexOf(id) >= 0 || c.indexOf(id) >= 0 || r.indexOf(id) >= 0 || hidden.indexOf(id) >= 0;
                    if (!hasWidget("notifications")) l.push("notifications");
                    if (!hasWidget("volume")) l.push("volume");
                    if (!hasWidget("brightness")) l.push("brightness");
                    root.lanes = { left: l, center: c, right: r };
                }
                if (Array.isArray(d.hidden_widgets)) {
                    root.hiddenWidgets = d.hidden_widgets;
                }
                root.layoutUpdated();
            } catch (_) {}
        }
    }

    function _writeConfig() {
        const obj = {
            position: root.position,
            autohide: root.autohide,
            floating: root.floating,
            height: root.height,
            bar_scale: root.barScale,
            motion: root.motion,
            drift_when_silent: root.driftWhenSilent,
            form: root.form,
            bar_border: root.barBorder,
            corner_radius: root.cornerRadius,
            panel_tooltip_border: root.panelTooltipBorder,
            depth: root.depth,
            frost: root.frost,
            gap_top: root.gapTop,
            gap_bottom: root.gapBottom,
            gap_left: root.gapLeft,
            gap_right: root.gapRight,
            accent_follows_wallpaper: root.accentFollowsWallpaper,
            accent_slot: root.accentSlot,
            picker_style: root.pickerStyle,
            launcher_logo_mode: root.launcherLogoMode,
            launcher_logo_text: root.launcherLogoText,
            launcher_logo_icon: root.launcherLogoIcon,
            workspace_count_mode: root.workspaceCountMode,
            workspace_style: root.workspaceStyle,
            per_monitor_workspaces: root.perMonitorWorkspaces,
            multi_monitor_mode: root.multiMonitorMode,
            show_workspaces: root.showWorkspaces,
            show_title: root.showTitle,
            show_island: root.showIsland,
            show_tray: root.showTray,
            show_battery: root.showBattery,
            show_network: root.showNetwork,
            show_settings: root.showSettings,
            show_power: root.showPower,
            show_music: root.showMusic,
            lanes: root.lanes,
            hidden_widgets: root.hiddenWidgets
        };
        configFile.setText(JSON.stringify(obj, null, 2));
    }

    function scheduleSave() { saveTimer.restart(); }

    function setPosition(pos) { if (pos && root.position !== pos) { root.position = pos; saveTimer.restart(); } }
    function setAutohide(val) { if (root.autohide !== val) { root.autohide = val; saveTimer.restart(); } }
    function setFloating(val) { if (root.floating !== val) { root.floating = val; saveTimer.restart(); } }
    function setHeight(h) { if (root.height !== h) { root.height = h; saveTimer.restart(); } }
    function setBarScale(s) { root.barScale = Math.max(0.8, Math.min(2.0, s)); saveTimer.restart(); }
    function setMotion(m) { if (m && root.motion !== m) { root.motion = m; saveTimer.restart(); } }
    function setDriftWhenSilent(v) { root.driftWhenSilent = v; saveTimer.restart(); }
    function setForm(f) {
        if (f && root.form !== f) {
            root.form = f;
            root.showIsland = (f === "island");
            if (f === "island" && root.position !== "top") {
                root.position = "top";
            } else if (f === "notch" && (root.position === "left" || root.position === "right")) {
                root.position = "top";
            }
            saveTimer.restart();
        }
    }
    function setBarBorder(v) { root.barBorder = v; saveTimer.restart(); }
    function setCornerRadius(r) { root.cornerRadius = r; saveTimer.restart(); }
    function setPanelTooltipBorder(v) { root.panelTooltipBorder = v; saveTimer.restart(); }
    function setDepth(v) { root.depth = v; saveTimer.restart(); }
    function setFrost(v) { root.frost = v; saveTimer.restart(); }
    function setGap(edge, val) {
        if (edge === "top") root.gapTop = val;
        else if (edge === "bottom") root.gapBottom = val;
        else if (edge === "left") root.gapLeft = val;
        else if (edge === "right") root.gapRight = val;
        saveTimer.restart();
    }
    function setAccentFollowsWallpaper(v) { root.accentFollowsWallpaper = v; saveTimer.restart(); }
    function setAccentSlot(s) { root.accentSlot = s; saveTimer.restart(); }
    function setPickerStyle(s) { root.pickerStyle = s; saveTimer.restart(); }
    function setLauncherLogoMode(m) { root.launcherLogoMode = m; saveTimer.restart(); }
    function setLauncherLogoText(t) { root.launcherLogoText = t; saveTimer.restart(); }
    function setLauncherLogoIcon(i) { root.launcherLogoIcon = i; saveTimer.restart(); }
    function setWorkspaceCountMode(m) { root.workspaceCountMode = m; saveTimer.restart(); }
    function setWorkspaceStyle(s) { if (s && root.workspaceStyle !== s) { root.workspaceStyle = s; saveTimer.restart(); } }
    function setPerMonitorWorkspaces(v) { root.perMonitorWorkspaces = v; saveTimer.restart(); }

    // ── LANE & WIDGET HELPERS ──
    function widgetEntry(id) {
        for (let i = 0; i < widgetCatalog.length; ++i) {
            if (widgetCatalog[i].id === id) return widgetCatalog[i];
        }
        return { id: id, label: id, glyph: "", desc: "", hideable: true };
    }

    function isWidgetShown(id) {
        return hiddenWidgets.indexOf(id) < 0;
    }

    function widgetSection(id) {
        const secs = ["left", "center", "right"];
        for (let s = 0; s < secs.length; ++s) {
            const arr = lanes[secs[s]] || [];
            if (arr.indexOf(id) >= 0) return secs[s];
        }
        return "";
    }

    function setWidgetShown(id, on) {
        let nextHidden = hiddenWidgets.slice();
        const idx = nextHidden.indexOf(id);
        if (on && idx >= 0) {
            nextHidden.splice(idx, 1);
        } else if (!on && idx < 0) {
            nextHidden.push(id);
        }
        if (on && widgetSection(id) === "") {
            let nl = { left: lanes.left.slice(), center: lanes.center.slice(), right: lanes.right.slice() };
            nl.right.push(id);
            lanes = nl;
        }
        hiddenWidgets = nextHidden;
        if (id === "workspaces") showWorkspaces = on;
        else if (id === "title") showTitle = on;
        else if (id === "battery") showBattery = on;
        else if (id === "wifi" || id === "bluetooth") showNetwork = isWidgetShown("wifi") || isWidgetShown("bluetooth");
        else if (id === "settings") showSettings = on;
        else if (id === "power") showPower = on;
        else if (id === "music") showMusic = on;
        layoutUpdated();
        saveTimer.restart();
    }

    function moveWidget(id, targetSection, targetIndex) {
        let nl = { left: lanes.left.slice(), center: lanes.center.slice(), right: lanes.right.slice() };
        const secs = ["left", "center", "right"];
        for (let s = 0; s < secs.length; ++s) {
            const arr = nl[secs[s]];
            const pos = arr.indexOf(id);
            if (pos >= 0) arr.splice(pos, 1);
        }
        const dest = nl[targetSection];
        if (!dest) return;
        const clamped = Math.max(0, Math.min(dest.length, targetIndex));
        dest.splice(clamped, 0, id);
        lanes = nl;
        layoutUpdated();
        saveTimer.restart();
    }

    function resetLayout() {
        lanes = {
            left:   defaultLanes.left.slice(),
            center: defaultLanes.center.slice(),
            right:  defaultLanes.right.slice()
        };
        hiddenWidgets = ["cpu", "memory"];
        showWorkspaces = true;
        showTitle = true;
        showBattery = true;
        showNetwork = true;
        showSettings = true;
        showPower = true;
        showMusic = true;
        layoutUpdated();
        saveTimer.restart();
    }

    function resetDefaults() {
        root.position = "top";
        root.autohide = false;
        root.floating = true;
        root.height = 44;
        root.barScale = 1.0;
        root.motion = "off";
        root.driftWhenSilent = false;
        root.form = "island";
        root.showIsland = true;
        root.barBorder = true;
        root.cornerRadius = 10;
        root.panelTooltipBorder = true;
        root.depth = false;
        root.frost = false;
        root.gapTop = 0;
        root.gapBottom = 0;
        root.gapLeft = 0;
        root.gapRight = 0;
        root.accentFollowsWallpaper = true;
        root.accentSlot = "primary";
        root.pickerStyle = "tanzaku";
        root.launcherLogoMode = "text";
        root.launcherLogoText = "NEXA";
        root.launcherLogoIcon = "󰣇";
        root.workspaceCountMode = "5";
        root.workspaceStyle = "dots";
        root.perMonitorWorkspaces = false;
        resetLayout();
    }
}
