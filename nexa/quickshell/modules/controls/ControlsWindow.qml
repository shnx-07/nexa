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

    property bool active: false
    property bool windowAlive: false
    property string currentPage: "controls" // "controls", "wifi", "bluetooth"

    function rad(n) {
        if (!NexaUI || !NexaUI.NexaTokens || NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    function open() {
        root.currentPage = "controls"
        root.active = true
        root.windowAlive = true
        root.visible = true
        refreshData()
    }

    function close() {
        root.active = false
        root.visible = false
        root.windowAlive = false
        root.currentPage = "controls"
    }

    function toggle() {
        if (root.visible) root.close()
        else root.open()
    }

    visible: false

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-controls"
    WlrLayershell.keyboardFocus: root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // ────────────────────────────────────────────────────────────
    // SYSTEM MONITOR (Ryoku.Blobs backend)
    // ────────────────────────────────────────────────────────────
    SystemMonitor {
        id: monitor
        active: root.visible
        samplePeriodMs: 1500
        historyLimit: 48
        includeVirtualNetwork: false
    }

    // ────────────────────────────────────────────────────────────
    // AUDIO STATE & VOLUME CONTROLS
    // ────────────────────────────────────────────────────────────
    readonly property var pwSink: Pipewire.defaultAudioSink
    readonly property var pwSource: Pipewire.defaultAudioSource

    property real volumeValue: Math.max(0, Math.min(100, Services.SystemState.volume !== undefined ? Services.SystemState.volume : 80)) / 100.0
    property bool isMuted: Services.SystemState.muted || false
    property bool isMicMuted: Services.SystemState.inputMuted || false

    Connections {
        target: Services.SystemState
        function onVolumeChanged() {
            root.volumeValue = Math.max(0, Math.min(100, Services.SystemState.volume)) / 100.0
        }
        function onMutedChanged() {
            root.isMuted = Services.SystemState.muted
        }
        function onInputMutedChanged() {
            root.isMicMuted = Services.SystemState.inputMuted
        }
        function onBrightnessChanged() {
            root.brightnessLevel = Services.SystemState.brightness
        }
    }

    function setVolume(v) {
        let clamped = Math.max(0.0, Math.min(1.0, v))
        root.volumeValue = clamped
        let intVal = Math.round(clamped * 100)
        Services.SystemState.volume = intVal
        if (pwSink && pwSink.audio) pwSink.audio.volume = clamped
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("audio.set", { volume: intVal }, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "set", intVal.toString()])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "set", intVal.toString()])
        }
    }

    function toggleMute() {
        root.isMuted = !root.isMuted
        Services.SystemState.muted = root.isMuted
        if (pwSink && pwSink.audio) pwSink.audio.muted = root.isMuted
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("audio.toggleMute", null, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "toggle-mute"])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "toggle-mute"])
        }
    }

    function toggleMicMute() {
        root.isMicMuted = !root.isMicMuted
        Services.SystemState.inputMuted = root.isMicMuted
        if (pwSource && pwSource.audio) pwSource.audio.muted = root.isMicMuted
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("audio.inputToggleMute", null, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "input-toggle-mute"])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "audio", "input-toggle-mute"])
        }
    }

    // ────────────────────────────────────────────────────────────
    // BRIGHTNESS STATE & CONTROLS
    // ────────────────────────────────────────────────────────────
    property int brightnessLevel: (Services.SystemState && Services.SystemState.brightness !== undefined) ? Services.SystemState.brightness : 95
    function setBrightness(pct) {
        let clamped = Math.max(1, Math.min(100, Math.round(pct)))
        root.brightnessLevel = clamped
        Services.SystemState.brightness = clamped
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call("brightness.set", { brightness: clamped }, null, () => {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "brightness", "set", clamped.toString()])
        })) {
            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "brightness", "set", clamped.toString()])
        }
    }

    // ────────────────────────────────────────────────────────────
    // WI-FI & TELEMETRY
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
                } catch(e) {}
            }
        }
    }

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

    function toggleWifiRadio() {
        if (Networking) {
            Networking.wifiEnabled = !Networking.wifiEnabled
        }
        Quickshell.execDetached(["nmcli", "radio", "wifi", wifiRadioOn ? "off" : "on"])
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

    // ────────────────────────────────────────────────────────────
    // BLUETOOTH
    // ────────────────────────────────────────────────────────────
    readonly property var btAdapter: Bluetooth ? Bluetooth.defaultAdapter : null
    readonly property bool btOn: btAdapter !== null && btAdapter.enabled
    readonly property string btStatusText: {
        if (!btOn) return "Blocked"
        if (Bluetooth && Bluetooth.devices) {
            for (let d of Bluetooth.devices.values) {
                if (d && d.connected) return d.name || d.address
            }
        }
        return "No devices connected"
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
        if (root.btAdapter) root.btAdapter.enabled = !root.btAdapter.enabled
        Quickshell.execDetached(["bluetoothctl", "power", btOn ? "off" : "on"])
    }

    // ────────────────────────────────────────────────────────────
    // TOOL TOGGLES (Caffeine, Nightlight, DND, GameMode)
    // ────────────────────────────────────────────────────────────
    property bool caffeineActive: false
    property bool gameModeActive: false
    property bool nightlightActive: Services.SystemState.nightlightEnabled || false
    property bool dndActive: Services.SystemState.dnd || false

    function toggleNightLight() {
        nightlightActive = !nightlightActive
        Services.SystemState.nightlightEnabled = nightlightActive
        if (nightlightActive) {
            Quickshell.execDetached(["hyprsunset", "-t", "4500"])
        } else {
            Quickshell.execDetached(["pkill", "-x", "hyprsunset"])
        }
    }

    function toggleCaffeine() {
        caffeineActive = !caffeineActive
        if (caffeineActive) {
            Quickshell.execDetached(["systemd-inhibit", "--what=idle:sleep", "--who=NEXA", "--why=Caffeine", "sleep", "infinity"])
        } else {
            Quickshell.execDetached(["pkill", "-f", "systemd-inhibit --what=idle:sleep"])
        }
    }

    function toggleDnd() {
        dndActive = !dndActive
        Services.SystemState.dnd = dndActive
    }

    function toggleGameMode() {
        gameModeActive = !gameModeActive
        let homeDir = Quickshell.env("HOME") || ""
        let configHome = Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
        let scriptPath = configHome + "/nexa/scripts/nexa-game-mode"
        Quickshell.execDetached(["bash", scriptPath, gameModeActive ? "start" : "stop"])
    }

    function refreshData() {
        wifiQueryProc.running = false
        wifiQueryProc.running = true
        gameModeQueryProc.running = false
        gameModeQueryProc.running = true
    }

    onVisibleChanged: {
        if (visible) refreshData()
    }

    // ────────────────────────────────────────────────────────────
    // FORMATTERS
    // ────────────────────────────────────────────────────────────
    function formatRate(bytes) {
        const value = Math.max(0, bytes)
        if (value >= 1024 * 1024 * 1024) return (value / (1024 * 1024 * 1024)).toFixed(1) + " GB/s"
        if (value >= 1024 * 1024) return (value / (1024 * 1024)).toFixed(1) + " MB/s"
        return (value / 1024).toFixed(1) + " KB/s"
    }

    function formatDiskRate(r, w) {
        const mr = Math.max(0, r)
        const mw = Math.max(0, w)
        const divisor = (Math.max(mr, mw) >= 1024 * 1024) ? (1024 * 1024) : 1024
        const unit = divisor > 1024 ? "MB/s" : "KB/s"
        return "R " + (mr / divisor).toFixed(1) + " · W " + (mw / divisor).toFixed(1) + " " + unit
    }

    function formatUptime(secs) {
        const m = Math.floor(secs / 60)
        const h = Math.floor(m / 60)
        if (h === 0) return "Up " + m + "m"
        return "Up " + h + "h " + (m % 60) + "m"
    }

    // ────────────────────────────────────────────────────────────
    // CLICK-AWAY DISMISS AREA
    // ────────────────────────────────────────────────────────────
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    // ────────────────────────────────────────────────────────────
    // MAIN CONTROL CENTER CARD
    // ────────────────────────────────────────────────────────────
    Rectangle {
        id: card
        focus: true
        Keys.onEscapePressed: {
            if (root.currentPage !== "controls") root.currentPage = "controls"
            else root.close()
        }
        width: 660
        implicitHeight: cardCol.implicitHeight + 32

        // Anchored top-left under the top bar
        x: 16
        y: 40

        radius: root.rad(16)
        color: NexaUI.NexaColors.surfaceContainerLow
        border.width: 1
        border.color: NexaUI.NexaColors.borderSubtle

        // Prevent click-through closing
        MouseArea {
            anchors.fill: parent
            propagateComposedEvents: false
        }

        Column {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 14

            // ════════════════════════════════════════════════════════
            // TOP HEADER: Page Title + Back Button + Tune + Close
            // ════════════════════════════════════════════════════════
            Item {
                width: parent.width
                height: 24

                RowLayout {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    // Back arrow when in subpage (Wi-Fi or Bluetooth)
                    Rectangle {
                        visible: root.currentPage !== "controls"
                        width: 24
                        height: 24
                        radius: root.rad(4)
                        color: backMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "←"
                            color: NexaUI.NexaColors.text
                            font.pixelSize: 14
                        }

                        MouseArea {
                            id: backMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentPage = "controls"
                        }
                    }

                    Text {
                        text: root.currentPage === "wifi" ? "Wi-Fi"
                            : root.currentPage === "bluetooth" ? "Bluetooth"
                            : "Controls"
                        color: NexaUI.NexaColors.text
                        font.family: NexaUI.NexaTypography.familyDisplay
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    // Tune / Settings button
                    Rectangle {
                        width: 24
                        height: 24
                        radius: root.rad(4)
                        color: tuneMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "󰒓"
                            color: NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 14
                        }

                        MouseArea {
                            id: tuneMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.close()
                                Quickshell.execDetached([
                                    "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                                    "ipc", "call", "settings", "open"
                                ])
                            }
                        }
                    }

                    // Close button
                    Rectangle {
                        width: 24
                        height: 24
                        radius: root.rad(4)
                        color: closeMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }
                }
            }

            // ════════════════════════════════════════════════════════
            // VIEW A: MAIN CONTROLS OVERVIEW
            // ════════════════════════════════════════════════════════
            Column {
                width: parent.width
                spacing: 14
                visible: root.currentPage === "controls"

                // ── 1. IDENTITY & EDITORIAL SERIF CLOCK ROW ──────────
                Item {
                    width: parent.width
                    height: 52

                    RowLayout {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        // Avatar Circle
                        Rectangle {
                            width: 38
                            height: 38
                            radius: root.rad(19)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: "file://" + Quickshell.env("HOME") + "/.face"
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: parent.children[0].status !== Image.Ready
                                text: monitor.userName ? monitor.userName.slice(0, 1).toUpperCase() : "S"
                                color: NexaUI.NexaColors.primary
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                        }

                        Column {
                            spacing: 2
                            Text {
                                text: (monitor.userName || "shnx") + "@" + (monitor.hostName || "shnx-arch")
                                color: NexaUI.NexaColors.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: root.formatUptime(monitor.uptimeSeconds) + " · Load " + (monitor.loadAverage ? monitor.loadAverage.toFixed(2) : "1.43")
                                color: NexaUI.NexaColors.mutedText
                                font.pixelSize: 11
                                font.family: NexaUI.NexaTypography.familyMono
                            }
                        }
                    }

                    // Right: Big elegant Serif Clock & Date (matching Fraunces in Ryoku)
                    Column {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0

                        Text {
                            anchors.right: parent.right
                            text: Qt.formatTime(new Date(), "hh:mm")
                            color: NexaUI.NexaColors.text
                            font.pixelSize: 34
                            font.weight: Font.Light
                            font.family: "Fraunces"
                        }
                        Text {
                            anchors.right: parent.right
                            text: Qt.formatDate(new Date(), "ddd, MMM d")
                            color: NexaUI.NexaColors.mutedText
                            font.pixelSize: 11
                            font.family: NexaUI.NexaTypography.familyMono
                        }
                    }
                }

                // ── 2. HARDWARE TELEMETRY GRID ───────────────────────
                Rectangle {
                    width: parent.width
                    height: 146
                    radius: root.rad(10)
                    color: NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.06)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 14

                        // Col 1: CPU
                        Column {
                            Layout.preferredWidth: 125
                            Layout.fillHeight: true
                            spacing: 4

                            Text {
                                text: "CPU"
                                color: NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 9
                                font.letterSpacing: 1.0
                            }

                            RowLayout {
                                spacing: 6
                                Text {
                                    text: Math.round(monitor.cpuPercent) + "%"
                                    color: NexaUI.NexaColors.text
                                    font.pixelSize: 24
                                    font.weight: Font.Light
                                    font.family: NexaUI.NexaTypography.familyDisplay
                                }

                                Rectangle {
                                    implicitWidth: tempRow.implicitWidth + 10
                                    implicitHeight: 18
                                    radius: root.rad(9)
                                    color: Qt.rgba(1, 1, 1, 0.06)
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.08)

                                    RowLayout {
                                        id: tempRow
                                        anchors.centerIn: parent
                                        spacing: 3
                                        Rectangle {
                                            width: 4
                                            height: 4
                                            radius: 2
                                            color: monitor.cpuTemp > 75 ? "#ff5252" : (monitor.cpuTemp > 60 ? "#ffab40" : "#69f0ae")
                                        }
                                        Text {
                                            text: Math.round(monitor.cpuTemp || 38) + " °C"
                                            color: NexaUI.NexaColors.text
                                            font.pixelSize: 9
                                            font.family: NexaUI.NexaTypography.familyMono
                                        }
                                    }
                                }
                            }

                            Text {
                                text: (monitor.cpuFrequencyGhz ? monitor.cpuFrequencyGhz.toFixed(2) : "1.67") + " GHz"
                                color: NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                            }

                            Item { Layout.fillHeight: true }

                            // Per-core mini EQ bars
                            Row {
                                spacing: 3
                                Repeater {
                                    model: (monitor.coreLoads && monitor.coreLoads.length > 0) ? Math.min(16, monitor.coreLoads.length) : 8
                                    delegate: Item {
                                        id: coreItem
                                        required property int index
                                        width: 5
                                        height: 16
                                        clip: true

                                        readonly property real corePct: {
                                            if (!monitor.coreLoads || index >= monitor.coreLoads.length) return 0.2;
                                            let val = monitor.coreLoads[index];
                                            if (!isFinite(val)) return 0.2;
                                            return Math.max(0.05, Math.min(1.0, val > 1.0 ? val / 100.0 : val));
                                        }

                                        // Track background
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 2
                                            color: Qt.rgba(1, 1, 1, 0.12)
                                        }

                                        // Active fill
                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: parent.width
                                            height: Math.max(2, Math.min(parent.height, Math.round(parent.height * coreItem.corePct)))
                                            radius: 2
                                            color: coreItem.corePct > 0.85 ? "#ff5252" : (coreItem.corePct > 0.6 ? "#ffab40" : NexaUI.NexaColors.text)
                                        }
                                    }
                                }
                            }
                        }

                        // Col 2: Activity Graph (SystemGraph from Ryoku.Blobs)
                        Column {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            RowLayout {
                                width: parent.width
                                Text {
                                    Layout.fillWidth: true
                                    text: "ACTIVITY"
                                    color: NexaUI.NexaColors.mutedText
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 9
                                    font.letterSpacing: 1.0
                                }
                                Row {
                                    spacing: 6
                                    Row {
                                        spacing: 2
                                        Text { text: "●"; color: "#ffab40"; font.pixelSize: 8 }
                                        Text { text: "CPU"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                    }
                                    Row {
                                        spacing: 2
                                        Text { text: "●"; color: "#80deea"; font.pixelSize: 8 }
                                        Text { text: "MEM"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                    }
                                    Row {
                                        spacing: 2
                                        Text { text: "●"; color: "#ff80ab"; font.pixelSize: 8 }
                                        Text { text: "GPU"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: parent.height - 20
                                radius: root.rad(4)
                                color: Qt.rgba(0, 0, 0, 0.25)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.05)
                                clip: true

                                SystemGraph {
                                    anchors.fill: parent
                                    source: monitor
                                    active: root.visible
                                    channels: ["cpu", "memory", "gpu"]
                                    colors: ["#ffab40", "#80deea", "#ff80ab"]
                                    fill: true
                                    showGrid: false
                                    lineWidth: 1.5
                                }
                            }
                        }

                        // Col 3: Memory, GPU, Network, Disk, Battery
                        Column {
                            Layout.preferredWidth: 175
                            Layout.fillHeight: true
                            spacing: 5

                            // Memory
                            Column {
                                width: parent.width
                                spacing: 2
                                RowLayout {
                                    width: parent.width
                                    Text { text: "MEMORY"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: {
                                            let u = isFinite(monitor.memoryUsedGiB) ? monitor.memoryUsedGiB.toFixed(1) : (monitor.memoryUsedBytes ? (monitor.memoryUsedBytes / 1073741824).toFixed(1) : "4.8")
                                            let t = isFinite(monitor.memoryTotalGiB) ? monitor.memoryTotalGiB.toFixed(1) : (monitor.memoryTotalBytes ? (monitor.memoryTotalBytes / 1073741824).toFixed(1) : "9.6")
                                            let s = (isFinite(monitor.swapUsedGiB) && monitor.swapUsedGiB > 0.1) ? (" · swap " + monitor.swapUsedGiB.toFixed(1) + " GiB") : ""
                                            return u + " / " + t + " GiB" + s
                                        }
                                        color: NexaUI.NexaColors.mutedText
                                        font.pixelSize: 8
                                        font.family: NexaUI.NexaTypography.familyMono
                                    }
                                }
                                Rectangle {
                                    width: parent.width; height: 3; radius: 1.5; color: Qt.rgba(1, 1, 1, 0.12)
                                    Rectangle {
                                        height: parent.height; radius: parent.radius
                                        width: parent.width * Math.min(1.0, Math.max(0.0, (monitor.memoryTotalGiB > 0 ? monitor.memoryUsedGiB / monitor.memoryTotalGiB : (monitor.memoryPercent / 100.0))))
                                        color: "#80deea"
                                    }
                                }
                            }

                            // GPU
                            Column {
                                width: parent.width
                                spacing: 2
                                RowLayout {
                                    width: parent.width
                                    Text { text: "GPU"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: Math.round(monitor.gpuPercent || 16) + "% · " + Math.round(monitor.gpuTemp || 36) + " °C"
                                        color: NexaUI.NexaColors.mutedText
                                        font.pixelSize: 8
                                        font.family: NexaUI.NexaTypography.familyMono
                                    }
                                }
                                Rectangle {
                                    width: parent.width; height: 3; radius: 1.5; color: Qt.rgba(1, 1, 1, 0.12)
                                    Rectangle {
                                        height: parent.height; radius: parent.radius
                                        width: parent.width * Math.min(1.0, Math.max(0.0, (monitor.gpuPercent || 16) / 100.0))
                                        color: "#ff80ab"
                                    }
                                }
                            }

                            // Network
                            RowLayout {
                                width: parent.width
                                Text { text: "NETWORK"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: "↓ " + root.formatRate(monitor.networkRxBytesPerSec) + " ↑ " + root.formatRate(monitor.networkTxBytesPerSec)
                                    color: NexaUI.NexaColors.mutedText
                                    font.pixelSize: 8
                                    font.family: NexaUI.NexaTypography.familyMono
                                }
                            }

                            // Disk
                            RowLayout {
                                width: parent.width
                                Text { text: "DISK"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: root.formatDiskRate(monitor.diskReadBytesPerSec, monitor.diskWriteBytesPerSec)
                                    color: NexaUI.NexaColors.mutedText
                                    font.pixelSize: 8
                                    font.family: NexaUI.NexaTypography.familyMono
                                }
                            }

                            // Battery
                            Column {
                                width: parent.width
                                spacing: 2
                                RowLayout {
                                    width: parent.width
                                    Text { text: "BATTERY"; color: NexaUI.NexaColors.mutedText; font.pixelSize: 8; font.family: NexaUI.NexaTypography.familyMono }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: (monitor.batteryPercent || 85) + "% · " + (monitor.batteryCharging ? "Charging" : "On battery")
                                        color: NexaUI.NexaColors.mutedText
                                        font.pixelSize: 8
                                        font.family: NexaUI.NexaTypography.familyMono
                                    }
                                }
                                Rectangle {
                                    width: parent.width; height: 3; radius: 1.5; color: Qt.rgba(1, 1, 1, 0.12)
                                    Rectangle {
                                        height: parent.height; radius: parent.radius
                                        width: parent.width * Math.min(1.0, Math.max(0.0, (monitor.batteryPercent || 85) / 100.0))
                                        color: NexaUI.NexaColors.primary
                                    }
                                }
                            }
                        }
                    }
                }

                // ── 3. QUICK TOGGLES (Wi-Fi & Bluetooth) ─────────────
                RowLayout {
                    width: parent.width
                    spacing: 12

                    // Wi-Fi Tile
                    Rectangle {
                        id: wifiTile
                        Layout.fillWidth: true
                        height: 58
                        radius: root.rad(10)

                        // Light cream/bone background when connected, dark container when not
                        readonly property bool isConnected: root.wifiSsid !== "" && root.wifiRadioOn
                        color: isConnected ? "#f3e8e2" : NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: isConnected ? "#f3e8e2" : Qt.rgba(1, 1, 1, 0.06)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            Text {
                                text: root.wifiRadioOn ? "󰤨" : "󰤭"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 20
                                color: wifiTile.isConnected ? "#191210" : NexaUI.NexaColors.mutedText
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: "Wi-Fi"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: wifiTile.isConnected ? "#191210" : NexaUI.NexaColors.text
                                }
                                Text {
                                    text: wifiTile.isConnected
                                        ? (root.wifiSsid + " · " + root.wifiFreq + " · " + root.wifiStrength + "%")
                                        : (root.wifiRadioOn ? "Not connected" : "Radio off")
                                    font.pixelSize: 10
                                    color: wifiTile.isConnected ? "#554d4a" : NexaUI.NexaColors.mutedText
                                    elide: Text.ElideRight
                                }
                            }

                            // Signal icon when connected
                            Text {
                                visible: wifiTile.isConnected
                                text: "󰤨"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                                color: "#191210"
                            }

                            // Custom Sleek Pill Switch (matching Ryoku ConnectionTile)
                            Rectangle {
                                id: wifiSwitch
                                z: 10
                                width: 38
                                height: 20
                                radius: 10
                                color: wifiTile.isConnected
                                    ? (root.wifiRadioOn ? "#191210" : Qt.rgba(0, 0, 0, 0.2))
                                    : (root.wifiRadioOn ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.16))

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: root.wifiRadioOn ? (parent.width - width - 3) : 3
                                    color: wifiTile.isConnected
                                        ? "#f3e8e2"
                                        : (root.wifiRadioOn ? NexaUI.NexaColors.onPrimary : Qt.rgba(1, 1, 1, 0.5))

                                    Behavior on x {
                                        NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleWifiRadio()
                                }
                            }
                        }

                        // Drill down into Wi-Fi Subpage
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentPage = "wifi"
                        }
                    }

                    // Bluetooth Tile
                    Rectangle {
                        id: btTile
                        Layout.fillWidth: true
                        height: 58
                        radius: root.rad(10)
                        color: NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            Text {
                                text: root.btOn ? "󰂯" : "󰂲"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 20
                                color: root.btOn ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: "Bluetooth"
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }
                                Text {
                                    text: root.btStatusText
                                    font.pixelSize: 10
                                    color: NexaUI.NexaColors.mutedText
                                    elide: Text.ElideRight
                                }
                            }

                            // Custom Sleek Pill Switch (matching Ryoku ConnectionTile)
                            Rectangle {
                                id: btSwitch
                                z: 10
                                width: 38
                                height: 20
                                radius: 10
                                color: root.btOn ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.16)

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: root.btOn ? (parent.width - width - 3) : 3
                                    color: root.btOn ? NexaUI.NexaColors.onPrimary : Qt.rgba(1, 1, 1, 0.5)

                                    Behavior on x {
                                        NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleBtRadio()
                                }
                            }
                        }

                        // Drill down into Bluetooth Subpage
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentPage = "bluetooth"
                        }
                    }
                }

                // ── 4. POWER PROFILE CARD ────────────────────────────
                Rectangle {
                    width: parent.width
                    height: 54
                    radius: root.rad(10)
                    color: NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.06)

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var cur = Services.SystemState.powerProfile || "balanced"
                            var next = cur === "power-saver" ? "balanced" : (cur === "balanced" ? "performance" : "power-saver")
                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", next])
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14

                        Rectangle {
                            width: 32
                            height: 32
                            radius: root.rad(8)
                            color: Services.SystemState.powerSaverActive ? Qt.rgba(0.2, 0.8, 0.4, 0.15) : NexaUI.NexaColors.surfaceContainerHighest

                            Text {
                                anchors.centerIn: parent
                                text: Services.SystemState.powerProfile === "performance" ? "󰓅" : (Services.SystemState.powerProfile === "power-saver" ? "󰌪" : "󰾅")
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 16
                                color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Power Profile"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: Services.SystemState.powerSaverActive
                                    ? "Power-Saver Active (GPU Shaders Throttled)"
                                    : (Services.SystemState.powerProfile === "performance" ? "Maximum Performance Mode" : "Balanced Profile (Standard)")
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        Rectangle {
                            height: 24
                            width: profileLabel.implicitWidth + 16
                            radius: root.rad(6)
                            color: Services.SystemState.powerSaverActive ? Qt.rgba(0.2, 0.8, 0.4, 0.15) : NexaUI.NexaColors.surfaceContainerHighest
                            border.width: 1
                            border.color: Services.SystemState.powerSaverActive ? "#4ade80" : Qt.rgba(1, 1, 1, 0.08)

                            Text {
                                id: profileLabel
                                anchors.centerIn: parent
                                text: (Services.SystemState.powerProfile || "BALANCED").toUpperCase()
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.letterSpacing: 1.0
                                font.weight: Font.Bold
                                color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.primary
                            }
                        }
                    }
                }

                // ── 5. SLIDERS: VOLUME & BRIGHTNESS ──────────────────
                Column {
                    width: parent.width
                    spacing: 8

                    // Volume Slider Row
                    Rectangle {
                        width: parent.width
                        height: 44
                        radius: root.rad(10)
                        color: NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 14
                            spacing: 10

                            // Mute button
                            Rectangle {
                                width: 28
                                height: 28
                                radius: root.rad(6)
                                color: root.isMuted ? NexaUI.NexaColors.primary : (volMuteMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent")

                                Text {
                                    anchors.centerIn: parent
                                    text: root.isMuted ? "󰝟" : (root.volumeValue > 0.5 ? "󰕾" : (root.volumeValue > 0 ? "󰖀" : "󰕿"))
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 16
                                    color: root.isMuted ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                                }

                                MouseArea {
                                    id: volMuteMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleMute()
                                }
                            }

                            Text {
                                text: "Volume"
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: NexaUI.NexaColors.text
                                Layout.preferredWidth: 64
                            }

                            // Interactive Slider Track
                            Item {
                                id: volSliderContainer
                                Layout.fillWidth: true
                                height: 24

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 4
                                    radius: 2
                                    color: Qt.rgba(1, 1, 1, 0.12)

                                    Rectangle {
                                        height: parent.height
                                        radius: parent.radius
                                        width: parent.width * root.volumeValue
                                        color: NexaUI.NexaColors.text
                                    }
                                }

                                // Interactive Thumb
                                Rectangle {
                                    x: Math.max(0, Math.min(parent.width - width, (parent.width * root.volumeValue) - width / 2))
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: "#ffffff"
                                }

                                MouseArea {
                                    id: volMouseArea
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    hoverEnabled: true

                                    function updatePos(mx) {
                                        let v = Math.max(0.0, Math.min(1.0, mx / width))
                                        root.setVolume(v)
                                    }

                                    onPressed: mouse => updatePos(mouse.x)
                                    onPositionChanged: mouse => { if (pressed) updatePos(mouse.x) }
                                }

                                WheelHandler {
                                    onWheel: event => {
                                        let delta = event.angleDelta.y > 0 ? 0.02 : -0.02
                                        root.setVolume(root.volumeValue + delta)
                                        event.accepted = true
                                    }
                                }
                            }

                            Text {
                                text: Math.round(root.volumeValue * 100) + "%"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.text
                                Layout.preferredWidth: 32
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: "⌄"
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    // Brightness Slider Row
                    Rectangle {
                        width: parent.width
                        height: 44
                        radius: root.rad(10)
                        color: NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 14
                            spacing: 10

                            Rectangle {
                                width: 28
                                height: 28
                                radius: root.rad(6)
                                color: "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰃠"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 16
                                    color: NexaUI.NexaColors.text
                                }
                            }

                            Text {
                                text: "Brightness"
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: NexaUI.NexaColors.text
                                Layout.preferredWidth: 64
                            }

                            Item {
                                id: brightSliderContainer
                                Layout.fillWidth: true
                                height: 24

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 4
                                    radius: 2
                                    color: Qt.rgba(1, 1, 1, 0.12)

                                    Rectangle {
                                        height: parent.height
                                        radius: parent.radius
                                        width: parent.width * (root.brightnessLevel / 100.0)
                                        color: NexaUI.NexaColors.text
                                    }
                                }

                                Rectangle {
                                    x: Math.max(0, Math.min(parent.width - width, (parent.width * (root.brightnessLevel / 100.0)) - width / 2))
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: "#ffffff"
                                }

                                MouseArea {
                                    id: brightMouseArea
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    hoverEnabled: true

                                    function updatePos(mx) {
                                        let p = Math.max(1, Math.min(100, Math.round((mx / width) * 100)))
                                        root.setBrightness(p)
                                    }

                                    onPressed: mouse => updatePos(mouse.x)
                                    onPositionChanged: mouse => { if (pressed) updatePos(mouse.x) }
                                }

                                WheelHandler {
                                    onWheel: event => {
                                        let delta = event.angleDelta.y > 0 ? 2 : -2
                                        root.setBrightness(root.brightnessLevel + delta)
                                        event.accepted = true
                                    }
                                }
                            }

                            Text {
                                text: root.brightnessLevel + "%"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.text
                                Layout.preferredWidth: 32
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: "⌄"
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }
                }

                // ── 6. BOTTOM ACTION DOCK ────────────────────────────
                RowLayout {
                    width: parent.width
                    spacing: 8

                    // Group 1: Session Actions (Left - 5 buttons)
                    Row {
                        spacing: 6

                        // Lock
                        Rectangle {
                            width: 44; height: 38; radius: root.rad(8)
                            color: lkMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰌾"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.text }
                            MouseArea { id: lkMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.close(); Quickshell.execDetached(["loginctl", "lock-session"]) } }
                        }

                        // Sleep (Moon icon)
                        Rectangle {
                            width: 44; height: 38; radius: root.rad(8)
                            color: slMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰤄"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.text }
                            MouseArea { id: slMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.close(); Quickshell.execDetached(["systemctl", "suspend"]) } }
                        }

                        // Logout
                        Rectangle {
                            width: 44; height: 38; radius: root.rad(8)
                            color: lgMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰗽"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.text }
                            MouseArea { id: lgMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.close(); Quickshell.execDetached(["hyprctl", "dispatch", "exit"]) } }
                        }

                        // Reboot
                        Rectangle {
                            width: 44; height: 38; radius: root.rad(8)
                            color: rbMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰜉"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.text }
                            MouseArea { id: rbMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.close(); Quickshell.execDetached(["systemctl", "reboot"]) } }
                        }

                        // Power off
                        Rectangle {
                            width: 44; height: 38; radius: root.rad(8)
                            color: poMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰐥"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.text }
                            MouseArea { id: poMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.close(); Quickshell.execDetached(["systemctl", "poweroff"]) } }
                        }
                    }

                    // Divider
                    Rectangle {
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 24
                        Layout.alignment: Qt.AlignVCenter
                        color: Qt.rgba(1, 1, 1, 0.12)
                    }

                    // Group 2: Quick Tools (Right - 6 buttons)
                    Row {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignRight
                        spacing: 6

                        // Night Light
                        Rectangle {
                            width: 40; height: 38; radius: root.rad(8)
                            color: root.nightlightActive ? NexaUI.NexaColors.primary : (nlMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰖔"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: root.nightlightActive ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                            MouseArea { id: nlMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleNightLight() }
                        }

                        // Caffeine
                        Rectangle {
                            width: 40; height: 38; radius: root.rad(8)
                            color: root.caffeineActive ? NexaUI.NexaColors.primary : (cfMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰅶"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: root.caffeineActive ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                            MouseArea { id: cfMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleCaffeine() }
                        }

                        // DND
                        Rectangle {
                            width: 40; height: 38; radius: root.rad(8)
                            color: root.dndActive ? NexaUI.NexaColors.primary : (dndMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰂛"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: root.dndActive ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                            MouseArea { id: dndMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleDnd() }
                        }

                        // Mic Mute (Active accent/coral highlight when muted)
                        Rectangle {
                            width: 40; height: 38; radius: root.rad(8)
                            color: root.isMicMuted ? "#b25345" : (micMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: 1; border.color: root.isMicMuted ? "#b25345" : Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: root.isMicMuted ? "󰍭" : "󰍬"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: root.isMicMuted ? "#ffffff" : NexaUI.NexaColors.text }
                            MouseArea { id: micMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleMicMute() }
                        }

                        // Game Mode
                        Rectangle {
                            width: 40; height: 38; radius: root.rad(8)
                            color: root.gameModeActive ? NexaUI.NexaColors.primary : (gmMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰊴"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: root.gameModeActive ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                            MouseArea { id: gmMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleGameMode() }
                        }

                        // Settings
                        Rectangle {
                            width: 40; height: 38; radius: root.rad(8)
                            color: stMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.06)
                            Text { anchors.centerIn: parent; text: "󰒓"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.text }
                            MouseArea {
                                id: stMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.close()
                                    Quickshell.execDetached([
                                        "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                                        "ipc", "call", "settings", "open"
                                    ])
                                }
                            }
                        }
                    }
                }
            }

            // ════════════════════════════════════════════════════════
            // VIEW B: WI-FI NETWORKS SUBPAGE (IMAGE 8)
            // ════════════════════════════════════════════════════════
            Column {
                width: parent.width
                spacing: 14
                visible: root.currentPage === "wifi"

                // Sub-header Row: [← Overview] | Title (Fraunces) | [↻ Refresh] [Toggle]
                Item {
                    width: parent.width
                    height: 36

                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: ovText.implicitWidth + 24
                        height: 32
                        radius: root.rad(6)
                        color: ovMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            Text { text: "←"; color: NexaUI.NexaColors.text; font.pixelSize: 12 }
                            Text { id: ovText; text: "Overview"; color: NexaUI.NexaColors.text; font.pixelSize: 12; font.weight: Font.Medium }
                        }

                        MouseArea {
                            id: ovMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentPage = "controls"
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 110
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Wi-Fi networks"
                        color: NexaUI.NexaColors.text
                        font.family: "Fraunces"
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                    }

                    RowLayout {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        // Refresh button
                        Rectangle {
                            width: refText.implicitWidth + 24
                            height: 32
                            radius: root.rad(6)
                            color: refMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.06)

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                Text { text: "↻"; color: NexaUI.NexaColors.text; font.pixelSize: 14 }
                                Text {
                                    id: refText
                                    text: root.wifiScanning ? "Scanning…" : "Refresh"
                                    color: NexaUI.NexaColors.text
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }

                            MouseArea {
                                id: refMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.rescanWifi()
                            }
                        }

                        // Pill switch
                        Rectangle {
                            width: 38
                            height: 20
                            radius: 10
                            color: root.wifiRadioOn ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.16)

                            Rectangle {
                                width: 14
                                height: 14
                                radius: 7
                                anchors.verticalCenter: parent.verticalCenter
                                x: root.wifiRadioOn ? (parent.width - width - 3) : 3
                                color: root.wifiRadioOn ? NexaUI.NexaColors.onPrimary : Qt.rgba(1, 1, 1, 0.5)

                                Behavior on x {
                                    NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleWifiRadio()
                            }
                        }
                    }
                }

                // Scanning strip indicator
                Rectangle {
                    visible: root.wifiScanning
                    width: parent.width
                    height: 2
                    radius: 1
                    color: NexaUI.NexaColors.primary
                    opacity: 0.6
                }

                // Connected network big card (Light cream / bone matching Image 8)
                Rectangle {
                    width: parent.width
                    height: 72
                    radius: root.rad(12)
                    color: root.wifiSsid !== "" ? "#f3e8e2" : NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: root.wifiSsid !== "" ? "#f3e8e2" : Qt.rgba(1, 1, 1, 0.06)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        // Dark circular badge with Wi-Fi icon
                        Rectangle {
                            width: 44
                            height: 44
                            radius: 22
                            color: root.wifiSsid !== "" ? "#191210" : Qt.rgba(1, 1, 1, 0.1)

                            Text {
                                anchors.centerIn: parent
                                text: "󰤨"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 22
                                color: root.wifiSsid !== "" ? "#f3e8e2" : NexaUI.NexaColors.mutedText
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: root.wifiSsid !== "" ? root.wifiSsid : (root.wifiRadioOn ? "Not connected" : "Wi-Fi is off")
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                color: root.wifiSsid !== "" ? "#191210" : NexaUI.NexaColors.text
                                elide: Text.ElideRight
                            }
                            Text {
                                text: root.wifiSsid !== ""
                                    ? ("Connected · " + root.wifiStrength + "% signal")
                                    : (root.wifiRadioOn ? "Choose a network below" : "Turn on the radio to search for nearby networks")
                                font.pixelSize: 11
                                color: root.wifiSsid !== "" ? "#554d4a" : NexaUI.NexaColors.mutedText
                            }
                        }

                        // Disconnect Button
                        Rectangle {
                            visible: root.wifiSsid !== ""
                            width: discText.implicitWidth + 24
                            height: 32
                            radius: root.rad(8)
                            color: discMouse.containsMouse ? "#191210" : "transparent"
                            border.width: 1
                            border.color: "#191210"

                            Text {
                                id: discText
                                anchors.centerIn: parent
                                text: "Disconnect"
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: discMouse.containsMouse ? "#f3e8e2" : "#191210"
                            }

                            MouseArea {
                                id: discMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.connectedAp && root.connectedAp.disconnect) root.connectedAp.disconnect()
                                    Quickshell.execDetached(["nmcli", "device", "disconnect", "wlan0"])
                                    root.wifiSsid = ""
                                }
                            }
                        }
                    }
                }

                // Available networks title
                Text {
                    text: "Available networks"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: NexaUI.NexaColors.mutedText
                }

                // Available networks list
                Column {
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: root.wifiNetworksList

                        delegate: Rectangle {
                            id: netCard
                            required property var modelData
                            width: parent.width
                            height: 48
                            radius: root.rad(8)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.06)
                            visible: netCard.modelData && netCard.modelData.name !== root.wifiSsid

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 12

                                Text {
                                    text: "󰤨"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 16
                                    color: NexaUI.NexaColors.text
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: netCard.modelData.name || ""
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: NexaUI.NexaColors.text
                                    }
                                    Text {
                                        text: (netCard.modelData.known ? "Saved · " : "") + Math.round((netCard.modelData.signalStrength || 0.7) * 100) + "% signal"
                                        font.pixelSize: 10
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                }

                                Rectangle {
                                    width: 70
                                    height: 28
                                    radius: root.rad(6)
                                    color: connMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : Qt.rgba(1, 1, 1, 0.08)
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.12)

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Connect"
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: NexaUI.NexaColors.text
                                    }

                                    MouseArea {
                                        id: connMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (netCard.modelData.connect) netCard.modelData.connect()
                                            else Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", netCard.modelData.name])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ════════════════════════════════════════════════════════
            // VIEW C: BLUETOOTH DEVICES SUBPAGE (IMAGE 9)
            // ════════════════════════════════════════════════════════
            Column {
                width: parent.width
                spacing: 14
                visible: root.currentPage === "bluetooth"

                // Sub-header Row: [← Overview] | Title (Fraunces) | [Toggle]
                Item {
                    width: parent.width
                    height: 36

                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: btOvText.implicitWidth + 24
                        height: 32
                        radius: root.rad(6)
                        color: btOvMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            Text { text: "←"; color: NexaUI.NexaColors.text; font.pixelSize: 12 }
                            Text { id: btOvText; text: "Overview"; color: NexaUI.NexaColors.text; font.pixelSize: 12; font.weight: Font.Medium }
                        }

                        MouseArea {
                            id: btOvMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentPage = "controls"
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 110
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Bluetooth devices"
                        color: NexaUI.NexaColors.text
                        font.family: "Fraunces"
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: root.btOn ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.16)

                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            anchors.verticalCenter: parent.verticalCenter
                            x: root.btOn ? (parent.width - width - 3) : 3
                            color: root.btOn ? NexaUI.NexaColors.onPrimary : Qt.rgba(1, 1, 1, 0.5)

                            Behavior on x {
                                NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleBtRadio()
                        }
                    }
                }

                // Blocked / Off Status Card (Image 9)
                Rectangle {
                    visible: !root.btOn
                    width: parent.width
                    height: 76
                    radius: root.rad(12)
                    color: NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.06)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 14

                        Rectangle {
                            width: 44
                            height: 44
                            radius: 22
                            color: Qt.rgba(1, 1, 1, 0.08)

                            Text {
                                anchors.centerIn: parent
                                text: "󰂲"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 22
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Text {
                                text: "Bluetooth is blocked"
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: "Turn on the radio to discover nearby devices."
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }
                }

                // If Bluetooth is ON: Scan button & device list
                Column {
                    visible: root.btOn
                    width: parent.width
                    spacing: 10

                    // Scan button
                    Rectangle {
                        width: parent.width
                        height: 38
                        radius: root.rad(6)
                        color: scanBtBtnMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        Text {
                            anchors.centerIn: parent
                            text: (root.btAdapter && root.btAdapter.discovering) ? "Scanning for nearby devices…" : "Scan for devices"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: NexaUI.NexaColors.text
                        }

                        MouseArea {
                            id: scanBtBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.btAdapter) root.btAdapter.discovering = !root.btAdapter.discovering
                                Quickshell.execDetached(["bluetoothctl", "scan", "on"])
                            }
                        }
                    }

                    // Device list
                    Repeater {
                        model: root.btDevicesList

                        delegate: Rectangle {
                            id: btCard
                            required property var modelData
                            width: parent.width
                            height: 52
                            radius: root.rad(8)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: btCard.modelData.connected ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.06)
                            visible: btCard.modelData && (btCard.modelData.name || btCard.modelData.address)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 12

                                Text {
                                    text: "󰂯"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 18
                                    color: btCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: btCard.modelData.name || btCard.modelData.address
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: NexaUI.NexaColors.text
                                    }
                                    Text {
                                        text: btCard.modelData.connected ? "Connected" : (btCard.modelData.paired ? "Paired" : "Available")
                                        font.pixelSize: 11
                                        color: btCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                    }
                                }

                                Rectangle {
                                    width: 80
                                    height: 28
                                    radius: root.rad(6)
                                    color: btCard.modelData.connected ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.primary

                                    Text {
                                        anchors.centerIn: parent
                                        text: btCard.modelData.connected ? "Disconnect" : "Connect"
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: btCard.modelData.connected ? NexaUI.NexaColors.text : NexaUI.NexaColors.onPrimary
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (btCard.modelData.connected) {
                                                if (btCard.modelData.disconnect) btCard.modelData.disconnect()
                                                else Quickshell.execDetached(["bluetoothctl", "disconnect", btCard.modelData.address])
                                            } else {
                                                if (btCard.modelData.connect) btCard.modelData.connect()
                                                else Quickshell.execDetached(["bluetoothctl", "connect", btCard.modelData.address])
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
