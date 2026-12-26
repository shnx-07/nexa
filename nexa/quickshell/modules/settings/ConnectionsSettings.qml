import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import "../network"
import "../lockthemes/components"
import "../../services" as Services
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    anchors.fill: parent

    signal requestClose()

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"
    readonly property string nexaKillScript: Quickshell.env("HOME") + "/.config/nexa/scripts/nexa-kill"

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    // ────────────────────────────────────────────────────────────
    // SUB-TABS
    // ────────────────────────────────────────────────────────────
    property string activeSubTab: "wifi"

    readonly property var subTabs: [
        { "id": "wifi", "label": "WI-FI" },
        { "id": "ethernet", "label": "ETHERNET" },
        { "id": "bluetooth", "label": "BLUETOOTH" },
        { "id": "hotspot", "label": "HOTSPOT" },
        { "id": "dns", "label": "DNS" }
    ]

    onActiveSubTabChanged: {
        if (activeSubTab === "dns") {
            dnsGetProc.running = false
            dnsGetProc.running = true
        } else if (activeSubTab === "wifi") {
            wifiInfoProc.running = false
            wifiInfoProc.running = true
            wifiScanProc.rescanFirst = false
            wifiScanProc.running = false
            wifiScanProc.running = true
        } else if (activeSubTab === "bluetooth") {
            btInfoProc.running = false
            btInfoProc.running = true
            refreshBtAudioProc.running = false
            refreshBtAudioProc.running = true
        }
    }

    // ────────────────────────────────────────────────────────────
    // STATE: BLUETOOTH HIGH-RES AUDIO CODECS
    // ────────────────────────────────────────────────────────────
    property var btAudioStatus: null

    Process {
        id: refreshBtAudioProc
        command: [NexaUI.NexaTokens.nexadBin, "bt-audio", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text && this.text.trim().length > 0) {
                    try {
                        root.btAudioStatus = JSON.parse(this.text.trim())
                    } catch (e) {}
                }
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // STATE: KILL SWITCH
    // ────────────────────────────────────────────────────────────
    property bool killSwitchIsolated: false
    property bool killSwitchBusy: false

    Process {
        id: killStatusProc
        command: [root.nexaKillScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = this.text.trim()
                root.killSwitchIsolated = (s === "on")
                root.killSwitchBusy = false
            }
        }
        onExited: function(code) { root.killSwitchBusy = false }
    }

    Process {
        id: killActionProc
        onExited: function(code) {
            root.killSwitchBusy = false
            killStatusProc.running = true
        }
    }

    function toggleKillSwitch() {
        if (root.killSwitchBusy) return
        root.killSwitchBusy = true
        const nextTarget = root.killSwitchIsolated ? "off" : "on"
        killActionProc.command = [root.nexaKillScript, nextTarget]
        killActionProc.running = true
    }

    // ────────────────────────────────────────────────────────────
    // STATE: DNS
    // ────────────────────────────────────────────────────────────
    property string dnsProvider: "DHCP"
    property string dnsCurrent: "The network's own servers (DHCP)"
    property string customDnsInput: ""
    property bool dnsBusy: false
    property string dnsError: ""
    property bool customDnsOpen: false

    Process {
        id: dnsGetProc
        command: [root.nexadBin, "network", "dns", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                root.dnsBusy = false
                if (!raw) return
                try {
                    const parsed = JSON.parse(raw)
                    if (parsed.provider) {
                        root.dnsProvider = parsed.provider
                    }
                    if (parsed.in_use && parsed.in_use.trim().length > 0) {
                        root.dnsCurrent = parsed.in_use.trim()
                    } else if (parsed.current && parsed.current.trim().length > 0) {
                        root.dnsCurrent = parsed.current.trim()
                    } else {
                        root.dnsCurrent = "The network's own servers (DHCP)"
                    }
                    if (parsed.current && root.dnsProvider.toLowerCase() === "custom" && root.customDnsInput === "") {
                        root.customDnsInput = parsed.current.trim()
                    }
                } catch(e) {}
            }
        }
        onExited: function(code) { root.dnsBusy = false }
    }

    Process {
        id: dnsSetProc
        stderr: StdioCollector {
            onStreamFinished: {
                const err = this.text.trim()
                if (err) root.dnsError = err
            }
        }
        onExited: function(code) {
            root.dnsBusy = false
            dnsGetProc.running = false
            dnsGetProc.running = true
        }
    }

    function applyDns(provider, customIp) {
        root.dnsBusy = true
        root.dnsError = ""
        root.dnsProvider = provider
        let args = [root.nexadBin, "network", "dns", "set", provider.toLowerCase()]
        if (provider.toLowerCase() === "custom" && customIp) {
            args.push(customIp)
        }
        dnsSetProc.command = args
        dnsSetProc.running = false
        dnsSetProc.running = true
    }

    // ────────────────────────────────────────────────────────────
    // STATE: WI-FI & TELEMETRY
    // ────────────────────────────────────────────────────────────
    readonly property var wifiDevice: {
        for (let d of Networking.devices.values) {
            if (d.type === DeviceType.Wifi) return d
        }
        return null
    }
    readonly property bool wifiEnabled: Networking.wifiEnabled && Networking.wifiHardwareEnabled

    readonly property var knownWifiMap: {
        const out = {}
        if (root.wifiDevice && root.wifiDevice.networks) {
            for (let n of root.wifiDevice.networks.values) {
                if (n && n.name && (n.known || n.connected)) {
                    out[n.name] = true
                }
            }
        }
        return out
    }

    property string wifiSsid: ""
    property string wifiIp: ""
    property string wifiFreq: ""
    property string wifiRate: ""
    property int wifiSignal: 0
    property string wifiBusySsid: ""

    Process {
        id: wifiActionProc
        onExited: function() {
            root.wifiBusySsid = ""
            wifiInfoProc.running = false
            wifiInfoProc.running = true
            wifiScanProc.rescanFirst = false
            wifiScanProc.running = false
            wifiScanProc.running = true
        }
    }

    Process {
        id: wifiInfoProc
        command: [NexaUI.NexaTokens.nexadBin, "network", "wifi", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim())
                    root.wifiSsid = d.ssid || (root.wifiDevice && root.wifiDevice.connectedAccessPoint ? root.wifiDevice.connectedAccessPoint.ssid : "")
                    root.wifiIp = d.ipv4 || d.ip || "—"
                    root.wifiRate = d.band || d.rate || "—"
                    root.wifiFreq = d.frequency_mhz ? (d.frequency_mhz + " MHz") : (d.freq || "—")
                    root.wifiSignal = parseInt(d.signal) || 0
                } catch(e) {}
            }
        }
    }

    Process {
        id: wifiConnectStdinProc
        stdinEnabled: true
        property string pendingSecret: ""
        onStarted: {
            write(pendingSecret + "\n");
            pendingSecret = "";
            stdinEnabled = false;
        }
    }

    // ────────────────────────────────────────────────────────────
    // STATE: BLUETOOTH (Dual BlueZ + nexad rfkill-aware backend)
    // ────────────────────────────────────────────────────────────
    readonly property var btAdapter: Bluetooth.defaultAdapter
    property bool btBackendEnabled: false
    property bool btPowerBusy: false
    property bool btManualScanning: false
    property var btBackendDevices: []

    readonly property bool btEnabled: root.btPowerBusy
        ? root.btBackendEnabled
        : (root.btBackendEnabled || (btAdapter !== null && btAdapter.enabled))

    readonly property bool btScanning: btEnabled && ((btAdapter !== null && btAdapter.discovering) || btManualScanning)
    property string btBusyAddr: ""
    property string btBusyLabel: ""

    Process {
        id: btInfoProc
        command: [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (this.text || "").trim()
                if (!raw) return
                try {
                    const parsed = JSON.parse(raw)
                    if (parsed.enabled !== undefined) root.btBackendEnabled = !!parsed.enabled
                    if (Array.isArray(parsed.devices)) root.btBackendDevices = parsed.devices
                } catch (_) {}
            }
        }
    }

    Process {
        id: btPowerProc
        onExited: function() {
            root.btPowerBusy = false
            btInfoProc.running = false
            btInfoProc.running = true
            refreshBtAudioProc.running = false
            refreshBtAudioProc.running = true
        }
    }

    Process {
        id: btScanCmdProc
        onExited: function() {
            btInfoProc.running = false
            btInfoProc.running = true
        }
    }

    Timer {
        id: btScanPollTimer
        interval: 2800
        repeat: true
        running: root.visible && root.activeSubTab === "bluetooth" && root.btScanning
        onTriggered: {
            if (!btInfoProc.running) btInfoProc.running = true
        }
    }

    Timer {
        id: btScanStopTimer
        interval: 16000
        repeat: false
        onTriggered: root.btManualScanning = false
    }

    function setBluetoothPower(nextOn) {
        if (btPowerProc.running) return
        root.btPowerBusy = true
        root.btBackendEnabled = nextOn
        if (!nextOn) root.btManualScanning = false
        if (root.btAdapter) root.btAdapter.enabled = nextOn
        btPowerProc.command = [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", nextOn ? "on" : "off"]
        btPowerProc.running = true
    }

    function toggleBluetoothScan() {
        if (!root.btEnabled) return
        const nextScan = !root.btScanning
        root.btManualScanning = nextScan
        if (nextScan) btScanStopTimer.restart()
        else btScanStopTimer.stop()
        if (root.btAdapter) root.btAdapter.discovering = nextScan
        if (!btScanCmdProc.running) {
            btScanCmdProc.command = [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "scan", nextScan ? "on" : "off"]
            btScanCmdProc.running = true
        }
    }

    Process {
        id: btActionProc
        onExited: function(code) {
            root.btBusyAddr = ""
            root.btBusyLabel = ""
            btInfoProc.running = false
            btInfoProc.running = true
            refreshBtAudioProc.running = false
            refreshBtAudioProc.running = true
        }
    }

    function btDeviceBatteryPercent(dev) {
        if (!dev || !dev.connected) return -1
        if (dev.battery_percentage !== undefined && dev.battery_percentage !== null && dev.battery_percentage >= 0) {
            return Math.round(Number(dev.battery_percentage))
        }
        if (dev.batteryAvailable && dev.battery !== undefined && dev.battery !== null && dev.battery >= 0) {
            return dev.battery <= 1.0 ? Math.round(dev.battery * 100) : Math.round(dev.battery)
        }
        if (dev.batteryPercentage !== undefined && dev.batteryPercentage !== null && dev.batteryPercentage >= 0) {
            return Math.round(dev.batteryPercentage)
        }
        return -1
    }

    function btBatteryGlyph(pct) {
        if (pct >= 90) return "󰁹"
        if (pct >= 70) return "󰂀"
        if (pct >= 50) return "󰁾"
        if (pct >= 30) return "󰁼"
        if (pct >= 15) return "󰁺"
        return "󰂎"
    }

    readonly property var btDevicesList: {
        if (!btEnabled) return []
        const byAddr = {}
        const out = []

        if (Bluetooth.devices) {
            for (let d of Bluetooth.devices.values) {
                if (d && d.address) {
                    byAddr[d.address.toUpperCase()] = d
                    out.push(d)
                }
            }
        }
        for (let i = 0; i < root.btBackendDevices.length; ++i) {
            const bd = root.btBackendDevices[i]
            if (bd && bd.address && !byAddr[bd.address.toUpperCase()]) {
                out.push(bd)
            }
        }

        out.sort(function(a, b) {
            const rank = function(x) {
                if (x.connected) return 0
                if (x.paired || x.bonded) return 1
                const nm = x.name || x.deviceName || ""
                if (nm.length > 0 && nm !== x.address && nm.replace(/[:-]/g, "") !== x.address.replace(/[:-]/g, "")) return 2
                return 3
            }
            return rank(a) - rank(b)
        })
        return out
    }

    // ────────────────────────────────────────────────────────────
    // LIFECYCLE
    // ────────────────────────────────────────────────────────────
    Component.onCompleted: {
        killStatusProc.running = true
        dnsGetProc.running = true
        wifiInfoProc.running = true
        btInfoProc.running = true
        refreshBtAudioProc.running = true
    }

    onVisibleChanged: {
        if (visible) {
            killStatusProc.running = true
            dnsGetProc.running = true
            wifiInfoProc.running = true
            btInfoProc.running = true
            refreshBtAudioProc.running = true
        }
    }

    // ────────────────────────────────────────────────────────────
    // MAIN LAYOUT
    // ────────────────────────────────────────────────────────────
    Column {
        anchors.fill: parent
        spacing: 16

        // ── SECTION 1: HEADER & TITLE ───────────────────────────
        Column {
            width: parent.width
            spacing: 3

            StyledText {
                text: "— カ DEVICES"
                font.pixelSize: 11
                font.family: NexaUI.NexaTypography.familyMono
                font.letterSpacing: 1.5
                font.weight: Font.DemiBold
                color: NexaUI.NexaColors.mutedText
            }

            StyledText {
                text: "Connections"
                font.pixelSize: 22
                font.weight: Font.Bold
                color: NexaUI.NexaColors.text
            }

            StyledText {
                text: "Wi-Fi, Ethernet, Bluetooth, hotspot, VPN and DNS resolver configuration, applied live."
                font.pixelSize: 12
                color: NexaUI.NexaColors.mutedText
            }
        }

        // ── SECTION 2: INTERNET KILL SWITCH CARD ────────────────
        Rectangle {
            width: parent.width
            implicitHeight: killSwitchRow.implicitHeight + 24
            radius: root.rad(8)
            color: root.killSwitchIsolated ? Qt.rgba(0.9, 0.2, 0.2, 0.12) : NexaUI.NexaColors.surfaceContainerHigh
            border.width: 1
            border.color: root.killSwitchIsolated ? Qt.rgba(0.9, 0.2, 0.2, 0.4) : NexaUI.NexaColors.borderSubtle

            RowLayout {
                id: killSwitchRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        text: "INTERNET KILL SWITCH"
                        font.pixelSize: 11
                        font.family: NexaUI.NexaTypography.familyMono
                        font.letterSpacing: 1.2
                        font.weight: Font.Bold
                        color: root.killSwitchIsolated ? Qt.rgba(0.95, 0.3, 0.3, 1.0) : NexaUI.NexaColors.text
                    }

                    StyledText {
                        text: "Blocks Wi-Fi, Ethernet, VPN, LAN and IPv4/IPv6 immediately across all network devices."
                        font.pixelSize: 12
                        color: NexaUI.NexaColors.mutedText
                    }
                }

                // ISOLATE / RESTORE BUTTON
                ClickableRect {
                    id: isolateBtn
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 108
                    implicitHeight: 36
                    radius: root.rad(6)
                    color: root.killSwitchIsolated 
                        ? (isolateBtn.hovered ? Qt.rgba(0.9, 0.25, 0.25, 1.0) : Qt.rgba(0.8, 0.2, 0.2, 1.0))
                        : (isolateBtn.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer)
                    border.width: 1
                    border.color: root.killSwitchIsolated ? Qt.rgba(0.9, 0.2, 0.2, 0.6) : NexaUI.NexaColors.borderStrong
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleKillSwitch()

                    StyledText {
                        anchors.centerIn: parent
                        text: root.killSwitchBusy ? "WORKING…" : (root.killSwitchIsolated ? "RESTORE" : "ISOLATE")
                        font.pixelSize: 11
                        font.family: NexaUI.NexaTypography.familyMono
                        font.letterSpacing: 1.2
                        font.weight: Font.Bold
                        color: root.killSwitchIsolated ? "#ffffff" : NexaUI.NexaColors.text
                    }
                }
            }
        }

        // ── SECTION 3: SUB-TAB PILL STRIP ───────────────────────
        Row {
            spacing: 8

            Repeater {
                model: root.subTabs

                delegate: ClickableRect {
                    id: tabPill
                    required property var modelData
                    required property int index

                    readonly property bool active: root.activeSubTab === tabPill.modelData.id

                    implicitWidth: pillText.implicitWidth + 24
                    implicitHeight: 32
                    radius: root.rad(6)
                    color: tabPill.active 
                        ? NexaUI.NexaColors.text 
                        : (tabPill.hovered ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
                    border.width: 1
                    border.color: tabPill.active ? "transparent" : NexaUI.NexaColors.borderSubtle
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activeSubTab = tabPill.modelData.id

                    StyledText {
                        id: pillText
                        anchors.centerIn: parent
                        text: (tabPill.active ? "// " : "") + tabPill.modelData.label
                        font.pixelSize: 11
                        font.family: NexaUI.NexaTypography.familyMono
                        font.letterSpacing: 1.0
                        font.weight: Font.Bold
                        color: tabPill.active ? NexaUI.NexaColors.surfaceContainerLow : NexaUI.NexaColors.mutedText
                    }
                }
            }
        }

        // ── SECTION 4: SUB-TAB CONTENT CONTAINER ────────────────
        Rectangle {
            width: parent.width
            height: parent.height - y
            radius: root.rad(8)
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle
            clip: true

            Flickable {
                id: tabFlickable
                anchors.fill: parent
                contentWidth: width
                contentHeight: tabContentCol.implicitHeight + 40
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                NexaUI.NexaSmoothScroll {}

                Column {
                    id: tabContentCol
                    x: 20
                    y: 20
                    width: parent.width - 40
                    spacing: 20

                    // ════════════════════════════════════════════
                    // SUBTAB: WI-FI & CLOUDFLARE SPEED TEST
                    // ════════════════════════════════════════════
                    Column {
                        width: parent.width
                        spacing: 16
                        visible: root.activeSubTab === "wifi"

                        // Radio Master Header
                        RowLayout {
                            width: parent.width
                            spacing: 16

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    text: "Wi-Fi Interface & Radio"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: Networking.wifiEnabled
                                        ? (root.wifiSsid !== "" ? "Connected to " + root.wifiSsid + " · " + root.wifiFreq + " · " + root.wifiRate : "Wireless radio is active · Scanning")
                                        : "Wireless radio is powered off"
                                    font.pixelSize: 11
                                    color: Networking.wifiEnabled ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }

                            NexaUI.NexaToggle {
                                checked: root.wifiEnabled
                                onToggled: function(val) {
                                    Networking.wifiEnabled = val
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "wifi", val ? "on" : "off"])
                                }
                            }
                        }

                        // ── CLOUDFLARE SPEED TEST CARD ───────
                        Rectangle {
                            width: parent.width
                            implicitHeight: speedTestCol.implicitHeight + 28
                            radius: root.rad(8)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle

                            CloudflareSpeedTest {
                                id: speedTester
                            }

                            Column {
                                id: speedTestCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 14
                                spacing: 14

                                // Header row
                                RowLayout {
                                    width: parent.width

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        StyledText {
                                            text: "CLOUDFLARE SPEED TEST"
                                            font.pixelSize: 11
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.letterSpacing: 1.2
                                            font.weight: Font.Bold
                                            color: NexaUI.NexaColors.text
                                        }

                                        StyledText {
                                            text: speedTester.running 
                                                ? "Measuring throughput across Cloudflare Edge (" + speedTester.phase.toUpperCase() + ")…"
                                                : (speedTester.phase === "error" || speedTester.phase === "timeout" || speedTester.phase === "offline"
                                                    ? (speedTester.errorText !== "" ? speedTester.errorText : "Speed test failed")
                                                    : (speedTester.edgeCode !== "" 
                                                        ? "Connected to Cloudflare Edge · " + speedTester.edgeCode + " " + speedTester.countryCode
                                                        : "Benchmark latency, download and upload throughput directly via Cloudflare Edge"))
                                            font.pixelSize: 11
                                            color: speedTester.running
                                                ? NexaUI.NexaColors.primary
                                                : ((speedTester.phase === "error" || speedTester.phase === "timeout" || speedTester.phase === "offline")
                                                    ? NexaUI.NexaColors.error
                                                    : NexaUI.NexaColors.mutedText)
                                        }
                                    }

                                    ClickableRect {
                                        id: speedRunBtn
                                        implicitWidth: 120
                                        implicitHeight: 32
                                        radius: root.rad(4)
                                        color: speedTester.running 
                                            ? Qt.rgba(0.9, 0.2, 0.2, 0.15)
                                            : (speedRunBtn.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.primary)
                                        border.width: 1
                                        border.color: speedTester.running ? Qt.rgba(0.9, 0.2, 0.2, 0.5) : NexaUI.NexaColors.primary
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (speedTester.running) speedTester.cancel()
                                            else speedTester.start()
                                        }

                                        StyledText {
                                            anchors.centerIn: parent
                                            text: speedTester.running ? "STOP TEST" : "START TEST"
                                            font.pixelSize: 10
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.letterSpacing: 1.0
                                            font.weight: Font.Bold
                                            color: speedTester.running ? Qt.rgba(0.95, 0.3, 0.3, 1.0) : NexaUI.NexaColors.onPrimary
                                        }
                                    }
                                }

                                // Metrics grid
                                RowLayout {
                                    width: parent.width
                                    spacing: 12

                                    // Latency
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 56
                                        radius: root.rad(6)
                                        color: NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: "LATENCY"
                                                font.pixelSize: 9
                                                font.family: NexaUI.NexaTypography.familyMono
                                                color: NexaUI.NexaColors.mutedText
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: speedTester.pingMs > 0 ? Math.round(speedTester.pingMs) + " ms" : "--"
                                                font.pixelSize: 14
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.weight: Font.Bold
                                                color: NexaUI.NexaColors.text
                                            }
                                        }
                                    }

                                    // Download
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 56
                                        radius: root.rad(6)
                                        color: NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: "DOWNLOAD"
                                                font.pixelSize: 9
                                                font.family: NexaUI.NexaTypography.familyMono
                                                color: NexaUI.NexaColors.mutedText
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: speedTester.downloadMbps > 0 ? speedTester.downloadMbps.toFixed(1) + " Mbps" : "--"
                                                font.pixelSize: 14
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.weight: Font.Bold
                                                color: speedTester.downloadMbps > 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                            }
                                        }
                                    }

                                    // Upload
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 56
                                        radius: root.rad(6)
                                        color: NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: "UPLOAD"
                                                font.pixelSize: 9
                                                font.family: NexaUI.NexaTypography.familyMono
                                                color: NexaUI.NexaColors.mutedText
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: speedTester.uploadMbps > 0 ? speedTester.uploadMbps.toFixed(1) + " Mbps" : "--"
                                                font.pixelSize: 14
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.weight: Font.Bold
                                                color: speedTester.uploadMbps > 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                            }
                                        }
                                    }

                                    // Edge Colo
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 56
                                        radius: root.rad(6)
                                        color: NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: "SERVER / COLO"
                                                font.pixelSize: 9
                                                font.family: NexaUI.NexaTypography.familyMono
                                                color: NexaUI.NexaColors.mutedText
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: speedTester.edgeCode !== "" ? speedTester.edgeCode + " " + (speedTester.countryCode || "") : "Cloudflare"
                                                font.pixelSize: 13
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.weight: Font.Bold
                                                color: NexaUI.NexaColors.text
                                            }
                                        }
                                    }
                                }

                                // Progress bar
                                Rectangle {
                                    width: parent.width
                                    height: 3
                                    radius: 1.5
                                    color: NexaUI.NexaColors.borderSubtle
                                    visible: speedTester.running

                                    Rectangle {
                                        height: parent.height
                                        radius: parent.radius
                                        color: NexaUI.NexaColors.primary
                                        width: speedTester.phase === "latency" ? parent.width * 0.25
                                             : speedTester.phase === "download" ? parent.width * 0.65
                                             : speedTester.phase === "upload" ? parent.width * 0.95 : 0

                                        Behavior on width {
                                            NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                                        }
                                    }
                                }
                            }
                        }

                        // ── AVAILABLE ACCESS POINTS ───────────
                        RowLayout {
                            width: parent.width

                            StyledText {
                                Layout.fillWidth: true
                                text: "Available Networks"
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.text
                            }

                            ClickableRect {
                                implicitWidth: 84
                                implicitHeight: 26
                                radius: root.rad(4)
                                color: hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.borderSubtle
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.wifiDevice) root.wifiDevice.scannerEnabled = true
                                    wifiScanProc.rescanFirst = true
                                    wifiScanProc.running = false
                                    wifiScanProc.running = true
                                    wifiInfoProc.running = false
                                    wifiInfoProc.running = true
                                }

                                StyledText {
                                    anchors.centerIn: parent
                                    text: wifiScanProc.running ? "SCANNING…" : "RESCAN"
                                    font.pixelSize: 9
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.letterSpacing: 1.0
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }
                            }

                            Process {
                                id: wifiScanProc
                                property bool rescanFirst: false
                                command: [
                                    NexaUI.NexaTokens.nexadBin,
                                    "network",
                                    "wifi",
                                    rescanFirst ? "refresh" : "scan"
                                ]
                                stdout: StdioCollector {
                                    onStreamFinished: {
                                        wifiScanProc.rescanFirst = false;
                                        const raw = (this.text || "").trim();
                                        if (!raw) return;
                                        try {
                                            const arr = JSON.parse(raw);
                                            if (!Array.isArray(arr)) return;
                                            const seen = {};
                                            const out = [];
                                            for (let i = 0; i < arr.length; i++) {
                                                const item = arr[i];
                                                if (!item || !item.ssid || seen[item.ssid]) continue;
                                                seen[item.ssid] = true;
                                                const sig = parseInt(item.signal, 10) || 0;
                                                const sec = String(item.security || "").trim();
                                                out.push({
                                                    ssid: item.ssid,
                                                    strength: sig,
                                                    signalStrength: sig / 100.0,
                                                    secured: sec !== "" && sec !== "--" && sec.toLowerCase() !== "open" && sec.toLowerCase() !== "none",
                                                    known: !!item.known,
                                                    connected: !!item.connected,
                                                    band: item.band || ""
                                                });
                                            }
                                            out.sort((a, b) => {
                                                if (a.known && !b.known) return -1;
                                                if (!a.known && b.known) return 1;
                                                return b.signalStrength - a.signalStrength;
                                            });
                                            wifiApRepeater.scannedList = out;
                                        } catch (_) {}
                                    }
                                }
                            }

                            Timer {
                                interval: 8000
                                repeat: true
                                triggeredOnStart: true
                                running: root.visible && root.activeSubTab === "wifi" && root.wifiEnabled
                                onTriggered: {
                                    if (!wifiScanProc.running) {
                                        wifiScanProc.rescanFirst = false;
                                        wifiScanProc.running = true;
                                    }
                                }
                            }
                        }

                        // Connected Access Point highlight card
                        Rectangle {
                            width: parent.width
                            height: 64
                            radius: root.rad(8)
                            color: Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.12)
                            border.width: 1
                            border.color: NexaUI.NexaColors.primary
                            visible: root.wifiSsid !== ""

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 14

                                Text {
                                    text: "󰤨"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 22
                                    color: NexaUI.NexaColors.primary
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    StyledText {
                                        text: root.wifiSsid
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: NexaUI.NexaColors.primary
                                    }
                                    StyledText {
                                        text: "Connected · IP: " + root.wifiIp + " · " + root.wifiFreq + " · " + root.wifiRate
                                        font.pixelSize: 11
                                        font.family: NexaUI.NexaTypography.familyMono
                                        color: NexaUI.NexaColors.text
                                    }
                                }

                                ClickableRect {
                                    implicitWidth: 84
                                    implicitHeight: 28
                                    radius: root.rad(4)
                                    color: NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.borderSubtle
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const iface = (root.wifiDevice && root.wifiDevice.name) ? root.wifiDevice.name : "wlan0"
                                        root.wifiSsid = ""
                                        wifiActionProc.command = ["nmcli", "device", "disconnect", iface]
                                        wifiActionProc.running = true
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: "Disconnect"
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: NexaUI.NexaColors.text
                                    }
                                }
                            }
                        }

                        // List of Wi-Fi Access Points from nmcli / Quickshell.Networking
                        Repeater {
                            id: wifiApRepeater
                            property var scannedList: []
                            model: scannedList.length > 0
                                ? scannedList
                                : ((root.wifiDevice && root.wifiDevice.accessPoints) ? root.wifiDevice.accessPoints.values : [])

                            delegate: Rectangle {
                                id: apCard
                                required property var modelData
                                property bool showPw: false
                                readonly property string apSsid: modelData ? (modelData.ssid || modelData.name || "") : ""
                                readonly property bool isKnown: !!(modelData && modelData.known) || !!root.knownWifiMap[apSsid]
                                readonly property bool isSecured: !!(modelData && (modelData.secured !== undefined ? modelData.secured : true))
                                readonly property int sigPct: modelData
                                    ? (modelData.strength !== undefined
                                        ? Number(modelData.strength)
                                        : Math.round((Number(modelData.signalStrength) || 0) * 100))
                                    : 0

                                width: parent.width
                                height: showPw ? 92 : 48
                                radius: root.rad(6)
                                color: apMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.borderSubtle
                                visible: apSsid !== "" && apSsid !== root.wifiSsid

                                Column {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    anchors.topMargin: 10
                                    spacing: 8

                                    Item {
                                        width: parent.width
                                        height: 28

                                        Text {
                                            id: apLockIcon
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: apCard.isSecured ? "󰌾" : "󰌿"
                                            font.family: NexaUI.NexaTypography.familyIcon
                                            font.pixelSize: 14
                                            color: NexaUI.NexaColors.mutedText
                                        }

                                        Row {
                                            anchors.left: apLockIcon.right
                                            anchors.leftMargin: 12
                                            anchors.right: apRightRow.left
                                            anchors.rightMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 8

                                            StyledText {
                                                text: apCard.apSsid
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: NexaUI.NexaColors.text
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                visible: apCard.isKnown
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: savedTag.implicitWidth + 10
                                                height: 18
                                                radius: root.rad(4)
                                                color: Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.14)
                                                border.width: 1
                                                border.color: Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.38)

                                                StyledText {
                                                    id: savedTag
                                                    anchors.centerIn: parent
                                                    text: "Saved"
                                                    font.pixelSize: 9
                                                    font.family: NexaUI.NexaTypography.familyMono
                                                    color: NexaUI.NexaColors.primary
                                                }
                                            }
                                        }

                                        Row {
                                            id: apRightRow
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 10

                                            // Upright bottom-aligned Signal Bars indicator (grows upward cleanly from baseline!)
                                            Row {
                                                height: 14
                                                spacing: 2
                                                anchors.verticalCenter: parent.verticalCenter
                                                Repeater {
                                                    model: 4
                                                    Rectangle {
                                                        required property int index
                                                        width: 3
                                                        height: 4 + index * 3
                                                        anchors.bottom: parent.bottom
                                                        radius: 1
                                                        color: (apCard.sigPct >= (index + 1) * 20)
                                                            ? NexaUI.NexaColors.text
                                                            : NexaUI.NexaColors.borderSubtle
                                                    }
                                                }
                                            }

                                            // Forget button ONLY shown for previously connected / saved networks!
                                            ClickableRect {
                                                visible: apCard.isKnown
                                                width: 64
                                                height: 26
                                                radius: root.rad(4)
                                                color: hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.18) : NexaUI.NexaColors.surfaceContainer
                                                border.width: 1
                                                border.color: hovered ? NexaUI.NexaColors.error : NexaUI.NexaColors.borderSubtle
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (wifiActionProc.running) return
                                                    root.wifiBusySsid = apCard.apSsid
                                                    wifiActionProc.command = [NexaUI.NexaTokens.nexadBin, "network", "wifi", "forget", apCard.apSsid]
                                                    wifiActionProc.running = true
                                                }

                                                StyledText {
                                                    anchors.centerIn: parent
                                                    text: root.wifiBusySsid === apCard.apSsid ? "…" : "Forget"
                                                    font.pixelSize: 10
                                                    color: parent.hovered ? NexaUI.NexaColors.error : NexaUI.NexaColors.mutedText
                                                }
                                            }

                                            ClickableRect {
                                                width: 72
                                                height: 26
                                                radius: root.rad(4)
                                                color: NexaUI.NexaColors.primary
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (apCard.isKnown || !apCard.isSecured) {
                                                        root.wifiBusySsid = apCard.apSsid;
                                                        wifiActionProc.command = [NexaUI.NexaTokens.nexadBin, "network", "wifi", "connect", apCard.apSsid];
                                                        wifiActionProc.running = true;
                                                    } else if (!apCard.showPw) {
                                                        apCard.showPw = true;
                                                        pwInput.forceActiveFocus();
                                                    } else {
                                                        apCard.showPw = false;
                                                    }
                                                }

                                                StyledText {
                                                    anchors.centerIn: parent
                                                    text: root.wifiBusySsid === apCard.apSsid ? "Joining…" : "Connect"
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                    color: NexaUI.NexaColors.onPrimary
                                                }
                                            }
                                        }
                                    }

                                    // Inline password prompt for secured networks
                                    Row {
                                        width: parent.width
                                        height: 30
                                        spacing: 8
                                        visible: apCard.showPw

                                        Rectangle {
                                            width: parent.width - 140
                                            height: 28
                                            radius: root.rad(4)
                                            color: NexaUI.NexaColors.surfaceContainer
                                            border.width: 1
                                            border.color: pwInput.activeFocus ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                                            TextInput {
                                                id: pwInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 8
                                                anchors.rightMargin: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                echoMode: TextInput.Password
                                                color: NexaUI.NexaColors.text
                                                font.pixelSize: 11
                                                font.family: NexaUI.NexaTypography.familyMono
                                                onAccepted: joinBtn.clicked()
                                            }

                                            StyledText {
                                                anchors.left: parent.left
                                                anchors.leftMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Enter Wi-Fi password..."
                                                font.pixelSize: 11
                                                color: NexaUI.NexaColors.mutedText
                                                visible: pwInput.text.length === 0
                                            }
                                        }

                                        ClickableRect {
                                            id: joinBtn
                                            width: 64
                                            height: 28
                                            radius: root.rad(4)
                                            color: NexaUI.NexaColors.primary
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const ssidTarget = apCard.apSsid;
                                                const secret = pwInput.text;
                                                const sent = Services.NexaDaemon.call(
                                                    "network.wifiConnect",
                                                    secret.length > 0 ? { ssid: ssidTarget, password: secret } : { ssid: ssidTarget },
                                                    function() {
                                                        wifiInfoProc.running = false;
                                                        wifiInfoProc.running = true;
                                                    },
                                                    null
                                                );
                                                if (!sent) {
                                                    if (secret.length > 0) {
                                                        wifiConnectStdinProc.pendingSecret = secret;
                                                        wifiConnectStdinProc.stdinEnabled = true;
                                                        wifiConnectStdinProc.command = [NexaUI.NexaTokens.nexadBin, "network", "wifi", "connect-stdin", ssidTarget];
                                                        wifiConnectStdinProc.running = true;
                                                    } else {
                                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "wifi", "connect", ssidTarget]);
                                                    }
                                                }
                                                apCard.showPw = false;
                                                pwInput.text = "";
                                                wifiInfoProc.running = false;
                                                wifiInfoProc.running = true;
                                            }
                                            StyledText { anchors.centerIn: parent; text: "Join"; font.pixelSize: 10; font.weight: Font.DemiBold; color: NexaUI.NexaColors.onPrimary }
                                        }

                                        ClickableRect {
                                            width: 60
                                            height: 28
                                            radius: root.rad(4)
                                            color: NexaUI.NexaColors.surfaceContainer
                                            border.width: 1
                                            border.color: NexaUI.NexaColors.borderSubtle
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: { apCard.showPw = false; pwInput.text = ""; }
                                            StyledText { anchors.centerIn: parent; text: "Cancel"; font.pixelSize: 10; color: NexaUI.NexaColors.mutedText }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: apMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    propagateComposedEvents: true
                                }
                            }
                        }
                    }

                    // ════════════════════════════════════════════
                    // SUBTAB: DNS (AUTHENTIC PORT FROM RYOKU)
                    // ════════════════════════════════════════════
                    Column {
                        width: parent.width
                        spacing: 16
                        visible: root.activeSubTab === "dns"

                        // DNS Master Header
                        RowLayout {
                            width: parent.width
                            spacing: 16

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    text: "DNS Resolver Configuration"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: "System-wide domain name resolution, encrypted upstream providers and fallback"
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.borderSubtle }

                        // Row 1: Provider selection
                        RowLayout {
                            width: parent.width
                            spacing: 16

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    text: "Provider"
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: "Where this machine looks up names. DHCP uses the servers the local router hands out."
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }

                            // Provider Pills: DHCP, Cloudflare, Google, Custom
                            Row {
                                spacing: 6
                                Layout.alignment: Qt.AlignVCenter

                                Repeater {
                                    model: [
                                        { label: "DHCP", val: "dhcp" },
                                        { label: "Cloudflare", val: "cloudflare" },
                                        { label: "Google", val: "google" },
                                        { label: "Custom", val: "custom" }
                                    ]

                                    delegate: ClickableRect {
                                        id: provPill
                                        required property var modelData
                                        readonly property bool isSelected: root.dnsProvider.toLowerCase() === provPill.modelData.val.toLowerCase()

                                        implicitWidth: provText.implicitWidth + 24
                                        implicitHeight: 30
                                        radius: root.rad(6)
                                        color: provPill.isSelected 
                                            ? Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.16)
                                            : (provPill.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                        border.width: 1
                                        border.color: provPill.isSelected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (provPill.modelData.val === "custom") {
                                                root.customDnsOpen = !root.customDnsOpen
                                                root.dnsProvider = "Custom"
                                            } else {
                                                root.customDnsOpen = false
                                                root.applyDns(provPill.modelData.val, "")
                                            }
                                        }

                                        StyledText {
                                            id: provText
                                            anchors.centerIn: parent
                                            text: provPill.modelData.label
                                            font.pixelSize: 11
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.weight: provPill.isSelected ? Font.Bold : Font.Normal
                                            color: provPill.isSelected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                        }
                                    }
                                }
                            }
                        }

                        // Custom DNS entry field (shown when Custom is selected or opened)
                        RowLayout {
                            width: parent.width
                            spacing: 12
                            visible: root.customDnsOpen || root.dnsProvider.toLowerCase() === "custom"

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    text: "Custom DNS Servers"
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: "IPv4 or IPv6 addresses separated by commas or spaces (e.g. 1.1.1.1, 8.8.8.8)"
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 240
                                height: 34
                                radius: root.rad(6)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: customDnsField.activeFocus ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                                TextInput {
                                    id: customDnsField
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: root.customDnsInput
                                    font.pixelSize: 11
                                    font.family: NexaUI.NexaTypography.familyMono
                                    color: NexaUI.NexaColors.text
                                    clip: true
                                    onTextEdited: root.customDnsInput = text
                                    onAccepted: root.applyDns("custom", root.customDnsInput.trim())
                                }
                            }

                            ClickableRect {
                                implicitWidth: 72
                                implicitHeight: 34
                                radius: root.rad(6)
                                color: NexaUI.NexaColors.primary
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.applyDns("custom", root.customDnsInput.trim())

                                StyledText {
                                    anchors.centerIn: parent
                                    text: "Apply"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.onPrimary
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.borderSubtle }

                        // Row 2: In use
                        Column {
                            width: parent.width
                            spacing: 6

                            StyledText {
                                text: "Active DNS Resolver(s) In Use"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: NexaUI.NexaColors.text
                            }

                            Rectangle {
                                width: parent.width
                                height: 42
                                radius: root.rad(6)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.borderSubtle

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14

                                    Text {
                                        text: "󰇄"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 16
                                        color: NexaUI.NexaColors.primary
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.dnsBusy ? "Applying DNS settings…" : root.dnsCurrent
                                        font.pixelSize: 12
                                        font.family: NexaUI.NexaTypography.familyMono
                                        color: root.dnsBusy ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                    }

                                    ClickableRect {
                                        implicitWidth: 64
                                        implicitHeight: 24
                                        radius: root.rad(4)
                                        color: NexaUI.NexaColors.surfaceContainerHighest
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            dnsGetProc.running = false
                                            dnsGetProc.running = true
                                        }

                                        StyledText {
                                            anchors.centerIn: parent
                                            text: "Refresh"
                                            font.pixelSize: 9
                                            font.family: NexaUI.NexaTypography.familyMono
                                            color: NexaUI.NexaColors.text
                                        }
                                    }
                                }
                            }
                        }

                        // Error message
                        StyledText {
                            visible: root.dnsError !== ""
                            text: root.dnsError
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.error
                        }
                    }

                    // ════════════════════════════════════════════
                    // SUBTAB: BLUETOOTH (AUTHENTIC PORT)
                    // ════════════════════════════════════════════
                    Column {
                        width: parent.width
                        spacing: 16
                        visible: root.activeSubTab === "bluetooth"

                        Item {
                            width: parent.width
                            height: 44

                            Column {
                                anchors.left: parent.left
                                anchors.right: btAdapterToggle.left
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                StyledText {
                                    text: "Bluetooth Adapter"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: root.btPowerBusy
                                        ? (root.btBackendEnabled ? "Enabling Bluetooth radio…" : "Disabling Bluetooth radio…")
                                        : (root.btEnabled ? "Bluetooth radio is active" : "Bluetooth radio is disabled")
                                    font.pixelSize: 11
                                    color: root.btEnabled ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }

                            NexaUI.NexaToggle {
                                id: btAdapterToggle
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                enabled: !root.btPowerBusy
                                checked: root.btEnabled
                                onToggled: function(val) {
                                    root.setBluetoothPower(val)
                                }
                            }
                        }

                        // Scan button
                        ClickableRect {
                            id: scanBtBtn
                            width: parent.width
                            height: 38
                            radius: root.rad(6)
                            opacity: root.btEnabled ? 1.0 : 0.45
                            enabled: root.btEnabled
                            color: root.btScanning
                                ? NexaUI.NexaColors.primaryContainer
                                : (scanBtBtn.hovered && root.btEnabled ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: 1
                            border.color: root.btScanning ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                            cursorShape: root.btEnabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                            onClicked: root.toggleBluetoothScan()

                            StyledText {
                                anchors.centerIn: parent
                                text: root.btScanning ? "Scanning for nearby devices… (Click to stop)" : "Scan for devices"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: root.btScanning ? NexaUI.NexaColors.onPrimaryContainer : NexaUI.NexaColors.text
                            }
                        }

                        // No devices empty state
                        Rectangle {
                            width: parent.width
                            height: 56
                            radius: root.rad(6)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            visible: root.btDevicesList.length === 0

                            StyledText {
                                anchors.centerIn: parent
                                text: root.btEnabled ? "No Bluetooth devices discovered nearby." : "Bluetooth radio is disabled."
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        // Devices list
                        Repeater {
                            model: root.btDevicesList

                            delegate: Rectangle {
                                id: btDevCard
                                required property var modelData
                                width: parent ? parent.width : 0
                                height: 52
                                radius: root.rad(6)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: btDevCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                                Item {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16

                                    Text {
                                        id: btDevIcon
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰂯"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 18
                                        color: btDevCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                    }

                                    Column {
                                        anchors.left: btDevIcon.right
                                        anchors.leftMargin: 12
                                        anchors.right: btDevActions.left
                                        anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2

                                        StyledText {
                                            width: parent.width
                                            text: btDevCard.modelData.name || btDevCard.modelData.address
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: NexaUI.NexaColors.text
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            width: parent.width
                                            readonly property int btPct: root.btDeviceBatteryPercent(btDevCard.modelData)
                                            text: (root.btBusyAddr === btDevCard.modelData.address)
                                                ? root.btBusyLabel
                                                : (btDevCard.modelData.connected
                                                    ? (btPct >= 0 ? ("Connected · " + btPct + "% battery") : "Connected")
                                                    : ((btDevCard.modelData.paired || btDevCard.modelData.bonded) ? "Paired" : "Available"))
                                            font.pixelSize: 11
                                            color: btDevCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                        }
                                    }

                                    Row {
                                        id: btDevActions
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8

                                        Rectangle {
                                            readonly property int btPct: root.btDeviceBatteryPercent(btDevCard.modelData)
                                            visible: btPct >= 0
                                            width: btBattRow.implicitWidth + 16
                                            height: 28
                                            radius: root.rad(4)
                                            color: NexaUI.NexaColors.surfaceContainer
                                            border.width: 1
                                            border.color: btPct <= 20 ? NexaUI.NexaColors.error : NexaUI.NexaColors.borderSubtle

                                            Row {
                                                id: btBattRow
                                                anchors.centerIn: parent
                                                spacing: 5

                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: root.btBatteryGlyph(Math.max(0, parent.parent.btPct))
                                                    font.family: NexaUI.NexaTypography.familyIcon
                                                    font.pixelSize: 12
                                                    color: parent.parent.btPct <= 20 ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary
                                                }

                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: parent.parent.btPct + "%"
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: parent.parent.btPct <= 20 ? NexaUI.NexaColors.error : NexaUI.NexaColors.text
                                                }
                                            }
                                        }

                                        ClickableRect {
                                            visible: (btDevCard.modelData.paired || btDevCard.modelData.bonded) && !btDevCard.modelData.connected && root.btBusyAddr !== btDevCard.modelData.address
                                            width: 68
                                            height: 28
                                            radius: root.rad(4)
                                            opacity: btActionProc.running ? 0.5 : 1.0
                                            color: NexaUI.NexaColors.surfaceContainer
                                            border.width: 1
                                            border.color: NexaUI.NexaColors.borderSubtle
                                            cursorShape: btActionProc.running ? Qt.ArrowCursor : Qt.PointingHandCursor
                                            onClicked: {
                                                if (btActionProc.running) return;
                                                const addr = btDevCard.modelData.address;
                                                if (!addr) return;
                                                root.btBusyAddr = addr;
                                                root.btBusyLabel = "Removing…";
                                                btActionProc.command = [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "forget", addr];
                                                btActionProc.running = true;
                                            }
                                            StyledText {
                                                anchors.centerIn: parent
                                                text: "Forget"
                                                font.pixelSize: 11
                                                color: NexaUI.NexaColors.mutedText
                                            }
                                        }

                                        ClickableRect {
                                            readonly property bool isBusy: root.btBusyAddr === btDevCard.modelData.address
                                            width: isBusy ? 98 : 88
                                            height: 28
                                            radius: root.rad(4)
                                            opacity: btActionProc.running && !isBusy ? 0.5 : 1.0
                                            color: (btDevCard.modelData.connected || isBusy)
                                                ? NexaUI.NexaColors.surfaceContainerHighest
                                                : NexaUI.NexaColors.primary
                                            cursorShape: btActionProc.running ? Qt.ArrowCursor : Qt.PointingHandCursor
                                            onClicked: {
                                                if (btActionProc.running) return;
                                                const dev = btDevCard.modelData;
                                                const addr = dev ? dev.address : "";
                                                if (!addr) return;
                                                root.btBusyAddr = addr;
                                                if (dev.connected) {
                                                    root.btBusyLabel = "Disconnecting…";
                                                    btActionProc.command = [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "disconnect", addr];
                                                } else if (!dev.paired && !dev.bonded) {
                                                    root.btBusyLabel = "Pairing…";
                                                    btActionProc.command = [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "pair", addr];
                                                } else {
                                                    root.btBusyLabel = "Connecting…";
                                                    btActionProc.command = [NexaUI.NexaTokens.nexadBin, "network", "bluetooth", "connect", addr];
                                                }
                                                btActionProc.running = true;
                                            }

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: parent.isBusy
                                                    ? root.btBusyLabel
                                                    : (btDevCard.modelData.connected ? "Disconnect" : "Connect")
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                                color: (btDevCard.modelData.connected || parent.isBusy) ? NexaUI.NexaColors.text : NexaUI.NexaColors.onPrimary
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ════════════════════════════════════════════
                        // BLUETOOTH HIGH-RES CODECS & AUDIO ENGINE
                        // ════════════════════════════════════════════
                        Rectangle {
                            width: parent.width
                            implicitHeight: btAudioCol.implicitHeight + 32
                            radius: root.rad(10)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle
                            visible: root.btEnabled

                            Column {
                                id: btAudioCol
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                    margins: 16
                                }
                                spacing: 14

                                RowLayout {
                                    width: parent.width
                                    spacing: 12

                                    Rectangle {
                                        width: 32
                                        height: 32
                                        radius: root.rad(8)
                                        color: NexaUI.NexaColors.primaryContainer

                                        Text {
                                            anchors.centerIn: parent
                                            text: "󰓃"
                                            font.family: NexaUI.NexaTypography.familyIcon
                                            font.pixelSize: 16
                                            color: NexaUI.NexaColors.onPrimaryContainer
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        StyledText {
                                            text: "High-Res Bluetooth Codec Persistence"
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            color: NexaUI.NexaColors.text
                                        }
                                        StyledText {
                                            text: "Automatically re-asserts high-fidelity A2DP codecs (LDAC, aptX HD, AAC, SBC-XQ) upon reconnection."
                                            font.pixelSize: 11
                                            color: NexaUI.NexaColors.mutedText
                                        }
                                    }

                                    ClickableRect {
                                        width: 80
                                        height: 28
                                        radius: root.rad(6)
                                        color: hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "bt-audio", "apply"])
                                            refreshBtAudioProc.running = true
                                        }

                                        StyledText {
                                            anchors.centerIn: parent
                                            text: "Re-apply"
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            color: NexaUI.NexaColors.text
                                        }
                                    }
                                }

                                Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.borderSubtle; opacity: 0.3 }

                                // Connected Audio Cards
                                Repeater {
                                    model: root.btAudioStatus ? root.btAudioStatus.cards : []

                                    delegate: Column {
                                        id: btAudioCardDelegate
                                        required property var modelData
                                        width: parent.width
                                        spacing: 8

                                        RowLayout {
                                            width: parent.width
                                            spacing: 8

                                            Text {
                                                text: "󰋋"
                                                font.family: NexaUI.NexaTypography.familyIcon
                                                font.pixelSize: 14
                                                color: NexaUI.NexaColors.primary
                                            }

                                            StyledText {
                                                text: btAudioCardDelegate.modelData.address
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: NexaUI.NexaColors.text
                                            }

                                            Item { Layout.fillWidth: true }

                                            Rectangle {
                                                height: 22
                                                width: activeCodeTxt.implicitWidth + 14
                                                radius: root.rad(6)
                                                color: NexaUI.NexaColors.primaryContainer

                                                StyledText {
                                                    id: activeCodeTxt
                                                    anchors.centerIn: parent
                                                    text: (btAudioCardDelegate.modelData.active_codec || "SBC").toUpperCase() + " (ACTIVE)"
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: NexaUI.NexaColors.onPrimaryContainer
                                                }
                                            }
                                        }

                                        // Available codecs chips
                                        Flow {
                                            width: parent.width
                                            spacing: 6

                                            Repeater {
                                                model: btAudioCardDelegate.modelData.offered_codecs || ["ldac", "aptx_hd", "aptx", "sbc_xq", "aac", "sbc"]
                                                delegate: ClickableRect {
                                                    id: codecChip
                                                    required property var modelData
                                                    readonly property bool isCur: (btAudioCardDelegate.modelData.active_codec || "").toLowerCase() === codecChip.modelData.toLowerCase()
                                                    width: cLabel.implicitWidth + 16
                                                    height: 26
                                                    radius: root.rad(6)
                                                    color: isCur ? NexaUI.NexaColors.primary : (hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer)
                                                    border.width: 1
                                                    border.color: isCur ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "bt-audio", "set", btAudioCardDelegate.modelData.address, codecChip.modelData])
                                                        refreshBtAudioProc.running = true
                                                    }

                                                    StyledText {
                                                        id: cLabel
                                                        anchors.centerIn: parent
                                                        text: codecChip.modelData.toUpperCase()
                                                        font.pixelSize: 11
                                                        font.weight: isCur ? Font.Bold : Font.Normal
                                                        color: isCur ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // If no connected audio device
                                Item {
                                    width: parent.width
                                    height: 32
                                    visible: !root.btAudioStatus || !root.btAudioStatus.cards || root.btAudioStatus.cards.length === 0

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: "Connect a Bluetooth audio headset or earbuds to view and lock high-res codecs."
                                        font.pixelSize: 11
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                }

                                Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.borderSubtle; opacity: 0.3 }

                                // Headset Mic Autoswitch Row
                                RowLayout {
                                    width: parent.width
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        StyledText {
                                            text: "Auto-switch to Headset Microphone on Calls"
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: NexaUI.NexaColors.text
                                        }
                                        StyledText {
                                            text: "When an app opens the mic, switch to wideband mSBC call mode; return to high-res stereo music when closed."
                                            font.pixelSize: 11
                                            color: NexaUI.NexaColors.mutedText
                                        }
                                    }

                                    NexaUI.NexaToggle {
                                        checked: root.btAudioStatus ? root.btAudioStatus.mic_autoswitch : true
                                        onToggled: {
                                            const nextVal = !(root.btAudioStatus ? root.btAudioStatus.mic_autoswitch : true)
                                            Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "bt-audio", "mic", nextVal ? "on" : "off"])
                                            refreshBtAudioProc.running = true
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ════════════════════════════════════════════
                    // SUBTAB: ETHERNET (AUTHENTIC PORT FROM RYOKU)
                    // ════════════════════════════════════════════
                    Column {
                        id: ethTabCol
                        width: parent.width
                        spacing: 16
                        visible: root.activeSubTab === "ethernet"

                        property var ethDevices: []

                        Process {
                            id: ethScanProc
                            command: ["sh", "-c", "nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev 2>/dev/null | grep ':ethernet:' | while IFS=: read -r dev typ st conn; do ip=$(ip -4 -o addr show dev \"$dev\" 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1); spd=$(cat /sys/class/net/\"$dev\"/speed 2>/dev/null || true); echo \"$dev|$st|$conn|$ip|$spd\"; done"]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    const out = []
                                    const lines = this.text.trim().split("\n")
                                    for (let i = 0; i < lines.length; i++) {
                                        const line = lines[i].trim()
                                        if (!line) continue
                                        const parts = line.split("|")
                                        const dev = parts[0] || ""
                                        if (!dev) continue
                                        const st = parts[1] || ""
                                        const conn = parts[2] || ""
                                        const ip = parts[3] || ""
                                        const spdNum = parseInt(parts[4] || "", 10)
                                        const spd = (!isNaN(spdNum) && spdNum > 0) ? (spdNum >= 1000 ? (spdNum / 1000) + " Gbps" : spdNum + " Mbps") : ""
                                        out.push({
                                            name: dev,
                                            connectionName: conn,
                                            state: st,
                                            connected: st.startsWith("connected"),
                                            ip: ip,
                                            speed: spd
                                        })
                                    }
                                    ethTabCol.ethDevices = out
                                }
                            }
                        }

                        Timer {
                            id: ethRefreshTimer
                            interval: 900
                            repeat: false
                            onTriggered: {
                                if (!ethScanProc.running) ethScanProc.running = true
                            }
                        }

                        onVisibleChanged: {
                            if (visible && !ethScanProc.running) ethScanProc.running = true
                        }
                        Component.onCompleted: {
                            if (!ethScanProc.running) ethScanProc.running = true
                        }

                        // Ethernet Master Header
                        RowLayout {
                            width: parent.width
                            spacing: 16

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    text: "Wired Network Adapters"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: (ethTabCol.ethDevices && ethTabCol.ethDevices.length > 0)
                                        ? ethTabCol.ethDevices.length + " wired ethernet interface(s) detected"
                                        : "No physical wired ethernet adapters connected"
                                    font.pixelSize: 11
                                    color: (ethTabCol.ethDevices && ethTabCol.ethDevices.length > 0) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }
                        }

                        // When no ethernet adapter is detected
                        Rectangle {
                            width: parent.width
                            height: 64
                            radius: root.rad(8)
                            visible: !ethTabCol.ethDevices || ethTabCol.ethDevices.length === 0
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 12

                                Text {
                                    text: "󰈀"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 22
                                    color: NexaUI.NexaColors.mutedText
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    StyledText { text: "No wired adapter found"; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                                    StyledText { text: "Plug in an Ethernet cable or USB LAN adapter to connect."; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                }
                            }
                        }

                        // List of ethernet adapters
                        Repeater {
                            model: ethTabCol.ethDevices || []
                            delegate: Rectangle {
                                id: ethCard
                                required property var modelData
                                width: parent.width
                                height: 72
                                radius: root.rad(8)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: ethCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 12

                                    Text {
                                        text: "󰈀"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 24
                                        color: ethCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        StyledText {
                                            text: ethCard.modelData.name || "Ethernet"
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            color: NexaUI.NexaColors.text
                                        }
                                        StyledText {
                                            text: ethCard.modelData.connected
                                                ? ("Connected" + (ethCard.modelData.connectionName ? " · " + ethCard.modelData.connectionName : "") + (ethCard.modelData.ip ? " · " + ethCard.modelData.ip : "") + (ethCard.modelData.speed ? " · " + ethCard.modelData.speed : ""))
                                                : ("Disconnected (" + (ethCard.modelData.state || "unavailable") + ")")
                                            font.pixelSize: 11
                                            color: ethCard.modelData.connected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                        }
                                    }

                                    ClickableRect {
                                        width: 96
                                        height: 32
                                        radius: root.rad(6)
                                        color: ethCard.modelData.connected ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.primary
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.primary
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (ethCard.modelData.connected) {
                                                Quickshell.execDetached(["nmcli", "device", "disconnect", ethCard.modelData.name])
                                            } else {
                                                Quickshell.execDetached(["nmcli", "device", "connect", ethCard.modelData.name])
                                            }
                                            ethRefreshTimer.restart()
                                        }

                                        StyledText {
                                            anchors.centerIn: parent
                                            text: ethCard.modelData.connected ? "Disconnect" : "Connect"
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: ethCard.modelData.connected ? NexaUI.NexaColors.text : NexaUI.NexaColors.onPrimary
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ════════════════════════════════════════════
                    // SUBTAB: HOTSPOT (AUTHENTIC PORT FROM RYOKU)
                    // ════════════════════════════════════════════
                    Column {
                        id: hotspotSubTab
                        width: parent.width
                        spacing: 16
                        visible: root.activeSubTab === "hotspot"

                        property bool hotspotActive: false
                        property string hotspotSsid: "Nexa Hotspot"
                        property string hotspotPass: "nexahotspot88"
                        property string hotspotBand: "bg" // "bg" (2.4GHz) or "a" (5GHz)
                        property string hotspotStatusMsg: ""

                        function generatePw() {
                            const chars = "abcdefghijkmnpqrstuvwxyz23456789"
                            let s = ""
                            for (let i = 0; i < 10; i++) s += chars.charAt(Math.floor(Math.random() * chars.length))
                            hotspotPass = s
                        }

                        function toggleHotspot(enable) {
                            hotspotActive = enable
                            if (enable) {
                                hotspotStatusMsg = "Starting hotspot…"
                                const ok = Services.NexaDaemon.call(
                                    "network.hotspotStart",
                                    { ssid: hotspotSsid, band: hotspotBand, password: hotspotPass },
                                    function() { hotspotSubTab.hotspotStatusMsg = "Hotspot active"; },
                                    function(err) {
                                        hotspotSubTab.hotspotActive = false;
                                        hotspotSubTab.hotspotStatusMsg = (err && err.message) ? err.message : "Failed to start hotspot";
                                    }
                                );
                                if (!ok) {
                                    hotspotActive = false
                                    hotspotStatusMsg = "Nexa daemon unavailable"
                                }
                            } else {
                                hotspotStatusMsg = "Hotspot stopped"
                                if (!Services.NexaDaemon.call("network.hotspotStop", null, null, null)) {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "network", "wifi", "hotspot-stop"])
                                }
                            }
                        }

                        // Hotspot Master Header
                        Item {
                            width: parent.width
                            height: 44

                            Column {
                                anchors.left: parent.left
                                anchors.right: hsTopToggle.left
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                StyledText {
                                    text: "Wireless Tethering & Hotspot"
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                }

                                StyledText {
                                    text: hotspotSubTab.hotspotActive
                                        ? "Broadcasting \"" + hotspotSubTab.hotspotSsid + "\" on " + (hotspotSubTab.hotspotBand === "a" ? "5 GHz" : "2.4 GHz")
                                        : "Share your internet connection with nearby devices over Wi-Fi"
                                    font.pixelSize: 11
                                    color: hotspotSubTab.hotspotActive ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }

                            NexaUI.NexaToggle {
                                id: hsTopToggle
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                checked: hotspotSubTab.hotspotActive
                                onToggled: function(val) {
                                    hotspotSubTab.toggleHotspot(val)
                                }
                            }
                        }

                        // Hotspot Control Card
                        Rectangle {
                            width: parent.width
                            implicitHeight: hsContentCol.implicitHeight + 32
                            radius: root.rad(12)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle

                            Column {
                                id: hsContentCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 16
                                spacing: 14

                                // Network Name (SSID)
                                Column {
                                    width: parent.width
                                    spacing: 6

                                    StyledText { text: "Network Name (SSID)"; font.pixelSize: 11; font.weight: Font.Medium; color: NexaUI.NexaColors.mutedText }

                                    Rectangle {
                                        width: parent.width
                                        height: 36
                                        radius: root.rad(6)
                                        color: NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle

                                        TextInput {
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            verticalAlignment: TextInput.AlignVCenter
                                            text: parent.parent.parent.parent.parent.hotspotSsid
                                            color: NexaUI.NexaColors.text
                                            font.pixelSize: 12
                                            onTextEdited: parent.parent.parent.parent.parent.hotspotSsid = text
                                        }
                                    }
                                }

                                // Password
                                Column {
                                    width: parent.width
                                    spacing: 6

                                    RowLayout {
                                        width: parent.width
                                        StyledText { 
                                            Layout.fillWidth: true
                                            text: "WPA2 Passphrase (minimum 8 characters)"
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            color: NexaUI.NexaColors.mutedText 
                                        }

                                        ClickableRect {
                                            implicitWidth: 70
                                            implicitHeight: 22
                                            radius: root.rad(4)
                                            color: NexaUI.NexaColors.surfaceContainerHighest
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: parent.parent.parent.parent.parent.generatePw()

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: "Randomize"
                                                font.pixelSize: 9
                                                font.family: NexaUI.NexaTypography.familyMono
                                                color: NexaUI.NexaColors.primary
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 36
                                        radius: root.rad(6)
                                        color: NexaUI.NexaColors.surfaceContainer
                                        border.width: 1
                                        border.color: NexaUI.NexaColors.borderSubtle

                                        TextInput {
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            verticalAlignment: TextInput.AlignVCenter
                                            text: parent.parent.parent.parent.parent.hotspotPass
                                            color: NexaUI.NexaColors.text
                                            font.pixelSize: 12
                                            onTextEdited: parent.parent.parent.parent.parent.hotspotPass = text
                                        }
                                    }
                                }

                                // Band Selector
                                Column {
                                    width: parent.width
                                    spacing: 6

                                    StyledText { text: "Transmission Frequency Band"; font.pixelSize: 11; font.weight: Font.Medium; color: NexaUI.NexaColors.mutedText }

                                    Row {
                                        spacing: 8
                                        Repeater {
                                            model: [
                                                { label: "2.4 GHz (Long Range)", val: "bg" },
                                                { label: "5 GHz (High Speed)", val: "a" }
                                            ]
                                            delegate: ClickableRect {
                                                readonly property bool isSelected: parent.parent.parent.parent.parent.hotspotBand === modelData.val
                                                width: bTxt.implicitWidth + 24
                                                height: 32
                                                radius: root.rad(6)
                                                color: isSelected 
                                                    ? Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.16)
                                                    : (hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer)
                                                border.width: 1
                                                border.color: isSelected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: parent.parent.parent.parent.parent.hotspotBand = modelData.val

                                                StyledText {
                                                    id: bTxt
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    font.pixelSize: 11
                                                    font.weight: isSelected ? Font.Bold : Font.Normal
                                                    color: isSelected ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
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
}
