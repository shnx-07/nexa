import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import "../../services" as Services
import "../../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    signal openSettingsRequested(string tab)

    property bool openState: false
    property real reveal: openState ? 1.0 : 0.0
    property string currentPage: "controls" // "controls", "wifi", "bluetooth"
    property bool sinksExpanded: false
    property bool brightPresetsExpanded: false
    property var audioSinks: []

    // Status caption shown under bottom dock (fixed height = zero layout jitter)
    property string dockStatusHint: ""
    property bool dockStatusIsAlert: false
    property bool anySessionHolding: false

    Behavior on reveal {
        NumberAnimation {
            duration: root.openState ? NexaUI.NexaMotion.durationNormal : NexaUI.NexaMotion.durationFast
            easing.type: root.openState ? NexaUI.NexaMotion.emphasizedEasing : NexaUI.NexaMotion.accelerationEasing
        }
    }

    visible: openState || reveal > 0.005

    // Crisp opaque Matugen palette tokens (harmonizes across all Light & Dark themes)
    readonly property color panelBg: NexaUI.MatugenColors.surface
    readonly property color cardBg: NexaUI.MatugenColors.surfaceContainerLow
    readonly property color elevatedBg: NexaUI.MatugenColors.surfaceContainer
    readonly property color highestBg: NexaUI.MatugenColors.surfaceContainerHigh
    readonly property color fgText: NexaUI.MatugenColors.on_surface
    readonly property color fgMuted: NexaUI.MatugenColors.on_surface_variant
    readonly property color hairline: NexaUI.NexaColors.alpha(NexaUI.MatugenColors.on_surface, 0.08)
    readonly property color hairlineStrong: NexaUI.NexaColors.alpha(NexaUI.MatugenColors.on_surface, 0.14)

    function rad(n) {
        if (!NexaUI || !NexaUI.NexaTokens || NexaUI.NexaTokens.nexaRounding === 0) return 0
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)))
    }

    function open() {
        root.currentPage = "controls"
        root.sinksExpanded = false
        root.brightPresetsExpanded = false
        root.anySessionHolding = false
        root.dockStatusHint = ""
        root.dockStatusIsAlert = false
        root.openState = true
        refreshData()
        Qt.callLater(() => card.forceActiveFocus())
    }

    function close() {
        root.anySessionHolding = false
        root.openState = false
    }

    function toggle() {
        if (root.openState) root.close()
        else root.open()
    }

    function openSettingsSection(tabName) {
        const target = tabName || "profile"
        root.close()
        root.openSettingsRequested(target)
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    focusable: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-controls"
    WlrLayershell.keyboardFocus: root.openState ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Live-ticking clock
    SystemClock {
        id: liveClock
        precision: SystemClock.Seconds
    }

    // ────────────────────────────────────────────────────────────
    // 4-SIDE BAR-AWARE & LANE-AWARE POSITIONING (TOP / BOTTOM / LEFT / RIGHT)
    // ────────────────────────────────────────────────────────────
    readonly property string barPos: Services.BarConfig.position || "top"
    readonly property string barForm: Services.BarConfig.form || "island"
    readonly property bool isVertBar: barPos === "left" || barPos === "right"
    readonly property int barThickness: Math.round(
        (Services.BarConfig.height || NexaUI.NexaTokens.barHeight || 44) * (Services.BarConfig.barScale || 1.0)
    )

    readonly property int barOuterTop: isVertBar
        ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapTop, 8) : Services.BarConfig.gapTop)
        : (barPos === "top" ? (barForm === "notch" ? 0 : (barForm === "dock" ? Math.max(Services.BarConfig.gapTop, 6) : Services.BarConfig.gapTop)) : 0)

    readonly property int barOuterBottom: isVertBar
        ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapBottom, 8) : Services.BarConfig.gapBottom)
        : (barPos === "bottom" ? (barForm === "notch" ? 0 : (barForm === "dock" ? Math.max(Services.BarConfig.gapBottom, 6) : Services.BarConfig.gapBottom)) : 0)

    readonly property int barOuterLeft: !isVertBar
        ? Services.BarConfig.gapLeft
        : (barPos === "left" ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapLeft, 6) : Services.BarConfig.gapLeft) : 0)

    readonly property int barOuterRight: !isVertBar
        ? Services.BarConfig.gapRight
        : (barPos === "right" ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapRight, 6) : Services.BarConfig.gapRight) : 0)

    readonly property string launcherAlign: {
        const lanes = Services.BarConfig.lanes
        if (lanes) {
            if (Array.isArray(lanes.right) && lanes.right.indexOf("launcher") !== -1) return "end"
            if (Array.isArray(lanes.center) && lanes.center.indexOf("launcher") !== -1) return "center"
        }
        return "start"
    }

    readonly property int edgeMargin: 14
    readonly property int barClearance: 12

    readonly property bool dockActive: Services.DockConfig.enabled && !Services.DockConfig.autoHide
    readonly property string dockPos: Services.DockConfig.effectivePosition || "bottom"
    readonly property int dockClearance: {
        if (!dockActive) return 0
        const iconSz = Services.DockConfig.iconSize || 44
        const dGap = Services.DockConfig.edgeGap || 0
        const isMelt = Services.DockConfig.meltEdge && dGap === 0 && (Services.DockConfig.design || "shima") === "shima"
        return (iconSz + 18) + (isMelt ? 0 : dGap + 6) + 12
    }

    readonly property int minBoundX: edgeMargin + (dockPos === "left" ? dockClearance : 0)
    readonly property int maxBoundMarginRight: edgeMargin + (dockPos === "right" ? dockClearance : 0)
    readonly property int minBoundY: edgeMargin + (dockPos === "top" ? dockClearance : 0)
    readonly property int maxBoundMarginBottom: edgeMargin + (dockPos === "bottom" ? dockClearance : 0)

    readonly property int reservedVerticalSpace: (isVertBar
        ? (minBoundY + maxBoundMarginBottom)
        : ((barPos === "top" ? barOuterTop : barOuterBottom) + barThickness + barClearance
            + (barPos === "top" ? maxBoundMarginBottom : minBoundY)))

    readonly property real slideOffsetX: {
        const d = (1.0 - root.reveal) * 12
        if (barPos === "left") return -d
        if (barPos === "right") return d
        return 0
    }

    readonly property real slideOffsetY: {
        const d = (1.0 - root.reveal) * 12
        if (barPos === "top") return -d
        if (barPos === "bottom") return d
        return 0
    }

    readonly property int targetCardX: {
        const w = root.width > 0 ? root.width : 1920
        let rawX = minBoundX
        if (barPos === "left") {
            rawX = barOuterLeft + barThickness + barClearance
        } else if (barPos === "right") {
            rawX = w - card.width - (barOuterRight + barThickness + barClearance)
        } else {
            if (launcherAlign === "end") {
                rawX = w - card.width - Math.max(maxBoundMarginRight, barOuterRight + edgeMargin)
            } else if (launcherAlign === "center") {
                rawX = Math.round((w - card.width) / 2)
            } else {
                rawX = Math.max(minBoundX, barOuterLeft + edgeMargin)
            }
        }
        return Math.max(minBoundX, Math.min(Math.max(minBoundX, w - card.width - maxBoundMarginRight), rawX))
    }

    readonly property int targetCardY: {
        const h = root.height > 0 ? root.height : 1080
        let rawY = minBoundY
        if (barPos === "top") {
            rawY = barOuterTop + barThickness + barClearance
        } else if (barPos === "bottom") {
            rawY = h - card.height - (barOuterBottom + barThickness + barClearance)
        } else {
            if (launcherAlign === "end") {
                rawY = h - card.height - Math.max(maxBoundMarginBottom, barOuterBottom + edgeMargin)
            } else if (launcherAlign === "center") {
                rawY = Math.round((h - card.height) / 2)
            } else {
                rawY = Math.max(minBoundY, barOuterTop + edgeMargin)
            }
        }
        return Math.max(minBoundY, Math.min(Math.max(minBoundY, h - card.height - maxBoundMarginBottom), rawY))
    }

    // ────────────────────────────────────────────────────────────
    // SYSTEM MONITOR
    // ────────────────────────────────────────────────────────────
    SystemMonitor {
        id: monitor
        active: root.visible
        samplePeriodMs: 1500
        historyLimit: 48
        includeVirtualNetwork: false
    }

    // ────────────────────────────────────────────────────────────
    // AUDIO STATE, SINKS & VOLUME CONTROLS
    // ────────────────────────────────────────────────────────────
    readonly property var pwSink: Pipewire.defaultAudioSink
    readonly property var pwSource: Pipewire.defaultAudioSource

    property real volumeValue: Math.max(0, Math.min(100, Services.SystemState.volume !== undefined ? Services.SystemState.volume : 80)) / 100.0
    property bool isMuted: Services.SystemState.muted || false
    property bool isMicMuted: Services.SystemState.inputMuted || false
    property bool volDragging: false
    property bool brightDragging: false
    property int _pendingVolInt: -1
    property int _lastSentVolInt: -1
    property int _pendingBrightInt: -1
    property int _lastSentBrightInt: -1

    Timer {
        id: volCommitTimer
        interval: 45
        repeat: false
        onTriggered: {
            const intVal = root._pendingVolInt
            if (intVal < 0 || intVal === root._lastSentVolInt) return
            root._lastSentVolInt = intVal
            Services.SystemState.volume = intVal
            if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("audio.set", { volume: intVal }, null, () => {
                Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "set", intVal.toString()])
            })) {
                Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "set", intVal.toString()])
            }
        }
    }

    Timer {
        id: brightCommitTimer
        interval: 45
        repeat: false
        onTriggered: {
            const clamped = root._pendingBrightInt
            if (clamped < 1 || clamped === root._lastSentBrightInt) return
            root._lastSentBrightInt = clamped
            Services.SystemState.brightness = clamped
            if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("brightness.set", { brightness: clamped }, null, () => {
                Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "brightness", "set", clamped.toString()])
            })) {
                Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "brightness", "set", clamped.toString()])
            }
        }
    }

    Connections {
        target: Services.SystemState
        function onVolumeChanged() {
            if (!root.volDragging && !volCommitTimer.running) {
                root.volumeValue = Math.max(0, Math.min(100, Services.SystemState.volume)) / 100.0
            }
        }
        function onMutedChanged() {
            root.isMuted = Services.SystemState.muted
        }
        function onInputMutedChanged() {
            root.isMicMuted = Services.SystemState.inputMuted
        }
        function onBrightnessChanged() {
            if (!root.brightDragging && !brightCommitTimer.running) {
                root.brightnessLevel = Services.SystemState.brightness
            }
        }
        function onNightlightEnabledChanged() {
            root.nightlightActive = Services.SystemState.nightlightEnabled
        }
        function onDndChanged() {
            root.dndActive = Services.SystemState.dnd
        }
    }

    Process {
        id: sinksProc
        command: [NexaUI.NexaTokens.nexadBin, "audio", "sinks"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse((this.text || "").trim() || "[]")
                    if (Array.isArray(parsed)) root.audioSinks = parsed
                } catch (_) {}
            }
        }
    }

    Process {
        id: micInfoProc
        command: [NexaUI.NexaTokens.nexadBin, "audio", "input-info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((this.text || "").trim() || "{}")
                    if (d && d.muted !== undefined) {
                        root.isMicMuted = !!d.muted
                        Services.SystemState.inputMuted = root.isMicMuted
                    }
                } catch (_) {}
            }
        }
    }

    function selectAudioSink(sinkItem) {
        if (!sinkItem) return
        const id = sinkItem.id !== undefined ? String(sinkItem.id) : (sinkItem.name || "")
        if (id.length > 0) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "set-sink", id])
            Qt.callLater(() => {
                sinksProc.running = false
                sinksProc.running = true
            })
        }
        root.sinksExpanded = false
    }

    function setVolume(v) {
        let clamped = Math.max(0.0, Math.min(1.0, v))
        root.volumeValue = clamped
        if (pwSink && pwSink.ready && pwSink.audio) {
            pwSink.audio.volume = clamped
        }
        let intVal = Math.round(clamped * 100)
        root._pendingVolInt = intVal
        if (!volCommitTimer.running) {
            volCommitTimer.start()
        }
    }

    function toggleMute() {
        root.isMuted = !root.isMuted
        Services.SystemState.muted = root.isMuted
        if (pwSink && pwSink.ready && pwSink.audio) pwSink.audio.muted = root.isMuted
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("audio.toggleMute", null, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "toggle-mute"])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "toggle-mute"])
        }
    }

    function toggleMicMute() {
        const next = !root.isMicMuted
        root.isMicMuted = next
        Services.SystemState.inputMuted = next
        if (pwSource && pwSource.audio) pwSource.audio.muted = next
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call(
            "audio.inputToggleMute",
            null,
            res => {
                if (res && res.muted !== undefined) {
                    root.isMicMuted = !!res.muted
                    Services.SystemState.inputMuted = root.isMicMuted
                }
            },
            () => Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "input-toggle-mute"])
        )) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "input-toggle-mute"])
        }
    }

    // ────────────────────────────────────────────────────────────
    // BRIGHTNESS & POWER PROFILE
    // ────────────────────────────────────────────────────────────
    property int brightnessLevel: (Services.SystemState && Services.SystemState.brightness !== undefined) ? Services.SystemState.brightness : 95

    function setBrightness(pct) {
        let clamped = Math.max(1, Math.min(100, Math.round(pct)))
        root.brightnessLevel = clamped
        root._pendingBrightInt = clamped
        if (!brightCommitTimer.running) {
            brightCommitTimer.start()
        }
    }

    function setPowerProfile(profileName) {
        Services.SystemState.powerProfile = profileName
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("power.setProfile", { profile: profileName }, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", profileName])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", profileName])
        }
    }

    // ────────────────────────────────────────────────────────────
    // WI-FI & BLUETOOTH STATE
    // ────────────────────────────────────────────────────────────
    readonly property var wifiDev: {
        if (!Networking || !Networking.devices) return null
        for (let d of Networking.devices.values) {
            if (d.type === DeviceType.Wifi) return d
        }
        return null
    }

    readonly property bool wifiRadioOn: Networking ? (Networking.wifiEnabled && Networking.wifiHardwareEnabled) : true
    readonly property var connectedAp: {
        if (!wifiDev || !wifiDev.networks) return null
        for (let n of wifiDev.networks.values) {
            if (n.connected) return n
        }
        return null
    }

    readonly property var wifiNetworksList: {
        if (!wifiDev || !wifiDev.networks || !wifiRadioOn) return []
        const map = new Map()
        for (let net of wifiDev.networks.values) {
            if (!net.name || net.name === "") continue
            const existing = map.get(net.name)
            if (!existing || net.signalStrength > existing.signalStrength) {
                map.set(net.name, net)
            }
        }
        const arr = Array.from(map.values())
        return arr.sort((a, b) => {
            if (a.connected) return -1
            if (b.connected) return 1
            if (a.known && !b.known) return -1
            if (!a.known && b.known) return 1
            return b.signalStrength - a.signalStrength
        })
    }

    // Filtered available networks (excludes currently connected SSID) for capped ListView
    readonly property var availableWifiList: {
        const list = root.wifiNetworksList || []
        const cur = root.wifiSsid
        return list.filter(n => n && n.name && n.name !== cur)
    }

    property string wifiSsid: connectedAp ? connectedAp.name : (Services.SystemState.wifiSsid || "")
    property string wifiFreq: "5 GHz"
    property int wifiStrength: (connectedAp && connectedAp.signalStrength !== undefined) ? Math.round(connectedAp.signalStrength * 100) : ((Services.SystemState && Services.SystemState.wifiSignal) || 60)
    property bool wifiScanning: false

    Process {
        id: wifiQueryProc
        command: [NexaUI.NexaTokens.nexadBin, "network", "wifi", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim())
                    if (d.ssid) root.wifiSsid = d.ssid
                    if (d.band) root.wifiFreq = d.band
                    else if (d.frequency_mhz) root.wifiFreq = Number(d.frequency_mhz) > 3000 ? "5 GHz" : "2.4 GHz"
                    if (d.signal && parseInt(d.signal) > 0) root.wifiStrength = parseInt(d.signal)
                } catch (e) {}
            }
        }
    }

    function toggleWifiRadio() {
        const next = !wifiRadioOn
        if (Networking) Networking.wifiEnabled = next
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("network.wifiSetEnabled", { enabled: next }, null, () => {
            Quickshell.execDetached(["nmcli", "radio", "wifi", next ? "on" : "off"])
        })) {
            Quickshell.execDetached(["nmcli", "radio", "wifi", next ? "on" : "off"])
        }
    }

    function rescanWifi() {
        root.wifiScanning = true
        if (root.wifiDev) root.wifiDev.scannerEnabled = true
        Quickshell.execDetached(["nmcli", "device", "wifi", "rescan"])
        wifiQueryProc.running = false
        wifiQueryProc.running = true
        scanResetTimer.restart()
    }

    Timer {
        id: scanResetTimer
        interval: 3500
        onTriggered: root.wifiScanning = false
    }

    readonly property var btAdapter: Bluetooth ? Bluetooth.defaultAdapter : null
    readonly property bool btOn: btAdapter !== null && btAdapter.enabled
    readonly property bool btConnected: {
        if (!btOn || !Bluetooth || !Bluetooth.devices) return false
        for (let d of Bluetooth.devices.values) {
            if (d && d.connected) return true
        }
        return false
    }
    readonly property string btStatusText: {
        if (!btOn) return "Off"
        if (Bluetooth && Bluetooth.devices) {
            for (let d of Bluetooth.devices.values) {
                if (d && d.connected) return d.name || d.address
            }
        }
        return "On · No device"
    }

    readonly property var btDevicesList: {
        if (!btOn || !Bluetooth || !Bluetooth.devices) return []
        var out = []
        for (var d of Bluetooth.devices.values) {
            if (!d) continue
            var known = d.connected || d.paired || d.bonded
            var named = (d.name && d.name.length > 0) || (d.deviceName && d.deviceName.length > 0)
            if (known || named) out.push(d)
        }
        out.sort(function(a, b) {
            var ra = a.connected ? 0 : (a.paired || a.bonded) ? 1 : 2
            var rb = b.connected ? 0 : (b.paired || b.bonded) ? 1 : 2
            return ra - rb
        })
        return out
    }

    function toggleBtRadio() {
        const next = !btOn
        if (root.btAdapter) root.btAdapter.enabled = next
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("network.btSetEnabled", { enabled: next }, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "bluetooth", next ? "on" : "off"])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "bluetooth", next ? "on" : "off"])
        }
    }

    // ────────────────────────────────────────────────────────────
    // BOTTOM-RIGHT QUICK TOOLS (100% AUTHENTIC NEXA BACKEND SYNC)
    // ────────────────────────────────────────────────────────────
    property bool nightlightActive: Services.SystemState.nightlightEnabled || false
    property bool caffeineActive: false
    property bool dndActive: Services.SystemState.dnd || false
    property bool gameModeActive: false
    property var _cachedIdleCfg: null

    // 1. Night Light (via nexad screenTemp so NightLightScheduler stays synced)
    Process {
        id: nightlightInfoProc
        command: [NexaUI.NexaTokens.nexadBin, "screenTemp", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((this.text || "").trim() || "{}")
                    if (d && d.enabled !== undefined) {
                        root.nightlightActive = !!d.enabled
                        Services.SystemState.nightlightEnabled = root.nightlightActive
                    }
                } catch (_) {}
            }
        }
    }

    Process {
        id: nightlightToggleProc
        command: [NexaUI.NexaTokens.nexadBin, "screenTemp", "toggle"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((this.text || "").trim() || "{}")
                    if (d && d.enabled !== undefined) {
                        root.nightlightActive = !!d.enabled
                        Services.SystemState.nightlightEnabled = root.nightlightActive
                    }
                } catch (_) {}
            }
        }
    }

    function toggleNightLight() {
        if (nightlightToggleProc.running) return
        root.nightlightActive = !root.nightlightActive
        Services.SystemState.nightlightEnabled = root.nightlightActive
        nightlightToggleProc.running = true
    }

    // 2. Caffeine / Stay Awake (synced with native Rust Wayland idle engine & PowerSettings)
    FileView {
        id: powerCfgWatcher
        path: Quickshell.env("HOME") + "/.config/nexa/config/power.json"
        watchChanges: true
        printErrors: false
        onFileChanged: root._refreshCaffeineState()
    }

    Process {
        id: idleGetCliProc
        command: [NexaUI.NexaTokens.nexadBin, "hypr", "idle", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const c = JSON.parse((this.text || "").trim() || "{}")
                    root._applyIdleCfg(c)
                } catch (_) {}
            }
        }
    }

    Process {
        id: idleSetCliProc
    }

    function _applyIdleCfg(c) {
        if (!c || typeof c !== "object") return
        root._cachedIdleCfg = c
        root.caffeineActive = c.stay_awake_active !== undefined
            ? !!c.stay_awake_active
            : (c.stay_awake !== undefined ? !!c.stay_awake : false)
    }

    function _refreshCaffeineState() {
        if (Services.NexaDaemon.connected) {
            const ok = Services.NexaDaemon.call(
                "hypr.idleGet",
                null,
                res => root._applyIdleCfg(res),
                () => {
                    if (!idleGetCliProc.running) idleGetCliProc.running = true
                }
            )
            if (ok) return
        }
        if (!idleGetCliProc.running) idleGetCliProc.running = true
    }

    function toggleCaffeine() {
        const next = !root.caffeineActive
        root.caffeineActive = next

        const base = root._cachedIdleCfg || {}
        const updated = {
            "screen_off_battery": base.screen_off_battery !== undefined ? base.screen_off_battery : 300,
            "screen_off_ac": base.screen_off_ac !== undefined ? base.screen_off_ac : 600,
            "lock_battery": base.lock_battery !== undefined ? base.lock_battery : 180,
            "lock_ac": base.lock_ac !== undefined ? base.lock_ac : 300,
            "sleep_battery": base.sleep_battery !== undefined ? base.sleep_battery : 900,
            "sleep_ac": base.sleep_ac !== undefined ? base.sleep_ac : 1800,
            "battery_saver_enabled": base.battery_saver_enabled !== undefined ? base.battery_saver_enabled : true,
            "battery_saver_threshold": base.battery_saver_threshold !== undefined ? base.battery_saver_threshold : 20,
            "low_battery_alerts": base.low_battery_alerts !== undefined ? base.low_battery_alerts : true,
            "warning_percent": base.warning_percent !== undefined ? base.warning_percent : 25,
            "critical_percent": base.critical_percent !== undefined ? base.critical_percent : 10,
            "dim_enabled": base.dim_enabled !== undefined ? base.dim_enabled : true,
            "dim_percent": base.dim_percent !== undefined ? base.dim_percent : 10,
            "lock_on_sleep": base.lock_on_sleep !== undefined ? base.lock_on_sleep : true,
            "sleep_mode": base.sleep_mode !== undefined ? base.sleep_mode : "suspend",
            "lid_battery": base.lid_battery !== undefined ? base.lid_battery : "sleep",
            "lid_ac": base.lid_ac !== undefined ? base.lid_ac : "clamshell",
            "media_inhibit": base.media_inhibit !== undefined ? base.media_inhibit : true,
            "stay_awake": next,
            "stay_awake_until": 0
        }
        root._cachedIdleCfg = updated

        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call(
            "hypr.idleSet",
            updated,
            null,
            () => {
                idleSetCliProc.exec([NexaUI.NexaTokens.nexadBin, "hypr", "idle", "set", JSON.stringify(updated)])
            }
        )) {
            idleSetCliProc.exec([NexaUI.NexaTokens.nexadBin, "hypr", "idle", "set", JSON.stringify(updated)])
        }
    }

    // 3. Do Not Disturb (via nexad notifications dnd)
    Process {
        id: dndInfoProc
        command: [NexaUI.NexaTokens.nexadBin, "notifications", "dnd", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((this.text || "").trim() || "{}")
                    if (d && d.enabled !== undefined) {
                        root.dndActive = !!d.enabled
                        Services.SystemState.dnd = root.dndActive
                    }
                } catch (_) {}
            }
        }
    }

    Process {
        id: dndToggleProc
        command: [NexaUI.NexaTokens.nexadBin, "notifications", "dnd", "toggle"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((this.text || "").trim() || "{}")
                    if (d && d.enabled !== undefined) {
                        root.dndActive = !!d.enabled
                        Services.SystemState.dnd = root.dndActive
                    }
                } catch (_) {}
            }
        }
    }

    function toggleDnd() {
        if (dndToggleProc.running) return
        root.dndActive = !root.dndActive
        Services.SystemState.dnd = root.dndActive
        dndToggleProc.running = true
    }

    // 5. Game Mode (via nexa-game-mode toggle + post-verify)
    Process {
        id: gameModeQueryProc
        command: [
            "sh", "-c",
            "if [ -f \"${XDG_STATE_HOME:-$HOME/.local/state}/nexa/game-mode.enabled\" ] || [ -f \"/tmp/nexa-state-$(id -u)/game-mode.enabled\" ]; then printf '1'; else printf '0'; fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.gameModeActive = (this.text.trim() === "1")
            }
        }
    }

    Process {
        id: gameModeToggleProc
        onExited: {
            gameModeQueryProc.running = false
            gameModeQueryProc.running = true
        }
    }

    function toggleGameMode() {
        if (gameModeToggleProc.running) return
        root.gameModeActive = !root.gameModeActive
        let homeDir = Quickshell.env("HOME") || ""
        let configHome = Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
        let scriptPath = configHome + "/nexa/scripts/nexa-game-mode"
        gameModeToggleProc.exec(["bash", scriptPath, root.gameModeActive ? "start" : "stop"])
    }

    Timer {
        id: dockHintTimer
        interval: 1800
        repeat: false
        onTriggered: {
            if (!root.anySessionHolding) {
                root.dockStatusHint = ""
                root.dockStatusIsAlert = false
            }
        }
    }

    function refreshData() {
        wifiQueryProc.running = false
        wifiQueryProc.running = true
        gameModeQueryProc.running = false
        gameModeQueryProc.running = true
        sinksProc.running = false
        sinksProc.running = true
        if (!nightlightInfoProc.running) nightlightInfoProc.running = true
        if (!dndInfoProc.running) dndInfoProc.running = true
        root._refreshCaffeineState()

        if (Services.NexaDaemon.connected) {
            Services.NexaDaemon.call("audio.inputInfo", null, res => {
                if (res && res.muted !== undefined) {
                    root.isMicMuted = !!res.muted
                    Services.SystemState.inputMuted = root.isMicMuted
                }
            }, () => {
                if (!micInfoProc.running) micInfoProc.running = true
            })
        } else if (!micInfoProc.running) {
            micInfoProc.running = true
        }
    }

    // ────────────────────────────────────────────────────────────
    // FORMATTERS
    // ────────────────────────────────────────────────────────────
    function formatRate(bytes) {
        const value = Math.max(0, bytes || 0)
        if (value >= 1024 * 1024 * 1024) return (value / (1024 * 1024 * 1024)).toFixed(1) + " GB/s"
        if (value >= 1024 * 1024) return (value / (1024 * 1024)).toFixed(1) + " MB/s"
        return (value / 1024).toFixed(1) + " KB/s"
    }

    function formatDiskRate(r, w) {
        const mr = Math.max(0, r || 0)
        const mw = Math.max(0, w || 0)
        const divisor = (Math.max(mr, mw) >= 1024 * 1024) ? (1024 * 1024) : 1024
        const unit = divisor > 1024 ? "MB/s" : "KB/s"
        return "R " + (mr / divisor).toFixed(1) + " · W " + (mw / divisor).toFixed(1) + " " + unit
    }

    function formatUptime(secs) {
        const s = Math.max(0, secs || 0)
        const m = Math.floor(s / 60)
        const h = Math.floor(m / 60)
        if (h === 0) return "Up " + m + "m"
        return "Up " + h + "h " + (m % 60) + "m"
    }

    // ────────────────────────────────────────────────────────────
    // REUSABLE SWITCH, HOLD-SESSION BUTTON & QUICK TOOL BUTTON
    // ────────────────────────────────────────────────────────────
    component ModernSwitch: Rectangle {
        id: sw
        property bool checked: false
        signal toggled()

        width: 40
        height: 22
        radius: 11
        color: sw.checked
            ? NexaUI.NexaColors.primary
            : NexaUI.NexaColors.alpha(root.fgText, 0.16)

        Behavior on color { ColorAnimation { duration: 150 } }

        Rectangle {
            width: 16
            height: 16
            radius: 8
            anchors.verticalCenter: parent.verticalCenter
            x: sw.checked ? (parent.width - width - 3) : 3
            color: sw.checked
                ? NexaUI.NexaColors.onPrimary
                : root.panelBg

            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }

    // Press-and-Hold Session Button (750ms hold sweep for Lock, Sleep, Logout, Reboot, Power Off)
    component HoldSessionBtn: Rectangle {
        id: hBtn
        property string glyph: ""
        property string actionName: ""
        property bool isDanger: false
        property real holdProgress: 0.0
        property bool holding: false
        signal confirmed()

        readonly property color fillAccent: hBtn.isDanger ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary
        readonly property color onFillAccent: hBtn.isDanger ? NexaUI.NexaColors.onError : NexaUI.NexaColors.onPrimary

        width: 42
        height: 38
        radius: root.rad(10)
        color: hMa.containsMouse
            ? NexaUI.NexaColors.alpha(hBtn.fillAccent, 0.15)
            : root.elevatedBg
        border.width: 1
        border.color: (hBtn.holding || hMa.containsMouse)
            ? NexaUI.NexaColors.alpha(hBtn.fillAccent, 0.48)
            : root.hairline
        clip: true

        scale: hBtn.holding ? 0.95 : 1.0
        Behavior on scale { NumberAnimation { duration: 110 } }

        NumberAnimation {
            id: holdSweepAnim
            target: hBtn
            property: "holdProgress"
            from: 0.0
            to: 1.0
            duration: 750
            easing.type: Easing.Linear
            onFinished: {
                if (hBtn.holding && hBtn.holdProgress >= 0.98) {
                    hBtn.holding = false
                    root.anySessionHolding = false
                    hBtn.holdProgress = 0.0
                    root.dockStatusHint = ""
                    root.dockStatusIsAlert = false
                    hBtn.confirmed()
                }
            }
        }

        NumberAnimation {
            id: holdResetAnim
            target: hBtn
            property: "holdProgress"
            to: 0.0
            duration: 140
            easing.type: Easing.OutQuad
        }

        function _startHold() {
            holdResetAnim.stop()
            dockHintTimer.stop()
            hBtn.holding = true
            root.anySessionHolding = true
            root.dockStatusIsAlert = hBtn.isDanger
            root.dockStatusHint = "Hold to " + hBtn.actionName + "…"
            holdSweepAnim.restart()
        }

        function _cancelHold(showTip) {
            if (!hBtn.holding && hBtn.holdProgress <= 0.0) return
            holdSweepAnim.stop()
            hBtn.holding = false
            root.anySessionHolding = false
            holdResetAnim.restart()
            if (showTip) {
                root.dockStatusIsAlert = hBtn.isDanger
                root.dockStatusHint = "Hold " + hBtn.glyph + " to " + hBtn.actionName
                dockHintTimer.restart()
            } else {
                root.dockStatusHint = ""
                root.dockStatusIsAlert = false
            }
        }

        // Sweeping progress bar fill
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.round(parent.width * hBtn.holdProgress)
            color: hBtn.fillAccent
        }

        Text {
            anchors.centerIn: parent
            text: hBtn.glyph
            font.family: NexaUI.NexaTypography.familyIcon
            font.pixelSize: 16
            color: hBtn.holdProgress > 0.45
                ? hBtn.onFillAccent
                : ((hMa.containsMouse || hBtn.holding) ? hBtn.fillAccent : root.fgText)
        }

        MouseArea {
            id: hMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: {
                if (!root.anySessionHolding) {
                    dockHintTimer.stop()
                    root.dockStatusIsAlert = hBtn.isDanger
                    root.dockStatusHint = "Hold to " + hBtn.actionName
                }
            }
            onExited: {
                if (hBtn.holding) {
                    hBtn._cancelHold(false)
                } else if (!root.anySessionHolding) {
                    root.dockStatusHint = ""
                    root.dockStatusIsAlert = false
                }
            }
            onPressed: hBtn._startHold()
            onReleased: {
                if (hBtn.holding) hBtn._cancelHold(true)
            }
            onCanceled: {
                if (hBtn.holding) hBtn._cancelHold(false)
            }
        }
    }

    component DockIconBtn: Rectangle {
        id: btn
        property string glyph: ""
        property string hint: ""
        property bool activeState: false
        property bool dangerActive: false
        signal clicked()

        width: 40
        height: 38
        radius: root.rad(10)
        color: btn.dangerActive
            ? NexaUI.NexaColors.error
            : (btn.activeState
                ? NexaUI.NexaColors.primary
                : (btnMa.containsMouse ? root.highestBg : root.elevatedBg))
        border.width: 1
        border.color: (btn.activeState || btn.dangerActive)
            ? "transparent"
            : root.hairline

        scale: btnMa.pressed ? 0.94 : 1.0
        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on scale { NumberAnimation { duration: 110 } }

        Text {
            anchors.centerIn: parent
            text: btn.glyph
            font.family: NexaUI.NexaTypography.familyIcon
            font.pixelSize: 16
            color: btn.dangerActive
                ? NexaUI.NexaColors.onError
                : (btn.activeState ? NexaUI.NexaColors.onPrimary : root.fgText)
        }

        MouseArea {
            id: btnMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: {
                if (!root.anySessionHolding && btn.hint.length > 0) {
                    dockHintTimer.stop()
                    root.dockStatusIsAlert = false
                    root.dockStatusHint = btn.hint
                }
            }
            onExited: {
                if (!root.anySessionHolding && root.dockStatusHint === btn.hint) {
                    root.dockStatusHint = ""
                }
            }
            onClicked: btn.clicked()
        }
    }

    // ────────────────────────────────────────────────────────────
    // PURE TRANSPARENT CLICK-OUTSIDE DISMISS AREA
    // ────────────────────────────────────────────────────────────
    MouseArea {
        anchors.fill: parent
        enabled: root.openState
        onClicked: root.close()
    }

    NexaUI.NexaShadow {
        targetItem: card
        elevation: 3
        spread: 0.14
    }

    // ────────────────────────────────────────────────────────────
    // MAIN FLOATING CONTROLS PANEL (COMPACT CAPPED HEIGHT ON ALL PAGES)
    // ────────────────────────────────────────────────────────────
    Rectangle {
        id: card
        focus: true
        Keys.onEscapePressed: {
            if (root.currentPage !== "controls") root.currentPage = "controls"
            else root.close()
        }

        width: Math.min(640, (root.width > 0 ? root.width : 1920) - root.edgeMargin * 2)
        height: Math.min(
            580,
            Math.max(320, (root.height > 0 ? root.height : 1080) - root.reservedVerticalSpace),
            bodyFlick.contentHeight + 36
        )

        x: Math.round(root.targetCardX + root.slideOffsetX)
        y: Math.round(root.targetCardY + root.slideOffsetY)

        opacity: root.reveal
        scale: 0.97 + 0.03 * root.reveal

        radius: root.rad(18)
        color: root.panelBg
        border.width: 1
        border.color: root.hairlineStrong
        clip: true

        NexaUI.NexaShaderSubstrate {
            anchors.fill: parent
            radius: parent.radius
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        Rectangle {
            anchors.fill: parent
            radius: card.radius
            color: "transparent"
            border.width: 1
            border.color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.22)
            enabled: false
            z: 40
        }

        Flickable {
            id: bodyFlick
            anchors.fill: parent
            anchors.margins: 18
            contentWidth: width
            contentHeight: cardCol.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            NexaUI.NexaSmoothScroll {
                visible: bodyFlick.interactive && root.currentPage === "controls"
                enabled: visible
            }

            Column {
                id: cardCol
                width: bodyFlick.width
                spacing: 12

                // ════════════════════════════════════════════════════
                // 1. UNIFIED HEADER: USER IDENTITY + LIVE CLOCK + TOOLS
                // ════════════════════════════════════════════════════
                RowLayout {
                    width: parent.width
                    spacing: 12

                    Rectangle {
                        visible: root.currentPage !== "controls"
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        radius: root.rad(10)
                        color: subBackMa.containsMouse ? root.highestBg : root.cardBg
                        border.width: 1
                        border.color: root.hairline

                        Text {
                            anchors.centerIn: parent
                            text: "←"
                            color: root.fgText
                            font.pixelSize: 15
                            font.weight: Font.Bold
                        }

                        MouseArea {
                            id: subBackMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentPage = "controls"
                        }
                    }

                    Rectangle {
                        visible: root.currentPage === "controls"
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        radius: root.rad(14)
                        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                        border.width: 1
                        border.color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.35)
                        clip: true

                        Image {
                            id: faceImg
                            anchors.fill: parent
                            source: "file://" + Quickshell.env("HOME") + "/.face"
                            fillMode: Image.PreserveAspectCrop
                            visible: status === Image.Ready
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: faceImg.status !== Image.Ready
                            text: monitor.userName ? monitor.userName.slice(0, 1).toUpperCase() : "S"
                            color: NexaUI.NexaColors.primary
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 16
                            font.weight: Font.Bold
                        }
                    }

                    ColumnLayout {
                        spacing: 3

                        Text {
                            text: root.currentPage === "wifi" ? "Wi-Fi Networks"
                                : root.currentPage === "bluetooth" ? "Bluetooth Devices"
                                : ((monitor.userName || "shnx") + "@" + (monitor.hostName || "arch"))
                            color: root.fgText
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: root.currentPage === "controls" ? 14 : 16
                            font.weight: Font.DemiBold
                        }

                        Row {
                            visible: root.currentPage === "controls"
                            spacing: 6

                            Rectangle {
                                width: 6
                                height: 6
                                radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: NexaUI.NexaColors.success
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.formatUptime(monitor.uptimeSeconds)
                                    + "  ·  Load " + (monitor.loadAverage ? monitor.loadAverage.toFixed(2) : "0.40")
                                color: root.fgMuted
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 11
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Column {
                        visible: root.currentPage === "controls"
                        spacing: 1

                        Text {
                            anchors.right: parent.right
                            text: Qt.formatTime(liveClock.date, "hh:mm")
                            color: root.fgText
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                        }

                        Text {
                            anchors.right: parent.right
                            text: Qt.formatDate(liveClock.date, "ddd, MMM d")
                            color: root.fgMuted
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }

                    // Header Action Pills (Settings & Close)
                    Row {
                        spacing: 6

                        Rectangle {
                            width: 32
                            height: 32
                            radius: root.rad(9)
                            color: hdrSetMa.containsMouse ? root.highestBg : root.cardBg
                            border.width: 1
                            border.color: root.hairline

                            Text {
                                anchors.centerIn: parent
                                text: "󰒓"
                                color: hdrSetMa.containsMouse ? NexaUI.NexaColors.primary : root.fgMuted
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                            }

                            MouseArea {
                                id: hdrSetMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openSettingsSection(
                                    root.currentPage === "wifi" || root.currentPage === "bluetooth"
                                        ? "connections"
                                        : "profile"
                                )
                            }
                        }

                        Rectangle {
                            width: 32
                            height: 32
                            radius: root.rad(9)
                            color: hdrCloseMa.containsMouse
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.error, 0.16)
                                : root.cardBg
                            border.width: 1
                            border.color: root.hairline

                            Text {
                                anchors.centerIn: parent
                                text: "󰅖"
                                color: hdrCloseMa.containsMouse ? NexaUI.NexaColors.error : root.fgMuted
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                            }

                            MouseArea {
                                id: hdrCloseMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }
                    }
                }

                // ════════════════════════════════════════════════════
                // VIEW A: MAIN CONTROLS OVERVIEW
                // ════════════════════════════════════════════════════
                Column {
                    width: parent.width
                    spacing: 10
                    visible: root.currentPage === "controls"

                    // ── 2. BENTO HARDWARE TELEMETRY CARD ─────────────
                    Rectangle {
                        width: parent.width
                        height: 142
                        radius: root.rad(14)
                        color: root.cardBg
                        border.width: 1
                        border.color: root.hairline

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 14

                            ColumnLayout {
                                Layout.preferredWidth: 122
                                Layout.fillHeight: true
                                spacing: 4

                                Text {
                                    text: "PROCESSOR"
                                    color: root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.8
                                }

                                RowLayout {
                                    spacing: 6

                                    Text {
                                        text: Math.round(monitor.cpuPercent || 0) + "%"
                                        color: root.fgText
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 24
                                        font.weight: Font.DemiBold
                                    }

                                    Rectangle {
                                        implicitWidth: cpuTempRow.implicitWidth + 10
                                        implicitHeight: 18
                                        radius: root.rad(9)
                                        color: root.elevatedBg
                                        border.width: 1
                                        border.color: root.hairline

                                        Row {
                                            id: cpuTempRow
                                            anchors.centerIn: parent
                                            spacing: 4

                                            Rectangle {
                                                width: 5
                                                height: 5
                                                radius: 3
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: monitor.cpuTemp > 78
                                                    ? NexaUI.NexaColors.error
                                                    : (monitor.cpuTemp > 62 ? NexaUI.NexaColors.warning : NexaUI.NexaColors.success)
                                            }

                                            Text {
                                                text: Math.round(monitor.cpuTemp || 38) + "°C"
                                                color: root.fgText
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.pixelSize: 10
                                            }
                                        }
                                    }
                                }

                                Text {
                                    text: (monitor.cpuFrequencyGhz ? monitor.cpuFrequencyGhz.toFixed(2) : "2.10") + " GHz"
                                    color: root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 10
                                }

                                Item { Layout.fillHeight: true }

                                Row {
                                    spacing: 3
                                    Repeater {
                                        model: (monitor.coreLoads && monitor.coreLoads.length > 0) ? Math.min(14, monitor.coreLoads.length) : 8
                                        delegate: Item {
                                            id: coreBar
                                            required property int index
                                            width: 5
                                            height: 16

                                            readonly property real pct: {
                                                if (!monitor.coreLoads || index >= monitor.coreLoads.length) return 0.18
                                                let val = monitor.coreLoads[index]
                                                if (!isFinite(val)) return 0.18
                                                return Math.max(0.08, Math.min(1.0, val > 1.0 ? val / 100.0 : val))
                                            }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 2
                                                color: NexaUI.NexaColors.alpha(root.fgText, 0.10)
                                            }

                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                width: parent.width
                                                height: Math.max(2, Math.round(parent.height * coreBar.pct))
                                                radius: 2
                                                color: coreBar.pct > 0.85
                                                    ? NexaUI.NexaColors.error
                                                    : (coreBar.pct > 0.60 ? NexaUI.NexaColors.warning : NexaUI.NexaColors.primary)
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 1
                                Layout.fillHeight: true
                                color: root.hairline
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: "LIVE TELEMETRY"
                                        color: root.fgMuted
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.8
                                    }

                                    Item { Layout.fillWidth: true }

                                    Row {
                                        spacing: 8
                                        Row {
                                            spacing: 3
                                            Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: "#ffab40" }
                                            Text { text: "CPU"; color: root.fgMuted; font.pixelSize: 9; font.family: NexaUI.NexaTypography.familyMono }
                                        }
                                        Row {
                                            spacing: 3
                                            Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: "#38bdf8" }
                                            Text { text: "MEM"; color: root.fgMuted; font.pixelSize: 9; font.family: NexaUI.NexaTypography.familyMono }
                                        }
                                        Row {
                                            spacing: 3
                                            Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: "#f472b6" }
                                            Text { text: "GPU"; color: root.fgMuted; font.pixelSize: 9; font.family: NexaUI.NexaTypography.familyMono }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: root.rad(8)
                                    color: NexaUI.NexaColors.alpha(root.fgText, 0.04)
                                    border.width: 1
                                    border.color: root.hairline
                                    clip: true

                                    SystemGraph {
                                        anchors.fill: parent
                                        source: monitor
                                        active: root.visible
                                        channels: ["cpu", "memory", "gpu"]
                                        colors: ["#ffab40", "#38bdf8", "#f472b6"]
                                        fill: true
                                        showGrid: false
                                        lineWidth: 1.5
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 1
                                Layout.fillHeight: true
                                color: root.hairline
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 184
                                Layout.fillHeight: true
                                spacing: 5

                                Column {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "MEM"; color: root.fgMuted; font.pixelSize: 9; font.weight: Font.DemiBold; font.family: NexaUI.NexaTypography.familyMono }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: {
                                                let u = isFinite(monitor.memoryUsedGiB) ? monitor.memoryUsedGiB.toFixed(1) : "3.2"
                                                let t = isFinite(monitor.memoryTotalGiB) ? monitor.memoryTotalGiB.toFixed(1) : "16.0"
                                                return u + " / " + t + " GiB"
                                            }
                                            color: root.fgText
                                            font.pixelSize: 10
                                            font.family: NexaUI.NexaTypography.familyMono
                                        }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 4; radius: 2
                                        color: NexaUI.NexaColors.alpha(root.fgText, 0.10)
                                        Rectangle {
                                            height: parent.height; radius: 2
                                            width: parent.width * Math.min(1.0, Math.max(0.0, monitor.memoryTotalGiB > 0 ? monitor.memoryUsedGiB / monitor.memoryTotalGiB : (monitor.memoryPercent / 100.0)))
                                            color: "#38bdf8"
                                        }
                                    }
                                }

                                Column {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "GPU"; color: root.fgMuted; font.pixelSize: 9; font.weight: Font.DemiBold; font.family: NexaUI.NexaTypography.familyMono }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: Math.round(monitor.gpuPercent || 0) + "% · " + Math.round(monitor.gpuTemp || 36) + "°C"
                                            color: root.fgText
                                            font.pixelSize: 10
                                            font.family: NexaUI.NexaTypography.familyMono
                                        }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 4; radius: 2
                                        color: NexaUI.NexaColors.alpha(root.fgText, 0.10)
                                        Rectangle {
                                            height: parent.height; radius: 2
                                            width: parent.width * Math.min(1.0, Math.max(0.0, (monitor.gpuPercent || 0) / 100.0))
                                            color: "#f472b6"
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "NET"; color: root.fgMuted; font.pixelSize: 9; font.weight: Font.DemiBold; font.family: NexaUI.NexaTypography.familyMono }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: "↓" + root.formatRate(monitor.networkRxBytesPerSec) + " ↑" + root.formatRate(monitor.networkTxBytesPerSec)
                                        color: root.fgMuted
                                        font.pixelSize: 9
                                        font.family: NexaUI.NexaTypography.familyMono
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "DISK"; color: root.fgMuted; font.pixelSize: 9; font.weight: Font.DemiBold; font.family: NexaUI.NexaTypography.familyMono }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: root.formatDiskRate(monitor.diskReadBytesPerSec, monitor.diskWriteBytesPerSec)
                                        color: root.fgMuted
                                        font.pixelSize: 9
                                        font.family: NexaUI.NexaTypography.familyMono
                                    }
                                }

                                Column {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "BAT"; color: root.fgMuted; font.pixelSize: 9; font.weight: Font.DemiBold; font.family: NexaUI.NexaTypography.familyMono }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: (monitor.batteryPercent !== undefined ? monitor.batteryPercent : Services.SystemState.batteryPercentage) + "% · "
                                                + ((monitor.batteryCharging || Services.SystemState.batteryCharging) ? "Charging" : "Battery")
                                            color: root.fgText
                                            font.pixelSize: 10
                                            font.family: NexaUI.NexaTypography.familyMono
                                        }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 4; radius: 2
                                        color: NexaUI.NexaColors.alpha(root.fgText, 0.10)
                                        Rectangle {
                                            height: parent.height; radius: 2
                                            width: parent.width * Math.min(1.0, Math.max(0.0, ((monitor.batteryPercent !== undefined ? monitor.batteryPercent : Services.SystemState.batteryPercentage) / 100.0)))
                                            color: NexaUI.NexaColors.primary
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── 3. CONNECTIVITY TILES (WI-FI & BLUETOOTH) ────
                    RowLayout {
                        width: parent.width
                        spacing: 10

                        Rectangle {
                            id: wifiTile
                            Layout.fillWidth: true
                            Layout.preferredHeight: 62
                            radius: root.rad(13)

                            readonly property bool isConnected: root.wifiSsid !== "" && root.wifiRadioOn

                            color: isConnected
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, wifiCardMa.containsMouse ? 0.18 : 0.13)
                                : (wifiCardMa.containsMouse ? root.elevatedBg : root.cardBg)
                            border.width: 1
                            border.color: isConnected
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.40)
                                : root.hairline

                            Behavior on color { ColorAnimation { duration: 140 } }

                            MouseArea {
                                id: wifiCardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.currentPage = "wifi"
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 11

                                Rectangle {
                                    Layout.preferredWidth: 38
                                    Layout.preferredHeight: 38
                                    radius: root.rad(11)
                                    color: wifiTile.isConnected
                                        ? NexaUI.NexaColors.primary
                                        : (root.wifiRadioOn ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.15) : root.elevatedBg)

                                    Text {
                                        anchors.centerIn: parent
                                        text: root.wifiRadioOn ? "󰤨" : "󰤭"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 18
                                        color: wifiTile.isConnected
                                            ? NexaUI.NexaColors.onPrimary
                                            : (root.wifiRadioOn ? NexaUI.NexaColors.primary : root.fgMuted)
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    RowLayout {
                                        spacing: 5
                                        Text {
                                            text: "Wi-Fi"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: root.fgText
                                        }
                                        Text {
                                            text: "›"
                                            font.pixelSize: 14
                                            color: root.fgMuted
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: wifiTile.isConnected
                                            ? (root.wifiSsid + " · " + root.wifiFreq + " · " + root.wifiStrength + "%")
                                            : (root.wifiRadioOn ? "Disconnected" : "Off")
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        color: wifiTile.isConnected ? NexaUI.NexaColors.primary : root.fgMuted
                                        elide: Text.ElideRight
                                    }
                                }

                                ModernSwitch {
                                    z: 10
                                    checked: root.wifiRadioOn
                                    onToggled: root.toggleWifiRadio()
                                }
                            }
                        }

                        Rectangle {
                            id: btTile
                            Layout.fillWidth: true
                            Layout.preferredHeight: 62
                            radius: root.rad(13)

                            color: root.btConnected
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, btCardMa.containsMouse ? 0.18 : 0.13)
                                : (btCardMa.containsMouse ? root.elevatedBg : root.cardBg)
                            border.width: 1
                            border.color: root.btConnected
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.40)
                                : root.hairline

                            Behavior on color { ColorAnimation { duration: 140 } }

                            MouseArea {
                                id: btCardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.currentPage = "bluetooth"
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 11

                                Rectangle {
                                    Layout.preferredWidth: 38
                                    Layout.preferredHeight: 38
                                    radius: root.rad(11)
                                    color: root.btConnected
                                        ? NexaUI.NexaColors.primary
                                        : (root.btOn ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.15) : root.elevatedBg)

                                    Text {
                                        anchors.centerIn: parent
                                        text: root.btOn ? "󰂯" : "󰂲"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 18
                                        color: root.btConnected
                                            ? NexaUI.NexaColors.onPrimary
                                            : (root.btOn ? NexaUI.NexaColors.primary : root.fgMuted)
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    RowLayout {
                                        spacing: 5
                                        Text {
                                            text: "Bluetooth"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: root.fgText
                                        }
                                        Text {
                                            text: "›"
                                            font.pixelSize: 14
                                            color: root.fgMuted
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: root.btStatusText
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        color: root.btConnected ? NexaUI.NexaColors.primary : root.fgMuted
                                        elide: Text.ElideRight
                                    }
                                }

                                ModernSwitch {
                                    z: 10
                                    checked: root.btOn
                                    onToggled: root.toggleBtRadio()
                                }
                            }
                        }
                    }

                    // ── 4. INLINE 3-SEGMENT POWER PROFILE BAR ────────
                    Rectangle {
                        width: parent.width
                        height: 54
                        radius: root.rad(13)
                        color: root.cardBg
                        border.width: 1
                        border.color: root.hairline

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 34
                                Layout.preferredHeight: 34
                                radius: root.rad(10)
                                color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)

                                Text {
                                    anchors.centerIn: parent
                                    text: Services.SystemState.powerProfile === "performance"
                                        ? "󰓅"
                                        : (Services.SystemState.powerProfile === "power-saver" ? "󰌪" : "󰾅")
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 16
                                    color: NexaUI.NexaColors.primary
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                Text {
                                    text: "Power Profile"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: root.fgText
                                }

                                Text {
                                    text: Services.SystemState.powerSaverActive
                                        ? "Battery Saver · Shaders throttled"
                                        : (Services.SystemState.powerProfile === "performance"
                                            ? "Max CPU/GPU governor"
                                            : "Balanced efficiency & speed")
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: root.fgMuted
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                Layout.preferredHeight: 32
                                Layout.preferredWidth: 222
                                radius: root.rad(9)
                                color: root.elevatedBg
                                border.width: 1
                                border.color: root.hairline

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    spacing: 3

                                    Repeater {
                                        model: [
                                            { id: "power-saver", label: "Saver",    icon: "󰌪" },
                                            { id: "balanced",    label: "Balanced", icon: "󰾅" },
                                            { id: "performance", label: "Perf",     icon: "󰓅" }
                                        ]

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool isCur: (Services.SystemState.powerProfile || "balanced") === modelData.id

                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: root.rad(7)
                                            color: isCur
                                                ? NexaUI.NexaColors.primary
                                                : (profSegMa.containsMouse ? root.highestBg : "transparent")

                                            Behavior on color { ColorAnimation { duration: 130 } }

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 4

                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: modelData.icon
                                                    font.family: NexaUI.NexaTypography.familyIcon
                                                    font.pixelSize: 12
                                                    color: isCur ? NexaUI.NexaColors.onPrimary : root.fgMuted
                                                }

                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: modelData.label
                                                    font.family: NexaUI.NexaTypography.familyBody
                                                    font.pixelSize: 11
                                                    font.weight: isCur ? Font.DemiBold : Font.Medium
                                                    color: isCur ? NexaUI.NexaColors.onPrimary : root.fgText
                                                }
                                            }

                                            MouseArea {
                                                id: profSegMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.setPowerProfile(modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── 5. TACTILE CAPSULE SLIDERS (VOLUME & BRIGHTNESS) ──
                    Column {
                        width: parent.width
                        spacing: 8

                        Rectangle {
                            width: parent.width
                            height: volCol.implicitHeight + 16
                            radius: root.rad(13)
                            color: root.cardBg
                            border.width: 1
                            border.color: root.hairline
                            clip: true

                            Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                            Column {
                                id: volCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 8
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                RowLayout {
                                    width: parent.width
                                    height: 32
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32
                                        radius: root.rad(9)
                                        color: root.isMuted
                                            ? NexaUI.NexaColors.error
                                            : (volMuteMa.containsMouse ? root.highestBg : root.elevatedBg)

                                        Text {
                                            anchors.centerIn: parent
                                            text: root.isMuted ? "󰝟" : (root.volumeValue > 0.5 ? "󰕾" : (root.volumeValue > 0 ? "󰖀" : "󰕿"))
                                            font.family: NexaUI.NexaTypography.familyIcon
                                            font.pixelSize: 16
                                            color: root.isMuted ? NexaUI.NexaColors.onError : NexaUI.NexaColors.primary
                                        }

                                        MouseArea {
                                            id: volMuteMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.toggleMute()
                                        }
                                    }

                                    Text {
                                        text: "Volume"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        color: root.fgText
                                        Layout.preferredWidth: 68
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 26

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 8
                                            radius: 4
                                            color: NexaUI.NexaColors.alpha(root.fgText, 0.10)

                                            Rectangle {
                                                height: parent.height
                                                radius: 4
                                                width: Math.max(0, Math.min(parent.width, parent.width * root.volumeValue))
                                                color: root.isMuted ? root.fgMuted : NexaUI.NexaColors.primary
                                            }
                                        }

                                        Rectangle {
                                            x: Math.max(0, Math.min(parent.width - width, (parent.width * root.volumeValue) - width / 2))
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: volDragMa.pressed ? 18 : 14
                                            height: volDragMa.pressed ? 18 : 14
                                            radius: width / 2
                                            color: root.panelBg
                                            border.width: 3
                                            border.color: root.isMuted ? root.fgMuted : NexaUI.NexaColors.primary

                                            Behavior on width { NumberAnimation { duration: 100 } }
                                            Behavior on height { NumberAnimation { duration: 100 } }
                                        }

                                        MouseArea {
                                            id: volDragMa
                                            anchors.fill: parent
                                            preventStealing: true
                                            cursorShape: Qt.PointingHandCursor
                                            function sync(mx) {
                                                root.setVolume(Math.max(0.0, Math.min(1.0, mx / Math.max(1, width))))
                                            }
                                            onPressed: mouse => {
                                                root.volDragging = true
                                                sync(mouse.x)
                                            }
                                            onPositionChanged: mouse => { if (pressed) sync(mouse.x) }
                                            onReleased: {
                                                root.volDragging = false
                                                volCommitTimer.stop()
                                                volCommitTimer.triggered()
                                            }
                                            onCanceled: root.volDragging = false
                                        }

                                        WheelHandler {
                                            onWheel: event => {
                                                root.setVolume(root.volumeValue + (event.angleDelta.y > 0 ? 0.02 : -0.02))
                                                event.accepted = true
                                            }
                                        }
                                    }

                                    Text {
                                        text: Math.round(root.volumeValue * 100) + "%"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: root.fgText
                                        Layout.preferredWidth: 36
                                        horizontalAlignment: Text.AlignRight
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 26
                                        Layout.preferredHeight: 26
                                        radius: root.rad(7)
                                        color: root.sinksExpanded
                                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                                            : (sinkExpMa.containsMouse ? root.highestBg : "transparent")

                                        Text {
                                            anchors.centerIn: parent
                                            text: root.sinksExpanded ? "▴" : "▾"
                                            font.pixelSize: 12
                                            color: root.sinksExpanded ? NexaUI.NexaColors.primary : root.fgMuted
                                        }

                                        MouseArea {
                                            id: sinkExpMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.sinksExpanded = !root.sinksExpanded
                                                if (root.sinksExpanded) {
                                                    sinksProc.running = false
                                                    sinksProc.running = true
                                                }
                                            }
                                        }
                                    }
                                }

                                Column {
                                    visible: root.sinksExpanded
                                    width: parent.width
                                    spacing: 4

                                    Rectangle {
                                        width: parent.width
                                        height: 1
                                        color: root.hairline
                                    }

                                    Repeater {
                                        model: root.audioSinks
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool isCurSink: !!(modelData.active || modelData.isDefault || modelData["default"])
                                            width: parent.width
                                            height: 30
                                            radius: root.rad(7)
                                            color: isCurSink
                                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                                                : (sinkRowMa.containsMouse ? root.elevatedBg : "transparent")

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                spacing: 8

                                                Text {
                                                    text: isCurSink ? "󰄬" : "󰓃"
                                                    font.family: NexaUI.NexaTypography.familyIcon
                                                    font.pixelSize: 13
                                                    color: isCurSink ? NexaUI.NexaColors.primary : root.fgMuted
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: modelData.description || modelData.nick || modelData.name || "Audio Output"
                                                    font.family: NexaUI.NexaTypography.familyBody
                                                    font.pixelSize: 12
                                                    font.weight: isCurSink ? Font.DemiBold : Font.Normal
                                                    color: isCurSink ? NexaUI.NexaColors.primary : root.fgText
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            MouseArea {
                                                id: sinkRowMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.selectAudioSink(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: brightCol.implicitHeight + 16
                            radius: root.rad(13)
                            color: root.cardBg
                            border.width: 1
                            border.color: root.hairline
                            clip: true

                            Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                            Column {
                                id: brightCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 8
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                RowLayout {
                                    width: parent.width
                                    height: 32
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32
                                        radius: root.rad(9)
                                        color: root.elevatedBg

                                        Text {
                                            anchors.centerIn: parent
                                            text: "󰃠"
                                            font.family: NexaUI.NexaTypography.familyIcon
                                            font.pixelSize: 16
                                            color: NexaUI.NexaColors.primary
                                        }
                                    }

                                    Text {
                                        text: "Brightness"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        color: root.fgText
                                        Layout.preferredWidth: 68
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 26

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 8
                                            radius: 4
                                            color: NexaUI.NexaColors.alpha(root.fgText, 0.10)

                                            Rectangle {
                                                height: parent.height
                                                radius: 4
                                                width: Math.max(0, Math.min(parent.width, parent.width * (root.brightnessLevel / 100.0)))
                                                color: NexaUI.NexaColors.primary
                                            }
                                        }

                                        Rectangle {
                                            x: Math.max(0, Math.min(parent.width - width, (parent.width * (root.brightnessLevel / 100.0)) - width / 2))
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: brightDragMa.pressed ? 18 : 14
                                            height: brightDragMa.pressed ? 18 : 14
                                            radius: width / 2
                                            color: root.panelBg
                                            border.width: 3
                                            border.color: NexaUI.NexaColors.primary

                                            Behavior on width { NumberAnimation { duration: 100 } }
                                            Behavior on height { NumberAnimation { duration: 100 } }
                                        }

                                        MouseArea {
                                            id: brightDragMa
                                            anchors.fill: parent
                                            preventStealing: true
                                            cursorShape: Qt.PointingHandCursor
                                            function sync(mx) {
                                                root.setBrightness(Math.max(1, Math.min(100, Math.round((mx / Math.max(1, width)) * 100))))
                                            }
                                            onPressed: mouse => {
                                                root.brightDragging = true
                                                sync(mouse.x)
                                            }
                                            onPositionChanged: mouse => { if (pressed) sync(mouse.x) }
                                            onReleased: {
                                                root.brightDragging = false
                                                brightCommitTimer.stop()
                                                brightCommitTimer.triggered()
                                            }
                                            onCanceled: root.brightDragging = false
                                        }

                                        WheelHandler {
                                            onWheel: event => {
                                                root.setBrightness(root.brightnessLevel + (event.angleDelta.y > 0 ? 2 : -2))
                                                event.accepted = true
                                            }
                                        }
                                    }

                                    Text {
                                        text: root.brightnessLevel + "%"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: root.fgText
                                        Layout.preferredWidth: 36
                                        horizontalAlignment: Text.AlignRight
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 26
                                        Layout.preferredHeight: 26
                                        radius: root.rad(7)
                                        color: root.brightPresetsExpanded
                                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                                            : (brExpMa.containsMouse ? root.highestBg : "transparent")

                                        Text {
                                            anchors.centerIn: parent
                                            text: root.brightPresetsExpanded ? "▴" : "▾"
                                            font.pixelSize: 12
                                            color: root.brightPresetsExpanded ? NexaUI.NexaColors.primary : root.fgMuted
                                        }

                                        MouseArea {
                                            id: brExpMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.brightPresetsExpanded = !root.brightPresetsExpanded
                                        }
                                    }
                                }

                                RowLayout {
                                    visible: root.brightPresetsExpanded
                                    width: parent.width
                                    spacing: 6

                                    Repeater {
                                        model: [20, 40, 60, 80, 100]
                                        delegate: Rectangle {
                                            required property int modelData
                                            readonly property bool isNear: Math.abs(root.brightnessLevel - modelData) <= 4
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 26
                                            radius: root.rad(7)
                                            color: isNear
                                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                                                : (bpMa.containsMouse ? root.highestBg : root.elevatedBg)
                                            border.width: 1
                                            border.color: isNear
                                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.40)
                                                : root.hairline

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData + "%"
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.pixelSize: 11
                                                font.weight: isNear ? Font.DemiBold : Font.Normal
                                                color: isNear ? NexaUI.NexaColors.primary : root.fgText
                                            }

                                            MouseArea {
                                                id: bpMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.setBrightness(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── 6. MODERN BOTTOM DOCK (ALL 5 POWER BUTTONS = PRESS & HOLD) ──
                    Column {
                        width: parent.width
                        spacing: 5

                        Rectangle {
                            width: parent.width
                            height: 52
                            radius: root.rad(13)
                            color: root.cardBg
                            border.width: 1
                            border.color: root.hairline

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 8

                                // Group 1: All 5 Session / Power Actions use Press-and-Hold (750ms)
                                Row {
                                    spacing: 5

                                    HoldSessionBtn {
                                        glyph: "󰌾"
                                        actionName: "lock session"
                                        isDanger: false
                                        onConfirmed: {
                                            root.close()
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "lock"])
                                        }
                                    }

                                    HoldSessionBtn {
                                        glyph: "󰤄"
                                        actionName: "sleep"
                                        isDanger: false
                                        onConfirmed: {
                                            root.close()
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "suspend"])
                                        }
                                    }

                                    HoldSessionBtn {
                                        glyph: "󰗽"
                                        actionName: "log out"
                                        isDanger: true
                                        onConfirmed: {
                                            root.close()
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "logout"])
                                        }
                                    }

                                    HoldSessionBtn {
                                        glyph: "󰜉"
                                        actionName: "reboot"
                                        isDanger: true
                                        onConfirmed: {
                                            root.close()
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "reboot"])
                                        }
                                    }

                                    HoldSessionBtn {
                                        glyph: "󰐥"
                                        actionName: "power off"
                                        isDanger: true
                                        onConfirmed: {
                                            root.close()
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "shutdown"])
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: 24
                                    color: root.hairlineStrong
                                }

                                Item { Layout.fillWidth: true }

                                // Group 2: Quick Tools Pod (Live synced with NEXA backend)
                                Row {
                                    spacing: 5

                                    DockIconBtn {
                                        glyph: "󰖔"
                                        hint: root.nightlightActive ? "Night Light · Active" : "Night Light · Off"
                                        activeState: root.nightlightActive
                                        onClicked: root.toggleNightLight()
                                    }

                                    DockIconBtn {
                                        glyph: "󰅶"
                                        hint: root.caffeineActive ? "Caffeine · Stay Awake On" : "Caffeine · Stay Awake Off"
                                        activeState: root.caffeineActive
                                        onClicked: root.toggleCaffeine()
                                    }

                                    DockIconBtn {
                                        glyph: "󰂛"
                                        hint: root.dndActive ? "Do Not Disturb · On" : "Do Not Disturb · Off"
                                        activeState: root.dndActive
                                        onClicked: root.toggleDnd()
                                    }

                                    DockIconBtn {
                                        glyph: root.isMicMuted ? "󰍭" : "󰍬"
                                        hint: root.isMicMuted ? "Microphone · Muted" : "Microphone · Live"
                                        dangerActive: root.isMicMuted
                                        onClicked: root.toggleMicMute()
                                    }

                                    DockIconBtn {
                                        glyph: "󰊴"
                                        hint: root.gameModeActive ? "Game Mode · Active" : "Game Mode · Off"
                                        activeState: root.gameModeActive
                                        onClicked: root.toggleGameMode()
                                    }

                                    DockIconBtn {
                                        glyph: "󰒓"
                                        hint: "Open NEXA Settings"
                                        onClicked: root.openSettingsSection("profile")
                                    }
                                }
                            }
                        }

                        // Fixed-height micro status caption (never twitches window height on hover)
                        Item {
                            width: parent.width
                            height: 14

                            Text {
                                anchors.centerIn: parent
                                text: root.dockStatusHint.length > 0
                                    ? root.dockStatusHint
                                    : "Press & hold session icons on left to confirm"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.weight: root.dockStatusHint.length > 0 ? Font.DemiBold : Font.Normal
                                opacity: root.dockStatusHint.length > 0 ? 1.0 : 0.55
                                color: root.dockStatusHint.length > 0
                                    ? (root.dockStatusIsAlert ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary)
                                    : root.fgMuted
                            }
                        }
                    }
                }

                // ════════════════════════════════════════════════════
                // VIEW B: WI-FI NETWORKS SUBPAGE (COMPACT CAPPED SCROLL)
                // ════════════════════════════════════════════════════
                Column {
                    width: parent.width
                    spacing: 10
                    visible: root.currentPage === "wifi"

                    RowLayout {
                        width: parent.width
                        spacing: 10

                        Text {
                            text: root.wifiScanning
                                ? "Scanning nearby networks…"
                                : (root.availableWifiList.length + " available network" + (root.availableWifiList.length === 1 ? "" : "s"))
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 12
                            color: root.wifiScanning ? NexaUI.NexaColors.primary : root.fgMuted
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            Layout.preferredWidth: refLabel.implicitWidth + 24
                            Layout.preferredHeight: 30
                            radius: root.rad(8)
                            color: refMa.containsMouse ? root.highestBg : root.cardBg
                            border.width: 1
                            border.color: root.hairline

                            Text {
                                id: refLabel
                                anchors.centerIn: parent
                                text: root.wifiScanning ? "↻ Scanning…" : "↻ Rescan"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: root.fgText
                            }

                            MouseArea {
                                id: refMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.rescanWifi()
                            }
                        }

                        ModernSwitch {
                            checked: root.wifiRadioOn
                            onToggled: root.toggleWifiRadio()
                        }
                    }

                    // Active Connection Card
                    Rectangle {
                        width: parent.width
                        height: 66
                        radius: root.rad(13)
                        color: root.wifiSsid !== ""
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                            : root.cardBg
                        border.width: 1
                        border.color: root.wifiSsid !== ""
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.40)
                            : root.hairline

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                radius: root.rad(11)
                                color: root.wifiSsid !== "" ? NexaUI.NexaColors.primary : root.elevatedBg

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰤨"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 18
                                    color: root.wifiSsid !== "" ? NexaUI.NexaColors.onPrimary : root.fgMuted
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    text: root.wifiSsid !== "" ? root.wifiSsid : (root.wifiRadioOn ? "Not connected" : "Wi-Fi is turned off")
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: root.fgText
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: root.wifiSsid !== ""
                                        ? ("Connected · " + root.wifiFreq + " · " + root.wifiStrength + "% signal")
                                        : (root.wifiRadioOn ? "Select an available network below" : "Enable Wi-Fi switch above")
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: root.wifiSsid !== "" ? NexaUI.NexaColors.primary : root.fgMuted
                                }
                            }

                            Rectangle {
                                visible: root.wifiSsid !== ""
                                Layout.preferredWidth: discTxt.implicitWidth + 22
                                Layout.preferredHeight: 30
                                radius: root.rad(8)
                                color: discMa.containsMouse
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.error, 0.16)
                                    : root.elevatedBg
                                border.width: 1
                                border.color: discMa.containsMouse
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.error, 0.45)
                                    : root.hairline

                                Text {
                                    id: discTxt
                                    anchors.centerIn: parent
                                    text: "Disconnect"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: discMa.containsMouse ? NexaUI.NexaColors.error : root.fgText
                                }

                                MouseArea {
                                    id: discMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (root.connectedAp && root.connectedAp.disconnect) root.connectedAp.disconnect()
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "wifi", "disconnect"])
                                        root.wifiSsid = ""
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.wifiRadioOn && root.availableWifiList.length > 0
                        text: "AVAILABLE NETWORKS"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: root.fgMuted
                    }

                    // Capped Scrollable Wi-Fi Networks List (Never stretches window huge, scrolls smoothly)
                    Item {
                        visible: root.wifiRadioOn && root.availableWifiList.length > 0
                        width: parent.width
                        height: Math.min(242, Math.max(52, root.availableWifiList.length * 54))

                        ListView {
                            id: wifiListView
                            anchors.fill: parent
                            spacing: 6
                            clip: true
                            interactive: true
                            flickDeceleration: 1400
                            maximumFlickVelocity: 3200
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.availableWifiList

                            ScrollBar.vertical: ScrollBar {
                                policy: wifiListView.contentHeight > wifiListView.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                                contentItem: Rectangle {
                                    implicitWidth: 4
                                    radius: 2
                                    color: NexaUI.NexaColors.alpha(root.fgText, 0.28)
                                }
                                background: Item {}
                            }

                            delegate: Rectangle {
                                id: netCard
                                required property var modelData
                                width: wifiListView.width - (wifiListView.contentHeight > wifiListView.height ? 10 : 0)
                                height: 48
                                radius: root.rad(10)
                                color: root.cardBg
                                border.width: 1
                                border.color: root.hairline

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Text {
                                        text: "󰤨"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 16
                                        color: NexaUI.NexaColors.primary
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        Text {
                                            Layout.fillWidth: true
                                            text: netCard.modelData.name || ""
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            color: root.fgText
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: (netCard.modelData.known ? "Saved · " : "")
                                                + Math.round((netCard.modelData.signalStrength || 0.7) * 100) + "% signal"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 10
                                            color: root.fgMuted
                                        }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 74
                                        Layout.preferredHeight: 28
                                        radius: root.rad(7)
                                        color: connMa.containsMouse
                                            ? NexaUI.NexaColors.primary
                                            : NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)

                                        Text {
                                            anchors.centerIn: parent
                                            text: "Connect"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: connMa.containsMouse ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.primary
                                        }

                                        MouseArea {
                                            id: connMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (netCard.modelData.known) {
                                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "wifi", "connect", netCard.modelData.name])
                                                } else if (netCard.modelData.connect) {
                                                    netCard.modelData.connect()
                                                } else {
                                                    root.openSettingsSection("connections")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                const minY = wifiListView.originY
                                const maxY = Math.max(minY, wifiListView.originY + wifiListView.contentHeight - wifiListView.height)
                                let dy = 0
                                if (event.pixelDelta.y !== 0) {
                                    dy = event.pixelDelta.y * 1.6
                                } else if (event.angleDelta.y !== 0) {
                                    dy = (event.angleDelta.y / 120.0) * 64.0
                                }
                                if (dy !== 0) {
                                    wifiListView.contentY = Math.max(minY, Math.min(maxY, wifiListView.contentY - dy))
                                    event.accepted = true
                                }
                            }
                        }
                    }
                }

                // ════════════════════════════════════════════════════
                // VIEW C: BLUETOOTH DEVICES SUBPAGE (COMPACT CAPPED SCROLL)
                // ════════════════════════════════════════════════════
                Column {
                    width: parent.width
                    spacing: 10
                    visible: root.currentPage === "bluetooth"

                    RowLayout {
                        width: parent.width
                        spacing: 10

                        Text {
                            text: root.btOn ? "Paired & nearby devices" : "Bluetooth adapter disabled"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 12
                            color: root.fgMuted
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            visible: root.btOn
                            Layout.preferredWidth: btScanTxt.implicitWidth + 24
                            Layout.preferredHeight: 30
                            radius: root.rad(8)
                            color: btScanMa.containsMouse ? root.highestBg : root.cardBg
                            border.width: 1
                            border.color: root.hairline

                            Text {
                                id: btScanTxt
                                anchors.centerIn: parent
                                text: (root.btAdapter && root.btAdapter.discovering) ? "↻ Scanning…" : "↻ Scan"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: root.fgText
                            }

                            MouseArea {
                                id: btScanMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.btAdapter) root.btAdapter.discovering = !root.btAdapter.discovering
                                    Quickshell.execDetached(["bluetoothctl", "scan", "on"])
                                }
                            }
                        }

                        ModernSwitch {
                            checked: root.btOn
                            onToggled: root.toggleBtRadio()
                        }
                    }

                    Rectangle {
                        visible: !root.btOn
                        width: parent.width
                        height: 68
                        radius: root.rad(13)
                        color: root.cardBg
                        border.width: 1
                        border.color: root.hairline

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 40
                                radius: root.rad(12)
                                color: root.elevatedBg

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰂲"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 20
                                    color: root.fgMuted
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: "Bluetooth is turned off"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: root.fgText
                                }

                                Text {
                                    text: "Enable the switch above to connect headphones, mice, or keyboards."
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: root.fgMuted
                                }
                            }
                        }
                    }

                    Item {
                        visible: root.btOn && root.btDevicesList.length > 0
                        width: parent.width
                        height: Math.min(248, Math.max(54, root.btDevicesList.length * 58))

                        ListView {
                            id: btListView
                            anchors.fill: parent
                            spacing: 6
                            clip: true
                            interactive: true
                            flickDeceleration: 1400
                            maximumFlickVelocity: 3200
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.btDevicesList

                            ScrollBar.vertical: ScrollBar {
                                policy: btListView.contentHeight > btListView.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                                contentItem: Rectangle {
                                    implicitWidth: 4
                                    radius: 2
                                    color: NexaUI.NexaColors.alpha(root.fgText, 0.28)
                                }
                                background: Item {}
                            }

                            delegate: Rectangle {
                                id: btCard
                                required property var modelData
                                width: btListView.width - (btListView.contentHeight > btListView.height ? 10 : 0)
                                height: 52
                                radius: root.rad(10)
                                color: btCard.modelData.connected
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.13)
                                    : root.cardBg
                                border.width: 1
                                border.color: btCard.modelData.connected
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.40)
                                    : root.hairline

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 34
                                        radius: root.rad(9)
                                        color: btCard.modelData.connected ? NexaUI.NexaColors.primary : root.elevatedBg

                                        Text {
                                            anchors.centerIn: parent
                                            text: "󰂯"
                                            font.family: NexaUI.NexaTypography.familyIcon
                                            font.pixelSize: 16
                                            color: btCard.modelData.connected ? NexaUI.NexaColors.onPrimary : root.fgMuted
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        Text {
                                            Layout.fillWidth: true
                                            text: btCard.modelData.name || btCard.modelData.address || "Bluetooth Device"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: root.fgText
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: btCard.modelData.connected ? "Connected" : (btCard.modelData.paired ? "Paired" : "Available")
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            color: btCard.modelData.connected ? NexaUI.NexaColors.primary : root.fgMuted
                                        }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 84
                                        Layout.preferredHeight: 28
                                        radius: root.rad(7)
                                        color: btCard.modelData.connected
                                            ? (btActMa.containsMouse ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.error, 0.16) : root.elevatedBg)
                                            : NexaUI.NexaColors.primary

                                        Text {
                                            anchors.centerIn: parent
                                            text: btCard.modelData.connected ? "Disconnect" : "Connect"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: btCard.modelData.connected
                                                ? (btActMa.containsMouse ? NexaUI.NexaColors.error : root.fgText)
                                                : NexaUI.NexaColors.onPrimary
                                        }

                                        MouseArea {
                                            id: btActMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (btCard.modelData.connected) {
                                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "disconnect", btCard.modelData.address])
                                                } else if (!btCard.modelData.paired && !btCard.modelData.bonded) {
                                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "pair", btCard.modelData.address])
                                                } else {
                                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "connect", btCard.modelData.address])
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                const minY = btListView.originY
                                const maxY = Math.max(minY, btListView.originY + btListView.contentHeight - btListView.height)
                                let dy = 0
                                if (event.pixelDelta.y !== 0) {
                                    dy = event.pixelDelta.y * 1.6
                                } else if (event.angleDelta.y !== 0) {
                                    dy = (event.angleDelta.y / 120.0) * 64.0
                                }
                                if (dy !== 0) {
                                    btListView.contentY = Math.max(minY, Math.min(maxY, btListView.contentY - dy))
                                    event.accepted = true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
