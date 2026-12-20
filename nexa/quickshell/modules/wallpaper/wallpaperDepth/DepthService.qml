pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../../services" as Services

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME") || "/home/shnx"
    readonly property string nexadBin: Quickshell.env("NEXAD_BIN") || (homeDir + "/.config/nexa/rust/target/release/nexad")
    readonly property string configPath: homeDir + "/.config/nexa/config/wallpaper_depth.json"
    readonly property string wallpaperConfPath: homeDir + "/.config/nexa/config/wallpaper.conf"
    readonly property string engineSettingsPath: homeDir + "/.config/nexa/config/wallpaper_settings.json"

    // ── TWO CLEAR TOP-LEVEL MASTER SWITCHES (INDEPENDENT DEPTH vs 3D) ──
    // 1) depthEnabled: Image Focal Depth (character/mountain/tree silhouette layering & widget depth sensing)
    // 2) parallaxEnabled: 3D Cursor-Hover View on the focal character/subject (only when hovering wallpaper, not apps)
    property bool depthEnabled: true
    property bool parallaxEnabled: true

    // 3D Options
    property string intensityPreset: "balanced" // "subtle" | "balanced" | "deep" | "cinema"
    property string hoverTriggerMode: "wallpaper-hover" // "wallpaper-hover" | "empty-only"
    property bool tiltEnabled: true
    property bool depthSheenEnabled: true

    // Depth & Widget Options
    property bool subjectOcclusionEnabled: true
    property bool widgetMultiPlaneParallax: false
    property bool showDragDepthGuide: true
    property bool autoAdaptWidgetsOnChange: false
    property real subjectThresholdOffset: 0.0 // -0.12 .. +0.12

    // Backward-compat alias
    readonly property bool widgetDepthEnabled: depthEnabled

    // ── ACTIVE WALLPAPER & FOCAL SUBJECT ANALYSIS STATE ──
    property string wallpaperPath: ""
    property string wallpaperType: "image"
    property int transitionDurationMs: 950
    property bool transitionHoldActive: false

    property bool analyzing: false
    property bool depthReady: false
    property string depthPngPath: ""
    property string depthHash: ""
    property int gridCols: 32
    property int gridRows: 18
    property var depthGrid: []
    property var gradientGrid: []
    property var recommendedZones: []
    property real baseSubjectThreshold: 0.42
    property bool hasDistinctSubject: false
    property real subjectCoverage: 0.0
    property real focusCenterX: 0.5
    property real focusCenterY: 0.5
    property real meanDepth: 0.0
    property real depthContrast: 0.0
    property int lastElapsedMs: 0
    property int depthRevision: 0

    property int cachedEntries: 0
    property string cachedSizeFormatted: "0 B"

    // ── LIGHTWEIGHT THROTTLED WIDGET DRAG TRACKING (ZERO FRAME HITCH) ──
    property int activeWidgetDragCount: 0
    property string draggedWidgetName: ""
    property real draggedWidgetDepth: 0.0
    property real draggedWidgetOcclusion: 0.0
    property real _pendingDragX: 0
    property real _pendingDragY: 0
    property real _pendingDragW: 200
    property real _pendingDragH: 120
    property real _pendingScreenW: 1920
    property real _pendingScreenH: 1080

    Timer {
        id: dragSampleThrottle
        interval: 75
        repeat: false
        onTriggered: {
            const m = root.sampleRectDepth(
                root._pendingDragX,
                root._pendingDragY,
                root._pendingDragW,
                root._pendingDragH,
                root._pendingScreenW,
                root._pendingScreenH
            )
            root.draggedWidgetDepth = m.meanDepth
            root.draggedWidgetOcclusion = m.occlusionRatio
        }
    }

    function beginWidgetDrag(name) {
        activeWidgetDragCount = Math.max(0, activeWidgetDragCount) + 1
        draggedWidgetName = name || "Widget"
        targetOffsetX = 0.0
        targetOffsetY = 0.0
    }

    function updateWidgetDragMetrics(x, y, w, h, screenW, screenH) {
        _pendingDragX = x
        _pendingDragY = y
        _pendingDragW = w
        _pendingDragH = h
        _pendingScreenW = screenW
        _pendingScreenH = screenH
        if (!dragSampleThrottle.running) dragSampleThrottle.start()
    }

    function endWidgetDrag() {
        dragSampleThrottle.stop()
        activeWidgetDragCount = Math.max(0, activeWidgetDragCount - 1)
    }

    // ── COMPUTED SHADER & LAYER STATES ──
    readonly property bool isStaticImage: {
        if (!wallpaperPath || wallpaperPath.length === 0) return false
        const t = String(wallpaperType || "image").toLowerCase()
        if (t === "video" || t === "gif" || t === "scene") return false
        const low = wallpaperPath.toLowerCase()
        if (low.endsWith(".gif") || low.endsWith(".mp4") || low.endsWith(".webm")
            || low.endsWith(".mkv") || low.endsWith(".mov") || low.endsWith(".avi")) {
            return false
        }
        return true
    }

    // Spatial background layer is active ONLY when 3D Hover is ON (when Depth Only is ON without 3D, skwd-paper renders base directly!)
    readonly property bool spatialLayerActive: parallaxEnabled
        && isStaticImage
        && depthReady
        && depthPngPath.length > 0

    // Foreground subject cutout layer is active when Image Depth is ON
    readonly property bool subjectOverlayActive: depthEnabled
        && subjectOcclusionEnabled
        && isStaticImage
        && depthReady
        && depthPngPath.length > 0
        && hasDistinctSubject

    readonly property bool cursorTrackingWanted: parallaxEnabled
        && isStaticImage
        && depthReady
        && activeWidgetDragCount === 0

    readonly property real effectiveStrength: {
        if (!parallaxEnabled) return 0.0
        switch (intensityPreset) {
        case "subtle": return 0.012
        case "deep": return 0.028
        case "cinema": return 0.038
        case "balanced":
        default: return 0.019
        }
    }

    // Keep background framing virtually 1:1 stationary (no whole-image zoom/slide!)
    readonly property real effectiveOverscan: 1.004

    readonly property real effectiveTilt: (parallaxEnabled && tiltEnabled)
        ? (effectiveStrength * 0.85)
        : 0.0

    readonly property real effectiveSheen: (parallaxEnabled && depthSheenEnabled) ? 1.0 : 0.0

    readonly property real effectiveSubjectThreshold: Math.max(
        0.22,
        Math.min(0.82, baseSubjectThreshold + subjectThresholdOffset)
    )

    function fileUrl(path) {
        if (!path || path.length === 0) return ""
        if (path.startsWith("file://")) return path
        return "file://" + encodeURI(path)
    }

    readonly property string wallpaperUrl: fileUrl(wallpaperPath)
    readonly property string depthPngUrl: depthPngPath.length > 0
        ? (fileUrl(depthPngPath) + "?rev=" + depthRevision)
        : ""

    // ── SMOOTH CRITICALLY-DAMPED CURSOR SPRING (-1.0 .. +1.0) ──
    property real targetOffsetX: 0.0
    property real targetOffsetY: 0.0
    property real smoothOffsetX: 0.0
    property real smoothOffsetY: 0.0
    property real velX: 0.0
    property real velY: 0.0
    property bool cursorOnWallpaper: false

    Timer {
        id: springTimer
        interval: 16
        repeat: true
        running: false
        onTriggered: {
            const stiffness = 0.13
            const damping = 0.74
            const fx = (root.targetOffsetX - root.smoothOffsetX) * stiffness
            const fy = (root.targetOffsetY - root.smoothOffsetY) * stiffness
            root.velX = (root.velX + fx) * damping
            root.velY = (root.velY + fy) * damping
            root.smoothOffsetX = Math.max(-1.05, Math.min(1.05, root.smoothOffsetX + root.velX))
            root.smoothOffsetY = Math.max(-1.05, Math.min(1.05, root.smoothOffsetY + root.velY))

            if (Math.abs(root.targetOffsetX - root.smoothOffsetX) < 0.001
                && Math.abs(root.targetOffsetY - root.smoothOffsetY) < 0.001
                && Math.abs(root.velX) < 0.0007
                && Math.abs(root.velY) < 0.0007) {
                root.smoothOffsetX = root.targetOffsetX
                root.smoothOffsetY = root.targetOffsetY
                root.velX = 0.0
                root.velY = 0.0
                springTimer.running = false
            }
        }
    }

    function returnToNeutral() {
        root.cursorOnWallpaper = false
        root.targetOffsetX = 0.0
        root.targetOffsetY = 0.0
        if (Math.abs(root.smoothOffsetX) > 0.0015 || Math.abs(root.smoothOffsetY) > 0.0015) {
            springTimer.running = true
        }
    }

    onCursorTrackingWantedChanged: {
        if (!cursorTrackingWanted) {
            returnToNeutral()
        }
    }

    onHoverTriggerModeChanged: {
        if (cursorStreamProc.running) {
            cursorStreamProc.running = false
            Qt.callLater(() => { cursorStreamProc.running = root.cursorTrackingWanted })
        }
    }

    Process {
        id: cursorStreamProc
        running: root.cursorTrackingWanted
        command: [
            root.nexadBin,
            "wallpaper-depth",
            "cursor-stream",
            "--fps",
            "45",
            "--mode",
            root.hoverTriggerMode
        ]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                const s = line.trim()
                if (!s) return

                // When cursor enters an open application window, TopBar, or Dock, Rust emits "REST"
                if (s === "REST") {
                    root.returnToNeutral()
                    return
                }

                const comma = s.indexOf(",")
                if (comma <= 0) return
                const cx = Number(s.substring(0, comma))
                const cy = Number(s.substring(comma + 1))
                if (isNaN(cx) || isNaN(cy)) return

                let sw = 1920
                let sh = 1080
                if (Quickshell.screens && Quickshell.screens.length > 0) {
                    const scr = Quickshell.screens[0]
                    if (scr.width > 0) sw = scr.width
                    if (scr.height > 0) sh = scr.height
                }

                root.cursorOnWallpaper = true
                const nx = Math.max(-1.0, Math.min(1.0, ((cx % sw) / sw) * 2.0 - 1.0))
                const ny = Math.max(-1.0, Math.min(1.0, ((cy % sh) / sh) * 2.0 - 1.0))
                root.targetOffsetX = nx
                root.targetOffsetY = ny
                if (!springTimer.running) springTimer.running = true
            }
        }
    }

    // ── CONFIG PERSISTENCE (wallpaper_depth.json) ──
    FileView {
        id: depthCfgFile
        path: root.configPath
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}")
                if (!d) return
                if (d.depthEnabled !== undefined) root.depthEnabled = !!d.depthEnabled
                else if (d.widgetDepthEnabled !== undefined) root.depthEnabled = !!d.widgetDepthEnabled
                if (d.parallaxEnabled !== undefined) root.parallaxEnabled = !!d.parallaxEnabled
                if (d.intensityPreset) root.intensityPreset = String(d.intensityPreset)
                if (d.hoverTriggerMode) root.hoverTriggerMode = String(d.hoverTriggerMode)
                if (d.tiltEnabled !== undefined) root.tiltEnabled = !!d.tiltEnabled
                if (d.depthSheenEnabled !== undefined) root.depthSheenEnabled = !!d.depthSheenEnabled
                if (d.subjectOcclusionEnabled !== undefined) root.subjectOcclusionEnabled = !!d.subjectOcclusionEnabled
                if (d.widgetMultiPlaneParallax !== undefined) root.widgetMultiPlaneParallax = !!d.widgetMultiPlaneParallax
                if (d.showDragDepthGuide !== undefined) root.showDragDepthGuide = !!d.showDragDepthGuide
                if (d.autoAdaptWidgetsOnChange !== undefined) root.autoAdaptWidgetsOnChange = !!d.autoAdaptWidgetsOnChange
                if (d.subjectThresholdOffset !== undefined) {
                    root.subjectThresholdOffset = Math.max(-0.15, Math.min(0.15, Number(d.subjectThresholdOffset) || 0.0))
                }
            } catch (_) {}
        }
    }

    Timer {
        id: saveCfgTimer
        interval: 150
        repeat: false
        onTriggered: {
            depthCfgFile.setText(JSON.stringify({
                depthEnabled: root.depthEnabled,
                parallaxEnabled: root.parallaxEnabled,
                intensityPreset: root.intensityPreset,
                hoverTriggerMode: root.hoverTriggerMode,
                tiltEnabled: root.tiltEnabled,
                depthSheenEnabled: root.depthSheenEnabled,
                subjectOcclusionEnabled: root.subjectOcclusionEnabled,
                widgetMultiPlaneParallax: root.widgetMultiPlaneParallax,
                showDragDepthGuide: root.showDragDepthGuide,
                autoAdaptWidgetsOnChange: root.autoAdaptWidgetsOnChange,
                subjectThresholdOffset: Math.round(root.subjectThresholdOffset * 1000) / 1000
            }, null, 2))
        }
    }

    function updateConfig(patch) {
        if (!patch) return
        for (const k in patch) {
            if (root[k] !== undefined) root[k] = patch[k]
        }
        if (!root.parallaxEnabled) {
            returnToNeutral()
        }
        saveCfgTimer.restart()
        if ((root.parallaxEnabled || root.depthEnabled) && root.isStaticImage && !root.depthReady && !root.analyzing) {
            triggerAnalyze(false, false)
        }
    }

    // ── PASSIVE READ-ONLY WATCHERS FOR WALLPAPER.CONF & TRANSITION DURATION ──
    function unescapeConf(val) {
        if (!val) return ""
        let s = val.trim()
        if ((s.startsWith("\"") && s.endsWith("\"")) || (s.startsWith("'") && s.endsWith("'"))) {
            return s.substring(1, s.length - 1)
        }
        return s.replace(/\\(.)/g, "$1")
    }

    FileView {
        id: engineCfgWatcher
        path: root.engineSettingsPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}")
                if (d && d.transition_duration_ms !== undefined) {
                    root.transitionDurationMs = Math.max(0, Number(d.transition_duration_ms) || 0)
                }
            } catch (_) {}
        }
    }

    property bool _initialWallLoad: true

    FileView {
        id: wallConfWatcher
        path: root.wallpaperConfPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const txt = text() || ""
            let nextPath = ""
            let nextType = "image"
            const lines = txt.split("\n")
            for (let i = 0; i < lines.length; ++i) {
                const line = lines[i].trim()
                if (line.startsWith("WALLPAPER=")) {
                    nextPath = root.unescapeConf(line.substring(10))
                } else if (line.startsWith("WALLPAPER_TYPE=")) {
                    nextType = root.unescapeConf(line.substring(15))
                }
            }

            const changed = nextPath !== root.wallpaperPath || nextType !== root.wallpaperType
            root.wallpaperPath = nextPath
            root.wallpaperType = nextType

            if (!changed) return

            if (!root._initialWallLoad && root.transitionDurationMs > 80) {
                root.transitionHoldActive = true
                transitionHoldTimer.interval = root.transitionDurationMs + 120
                transitionHoldTimer.restart()
            }
            root._initialWallLoad = false

            if (root.isStaticImage) {
                root.triggerAnalyze(false, true)
            } else {
                root.depthReady = false
                root.depthPngPath = ""
            }
        }
    }

    Timer {
        id: transitionHoldTimer
        interval: 1050
        repeat: false
        onTriggered: root.transitionHoldActive = false
    }

    // ── PURE-RUST FOCAL SUBJECT DEPTH ANALYZER PROCESS ──
    property bool _autoPlaceAfterAnalyze: false

    function triggerAnalyze(forceRebuild, fromWallpaperChange) {
        if (!root.isStaticImage || !root.wallpaperPath) return
        root._autoPlaceAfterAnalyze = !!fromWallpaperChange && root.autoAdaptWidgetsOnChange && root.depthEnabled
        const args = [root.nexadBin, "wallpaper-depth", "analyze", root.wallpaperPath]
        if (forceRebuild) args.push("--force")
        if (analyzeProc.running) analyzeProc.running = false
        analyzeProc.command = args
        root.analyzing = true
        analyzeProc.running = true
    }

    Process {
        id: analyzeProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.analyzing = false
                const raw = this.text.trim()
                if (!raw) return
                try {
                    const res = JSON.parse(raw)
                    if (res && res.depthPng) {
                        root.depthHash = res.hash || ""
                        root.depthPngPath = res.depthPng
                        root.gridCols = Number(res.cols) || 32
                        root.gridRows = Number(res.rows) || 18
                        root.depthGrid = Array.isArray(res.grid) ? res.grid : []
                        root.gradientGrid = Array.isArray(res.gradientGrid) ? res.gradientGrid : []
                        root.recommendedZones = Array.isArray(res.recommendedZones) ? res.recommendedZones : []
                        root.baseSubjectThreshold = Number(res.subjectThreshold) || 0.42
                        root.hasDistinctSubject = !!res.hasDistinctSubject
                        root.subjectCoverage = Number(res.subjectCoverage) || 0.0
                        root.focusCenterX = res.focusCenterX !== undefined ? Number(res.focusCenterX) : 0.5
                        root.focusCenterY = res.focusCenterY !== undefined ? Number(res.focusCenterY) : 0.5
                        root.meanDepth = Number(res.meanDepth) || 0.0
                        root.depthContrast = Number(res.depthContrast) || 0.0
                        root.lastElapsedMs = Number(res.elapsedMs) || 0
                        root.depthRevision = root.depthRevision + 1
                        root.depthReady = true
                        root.refreshCacheStats()
                        if (root._autoPlaceAfterAnalyze) {
                            root._autoPlaceAfterAnalyze = false
                            root.autoPlaceEnabledWidgets()
                        }
                    }
                } catch (_) {}
            }
        }
        onExited: code => {
            if (code !== 0) {
                root.analyzing = false
                root.depthReady = false
            }
        }
    }

    function refreshCacheStats() {
        if (!cacheStatsProc.running) {
            cacheStatsProc.command = [root.nexadBin, "wallpaper-depth", "cache-stats"]
            cacheStatsProc.running = true
        }
    }

    function clearDepthCache() {
        if (!cacheStatsProc.running) {
            cacheStatsProc.command = [root.nexadBin, "wallpaper-depth", "clear-cache"]
            cacheStatsProc.running = true
        }
    }

    Process {
        id: cacheStatsProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                if (!raw) return
                try {
                    const st = JSON.parse(raw)
                    root.cachedEntries = Number(st.entries) || 0
                    root.cachedSizeFormatted = st.formatted || "0 B"
                } catch (_) {}
            }
        }
    }

    Component.onCompleted: {
        refreshCacheStats()
    }

    // ── WIDGET FOCAL DEPTH SENSING & SMART PLACEMENT API ──
    function sampleRectDepth(x, y, w, h, screenW, screenH) {
        const sw = screenW > 0 ? screenW : 1920
        const sh = screenH > 0 ? screenH : 1080
        if (!root.depthReady || !root.depthGrid || root.depthGrid.length === 0) {
            return {
                meanDepth: 0.0,
                occlusionRatio: 0.0,
                topOcclusionRatio: 0.0,
                shouldOcclude: false,
                parallaxPxX: 0,
                parallaxPxY: 0
            }
        }

        const cols = root.gridCols
        const rows = root.gridRows
        const gx0 = Math.max(0, Math.min(cols - 1, Math.floor((x / sw) * cols)))
        const gy0 = Math.max(0, Math.min(rows - 1, Math.floor((y / sh) * rows)))
        const gx1 = Math.max(gx0 + 1, Math.min(cols, Math.ceil(((x + Math.max(40, w)) / sw) * cols)))
        const gy1 = Math.max(gy0 + 1, Math.min(rows, Math.ceil(((y + Math.max(30, h)) / sh) * rows)))

        let sumD = 0.0
        let occ = 0
        let topOcc = 0
        let topCnt = 0
        let cnt = 0
        const thresh = root.effectiveSubjectThreshold
        const midY = gy0 + Math.max(1, Math.floor((gy1 - gy0) / 2))

        for (let r = gy0; r < gy1; ++r) {
            for (let c = gx0; c < gx1; ++c) {
                const d = Number(root.depthGrid[r * cols + c]) || 0.0
                sumD += d
                if (d >= thresh) {
                    occ++
                    if (r < midY) topOcc++
                }
                if (r < midY) topCnt++
                cnt++
            }
        }

        const total = Math.max(1, cnt)
        const meanD = sumD / total
        const occRatio = occ / total
        const topOccRatio = topOcc / Math.max(1, topCnt)
        const canOcclude = root.subjectOverlayActive && occRatio <= 0.52 && topOccRatio <= 0.28

        // Only apply subtle widget parallax when widgets are LOCKED (never while unlocked/moving!)
        const allowWidgetDrift = root.depthEnabled
            && root.parallaxEnabled
            && root.widgetMultiPlaneParallax
            && Services.WidgetsConfig.locked
            && root.activeWidgetDragCount === 0
        const planeShift = allowWidgetDrift ? ((0.35 - Math.min(0.7, meanD)) * 14.0) : 0.0

        return {
            meanDepth: Math.round(meanD * 1000) / 1000,
            occlusionRatio: Math.round(occRatio * 1000) / 1000,
            topOcclusionRatio: Math.round(topOccRatio * 1000) / 1000,
            shouldOcclude: canOcclude,
            parallaxPxX: Math.round(root.smoothOffsetX * planeShift * 10) / 10,
            parallaxPxY: Math.round(root.smoothOffsetY * planeShift * 10) / 10
        }
    }

    function widgetOffsetX(x, y, w, h, screenW, screenH) {
        if (!root.depthEnabled || !root.parallaxEnabled || !root.widgetMultiPlaneParallax || !Services.WidgetsConfig.locked || !root.depthReady) return 0
        return sampleRectDepth(x, y, w, h, screenW, screenH).parallaxPxX
    }

    function widgetOffsetY(x, y, w, h, screenW, screenH) {
        if (!root.depthEnabled || !root.parallaxEnabled || !root.widgetMultiPlaneParallax || !Services.WidgetsConfig.locked || !root.depthReady) return 0
        return sampleRectDepth(x, y, w, h, screenW, screenH).parallaxPxY
    }

    function autoPlaceEnabledWidgets(screenW, screenH) {
        if (!root.depthReady || !root.depthGrid || root.depthGrid.length === 0) return 0

        let sw = screenW > 0 ? screenW : 1920
        let sh = screenH > 0 ? screenH : 1080
        if ((!screenW || screenW <= 0) && Quickshell.screens && Quickshell.screens.length > 0) {
            sw = Quickshell.screens[0].width || 1920
            sh = Quickshell.screens[0].height || 1080
        }

        const barPos = Services.BarConfig.position || "top"
        const barThick = Math.round((Services.BarConfig.height || 44) * (Services.BarConfig.barScale || 1.0)) + 20
        const dockOn = Services.DockConfig.enabled && !Services.DockConfig.autoHide
        const dockPos = Services.DockConfig.effectivePosition || "bottom"
        const dockThick = dockOn ? ((Services.DockConfig.iconSize || 44) + 34) : 0

        const minX = 36 + (barPos === "left" ? barThick : 0) + (dockPos === "left" ? dockThick : 0)
        const maxX = sw - 36 - (barPos === "right" ? barThick : 0) - (dockPos === "right" ? dockThick : 0)
        const minY = 32 + (barPos === "top" ? barThick : 0) + (dockPos === "top" ? dockThick : 0)
        const maxY = sh - 32 - (barPos === "bottom" ? barThick : 0) - (dockPos === "bottom" ? dockThick : 0)

        const activeWidgets = []
        if (Services.WidgetsConfig.clockEnabled) {
            activeWidgets.push({ id: "clock", w: Math.round(250 * Services.WidgetsConfig.clockScale), h: Math.round(125 * Services.WidgetsConfig.clockScale), heroCapable: true, apply: (nx, ny) => Services.WidgetsConfig.setClockPos(nx, ny) })
        }
        if (Services.WidgetsConfig.weatherEnabled) {
            activeWidgets.push({ id: "weather", w: Math.round(280 * Services.WidgetsConfig.weatherScale), h: Math.round(180 * Services.WidgetsConfig.weatherScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setWeatherPos(nx, ny) })
        }
        if (Services.WidgetsConfig.calendarEnabled) {
            activeWidgets.push({ id: "calendar", w: Math.round(280 * Services.WidgetsConfig.calendarScale), h: Math.round(290 * Services.WidgetsConfig.calendarScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setCalendarPos(nx, ny) })
        }
        if (Services.WidgetsConfig.musicEnabled) {
            activeWidgets.push({ id: "music", w: Math.round(310 * Services.WidgetsConfig.musicScale), h: Math.round(150 * Services.WidgetsConfig.musicScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setMusicPos(nx, ny) })
        }
        if (Services.WidgetsConfig.statsEnabled) {
            activeWidgets.push({ id: "stats", w: Math.round(300 * Services.WidgetsConfig.statsScale), h: Math.round(200 * Services.WidgetsConfig.statsScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setStatsPos(nx, ny) })
        }
        if (Services.WidgetsConfig.dayProgressEnabled) {
            activeWidgets.push({ id: "dayProgress", w: Math.round(260 * Services.WidgetsConfig.dayProgressScale), h: Math.round(120 * Services.WidgetsConfig.dayProgressScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setDayProgressPos(nx, ny) })
        }
        if (Services.WidgetsConfig.aioEnabled) {
            activeWidgets.push({ id: "aio", w: Math.round(340 * Services.WidgetsConfig.aioScale), h: Math.round(320 * Services.WidgetsConfig.aioScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setAioPos(nx, ny) })
        }
        if (Services.WidgetsConfig.notesEnabled) {
            activeWidgets.push({ id: "notes", w: Math.round(280 * Services.WidgetsConfig.notesScale), h: Math.round(240 * Services.WidgetsConfig.notesScale), heroCapable: false, apply: (nx, ny) => Services.WidgetsConfig.setNotesPos(nx, ny) })
        }

        if (activeWidgets.length === 0) return 0

        const placedRects = []
        const pad = 22

        function overlapsPlaced(cx, cy, cw, ch) {
            for (let i = 0; i < placedRects.length; ++i) {
                const r = placedRects[i]
                if (cx < r.x + r.w + pad && cx + cw + pad > r.x && cy < r.y + r.h + pad && cy + ch + pad > r.y) {
                    return true
                }
            }
            return false
        }

        let placedCount = 0
        const cols = root.gridCols
        const rows = root.gridRows

        for (let wi = 0; wi < activeWidgets.length; ++wi) {
            const wgt = activeWidgets[wi]
            let bestX = minX
            let bestY = minY
            let bestScore = -9999.0

            if (wgt.heroCapable && root.subjectOcclusionEnabled && root.hasDistinctSubject) {
                for (let zi = 0; zi < root.recommendedZones.length; ++zi) {
                    const z = root.recommendedZones[zi]
                    if (z.role === "hero_occlude") {
                        const hx = Math.max(minX, Math.min(maxX - wgt.w, Math.round(z.xNorm * sw)))
                        const hy = Math.max(minY, Math.min(maxY - wgt.h, Math.round(z.yNorm * sh)))
                        if (!overlapsPlaced(hx, hy, wgt.w, wgt.h)) {
                            bestX = hx
                            bestY = hy
                            bestScore = 100.0
                        }
                        break
                    }
                }
            }

            if (bestScore < 50.0) {
                const stepX = Math.max(32, Math.round((maxX - minX) / 18))
                const stepY = Math.max(28, Math.round((maxY - minY) / 12))

                for (let cy = minY; cy <= Math.max(minY, maxY - wgt.h); cy += stepY) {
                    for (let cx = minX; cx <= Math.max(minX, maxX - wgt.w); cx += stepX) {
                        if (overlapsPlaced(cx, cy, wgt.w, wgt.h)) continue

                        const m = root.sampleRectDepth(cx, cy, wgt.w, wgt.h, sw, sh)
                        const gx0 = Math.max(0, Math.min(cols - 1, Math.floor((cx / sw) * cols)))
                        const gy0 = Math.max(0, Math.min(rows - 1, Math.floor((cy / sh) * rows)))
                        const gx1 = Math.max(gx0 + 1, Math.min(cols, Math.ceil(((cx + wgt.w) / sw) * cols)))
                        const gy1 = Math.max(gy0 + 1, Math.min(rows, Math.ceil(((cy + wgt.h) / sh) * rows)))
                        let gradSum = 0.0
                        let gCnt = 0
                        for (let r = gy0; r < gy1; ++r) {
                            for (let c = gx0; c < gx1; ++c) {
                                gradSum += Number(root.gradientGrid[r * cols + c]) || 0.0
                                gCnt++
                            }
                        }
                        const meanGrad = gradSum / Math.max(1, gCnt)

                        // Strongly avoid covering the main character / mountain / tree focal subject!
                        const leftRightDockBonus = (cx <= minX + stepX * 2 || cx >= maxX - wgt.w - stepX * 2) ? 0.09 : 0.0
                        const upperBonus = (1.0 - (cy / sh)) * 0.08
                        const score = (1.0 - m.meanDepth) * 0.54
                            + (1.0 - m.occlusionRatio) * 0.36
                            + (1.0 - Math.min(1.0, meanGrad * 2.2)) * 0.10
                            + leftRightDockBonus
                            + upperBonus

                        if (score > bestScore) {
                            bestScore = score
                            bestX = cx
                            bestY = cy
                        }
                    }
                }
            }

            wgt.apply(bestX, bestY)
            placedRects.push({ x: bestX, y: bestY, w: wgt.w, h: wgt.h })
            placedCount++
        }

        return placedCount
    }
}
