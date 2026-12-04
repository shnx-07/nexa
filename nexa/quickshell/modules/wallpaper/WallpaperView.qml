import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Controls
import QtMultimedia
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    visible: false
    focusable: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore

    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string nexad: Quickshell.env("NEXAD_BIN") || (homeDir + "/.config/nexa/rust/target/release/nexad")

    function fileUrl(path) {
        if (!path || path.length === 0) return "";
        if (path.startsWith("file://")) return path;
        return "file://" + encodeURI(path);
    }

    property bool loaded: false
    property string currentFilter: "All"
    property string applyTarget: "Background"
    property string overrideMonitorTarget: ""
    property int currentIndex: 0
    property string currentWallpaperPath: ""
    property string currentLockWallpaperPath: ""
    property string viewMode: "carousel" // "carousel" | "grid"
    property string layoutPreset: "nexa" // "nexa" | "slices" | "depth" | "hex" | "wall" | "sandy" | "hand" | "collection" | "duel"
    readonly property bool isSpecialPreset: root.layoutPreset !== "nexa"
        && root.layoutPreset !== "wall"
    property string searchQuery: ""
    property int hueFilter: -1
    property string sortMode: "Newest"
    property string currentFolder: ""
    property bool userSelectedFolder: false
    property string themeMode: "dark"
    property string themeStyle: "wallpaperFull"

    // Persisted Wallpaper Engine Settings (backed by nexad wallpaper settings)
    property var engineSettings: ({
        fill_mode: "fill",
        transition_effect: "random",
        transition_duration_ms: 950,
        monitor_target: "*",
        video_mute: true,
        video_volume: 50,
        idle_pause_seconds: 0,
        auto_theme: true,
        recursive_scan: true,
        default_sort: "Newest",
        close_on_apply: true,
        jump_to_active_on_open: true
    })
    property var availableMonitors: []
    property var availableFolders: [{ label: "Wallpapers", path: "" }]
    property var cacheStats: ({ cached_files: 0, cache_formatted: "0 B" })

    readonly property string effectiveActiveWallpaperPath: {
        const t = (root.applyTarget || "Background").toLowerCase();
        if ((t === "lock screen" || t === "lockscreen" || t === "lock") && root.currentLockWallpaperPath.length > 0) {
            return root.currentLockWallpaperPath;
        }
        return root.currentWallpaperPath;
    }

    function unescapeConfVal(raw) {
        if (!raw) return "";
        let s = raw.trim();
        if ((s.startsWith("\"") && s.endsWith("\"")) || (s.startsWith("'") && s.endsWith("'"))) {
            return s.substring(1, s.length - 1);
        }
        return s.replace(/\\(.)/g, "$1");
    }

    function loadEngineSettings() {
        if (!engineSettingsGetProc.running) engineSettingsGetProc.running = true;
    }

    function updateEngineSettings(patch) {
        const merged = Object.assign({}, root.engineSettings, patch || {});
        root.engineSettings = merged;
        if (patch && patch.default_sort && patch.default_sort !== root.sortMode) {
            root.sortMode = patch.default_sort;
            root.populateModel();
        }
        engineSettingsSetProc.command = [nexad, "wallpaper", "settings", "set", JSON.stringify(merged)];
        engineSettingsSetProc.running = true;
        if (patch && patch.recursive_scan !== undefined) {
            Qt.callLater(root.reload);
        }
    }

    function runEngineAction(subcmd, arg) {
        const cmd = [nexad, "wallpaper", "settings", subcmd];
        if (arg !== undefined && arg !== null && String(arg).length > 0) cmd.push(String(arg));
        engineActionProc.command = cmd;
        engineActionProc.running = true;
    }

    function setThemeStyleAndMode(style, mode) {
        const nextStyle = style === "wallpaperAccents" ? "wallpaperAccents" : "wallpaperFull";
        const nextMode = String(mode || root.themeMode).toLowerCase() === "light" ? "light" : "dark";
        root.themeStyle = nextStyle;
        root.themeMode = nextMode;
        Quickshell.execDetached([nexad, "theme", "apply-style", nextStyle, nextMode]);
    }

    function syncFolderToCurrentWallpaper() {
        if (root.userSelectedFolder || !root.currentWallpaperPath) return false;
        const inSlideshow = root.currentWallpaperPath === root.slideshowFolder || root.currentWallpaperPath.startsWith(root.slideshowFolder + "/");
        const targetFolder = inSlideshow ? root.slideshowFolder : "";
        if (root.currentFolder !== targetFolder) {
            root.currentFolder = targetFolder;
            return true;
        }
        return false;
    }

    function setThemeMode(mode) {
        const next = String(mode).toLowerCase() === "light" ? "light" : "dark";
        const styleToUse = root.themeStyle === "wallpaperAccents" ? "wallpaperAccents" : "wallpaperFull";
        if (root.themeMode === next && (root.themeStyle === "wallpaperFull" || root.themeStyle === "wallpaperAccents")) return;
        root.themeMode = next;
        root.themeStyle = styleToUse;
        Quickshell.execDetached([nexad, "theme", "apply-style", styleToUse, next]);
    }

    // Slideshow state
    property bool slideshowEnabled: false
    property bool slideshowPaused: false
    property string slideshowInterval: "30m"
    property string slideshowType: "All"
    property string slideshowTarget: "Background"
    property string slideshowOrder: "shuffle"
    property string slideshowSource: "slideshow"
    property string slideshowLastWallpaper: ""
    readonly property string slideshowFolder: homeDir + "/Pictures/Wallpapers/Slideshow"
    readonly property string effectiveFolder: root.slideshowEnabled
        ? root.slideshowFolder
        : (root.currentFolder.length > 0 ? root.currentFolder : "")

    onSlideshowEnabledChanged: {
        if (root.slideshowEnabled) {
            root.currentFolder = root.slideshowFolder;
            root.reload();
        }
    }

    function setSlideshowEnabled(on) {
        const next = on === true;
        root.slideshowEnabled = next;
        Quickshell.execDetached([nexad, "wallpaper", "slideshow", "set", "enabled", next ? "true" : "false"]);
        if (next) {
            root.currentFolder = root.slideshowFolder;
        } else if (root.currentFolder === root.slideshowFolder && !root.userSelectedFolder) {
            root.currentFolder = "";
        }
        root.reload();
    }

    function updateSlideshow(key, val) {
        Quickshell.execDetached([nexad, "wallpaper", "slideshow", "set", key, String(val)]);
    }

    function nextSlideshow() {
        Quickshell.execDetached([nexad, "wallpaper", "slideshow", "next"]);
    }

    function refreshWallpapers() {
        Quickshell.execDetached([nexad, "wallpaper", "refresh"]);
        root.reload();
    }

    function closeWallpaper() {
        if (wallpaperSettingsLoader.item && wallpaperSettingsLoader.item.visible) {
            wallpaperSettingsLoader.item.close();
            return;
        }
        root.visible = false;
    }

    function setViewMode(mode) {
        if (mode !== "carousel" && mode !== "grid") return;
        root.viewMode = mode;
        if (mode === "grid" && root.layoutPreset !== "wall") {
            root.layoutPreset = "wall";
        } else if (mode === "carousel" && root.layoutPreset === "wall") {
            root.layoutPreset = "nexa";
        }
        viewStateFile.setText(JSON.stringify({ viewMode: root.viewMode, layoutPreset: root.layoutPreset }, null, 2));
        root.layoutMetrics = root.computePresetMetrics(root.layoutPreset);
        if (root.viewMode !== "grid") {
            carouselList.forceActiveFocus();
        }
    }

    function setLayoutPreset(preset) {
        const valid = ["nexa", "slices", "depth", "hex", "wall", "sandy", "hand", "collection", "duel"];
        if (valid.indexOf(preset) < 0) return;
        root.layoutPreset = preset;
        root.viewMode = (preset === "wall") ? "grid" : "carousel";
        viewStateFile.setText(JSON.stringify({ viewMode: root.viewMode, layoutPreset: root.layoutPreset }, null, 2));
        root.layoutMetrics = root.computePresetMetrics(preset);
        if (root.viewMode !== "grid") {
            carouselList.forceActiveFocus();
        }
    }

    function computePresetMetrics(preset) {
        const w = root.width > 100 ? root.width : 1920;
        const h = root.height > 100 ? root.height : 1080;
        const small = w < 1400;
        const baseH = Math.max(280, Math.min(440, h * 0.40));
        switch (preset) {
        case "slices":
            return { card_width: small ? 188 : 220, card_height: baseH, selected_width: small ? 640 : 880, selected_height: baseH, side_width: small ? 188 : 220, item_spacing: 14, skew_factor: -0.305, media_center_offset: 0.32, tilt_deg: 0, arc_y: 0, scale_step: 0, corner_radius: 18 };
        case "depth":
            return { card_width: 380, card_height: baseH, selected_width: small ? 580 : 700, selected_height: baseH + 40, side_width: small ? 240 : 300, item_spacing: -28, skew_factor: 0, media_center_offset: 0.32, tilt_deg: 0, arc_y: 0, scale_step: 0.14, corner_radius: 16 };
        case "duel":
            return { card_width: 400, card_height: 420, selected_width: small ? 520 : 640, selected_height: 450, side_width: 400, item_spacing: 12, skew_factor: -0.35, media_center_offset: 0.32, tilt_deg: 0, arc_y: 0, scale_step: 0.02, corner_radius: 14 };
        case "nexa":
        default:
            return { card_width: 400, card_height: 420, selected_width: 600, selected_height: 450, side_width: 200, item_spacing: 10, skew_factor: -0.35, media_center_offset: 0.32, tilt_deg: 0, arc_y: 0, scale_step: 0, corner_radius: 14 };
        }
    }

    function toggleViewMode() {
        root.setViewMode(root.viewMode === "carousel" ? "grid" : "carousel");
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: root.visible
        onActivated: root.closeWallpaper()
    }

    Shortcut {
        sequence: "/"
        context: Qt.ApplicationShortcut
        enabled: root.visible && !searchInput.activeFocus
        onActivated: { searchInput.forceActiveFocus(); searchInput.selectAll(); }
    }

    Shortcut {
        sequence: "M"
        context: Qt.ApplicationShortcut
        enabled: root.visible && !searchInput.activeFocus
        onActivated: root.toggleViewMode()
    }

    Shortcut {
        sequence: "G"
        context: Qt.ApplicationShortcut
        enabled: root.visible && !searchInput.activeFocus
        onActivated: root.toggleViewMode()
    }

    function handleDirection(dx, dy) {
        if (specialPresetLoader.active && specialPresetLoader.item && typeof specialPresetLoader.item.navigateDirection === "function") {
            specialPresetLoader.item.navigateDirection(dx, dy);
            return;
        }
        if (dx !== 0) root.stepIndex(dx);
    }

    Shortcut {
        sequence: "Left"
        context: Qt.ApplicationShortcut
        enabled: root.visible && root.viewMode !== "grid" && !searchInput.activeFocus
        onActivated: root.handleDirection(-1, 0)
    }

    Shortcut {
        sequence: "Right"
        context: Qt.ApplicationShortcut
        enabled: root.visible && root.viewMode !== "grid" && !searchInput.activeFocus
        onActivated: root.handleDirection(1, 0)
    }

    Shortcut {
        sequence: "Up"
        context: Qt.ApplicationShortcut
        enabled: root.visible && root.viewMode !== "grid" && !searchInput.activeFocus
        onActivated: root.handleDirection(0, -1)
    }

    Shortcut {
        sequence: "Down"
        context: Qt.ApplicationShortcut
        enabled: root.visible && root.viewMode !== "grid" && !searchInput.activeFocus
        onActivated: root.handleDirection(0, 1)
    }

    function handleApplyRequest() {
        if (root.viewMode === "grid") {
            if (slideshowLoader.item && typeof slideshowLoader.item.applySelected === "function") {
                slideshowLoader.item.applySelected();
            }
        } else {
            root.applySelected();
        }
    }

    Shortcut {
        sequence: "Return"
        context: Qt.ApplicationShortcut
        enabled: root.visible
        onActivated: root.handleApplyRequest()
    }

    Shortcut {
        sequence: "Enter"
        context: Qt.ApplicationShortcut
        enabled: root.visible
        onActivated: root.handleApplyRequest()
    }

    // =========================================================================
    // [EXTENSION POINT]: SKEWED PAPER CAROUSEL LAYOUT METRICS (-0.35 Skew)
    // =========================================================================
    property var layoutMetrics: ({
        card_width: 400, card_height: 420, selected_width: 600, selected_height: 450,
        side_width: 200, item_spacing: 10, skew_factor: -0.35, media_center_offset: 0.32,
        tilt_deg: 0, arc_y: 0, scale_step: 0, corner_radius: 14, is_grid: false
    })
    readonly property var activeMetrics: root.layoutMetrics
    readonly property real selectedWidth: activeMetrics.selected_width || 600
    readonly property real selectedHeight: activeMetrics.selected_height || 450
    readonly property real sideWidth: activeMetrics.side_width || 200
    readonly property real cardHeight: activeMetrics.card_height || 420
    readonly property real itemSpacing: activeMetrics.item_spacing !== undefined ? activeMetrics.item_spacing : 10
    readonly property real skewFactor: activeMetrics.skew_factor !== undefined ? activeMetrics.skew_factor : -0.35
    readonly property real tiltDeg: activeMetrics.tilt_deg || 0
    readonly property real arcY: activeMetrics.arc_y || 0
    readonly property real scaleStep: activeMetrics.scale_step || 0
    readonly property real cornerRadius: activeMetrics.corner_radius || 14

    Process {
        id: layoutProcess
        command: [nexad, "wallpaper", "layout", "--width", String(root.width || 1920), "--height", String(root.height || 1080), "--mode", root.layoutPreset]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    const parsed = JSON.parse(this.text.trim());
                    if (parsed.active) root.layoutMetrics = parsed.active;
                    else if (parsed.carousel) root.layoutMetrics = parsed.carousel;
                } catch (e) {}
            }
        }
    }

    // Config file sync with Nexa Settings
    FileView {
        id: slideshowFileView
        path: homeDir + "/.config/nexa/config/slideshow.json"
        watchChanges: true
        onFileChanged: slideshowFileView.reload()
        onLoaded: {
            try {
                const st = JSON.parse(text());
                root.slideshowEnabled = st.enabled === true;
                root.slideshowPaused = st.paused === true;
                root.slideshowInterval = st.interval || "30m";
                root.slideshowType = st.type_filter || "All";
                root.slideshowTarget = st.apply_target || "Background";
                root.slideshowOrder = st.order || "shuffle";
                root.slideshowSource = st.source || "slideshow";
                root.applyTarget = st.apply_target || "Background";
                root.slideshowLastWallpaper = st.last_wallpaper || "";
            } catch (e) {}
        }
    }

    FileView {
        id: wallpaperConfView
        path: homeDir + "/.config/nexa/config/wallpaper.conf"
        watchChanges: true
        onFileChanged: wallpaperConfView.reload()
        onLoaded: {
            const m = text().match(/WALLPAPER=(.+)/);
            if (m && m[1]) {
                root.currentWallpaperPath = root.unescapeConfVal(m[1]);
                if (root.syncFolderToCurrentWallpaper()) {
                    root.reload();
                }
            }
        }
    }

    FileView {
        id: lockscreenConfView
        path: homeDir + "/.config/nexa/config/lockscreen.conf"
        watchChanges: true
        onFileChanged: lockscreenConfView.reload()
        onLoaded: {
            const m = text().match(/WALLPAPER=(.+)/);
            if (m && m[1]) root.currentLockWallpaperPath = root.unescapeConfVal(m[1]);
        }
    }

    FileView {
        id: themeConfView
        path: homeDir + "/.config/nexa/config/theme.conf"
        watchChanges: true
        onFileChanged: themeConfView.reload()
        onLoaded: {
            const m = text().match(/MODE=(.+)/);
            if (m && m[1]) {
                const parsed = m[1].replace(/^["']|["']$/g, "").trim().toLowerCase();
                if (parsed === "light" || parsed === "dark") root.themeMode = parsed;
            }
            const s = text().match(/STYLE=(.+)/);
            if (s && s[1]) {
                root.themeStyle = s[1].replace(/^["']|["']$/g, "").trim();
            }
        }
    }

    FileView {
        id: viewStateFile
        path: homeDir + "/.config/nexa/config/wallpaper_view.json"
        watchChanges: true
        onFileChanged: viewStateFile.reload()
        onLoaded: {
            try {
                const st = JSON.parse(text());
                if (st && (st.viewMode === "carousel" || st.viewMode === "grid")) {
                    root.viewMode = st.viewMode;
                } else if (st && st.viewMode === "ryoku") {
                    root.viewMode = "carousel";
                }
                if (st && st.layoutPreset) {
                    root.layoutPreset = st.layoutPreset;
                    root.layoutMetrics = root.computePresetMetrics(st.layoutPreset);
                }
            } catch (e) {}
        }
    }

    function applyParsedEngineSettings(parsed) {
        if (!parsed) return;
        root.engineSettings = {
            fill_mode: parsed.fill_mode || "fill",
            transition_effect: parsed.transition_effect || "random",
            transition_duration_ms: parsed.transition_duration_ms !== undefined ? parsed.transition_duration_ms : 950,
            monitor_target: parsed.monitor_target || "*",
            video_mute: parsed.video_mute !== undefined ? !!parsed.video_mute : true,
            video_volume: parsed.video_volume !== undefined ? parsed.video_volume : 50,
            idle_pause_seconds: parsed.idle_pause_seconds || 0,
            auto_theme: parsed.auto_theme !== undefined ? !!parsed.auto_theme : true,
            recursive_scan: parsed.recursive_scan !== undefined ? !!parsed.recursive_scan : true,
            default_sort: parsed.default_sort || "Newest",
            close_on_apply: parsed.close_on_apply !== undefined ? !!parsed.close_on_apply : true,
            jump_to_active_on_open: parsed.jump_to_active_on_open !== undefined ? !!parsed.jump_to_active_on_open : true
        };
        if (Array.isArray(parsed.monitors)) root.availableMonitors = parsed.monitors;
        if (Array.isArray(parsed.folders) && parsed.folders.length > 0) root.availableFolders = parsed.folders;
        if (parsed.cache) root.cacheStats = parsed.cache;
    }

    Process {
        id: engineSettingsGetProc
        command: [nexad, "wallpaper", "settings", "get"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    const parsed = JSON.parse(this.text.trim());
                    const firstLoad = !root.loaded;
                    root.applyParsedEngineSettings(parsed);
                    if (firstLoad && parsed.default_sort) {
                        root.sortMode = parsed.default_sort;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: engineSettingsSetProc
        command: ["true"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try { root.applyParsedEngineSettings(JSON.parse(this.text.trim())); } catch (e) {}
            }
        }
    }

    Process {
        id: engineActionProc
        command: ["true"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadEngineSettings();
                root.reload();
            }
        }
    }

    // Rust Wallpaper List Scanner
    property var rawWallpapers: []
    property string _lastListSignature: ""
    Process {
        id: listProcess
        command: root.effectiveFolder.length > 0
            ? [nexad, "wallpaper", "list", root.effectiveFolder, "--sort", root.sortMode, "--json"]
            : [nexad, "wallpaper", "list", "--sort", root.sortMode, "--json"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    const data = JSON.parse(this.text.trim());
                    if (data.current_desktop) root.currentWallpaperPath = data.current_desktop;
                    if (data.current_lock) root.currentLockWallpaperPath = data.current_lock;
                    if (root.syncFolderToCurrentWallpaper()) {
                        Qt.callLater(root.reload);
                        return;
                    }
                    const incoming = data.wallpapers || [];
                    const firstPath = incoming.length > 0 ? (incoming[0].path || "") : "";
                    const lastPath = incoming.length > 0 ? (incoming[incoming.length - 1].path || "") : "";
                    const sig = root.effectiveFolder + "|" + root.sortMode + "|" + incoming.length + "|" + firstPath + "|" + lastPath;
                    if (root.loaded && sig === root._lastListSignature && filteredModel.count > 0) {
                        return;
                    }
                    root._lastListSignature = sig;
                    root.rawWallpapers = incoming;
                    root.populateModel();
                    root.loaded = true;
                } catch (e) {
                    console.warn("[WallpaperView] List JSON parse error:", e);
                }
            }
        }
    }

    // Idempotency: Avoid redundant wallpaper re-application if already active on target
    function isCurrentlyApplied(path, target) {
        if (!path || path.trim() === "") return false;
        const norm = p => {
            if (!p) return "";
            let s = p.trim().replace(/^file:\/\//, "");
            try { return decodeURI(s); } catch (e) { return s; }
        };
        const pNorm = norm(path);
        const deskNorm = norm(root.currentWallpaperPath);
        const lockNorm = norm(root.currentLockWallpaperPath);
        const t = (target || root.applyTarget || "Background").toLowerCase();

        if (t === "background") {
            return pNorm !== "" && pNorm === deskNorm;
        } else if (t === "lock screen" || t === "lock" || t === "lockscreen") {
            return pNorm !== "" && pNorm === lockNorm;
        } else if (t === "both") {
            return pNorm !== "" && pNorm === deskNorm && pNorm === lockNorm;
        }
        return false;
    }

    // Rust Wallpaper Apply Engine (apply.rs)
    function applySelected(pathOverride) {
        let p = pathOverride;
        if (!p && filteredModel.count > 0 && carouselList.currentIndex >= 0 && carouselList.currentIndex < filteredModel.count) {
            p = filteredModel.get(carouselList.currentIndex).wallPath;
        }
        if (!p) return;
        const target = root.applyTarget || "Background";
        const effMonitor = (root.overrideMonitorTarget && root.overrideMonitorTarget.length > 0)
            ? root.overrideMonitorTarget
            : (root.engineSettings.monitor_target || "*");

        if (effMonitor === "*" && root.isCurrentlyApplied(p, target)) {
            console.log("[WallpaperView] Wallpaper is already applied to target (" + target + "):", p);
            if (root.engineSettings.close_on_apply !== false) root.closeWallpaper();
            return;
        }

        const applyCmd = [nexad, "wallpaper", "apply", p, "--target", target];
        if (effMonitor && effMonitor !== "*") {
            applyCmd.push("--monitor", effMonitor);
        }
        Quickshell.execDetached(applyCmd);
        root.overrideMonitorTarget = "";
        if (root.slideshowEnabled) {
            Quickshell.execDetached([nexad, "wallpaper", "slideshow", "set", "--current", p]);
        }
        const t = target.toLowerCase();
        if (t === "background" || t === "both") {
            root.currentWallpaperPath = p;
        }
        if (t === "lock screen" || t === "lock" || t === "lockscreen" || t === "both") {
            root.currentLockWallpaperPath = p;
        }
        if (root.engineSettings.close_on_apply !== false) {
            root.closeWallpaper();
        }
    }

    function toggleSlideshow() {
        const nextState = !root.slideshowEnabled;
        root.slideshowEnabled = nextState;
        dispatchSlideshowCmd(["set", "--enabled", nextState ? "true" : "false"]);
        if (!nextState && root.viewMode !== "grid") {
            carouselList.forceActiveFocus();
        }
    }

    function dispatchSlideshowCmd(args) {
        Quickshell.execDetached([nexad, "wallpaper", "slideshow"].concat(args));
    }

    Process {
        id: nextProcess
        command: [nexad, "wallpaper", "slideshow", "next"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    const res = JSON.parse(this.text.trim());
                    if (res && res.wallpaper) {
                        root.slideshowLastWallpaper = res.wallpaper;
                        if (root.applyTarget === "Background" || root.applyTarget === "Both") {
                            root.currentWallpaperPath = res.wallpaper;
                        }
                        if (root.applyTarget === "Lock Screen" || root.applyTarget === "Both") {
                            root.currentLockWallpaperPath = res.wallpaper;
                        }
                    }
                } catch (e) {}
            }
        }
    }

    // Matugen Info & Palette Process
    property var currentSelectedInfo: null
    property var wallpaperHueMap: ({})
    property var _infoCache: ({})

    Process {
        id: infoProcess
        property string pendingPath: ""
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    const parsed = JSON.parse(this.text.trim());
                    if (infoProcess.pendingPath.length > 0) {
                        root._infoCache[infoProcess.pendingPath] = parsed;
                    }
                    root.currentSelectedInfo = parsed;
                    if (parsed && parsed.path && parsed.palette && parsed.palette.primary) {
                        const h = root.hexToHueBucket(parsed.palette.primary);
                        root.wallpaperHueMap[parsed.path] = h;
                    }
                } catch (e) {}
            }
        }
    }

    Timer {
        id: infoDebounce; interval: 80; repeat: false
        onTriggered: {
            if (filteredModel.count > 0 && carouselList.currentIndex >= 0 && carouselList.currentIndex < filteredModel.count) {
                const cur = filteredModel.get(carouselList.currentIndex);
                if (cur && cur.wallPath) {
                    if (root._infoCache[cur.wallPath]) {
                        root.currentSelectedInfo = root._infoCache[cur.wallPath];
                        return;
                    }
                    infoProcess.pendingPath = cur.wallPath;
                    infoProcess.command = [nexad, "wallpaper", "info", cur.wallPath];
                    infoProcess.running = true;
                }
            }
        }
    }

    // Fluid Spring & Jiggle Physics Engine (Mapped to Nexa Theme Motion Settings)
    property real jiggleOffset: 0.0
    property real jiggleVelocity: 0.0
    readonly property real jiggleStiffness: NexaUI.NexaMotion.useSpring("wallpaper") ? (NexaUI.NexaMotion.springStiffness * 18.0) : 140.0
    readonly property real jiggleDamping: NexaUI.NexaMotion.useSpring("wallpaper") ? (NexaUI.NexaMotion.springDamping * 28.0) : 8.5
    property real lastContentX: 0.0

    function triggerJiggle(direction) {
        if (!NexaUI.NexaMotion.useSpring("wallpaper")) return;
        jiggleVelocity += direction * 9.0;
        jigglePhysics.running = true;
    }

    FrameAnimation {
        id: jigglePhysics
        running: false

        onTriggered: {
            const dt = Math.min(frameTime, 0.04);
            if (dt <= 0.0001) return;

            const currentX = carouselList.contentX;
            const contentDx = currentX - root.lastContentX;
            root.lastContentX = currentX;

            if (carouselList.moving && Math.abs(contentDx) > 0.3) {
                root.jiggleVelocity += (-contentDx / dt) * 0.0006;
            }

            const springForce = (-root.jiggleStiffness * root.jiggleOffset) - (root.jiggleDamping * root.jiggleVelocity);
            root.jiggleVelocity += springForce * dt;
            root.jiggleOffset += root.jiggleVelocity * dt;

            if (Math.abs(root.jiggleOffset) < 0.0005 && Math.abs(root.jiggleVelocity) < 0.003 && !carouselList.moving) {
                root.jiggleOffset = 0.0;
                root.jiggleVelocity = 0.0;
                running = false;
            }
        }
    }

    // High-Speed Filtered Model
    ListModel { id: filteredModel }

    function stepIndex(direction) {
        if (filteredModel.count <= 0) return;
        const count = filteredModel.count;
        let next = (carouselList.currentIndex + direction) % count;
        if (next < 0) next += count;
        triggerJiggle(direction);
        carouselList.currentIndex = next;
    }

    function hexToHueBucket(hex) {
        if (!hex || hex === "#------" || hex.length < 7) return 99;
        const r = parseInt(hex.slice(1, 3), 16) / 255;
        const g = parseInt(hex.slice(3, 5), 16) / 255;
        const b = parseInt(hex.slice(5, 7), 16) / 255;
        const max = Math.max(r, g, b), min = Math.min(r, g, b);
        const d = max - min;
        if (max === 0 || d < 0.08) return 99; // Grey / Low Saturation
        let h = 0;
        if (max === r) h = ((g - b) / d) % 6;
        else if (max === g) h = (b - r) / d + 2;
        else h = (r - g) / d + 4;
        h = Math.round(h * 60);
        if (h < 0) h += 360;
        return Math.floor(((h + 15) % 360) / 30);
    }

    function populateModel() {
        const f = root.currentFilter.toLowerCase();
        const q = root.searchQuery.trim().toLowerCase();
        filteredModel.clear();
        let targetIdx = 0;
        let batch = [];
        for (let i = 0; i < root.rawWallpapers.length; ++i) {
            const it = root.rawWallpapers[i];
            const kind = (it.kind || "").toLowerCase();
            if (f !== "all" && kind !== f) continue;
            if (q.length > 0 && !(it.name || "").toLowerCase().includes(q)) continue;

            // Color / Theme Hue Filter
            if (root.hueFilter !== -1) {
                let wallHue = -1;
                if (it.hue !== undefined && it.hue !== null) {
                    wallHue = it.hue;
                } else if (it.primary_color) {
                    wallHue = root.hexToHueBucket(it.primary_color);
                } else if (root.wallpaperHueMap[it.path] !== undefined) {
                    wallHue = root.wallpaperHueMap[it.path];
                }
                if (wallHue !== -1 && wallHue !== root.hueFilter) {
                    continue;
                }
            }

            batch.push({
                wallType: it.kind, wallPath: it.path, wallThumb: it.thumb,
                wallProxy: it.proxy, wallName: it.name, formattedSize: it.formatted_size,
                sizeBytes: it.size_bytes || 0, mtimeSecs: it.mtime_secs || 0, id: it.id || i,
                primaryColor: it.primary_color || "", hue: it.hue !== undefined ? it.hue : -1
            });
        }

        // Sorting (Newest, Oldest, Name, Size)
        if (root.sortMode === "Newest") {
            batch.sort((a, b) => (b.mtimeSecs || 0) - (a.mtimeSecs || 0) || (a.wallName || "").localeCompare(b.wallName || ""));
        } else if (root.sortMode === "Oldest") {
            batch.sort((a, b) => (a.mtimeSecs || 0) - (b.mtimeSecs || 0) || (a.wallName || "").localeCompare(b.wallName || ""));
        } else if (root.sortMode === "Name") {
            batch.sort((a, b) => (a.wallName || "").localeCompare(b.wallName || ""));
        } else if (root.sortMode === "Size") {
            batch.sort((a, b) => (b.sizeBytes || 0) - (a.sizeBytes || 0));
        }

        const activePath = root.effectiveActiveWallpaperPath;
        const activeName = activePath ? activePath.split("/").pop() : "";

        // Find active wallpaper index (exact path first, then filename fallback)
        let matched = false;
        for (let j = 0; j < batch.length; ++j) {
            if (batch[j].wallPath === activePath) {
                targetIdx = j;
                matched = true;
                break;
            }
        }
        if (!matched && activeName.length > 0) {
            for (let j = 0; j < batch.length; ++j) {
                if (batch[j].wallName === activeName) {
                    targetIdx = j;
                    break;
                }
            }
        }

        if (batch.length > 0) {
            filteredModel.append(batch);
        }
        const clampedIdx = Math.min(targetIdx, Math.max(0, filteredModel.count - 1));
        root.positionAllViewsOnIndex(clampedIdx);
        infoDebounce.restart();
    }

    property bool instantPositioning: false
    property int pendingTargetIndex: -1

    Timer {
        id: postPolishCenterTimer
        interval: 16
        repeat: false
        onTriggered: {
            const tIdx = root.pendingTargetIndex;
            if (tIdx >= 0 && tIdx < filteredModel.count) {
                carouselList.currentIndex = tIdx;
                carouselList.forceLayout();
                carouselList.positionViewAtIndex(tIdx, ListView.Center);
                carouselList.forceLayout();
            }
            root.instantPositioning = false;
            if (tIdx >= 0 && tIdx < filteredModel.count && carouselList.currentIndex !== tIdx) {
                carouselList.currentIndex = tIdx;
            }
        }
    }

    function findActiveIndexInModel() {
        const activePath = root.effectiveActiveWallpaperPath;
        if (!activePath || filteredModel.count <= 0) return -1;
        const activeName = activePath.split("/").pop();
        for (let i = 0; i < filteredModel.count; ++i) {
            const it = filteredModel.get(i);
            if (it && it.wallPath === activePath) return i;
        }
        if (activeName && activeName.length > 0) {
            for (let i = 0; i < filteredModel.count; ++i) {
                const it = filteredModel.get(i);
                if (it && it.wallName === activeName) return i;
            }
        }
        return -1;
    }

    function positionAllViewsOnIndex(idx) {
        if (filteredModel.count <= 0 || idx < 0) return;
        const targetIdx = Math.min(idx, filteredModel.count - 1);
        root.pendingTargetIndex = targetIdx;
        root.instantPositioning = true;

        // Pass 1: jump to targetIdx & instantiate target delegate with SpringAnimation disabled
        carouselList.currentIndex = targetIdx;
        carouselList.forceLayout();
        carouselList.positionViewAtIndex(targetIdx, ListView.Center);

        // Pass 2: relayout instantiated target delegate at full selectedWidth and center precisely
        carouselList.forceLayout();
        carouselList.positionViewAtIndex(targetIdx, ListView.Center);
        carouselList.forceLayout();

        postPolishCenterTimer.restart();

        Qt.callLater(() => {
            if (specialPresetLoader.active && specialPresetLoader.item && typeof specialPresetLoader.item.centerOnCurrent === "function") {
                specialPresetLoader.item.centerOnCurrent();
            }
            if (slideshowLoader.item && typeof slideshowLoader.item.syncCurrentSelection === "function") {
                slideshowLoader.item.syncCurrentSelection();
            }
        });
    }

    function focusActiveWallpaper() {
        const idx = root.findActiveIndexInModel();
        if (idx >= 0) {
            root.positionAllViewsOnIndex(idx);
        }
    }

    onCurrentFilterChanged: {
        populateModel();
        if (root.slideshowEnabled && root.slideshowType !== root.currentFilter) {
            root.slideshowType = root.currentFilter;
            root.dispatchSlideshowCmd(["set", "--type", root.currentFilter.toLowerCase()]);
        }
    }

    onSlideshowTypeChanged: {
        if (root.slideshowEnabled && root.currentFilter !== root.slideshowType) {
            root.currentFilter = root.slideshowType;
        }
    }

    function reload() {
        if (!listProcess.running) listProcess.running = true;
        if (!layoutProcess.running) layoutProcess.running = true;
    }

    Component.onCompleted: {
        loadEngineSettings();
        reload();
    }
    onVisibleChanged: if (visible) {
        root.userSelectedFolder = false;
        if (searchInput.text.length > 0) {
            searchInput.text = "";
            root.searchQuery = "";
        }
        root.loadEngineSettings();
        root.syncFolderToCurrentWallpaper();
        if (root.engineSettings.jump_to_active_on_open !== false) {
            root.focusActiveWallpaper();
        }
        reload();
        if (root.viewMode !== "grid") {
            carouselList.forceActiveFocus();
        }
    }

    // ---------------------------------------------------------
    // Reusable Drop Selector Component (Supports up / down direction)
    // ---------------------------------------------------------
    component DropUpSelector: Item {
        id: selector
        property string label: ""
        property string currentValue: ""
        property var options: []
        property int menuWidth: 160
        property bool alignLeft: false
        property int customHeight: 34
        property string direction: "up" // "up" | "down"
        signal selected(string value)

        implicitWidth: selRow.implicitWidth + 24
        width: implicitWidth
        height: customHeight

        Popup {
            id: dropPopup
            y: selector.direction === "down" ? (selector.height + 6) : (-implicitHeight - 8)
            x: (selector.width - width) / 2
            width: selector.menuWidth
            padding: 6
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

            background: Rectangle {
                radius: 8
                color: NexaUI.NexaColors.surfaceContainer
                border.width: 1
                border.color: NexaUI.NexaColors.borderSubtle
            }

            contentItem: Column {
                spacing: 2
                Repeater {
                    model: selector.options
                    delegate: Rectangle {
                        readonly property bool active: selector.currentValue === modelData
                        width: parent.width; height: 32; radius: 6
                        color: active ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16) : (itemM.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
                        border.width: active ? 1 : 0
                        border.color: NexaUI.NexaColors.primary

                        Text {
                            anchors {
                                left: selector.alignLeft ? parent.left : undefined
                                leftMargin: selector.alignLeft ? 12 : 0
                                centerIn: selector.alignLeft ? undefined : parent
                                verticalCenter: selector.alignLeft ? parent.verticalCenter : undefined
                            }
                            text: modelData
                            color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                            font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeSm; font.weight: active ? NexaUI.NexaTypography.weightSemiBold : NexaUI.NexaTypography.weightNormal
                        }
                        MouseArea {
                            id: itemM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                selector.selected(modelData);
                                dropPopup.close();
                            }
                        }
                    }
                }
            }
        }

        // Trigger Button
        Rectangle {
            anchors.fill: parent; radius: 6
            color: dropPopup.visible ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16) : (btnM.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
            border.width: dropPopup.visible ? 1 : 0
            border.color: NexaUI.NexaColors.primary
            Row {
                id: selRow; anchors.centerIn: parent; spacing: 6
                Text { text: selector.label; color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeSm }
                Text { text: selector.currentValue; color: dropPopup.visible ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeSm; font.weight: NexaUI.NexaTypography.weightSemiBold }
                Text {
                    text: selector.direction === "down" ? (dropPopup.visible ? "▴" : "▾") : (dropPopup.visible ? "▾" : "▴")
                    color: NexaUI.NexaColors.mutedText
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: NexaUI.NexaTypography.sizeXs
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                id: btnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (dropPopup.visible) dropPopup.close();
                    else dropPopup.open();
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)

        MouseArea { anchors.fill: parent; onClicked: root.closeWallpaper() }

        // ============================================================
        // LIVE AMBIENT BACKGROUND CROSSFADE (Carousel View)
        // Softly reflects the active wallpaper's scenery and colors
        // ============================================================
        Item {
            id: ambientBgContainer
            anchors.fill: parent
            visible: root.viewMode !== "grid" && root.visible

            property string activeThumb: {
                if (filteredModel.count <= 0) return "";
                const cur = filteredModel.get(carouselList.currentIndex);
                if (!cur) return "";
                return root.fileUrl(cur.wallThumb && cur.wallThumb.length > 0 ? cur.wallThumb : cur.wallPath);
            }

            property bool toggleA: true
            property string _pendingThumb: ""

            Timer {
                id: ambientBgDebounce
                interval: 75
                repeat: false
                onTriggered: {
                    const nextThumb = ambientBgContainer._pendingThumb;
                    if (!nextThumb || nextThumb === "") return;
                    if (ambientBgContainer.toggleA) {
                        bgImageB.source = nextThumb;
                        bgFadeB.restart();
                    } else {
                        bgImageA.source = nextThumb;
                        bgFadeA.restart();
                    }
                    ambientBgContainer.toggleA = !ambientBgContainer.toggleA;
                }
            }

            onActiveThumbChanged: {
                if (!activeThumb || activeThumb === "") return;
                _pendingThumb = activeThumb;
                if (bgImageA.source == "" && bgImageB.source == "") {
                    bgImageA.source = activeThumb;
                    bgImageA.opacity = 1.0;
                    toggleA = true;
                } else {
                    ambientBgDebounce.restart();
                }
            }

            // Layer A
            Image {
                id: bgImageA
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                sourceSize.width: 960
                sourceSize.height: 540
                opacity: 1.0
            }

            // Layer B
            Image {
                id: bgImageB
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                sourceSize.width: 960
                sourceSize.height: 540
                opacity: 0.0
            }

            // Smooth crossfade animations
            ParallelAnimation {
                id: bgFadeB
                NumberAnimation { target: bgImageB; property: "opacity"; to: 1.0; duration: 420; easing.type: Easing.OutCubic }
                NumberAnimation { target: bgImageA; property: "opacity"; to: 0.0; duration: 420; easing.type: Easing.OutCubic }
            }

            ParallelAnimation {
                id: bgFadeA
                NumberAnimation { target: bgImageA; property: "opacity"; to: 1.0; duration: 420; easing.type: Easing.OutCubic }
                NumberAnimation { target: bgImageB; property: "opacity"; to: 0.0; duration: 420; easing.type: Easing.OutCubic }
            }

            // Ambient Darkening & Contrast Overlay (Keeps cards ultra-sharp and punchy)
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.58)
            }

            // Edge Vignette
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.45) }
                    GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.15) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.55) }
                }
            }
        }

        // ============================================================
        // TOP MASTHEAD & FILTER STRIP (Unified across Carousel and Grid)
        // ============================================================
        Rectangle {
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: 132
            z: 590
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 0.65; color: Qt.rgba(0, 0, 0, 0.22) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        Item {
            id: mastheadArea
            anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: 16; leftMargin: 24; rightMargin: 24 }
            height: 86
            z: 600

            // ROW 1: BRAND + THEME MODE TOGGLE + SEARCH + UNIFIED ACTION DOCK
            RowLayout {
                id: mastheadRow
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: 40
                spacing: 10

                // Left Capsule: Brand & Theme Settings Bridge
                Rectangle {
                    height: 40
                    radius: 8
                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.94)
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle
                    implicitWidth: brandRow.implicitWidth + 20

                    // Specular Highlight
                    Rectangle {
                        anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.10 * NexaUI.NexaOptics.specularIntensity)
                        visible: NexaUI.NexaOptics.specularHighlight
                    }

                    Row {
                        id: brandRow
                        anchors.centerIn: parent
                        spacing: 10

                        // Brand Emblem (力)
                        Rectangle {
                            width: 24; height: 24; radius: 6
                            color: NexaUI.NexaColors.primary
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: "力"
                                color: NexaUI.NexaColors.onPrimary
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.weight: NexaUI.NexaTypography.weightBold
                            }
                        }

                        // Wallpapers (壁紙)
                        Row {
                            spacing: 5
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                text: "Wallpapers"
                                color: NexaUI.NexaColors.text
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: NexaUI.NexaTypography.sizeSm
                                font.weight: NexaUI.NexaTypography.weightSemiBold
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: "壁紙"
                                color: NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: NexaUI.NexaTypography.sizeXs
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Rectangle { width: 1; height: 16; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                        // Theme Settings Bridge Button
                        Rectangle {
                            height: 28
                            radius: 6
                            color: themeBtnMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                            border.width: themeBtnMouse.containsMouse ? 1 : 0
                            border.color: NexaUI.NexaColors.primary
                            implicitWidth: themeBtnRow.implicitWidth + 12
                            anchors.verticalCenter: parent.verticalCenter

                            Row {
                                id: themeBtnRow
                                anchors.centerIn: parent
                                spacing: 5
                                Text {
                                    text: "󰔎"
                                    color: NexaUI.NexaColors.primary
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 13
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: "Theme Settings ↗"
                                    color: themeBtnMouse.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: NexaUI.NexaTypography.sizeXs
                                    font.weight: NexaUI.NexaTypography.weightMedium
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: themeBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.closeWallpaper();
                                    Quickshell.execDetached([nexad, "qs", "settings", "openTab", "system"]);
                                }
                            }
                        }
                    }
                }

                // Direct Dark / Light Mode Segmented Switch
                Rectangle {
                    height: 40
                    radius: 8
                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.94)
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle
                    implicitWidth: modeSwitchRow.implicitWidth + 10

                    Row {
                        id: modeSwitchRow
                        anchors.centerIn: parent
                        spacing: 4

                        Repeater {
                            model: [
                                { id: "dark", label: "Dark", icon: "󰖔" },
                                { id: "light", label: "Light", icon: "󰖨" }
                            ]
                            delegate: Rectangle {
                                id: modePill
                                required property var modelData
                                readonly property bool active: root.themeMode === modelData.id
                                height: 30
                                radius: 6
                                implicitWidth: modePillRow.implicitWidth + 16
                                anchors.verticalCenter: parent.verticalCenter
                                color: active
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                                    : (modePillMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent")
                                border.width: active ? 1 : 0
                                border.color: NexaUI.NexaColors.primary

                                Row {
                                    id: modePillRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Text {
                                        text: modePill.modelData.icon
                                        color: modePill.active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 13
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: modePill.modelData.label
                                        color: modePill.active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: NexaUI.NexaTypography.sizeXs
                                        font.weight: modePill.active ? NexaUI.NexaTypography.weightSemiBold : NexaUI.NexaTypography.weightMedium
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                MouseArea {
                                    id: modePillMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setThemeMode(modePill.modelData.id)
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Right Section: Search Field + Unified Control Dock (Count | View | Close)
                Row {
                    spacing: 8
                    Layout.alignment: Qt.AlignVCenter

                    // Search Bar
                    Rectangle {
                        id: mastheadSearch
                        height: 40
                        radius: 8
                        color: searchInput.activeFocus ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.94)
                        border.width: 1
                        border.color: searchInput.activeFocus ? NexaUI.NexaColors.primary : (root.searchQuery.length > 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle)
                        implicitWidth: searchInput.activeFocus || root.searchQuery.length > 0 ? 250 : 190
                        Behavior on implicitWidth { NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing } }

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 6
                            Text {
                                text: "󰍉"
                                color: searchInput.activeFocus || root.searchQuery.length > 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                                Layout.alignment: Qt.AlignVCenter
                            }
                            Item {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    visible: searchInput.text.length === 0
                                    text: "Search... (/)"
                                    color: NexaUI.NexaColors.mutedText
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: NexaUI.NexaTypography.sizeXs
                                }
                                TextInput {
                                    id: searchInput
                                    anchors.fill: parent
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: NexaUI.NexaColors.text
                                    selectionColor: NexaUI.NexaColors.primary
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: NexaUI.NexaTypography.sizeXs
                                    clip: true
                                    onTextChanged: {
                                        root.searchQuery = text;
                                        searchDebounce.restart();
                                    }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Escape) {
                                            if (text.length > 0) text = "";
                                            else root.closeWallpaper();
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Down) {
                                            if (root.viewMode !== "grid") carouselList.forceActiveFocus();
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            root.applySelected();
                                            event.accepted = true;
                                        }
                                    }
                                }
                            }
                            Text {
                                visible: searchInput.text.length > 0
                                text: "󰅖"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                                Layout.alignment: Qt.AlignVCenter
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { searchInput.text = ""; searchInput.forceActiveFocus(); } }
                            }
                        }
                    }

                    // Unified Action Dock (Counter | View Mode | Close)
                    Rectangle {
                        height: 40
                        radius: 8
                        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.94)
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle
                        implicitWidth: rightActionRow.implicitWidth + 12

                        Row {
                            id: rightActionRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                id: countText
                                text: root.searchQuery.length > 0 ? (filteredModel.count + " Found") : (filteredModel.count + " Walls")
                                color: root.searchQuery.length > 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: NexaUI.NexaTypography.sizeXs
                                font.weight: NexaUI.NexaTypography.weightSemiBold
                                anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 6
                                rightPadding: 4
                            }

                            Rectangle { width: 1; height: 16; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                            // Wallpaper Settings Button (opens WallpaperSettingsPanel)
                            Rectangle {
                                id: settingsGearBtn
                                width: 32; height: 32; radius: 8
                                anchors.verticalCenter: parent.verticalCenter
                                color: settingsGearMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: (wallpaperSettingsLoader.item && wallpaperSettingsLoader.item.visible) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰒓"
                                    color: (wallpaperSettingsLoader.item && wallpaperSettingsLoader.item.visible) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 15
                                }

                                MouseArea {
                                    id: settingsGearMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openSettingsPanel("general")
                                }
                            }

                            Rectangle { width: 1; height: 16; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                            // Close Button
                            Rectangle {
                                width: 30; height: 30
                                radius: 6
                                color: closeMouse.containsMouse ? NexaUI.NexaColors.errorContainer : "transparent"
                                border.width: closeMouse.containsMouse ? 1 : 0
                                border.color: NexaUI.NexaColors.error
                                anchors.verticalCenter: parent.verticalCenter

                                Text {
                                    anchors.centerIn: parent
                                    text: "✕"
                                    color: closeMouse.containsMouse ? NexaUI.NexaColors.onErrorContainer : NexaUI.NexaColors.mutedText
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 12
                                    font.weight: NexaUI.NexaTypography.weightBold
                                }

                                MouseArea {
                                    id: closeMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.closeWallpaper()
                                }
                            }
                        }
                    }
                }
            }

            // ROW 2: UNIFIED FILTER DOCK & RIGHT-ALIGNED INSPECTOR CAPSULE
            RowLayout {
                anchors { top: mastheadRow.bottom; topMargin: 8; left: parent.left; right: parent.right }
                height: 38
                spacing: 10

                // Unified Filter Dock
                Rectangle {
                    height: 38
                    radius: 8
                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.94)
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle
                    implicitWidth: filterDockRow.implicitWidth + 14

                    Row {
                        id: filterDockRow
                        anchors.centerIn: parent
                        spacing: 6

                        // Type Segment (All, Stills, GIF, Video)
                        Row {
                            id: typeRow
                            spacing: 3
                            anchors.verticalCenter: parent.verticalCenter

                            Repeater {
                                model: ["All", "Image", "GIF", "Video"]
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool active: root.currentFilter.toLowerCase() === modelData.toLowerCase()
                                    height: 28; radius: 6
                                    implicitWidth: segText.implicitWidth + 16
                                    color: active ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16) : (segMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent")
                                    border.width: active ? 1 : 0
                                    border.color: NexaUI.NexaColors.primary
                                    anchors.verticalCenter: parent.verticalCenter

                                    Text {
                                        id: segText
                                        anchors.centerIn: parent
                                        text: modelData === "Image" ? "Stills" : modelData
                                        color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: NexaUI.NexaTypography.sizeXs
                                        font.weight: active ? NexaUI.NexaTypography.weightSemiBold : NexaUI.NexaTypography.weightNormal
                                    }

                                    MouseArea {
                                        id: segMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.currentFilter = modelData;
                                            root.populateModel();
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: 1; height: 16; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

    Timer {
        id: searchDebounce
        interval: 85
        repeat: false
        onTriggered: root.populateModel()
    }

                        // Folder Selector Dropdown (Dynamically populated from Rust)
                        DropUpSelector {
                            direction: "down"
                            label: "📁"
                            currentValue: {
                                if (root.currentFolder.length === 0) return "All Wallpapers";
                                const parts = root.currentFolder.split("/");
                                return parts[parts.length - 1] || "All Wallpapers";
                            }
                            options: {
                                const labels = [];
                                for (let i = 0; i < root.availableFolders.length; ++i) {
                                    labels.push(root.availableFolders[i].label);
                                }
                                if (labels.indexOf("Slideshow") < 0) labels.push("Slideshow");
                                return labels;
                            }
                            customHeight: 28
                            menuWidth: 165
                            anchors.verticalCenter: parent.verticalCenter
                            onSelected: v => {
                                root.userSelectedFolder = true;
                                if (v === "All Wallpapers" || v === "Wallpapers") {
                                    root.currentFolder = "";
                                } else if (v === "Slideshow") {
                                    root.currentFolder = root.slideshowFolder;
                                } else {
                                    for (let i = 0; i < root.availableFolders.length; ++i) {
                                        if (root.availableFolders[i].label === v) {
                                            root.currentFolder = root.availableFolders[i].path;
                                            break;
                                        }
                                    }
                                }
                                root.reload();
                            }
                        }

                        Rectangle { width: 1; height: 16; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                        // Sort Selector Dropdown
                        DropUpSelector {
                            direction: "down"
                            label: "Sort:"
                            currentValue: root.sortMode
                            options: ["Newest", "Oldest", "Name", "Size"]
                            customHeight: 28
                            menuWidth: 120
                            anchors.verticalCenter: parent.verticalCenter
                            onSelected: v => {
                                root.sortMode = v;
                                root.populateModel();
                            }
                        }

                        Rectangle { width: 1; height: 16; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                        // 13-POINT RAINBOW HUE SWATCHES (Authentic Ryoku Palette Formula)
                        Row {
                            id: hueRow
                            spacing: 4
                            anchors.verticalCenter: parent.verticalCenter

                            Repeater {
                                model: 13
                                delegate: Item {
                                    id: swatchCell
                                    required property int index
                                    readonly property int filterVal: index < 12 ? index : 99
                                    readonly property bool isSelected: root.hueFilter === filterVal
                                    readonly property bool isHovered: swatchCellMouse.containsMouse
                                    width: 17; height: 26

                                    // Outer Bone Ring on selection
                                    Rectangle {
                                        anchors.centerIn: swatchDot
                                        width: swatchDot.width + 6
                                        height: width
                                        radius: 4
                                        color: "transparent"
                                        border.width: 1.5
                                        border.color: NexaUI.NexaColors.primary
                                        opacity: swatchCell.isSelected ? 1.0 : 0.0
                                        scale: swatchCell.isSelected ? 1.0 : 0.6
                                        Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationInstant } }
                                        Behavior on scale { NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: Easing.OutBack } }
                                    }

                                    // The Color Dot
                                    Rectangle {
                                        id: swatchDot
                                        anchors.centerIn: parent
                                        y: (parent.height - height) * 0.5 - (swatchCell.isHovered ? 2 : 0)
                                        width: 11; height: 11; radius: 3
                                        color: swatchCell.index === 12 ? Qt.hsla(0, 0, 0.55, 1.0) : Qt.hsla(swatchCell.index / 12.0, 0.58, 0.52, 1.0)
                                        opacity: (swatchCell.isSelected || swatchCell.isHovered || root.hueFilter === -1) ? 1.0 : 0.32
                                        scale: swatchCell.isHovered ? 1.25 : 1.0
                                        Behavior on scale { NumberAnimation { duration: NexaUI.NexaMotion.durationInstant; easing.type: Easing.OutBack } }
                                        Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }
                                    }

                                    MouseArea {
                                        id: swatchCellMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.hueFilter = swatchCell.isSelected ? -1 : swatchCell.filterVal;
                                            root.populateModel();
                                        }
                                    }
                                }
                            }
                        }

                        // Dedicated Reset Color Filter Button (Visible when hueFilter is active)
                        Rectangle {
                            id: resetColorBtn
                            visible: root.hueFilter !== -1
                            height: 26
                            radius: 6
                            color: resetColorMouse.containsMouse ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16) : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: resetColorMouse.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                            implicitWidth: resetColorRow.implicitWidth + 12
                            anchors.verticalCenter: parent.verticalCenter

                            Row {
                                id: resetColorRow
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    text: "✕"
                                    color: NexaUI.NexaColors.primary
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 10
                                    font.weight: NexaUI.NexaTypography.weightBold
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: "Reset"
                                    color: resetColorMouse.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: NexaUI.NexaTypography.sizeXs
                                    font.weight: NexaUI.NexaTypography.weightMedium
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: resetColorMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.hueFilter = -1;
                                    root.populateModel();
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Right-Aligned Inspector Capsule (5-Color Matugen Palette)
                WallpaperInspectorCapsule {
                    id: inspectorCapsule
                    Layout.alignment: Qt.AlignVCenter
                    height: 38
                    visible: filteredModel.count > 0 && root.width >= 1360
                    wallpaperPath: {
                        if (root.viewMode !== "grid") {
                            if (filteredModel.count > 0 && carouselList.currentIndex >= 0 && carouselList.currentIndex < filteredModel.count) {
                                const cur = filteredModel.get(carouselList.currentIndex);
                                return cur && cur.wallPath ? String(cur.wallPath) : "";
                            }
                        } else {
                            if (slideshowLoader.item && slideshowLoader.item.selectedWallpaperPath) {
                                return slideshowLoader.item.selectedWallpaperPath;
                            }
                        }
                        return root.currentWallpaperPath || "";
                    }
                    wallpaperTitle: {
                        if (root.viewMode !== "grid") {
                            if (filteredModel.count > 0 && carouselList.currentIndex >= 0 && carouselList.currentIndex < filteredModel.count) {
                                const cur = filteredModel.get(carouselList.currentIndex);
                                if (!cur || !cur.wallName) return "";
                                let s = String(cur.wallName);
                                const dot = s.lastIndexOf(".");
                                return (dot > 0 ? s.substring(0, dot) : s).replace(/[-_]/g, " ").trim();
                            }
                        } else {
                            if (slideshowLoader.item && slideshowLoader.item.selectedWallpaperTitle) {
                                return slideshowLoader.item.selectedWallpaperTitle;
                            }
                        }
                        return "";
                    }
                }
            }
        }

        // ============================================================
        // VIEW 1: 5x4 Grid Gallery View
        // ============================================================
        Loader {
            id: slideshowLoader
            anchors { fill: parent; topMargin: 112; bottomMargin: 82; leftMargin: 24; rightMargin: 24 }
            active: root.viewMode === "grid" || (slideshowLoader.status === Loader.Ready)
            visible: root.viewMode === "grid"
            sourceComponent: Component {
                SlideshowWallpaperView {
                    showHeader: false
                    externalModel: filteredModel
                    searchQuery: root.searchQuery
                    hueFilter: root.hueFilter
                    slideshowFolder: root.slideshowEnabled
                        ? root.slideshowFolder
                        : (root.currentFolder.length > 0 ? root.currentFolder : (root.homeDir + "/Pictures/Wallpapers"))
                    slideshowType: root.currentFilter || root.slideshowType
                    slideshowTarget: root.slideshowTarget
                    lastWallpaper: root.slideshowEnabled
                        ? (root.slideshowLastWallpaper || root.currentWallpaperPath)
                        : root.effectiveActiveWallpaperPath
                    onApplyWallpaper: path => root.applySelected(path)
                    onCloseRequested: () => root.closeWallpaper()
                }
            }
        }

        // ============================================================
        // VIEW 2: 3D Skewed Coverflow Carousel (-0.35 Skewed Paper)
        // ============================================================
        ListView {
            id: carouselList
            anchors { fill: parent; topMargin: 112; bottomMargin: 82 }
            visible: root.viewMode !== "grid" && !root.isSpecialPreset
            focus: true
            orientation: ListView.Horizontal
            spacing: 0
            model: filteredModel
            cacheBuffer: 600
            keyNavigationWraps: true
            highlightRangeMode: root.instantPositioning ? ListView.NoHighlightRange : ListView.StrictlyEnforceRange
            preferredHighlightBegin: (width / 2) - ((root.selectedWidth + root.itemSpacing) / 2)
            preferredHighlightEnd: (width / 2) + ((root.selectedWidth + root.itemSpacing) / 2)
            highlightMoveVelocity: -1
            highlightMoveDuration: root.instantPositioning ? 0 : 320
            flickDeceleration: 1800
            maximumFlickVelocity: 2500

            header: Item { width: Math.max(0, (carouselList.width / 2) - (root.selectedWidth / 2)) }
            footer: Item { width: Math.max(0, (carouselList.width / 2) - (root.selectedWidth / 2)) }

            onCurrentIndexChanged: infoDebounce.restart()

            delegate: Item {
                id: cardRoot
                readonly property bool selected: ListView.isCurrentItem
                readonly property bool isCurrentlyActiveWall: root.effectiveActiveWallpaperPath.length > 0
                    && (model.wallPath === root.effectiveActiveWallpaperPath
                        || (model.wallName && root.effectiveActiveWallpaperPath.endsWith("/" + model.wallName)))
                readonly property bool isImage: (model.wallType || "").toLowerCase() === "image"
                readonly property bool isVideo: (model.wallType || "").toLowerCase() === "video"
                readonly property bool isGif: (model.wallType || "").toLowerCase() === "gif"
                readonly property int distFromSelected: Math.abs(index - carouselList.currentIndex)
                readonly property real cardJiggle: root.jiggleOffset / (1.0 + (distFromSelected * 0.4))

                width: (selected
                    ? root.selectedWidth
                    : (root.layoutPreset === "duel"
                        ? Math.max(140, 400 * Math.pow(0.88, distFromSelected))
                        : root.sideWidth)) + root.itemSpacing
                height: carouselList.height
                z: selected ? 50 : (20 - Math.min(15, Math.abs(carouselList.currentIndex - index)))
                opacity: selected ? 1.0 : (cardMouse.containsMouse ? 0.92 : Math.max(0.48, 0.78 - (distFromSelected * 0.07)))

                // Motion & Physics Integration with NexaMotion
                Behavior on width {
                    enabled: !root.instantPositioning
                    SpringAnimation {
                        spring: NexaUI.NexaMotion.effectiveSpring
                        damping: NexaUI.NexaMotion.effectiveDamping
                        mass: NexaUI.NexaMotion.effectiveMass
                        epsilon: 0.25
                    }
                }
                Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing } }

                Item {
                    id: skewContainer
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: cardRoot.distFromSelected * root.arcY
                    width: Math.max(0, parent.width - root.itemSpacing)
                    height: cardRoot.selected ? root.selectedHeight : root.cardHeight
                    rotation: (index - carouselList.currentIndex) * root.tiltDeg
                    Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Behavior on rotation { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

                    scale: cardMouse.pressed ? 0.95
                        : (cardRoot.selected ? 1.0
                        : (cardMouse.containsMouse ? 0.98
                        : (root.scaleStep > 0
                            ? Math.max(0.68, 1.0 - (cardRoot.distFromSelected * root.scaleStep))
                            : Math.max(0.86, 0.94 - (cardRoot.distFromSelected * 0.025)))))
                    Behavior on scale {
                        SpringAnimation {
                            spring: NexaUI.NexaMotion.effectiveSpring
                            damping: NexaUI.NexaMotion.effectiveDamping
                            mass: NexaUI.NexaMotion.effectiveMass
                            epsilon: 0.005
                        }
                    }
                    Behavior on height {
                        SpringAnimation {
                            spring: NexaUI.NexaMotion.effectiveSpring
                            damping: NexaUI.NexaMotion.effectiveDamping
                            mass: NexaUI.NexaMotion.effectiveMass
                            epsilon: 0.25
                        }
                    }

                    transform: Matrix4x4 {
                        property real skew: (root.layoutPreset === "duel" ? -0.35 : root.skewFactor) + (cardRoot.cardJiggle * 0.04)
                        matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                    }

                    // Ambient Light Halo Aura (Pre-scaled 48x36 texture for silky smooth ambient glow)
                    Item {
                        id: auraLayer
                        anchors.centerIn: parent
                        width: parent.width + 120
                        height: parent.height + 120
                        z: -1
                        opacity: cardRoot.selected ? 0.75 : (cardMouse.containsMouse ? 0.30 : 0.0)
                        visible: opacity > 0.01
                        scale: cardRoot.selected ? 1.06 : 0.94

                        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                        Behavior on scale {
                            SpringAnimation {
                                spring: NexaUI.NexaMotion.effectiveSpring
                                damping: NexaUI.NexaMotion.effectiveDamping
                                mass: NexaUI.NexaMotion.effectiveMass
                                epsilon: 0.01
                            }
                        }

                        Item {
                            id: auraSourceContainer
                            anchors.fill: parent
                            visible: false

                            Image {
                                id: auraImg
                                anchors.centerIn: parent
                                width: skewContainer.width
                                height: skewContainer.height
                                source: root.fileUrl(model.wallThumb && model.wallThumb.length > 0 ? model.wallThumb : model.wallPath)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                sourceSize.width: 48
                                sourceSize.height: 36
                            }
                        }

                        MultiEffect {
                            anchors.fill: parent
                            visible: auraLayer.visible
                            source: auraSourceContainer
                            blurEnabled: auraLayer.visible
                            blur: 1.0
                            blurMax: 36
                            saturation: 0.65
                            brightness: 0.12
                        }
                    }

                    // Rounded Smooth Parallelogram Card Frame
                    Rectangle {
                        anchors.fill: parent
                        radius: root.cornerRadius
                        color: NexaUI.NexaColors.surfaceContainerLow
                        clip: true
                        border.width: (cardRoot.selected || cardRoot.isCurrentlyActiveWall) ? 2 : 1
                        border.color: (cardRoot.selected || cardRoot.isCurrentlyActiveWall) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.alpha(NexaUI.NexaColors.onSurface, 0.16)

                        // 1. Static Image / Thumbnail (Always present behind video so NO white screen!)
                        Image {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: (skewContainer.height * root.skewFactor * (root.layoutMetrics.media_center_offset || 0.32)) + ((index - carouselList.currentIndex) * 6)
                            width: skewContainer.width + (skewContainer.height * Math.abs(root.skewFactor)) + 120
                            height: skewContainer.height + 20
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: true
                            sourceSize.width: 680
                            sourceSize.height: 480
                            source: root.fileUrl(model.wallThumb && model.wallThumb.length > 0 ? model.wallThumb : model.wallPath)
                            visible: !cardRoot.isGif || !cardRoot.selected
                            transform: Matrix4x4 {
                                property real skew: -root.skewFactor
                                matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                            }
                        }

                        // 2. Animated GIF (Plays on selected center card)
                        AnimatedImage {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: skewContainer.height * root.skewFactor * (root.layoutMetrics.media_center_offset || 0.32)
                            width: skewContainer.width + (skewContainer.height * Math.abs(root.skewFactor)) + 100
                            height: skewContainer.height + 20
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true; cache: true
                            source: (cardRoot.isGif && cardRoot.selected) ? root.fileUrl(model.wallPath) : ""
                            playing: cardRoot.selected && cardRoot.isGif
                            opacity: (cardRoot.isGif && cardRoot.selected) ? 1.0 : 0.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                            transform: Matrix4x4 {
                                property real skew: -root.skewFactor
                                matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                            }
                        }

                        // 3. Video Player (On-demand Loader when selected)
                        Loader {
                            id: videoPlayerLoader
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: skewContainer.height * root.skewFactor * (root.layoutMetrics.media_center_offset || 0.32)
                            width: skewContainer.width + (skewContainer.height * Math.abs(root.skewFactor)) + 100
                            height: skewContainer.height + 20
                            active: cardRoot.isVideo && cardRoot.selected && root.visible
                            opacity: (cardRoot.isVideo && cardRoot.selected) ? 1.0 : 0.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                            transform: Matrix4x4 {
                                property real skew: -root.skewFactor
                                matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                            }
                            sourceComponent: Component {
                                Item {
                                    anchors.fill: parent

                                    MediaPlayer {
                                        id: previewPlayer
                                        source: root.fileUrl(model.wallProxy && model.wallProxy.length > 0 ? model.wallProxy : model.wallPath)
                                        loops: MediaPlayer.Infinite
                                        audioOutput: AudioOutput { muted: true }
                                        videoOutput: previewOutput
                                        autoPlay: true
                                        Component.onCompleted: play()
                                    }

                                    VideoOutput {
                                        id: previewOutput
                                        anchors.fill: parent
                                        fillMode: VideoOutput.PreserveAspectCrop
                                        visible: previewPlayer.playbackState === MediaPlayer.PlayingState
                                    }
                                }
                            }
                        }

                        // Floating Glass Chip 1: Top-Left Kind Badge [ PIC / GIF / VID ]
                        Rectangle {
                            anchors { left: parent.left; top: parent.top; margins: 12 }
                            height: 24
                            radius: 6
                            color: Qt.rgba(0, 0, 0, 0.70)
                            border.width: 1
                            border.color: Qt.rgba(255, 255, 255, 0.18)
                            implicitWidth: typeLabel.implicitWidth + 14
                            visible: cardRoot.selected || cardMouse.containsMouse
                            transform: Matrix4x4 {
                                property real skew: -root.skewFactor
                                matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                            }
                            Text {
                                id: typeLabel
                                anchors.centerIn: parent
                                text: {
                                    const k = (model.wallType || "").toLowerCase();
                                    if (k === "video") return "VID";
                                    if (k === "gif") return "GIF";
                                    return "PIC";
                                }
                                color: cardRoot.selected ? NexaUI.NexaColors.primary : "#ffffff"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.weight: NexaUI.NexaTypography.weightBold
                            }
                        }

                        // Floating Active Wallpaper Badge (Top-Right)
                        Rectangle {
                            visible: cardRoot.isCurrentlyActiveWall
                            anchors { right: parent.right; top: parent.top; margins: 12 }
                            height: 22
                            radius: 6
                            color: NexaUI.NexaColors.primary
                            implicitWidth: activeCoverTxt.implicitWidth + 14
                            transform: Matrix4x4 {
                                property real skew: -root.skewFactor
                                matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                            }
                            Text {
                                id: activeCoverTxt
                                anchors.centerIn: parent
                                text: "ACTIVE"
                                color: NexaUI.NexaColors.onPrimary
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                        }

                        // Floating Glass Chip 2: Bottom-Left Filename
                        Rectangle {
                            anchors { left: parent.left; bottom: parent.bottom; margins: 12 }
                            height: 26
                            radius: 6
                            color: Qt.rgba(0, 0, 0, 0.70)
                            border.width: 1
                            border.color: Qt.rgba(255, 255, 255, 0.18)
                            implicitWidth: Math.min(nameRow.implicitWidth + 16, skewContainer.width - 24)
                            visible: cardRoot.selected || cardMouse.containsMouse
                            transform: Matrix4x4 {
                                property real skew: -root.skewFactor
                                matrix: Qt.matrix4x4(1, skew, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                            }
                            Row {
                                id: nameRow
                                anchors.centerIn: parent
                                spacing: 6
                                Text {
                                    text: "󰋩"
                                    color: NexaUI.NexaColors.primary
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: model.wallName || ""
                                    color: "#ffffff"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: NexaUI.NexaTypography.weightMedium
                                    elide: Text.ElideMiddle
                                    maximumLineCount: 1
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }

                        MouseArea {
                            id: cardMouse; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const dir = index > carouselList.currentIndex ? 1 : (index < carouselList.currentIndex ? -1 : 0);
                                if (dir !== 0) root.triggerJiggle(dir);
                                carouselList.currentIndex = index;
                                root.applySelected();
                            }
                            onDoubleClicked: { carouselList.currentIndex = index; root.applySelected(); }
                        }
                    }
                }
            }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Left) { root.stepIndex(-1); event.accepted = true; }
                else if (event.key === Qt.Key_Right) { root.stepIndex(1); event.accepted = true; }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.applySelected(); event.accepted = true; }
                else if (event.key === Qt.Key_Escape) { root.closeWallpaper(); event.accepted = true; }
            }

            WheelHandler {
                orientation: Qt.Vertical; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                property real acc: 0
                onWheel: event => {
                    let dy = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                    acc += dy;
                    if (Math.abs(acc) >= 45) {
                        if (acc < 0) root.stepIndex(1);
                        else root.stepIndex(-1);
                        acc = 0;
                    }
                }
            }
        }

        // ============================================================
        // SPECIAL PRESET VIEWS (Loaded lazily from separate QML files)
        // ============================================================
        Loader {
            id: specialPresetLoader
            anchors { fill: parent; topMargin: 112; bottomMargin: 82; leftMargin: 24; rightMargin: 24 }
            active: root.viewMode !== "grid" && root.isSpecialPreset
            visible: active
            source: {
                switch (root.layoutPreset) {
                case "slices": return Qt.resolvedUrl("SlicesWallpaperView.qml")
                case "depth": return Qt.resolvedUrl("DepthWallpaperView.qml")
                case "hex": return Qt.resolvedUrl("HexWallpaperView.qml")
                case "sandy": return Qt.resolvedUrl("SandyWallpaperView.qml")
                case "hand": return Qt.resolvedUrl("HandWallpaperView.qml")
                case "collection": return Qt.resolvedUrl("CollectionWallpaperView.qml")
                case "duel": return Qt.resolvedUrl("DuelWallpaperView.qml")
                default: return ""
                }
            }
            onLoaded: {
                if (item) {
                    item.wallModel = Qt.binding(() => filteredModel)
                    item.currentIndex = Qt.binding(() => carouselList.currentIndex)
                    item.activeWallpaperPath = Qt.binding(() => root.effectiveActiveWallpaperPath)
                    item.fileUrlFn = root.fileUrl
                    item.selectIndex.connect(idx => { carouselList.currentIndex = idx })
                    item.applyPath.connect(path => { root.applySelected(path) })
                    if (typeof item.centerOnCurrent === "function") {
                        Qt.callLater(() => item.centerOnCurrent())
                    }
                }
            }
        }

        // ============================================================
        // FLOATING BOTTOM CONTROLS DOCK (Applied to both Carousel & Grid)
        // ============================================================
        Rectangle {
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
            height: 96
            z: 490
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.50) }
            }
        }

        // UNIFIED FLOATING BOTTOM CONTROLS DOCK (WiFi Popup Aesthetic)
        Rectangle {
            id: bottomControlsRow
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 20 }
            height: 46
            radius: 10
            color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.94)
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle
            implicitWidth: unifiedBottomRow.implicitWidth + 16
            z: 500

            // Specular Highlight
            Rectangle {
                anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10 }
                height: 1
                color: Qt.rgba(1, 1, 1, 0.10 * NexaUI.NexaOptics.specularIntensity)
                visible: NexaUI.NexaOptics.specularHighlight
            }

            Row {
                id: unifiedBottomRow
                anchors.centerIn: parent
                spacing: 6

                // 1. APPLY TARGET (Desktop / Lock Screen / Both)
                DropUpSelector {
                    label: "Apply to:"
                    currentValue: root.applyTarget
                    options: ["Background", "Lock Screen", "Both"]
                    menuWidth: 160
                    alignLeft: true
                    customHeight: 34
                    anchors.verticalCenter: parent.verticalCenter
                    onSelected: v => {
                        root.applyTarget = v;
                        root.slideshowTarget = v;
                        root.dispatchSlideshowCmd(["set", "--target", v]);
                    }
                }

                Rectangle { width: 1; height: 20; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                // 2. NAVIGATION & PRIMARY APPLY CTA
                // Prev Button
                Rectangle {
                    height: 34; radius: 6
                    implicitWidth: prevBtnRow.implicitWidth + 18
                    color: prevBtnMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: prevBtnMouse.containsMouse ? 1 : 0
                    border.color: NexaUI.NexaColors.borderSubtle
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: prevBtnRow
                        anchors.centerIn: parent; spacing: 6
                        Text { text: "◀"; color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Prev"; color: NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeXs; font.weight: NexaUI.NexaTypography.weightMedium; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: prevBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.stepIndex(-1) }
                }

                // Primary Apply CTA (Matches WiFi "Network settings" button)
                Rectangle {
                    height: 34; radius: 6
                    implicitWidth: applyBtnRow.implicitWidth + 24
                    color: applyBtnMouse.pressed ? Qt.darker(NexaUI.NexaColors.primary, 1.12) : (applyBtnMouse.containsMouse ? Qt.lighter(NexaUI.NexaColors.primary, 1.06) : NexaUI.NexaColors.primary)
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Row {
                        id: applyBtnRow
                        anchors.centerIn: parent; spacing: 6
                        Text { text: "⏎"; color: NexaUI.NexaColors.onPrimary; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: NexaUI.NexaTypography.weightBold; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Apply"; color: NexaUI.NexaColors.onPrimary; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeXs; font.weight: NexaUI.NexaTypography.weightBold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: applyBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.handleApplyRequest() }
                }

                // Random Wallpaper Button
                Rectangle {
                    height: 34; radius: 6
                    implicitWidth: rndBtnRow.implicitWidth + 18
                    color: rndBtnMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: rndBtnMouse.containsMouse ? 1 : 0
                    border.color: NexaUI.NexaColors.borderSubtle
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: rndBtnRow
                        anchors.centerIn: parent; spacing: 6
                        Text { text: "󰒟"; color: NexaUI.NexaColors.primary; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Random"; color: NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeXs; font.weight: NexaUI.NexaTypography.weightMedium; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: rndBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (filteredModel.count > 0) {
                                const rnd = Math.floor(Math.random() * filteredModel.count);
                                carouselList.currentIndex = rnd;
                                root.applySelected();
                            }
                        }
                    }
                }

                // Next Button
                Rectangle {
                    height: 34; radius: 6
                    implicitWidth: nextBtnRow.implicitWidth + 18
                    color: nextBtnMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: nextBtnMouse.containsMouse ? 1 : 0
                    border.color: NexaUI.NexaColors.borderSubtle
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: nextBtnRow
                        anchors.centerIn: parent; spacing: 6
                        Text { text: "Next"; color: NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeXs; font.weight: NexaUI.NexaTypography.weightMedium; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "▶"; color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea { id: nextBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.stepIndex(1) }
                }

                Rectangle { width: 1; height: 20; color: NexaUI.NexaColors.borderSubtle; anchors.verticalCenter: parent.verticalCenter }

                // 3. SLIDESHOW CONTROLS & STATUS
                // When Slideshow is OFF
                Rectangle {
                    visible: !root.slideshowEnabled
                    height: 34
                    radius: 6
                    implicitWidth: slideOffRow.implicitWidth + 18
                    color: slideOffMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: slideOffMouse.containsMouse ? 1 : 0
                    border.color: NexaUI.NexaColors.borderSubtle
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: slideOffRow
                        anchors.centerIn: parent
                        spacing: 6

                        Rectangle {
                            width: 7; height: 7; radius: 4
                            color: NexaUI.NexaColors.mutedText
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: "Slideshow: OFF"
                            color: slideOffMouse.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: NexaUI.NexaTypography.sizeXs
                            font.weight: NexaUI.NexaTypography.weightMedium
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: slideOffMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleSlideshow()
                    }
                }

                // When Slideshow is ON: Timer, Pause/Resume, Next, Status Pill
                DropUpSelector {
                    visible: root.slideshowEnabled
                    label: "Timer:"
                    currentValue: root.slideshowInterval
                    options: ["1m", "5m", "10m", "15m", "30m", "1h"]
                    menuWidth: 100
                    customHeight: 34
                    anchors.verticalCenter: parent.verticalCenter
                    onSelected: v => {
                        root.slideshowInterval = v;
                        root.dispatchSlideshowCmd(["set", "--interval", v]);
                    }
                }

                // Pause / Resume Button
                Rectangle {
                    visible: root.slideshowEnabled
                    height: 34; radius: 6
                    implicitWidth: pauseBtnRow.implicitWidth + 16
                    color: root.slideshowPaused
                        ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                        : (pauseBtnMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent")
                    border.width: root.slideshowPaused || pauseBtnMouse.containsMouse ? 1 : 0
                    border.color: root.slideshowPaused ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: pauseBtnRow
                        anchors.centerIn: parent; spacing: 5
                        Text { text: root.slideshowPaused ? "▶" : "⏸"; color: root.slideshowPaused ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: root.slideshowPaused ? "Resume" : "Pause"; color: root.slideshowPaused ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeXs; font.weight: NexaUI.NexaTypography.weightMedium; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: pauseBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.slideshowPaused = !root.slideshowPaused;
                            root.dispatchSlideshowCmd([root.slideshowPaused ? "pause" : "resume"]);
                        }
                    }
                }

                // Slideshow Next Button
                Rectangle {
                    visible: root.slideshowEnabled
                    height: 34; radius: 6
                    implicitWidth: slideNextRow.implicitWidth + 16
                    color: slideNextMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: slideNextMouse.containsMouse ? 1 : 0
                    border.color: NexaUI.NexaColors.borderSubtle
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: slideNextRow
                        anchors.centerIn: parent; spacing: 5
                        Text { text: "⏭"; color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Skip"; color: NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: NexaUI.NexaTypography.sizeXs; font.weight: NexaUI.NexaTypography.weightMedium; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: slideNextMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (!nextProcess.running) nextProcess.running = true; }
                    }
                }

                // Slideshow: ON Pill with live status dot
                Rectangle {
                    visible: root.slideshowEnabled
                    height: 34
                    radius: 6
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: slideOnRow.implicitWidth + 18
                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                    border.width: 1
                    border.color: NexaUI.NexaColors.primary

                    Row {
                        id: slideOnRow
                        anchors.centerIn: parent
                        spacing: 6

                        Rectangle {
                            width: 7; height: 7; radius: 4
                            color: root.slideshowPaused ? NexaUI.NexaColors.warning : NexaUI.NexaColors.success
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: "Slideshow: ON"
                            color: NexaUI.NexaColors.primary
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: NexaUI.NexaTypography.sizeXs
                            font.weight: NexaUI.NexaTypography.weightSemiBold
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleSlideshow()
                    }
                }
            }
        }
    }

    function openSettingsPanel(page) {
        if (wallpaperSettingsLoader.item) {
            wallpaperSettingsLoader.item.open(page || "general");
        } else {
            wallpaperSettingsLoader.pendingPage = page || "general";
            wallpaperSettingsLoader.setSource("WallpaperSettingsPanel.qml", { wallpaperView: root });
            wallpaperSettingsLoader.active = true;
        }
    }

    Loader {
        id: wallpaperSettingsLoader
        anchors.fill: parent
        z: 90
        active: false
        property string pendingPage: "general"
        onLoaded: {
            if (item) {
                item.wallpaperView = root;
                item.open(pendingPage);
            }
        }
    }
}
