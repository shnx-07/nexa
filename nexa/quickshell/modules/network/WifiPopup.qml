import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Networking
import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../bar" as BarModule

PanelWindow {
    id: root

    property Item anchorItem: null
    property real targetX: 0
    property real targetY: 0

    function updatePosition() {
        if (anchorItem) {
            try {
                let mapped = anchorItem.mapToItem(null, anchorItem.width / 2, anchorItem.height / 2)
                if (mapped && isFinite(mapped.x) && mapped.x >= 0) {
                    root.targetX = mapped.x
                }
                if (mapped && isFinite(mapped.y) && mapped.y >= 0) {
                    root.targetY = mapped.y
                }
            } catch(e) {}
        }
    }

    onVisibleChanged: {
        if (visible) {
            updatePosition()
            wifiInfoProc.running = true
            root.refreshEthernet()
            if (dnsSection) dnsSection.refresh()
        } else {
            root.selectedNetwork = null
            root.passwordText = ""
        }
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
    focusable: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-network"
    WlrLayershell.keyboardFocus: (root.visible && root.selectedNetwork !== null)
        ? WlrKeyboardFocus.OnDemand
        : WlrKeyboardFocus.None

    // ────────────────────────────────────────────────────────────
    // THEME COLORS & FONTS (Matching Ryoku qsbar 1:1)
    // ────────────────────────────────────────────────────────────
    readonly property color bg: NexaUI.NexaColors.surfaceContainerLow
    readonly property color cardBorder: NexaUI.NexaColors.border
    readonly property color ink: NexaUI.NexaColors.text
    readonly property color sumi: NexaUI.NexaColors.mutedText
    readonly property color sumiHi: NexaUI.NexaColors.text
    readonly property color sep: NexaUI.NexaColors.borderSubtle
    readonly property color fillIdle: NexaUI.NexaColors.surfaceContainerHigh
    readonly property color fillHover: NexaUI.NexaColors.surfaceContainerHighest
    readonly property color fillActive: NexaUI.NexaColors.primaryContainer
    readonly property color seal: NexaUI.NexaColors.primary
    readonly property string mono: NexaUI.NexaTypography.familyMono

    readonly property string nexad: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    // ────────────────────────────────────────────────────────────
    // STATE & NETWORKING
    // ────────────────────────────────────────────────────────────
    readonly property var device: {
        for (let d of Networking.devices.values) {
            if (d.type === DeviceType.Wifi) return d
        }
        return null
    }

    readonly property var connectedNetwork: {
        if (!root.device) return null
        for (let n of root.device.networks.values) {
            if (n.connected) return n
        }
        return null
    }

    readonly property bool wifiEnabled: Networking.wifiEnabled && Networking.wifiHardwareEnabled
    readonly property bool isScanning: (root.device && root.device.scannerEnabled) || wifiInfoProc.running

    property string wifiInterface: "wlan0"
    property string wifiIp: "192.168.1.1"
    property string wifiFreq: "5785.0 MHz"
    property string wifiLinkSpeed: "130.0 MBit/s"
    readonly property int wifiSignal: connectedNetwork ? Math.round(connectedNetwork.signalStrength * 100) : 0

    property bool ethernetConnected: false
    property bool ethernetPlugged: false
    property string ethernetName: "Wired"
    property string ethernetInterface: ""
    property string ethernetIp: ""
    property string ethernetSpeed: ""

    function refreshEthernet() {
        Services.NexaDaemon.call("network.ethernetInfo", null, function(res) {
            if (!res) return;
            root.ethernetConnected = !!res.connected;
            root.ethernetPlugged = !!res.plugged;
            root.ethernetInterface = res.interface || "";
            root.ethernetName = res.name || "Wired";
            root.ethernetIp = res.ip || "";
            root.ethernetSpeed = res.speed || "";
        }, null);
    }

    Timer {
        id: ethRefreshTimer
        interval: 900
        repeat: false
        onTriggered: {
            root.refreshEthernet()
        }
    }

    property bool savedOnly: false
    property var selectedNetwork: null
    property string passwordText: ""
    property bool passwordError: false
    property string wifiBusySsid: ""
    property string wifiBusyLabel: ""

    Process {
        id: wifiActionProc
        onExited: function() {
            root.wifiBusySsid = ""
            root.wifiBusyLabel = ""
            if (root.device) root.device.scannerEnabled = true
            wifiInfoProc.running = false
            wifiInfoProc.running = true
        }
    }

    function disconnectWifi(ssid) {
        if (wifiActionProc.running) return
        root.wifiBusySsid = ssid || (root.connectedNetwork ? root.connectedNetwork.name : "")
        root.wifiBusyLabel = "disconnecting…"
        root.selectedNetwork = null
        const iface = root.wifiInterface || (root.device && root.device.name ? root.device.name : "wlan0")
        wifiActionProc.command = ["nmcli", "device", "disconnect", iface]
        wifiActionProc.running = true
    }

    function forgetWifi(ssid) {
        if (!ssid || wifiActionProc.running) return
        root.wifiBusySsid = ssid
        root.wifiBusyLabel = "forgetting…"
        root.selectedNetwork = null
        wifiActionProc.command = [root.nexad, "network", "wifi", "forget", ssid]
        wifiActionProc.running = true
    }

    readonly property var availableList: {
        if (!root.device || !root.wifiEnabled) return []
        const map = new Map()
        for (let net of root.device.networks.values) {
            if (!net.name || net.name === "") continue
            const existing = map.get(net.name)
            if (!existing || net.signalStrength > existing.signalStrength) {
                map.set(net.name, net)
            }
        }
        const arr = Array.from(map.values())
        if (root.savedOnly) {
            return arr.filter(n => n.known)
        }
        return arr.sort((a, b) => {
            if (a.connected) return -1
            if (b.connected) return 1
            if (a.known && !b.known) return -1
            if (!a.known && b.known) return 1
            return b.signalStrength - a.signalStrength
        })
    }

    readonly property int savedCount: {
        if (!root.device) return 0
        let count = 0
        const seen = new Set()
        for (let net of root.device.networks.values) {
            if (net.known && !seen.has(net.name)) {
                seen.add(net.name)
                count++
            }
        }
        return count
    }

    Process {
        id: wifiInfoProc
        command: [root.nexad, "network", "wifi", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                if (!raw) return
                try {
                    const p = JSON.parse(raw)
                    if (p.interface) root.wifiInterface = p.interface
                    if (p.ipv4) root.wifiIp = p.ipv4
                    if (p.frequency_mhz) root.wifiFreq = p.frequency_mhz + ".0 MHz"
                    if (p.band) root.wifiLinkSpeed = p.band
                } catch(e) {}
            }
        }
    }

    CloudflareSpeedTest {
        id: speedTester
    }

    function toggleWifi() {
        Quickshell.execDetached([root.nexad, "network", "wifi", root.wifiEnabled ? "off" : "on"])
        Networking.wifiEnabled = !Networking.wifiEnabled
    }

    function scan() {
        if (root.device) {
            root.device.scannerEnabled = true
        }
        Quickshell.execDetached(["nmcli", "device", "wifi", "rescan"])
        wifiInfoProc.running = true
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

    function connectNetwork(net, psk) {
        if (!net) return
        const ssidName = net.name || ""
        if (!ssidName) return
        root.passwordError = false
        root.wifiBusySsid = ssidName
        root.wifiBusyLabel = "connecting…"
        const secret = (psk && psk.length > 0) ? psk : ""
        const sent = Services.NexaDaemon.call(
            "network.wifiConnect",
            secret.length > 0 ? { ssid: ssidName, password: secret } : { ssid: ssidName },
            function() {
                root.wifiBusySsid = ""
                root.wifiBusyLabel = ""
                wifiInfoProc.running = false
                wifiInfoProc.running = true
            },
            function() {
                root.wifiBusySsid = ""
                root.wifiBusyLabel = ""
                root.passwordError = true
            }
        )
        if (!sent) {
            if (secret.length > 0) {
                wifiConnectStdinProc.pendingSecret = secret
                wifiConnectStdinProc.stdinEnabled = true
                wifiConnectStdinProc.command = [root.nexad, "network", "wifi", "connect-stdin", ssidName]
                wifiConnectStdinProc.running = true
            } else {
                wifiActionProc.command = [root.nexad, "network", "wifi", "connect", ssidName]
                wifiActionProc.running = true
            }
        }
        root.selectedNetwork = null
        root.passwordText = ""
    }

    function openNetworkSettings() {
        root.visible = false
        Quickshell.execDetached([
            "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
            "ipc", "call", "settings", "openTab", "connections"
        ])
    }

    // Dismiss on outside click
    MouseArea {
        anchors.fill: parent
        onClicked: root.visible = false
    }

    BarModule.PopupCaret {
        visible: root.visible
        cardItem: cardContainer
        edge: Services.BarConfig.position
        anchorX: root.targetX > 0 ? root.targetX : -1
        anchorY: root.targetY > 0 ? root.targetY : -1
    }

    // ────────────────────────────────────────────────────────────
    // POPUP CARD
    // ────────────────────────────────────────────────────────────
    Item {
        id: cardContainer
        width: 310
        height: cardColumn.implicitHeight + 18

        readonly property real screenW: (root.screen && root.screen.width > 0) ? root.screen.width : (root.width > 100 ? root.width : 1920)
        readonly property real screenH: (root.screen && root.screen.height > 0) ? root.screen.height : (root.height > 100 ? root.height : 1080)
        readonly property int barThickness: Math.round((Services.BarConfig.height || 44) * (Services.BarConfig.barScale || 1.0))

        Connections {
            target: Services.BarConfig
            function onPositionChanged() { if (root.visible) root.updatePosition() }
            function onHeightChanged() { if (root.visible) root.updatePosition() }
        }

        x: {
            if (Services.BarConfig.position === "left") {
                return barThickness + Services.BarConfig.gapLeft + 8
            }
            if (Services.BarConfig.position === "right") {
                return screenW - width - barThickness - Services.BarConfig.gapRight - 8
            }
            let tx = root.targetX > 0 ? root.targetX : (screenW - width - 12)
            return Math.round(Math.max(8, Math.min(tx - width / 2, screenW - width - 8)))
        }
        y: {
            if (Services.BarConfig.position === "left" || Services.BarConfig.position === "right") {
                let ty = root.targetY > 0 ? root.targetY : (screenH / 2)
                return Math.round(Math.max(12, Math.min(screenH - height - 12, ty - height / 2)))
            }
            if (Services.BarConfig.position === "bottom") {
                return screenH - barThickness - Services.BarConfig.gapBottom - 8 - height
            }
            return root.visible ? (barThickness + Services.BarConfig.gapTop + 4) : (barThickness + Services.BarConfig.gapTop - 4)
        }
        opacity: root.visible ? 1.0 : 0.0

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        // Card Body
        Rectangle {
            id: cardSurface
            anchors.fill: parent
            radius: NexaUI.NexaTokens.radiusLg
            color: root.bg
            border.color: root.cardBorder
            border.width: 1
            clip: true

            NexaUI.NexaShaderSubstrate {
                anchors.fill: parent
                radius: parent.radius
            }

            MouseArea {
                anchors.fill: parent
                onClicked: {} // Catch clicks inside card
            }

            Column {
                id: cardColumn
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 12
                }
                spacing: 8

                // ── 1. Header Row ────────────────────────────────────
                Item {
                    width: parent.width
                    height: 20

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Network"
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 12
                        font.letterSpacing: 1.5
                        font.weight: Font.Medium
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "✕"
                        color: closeMouse.containsMouse ? root.seal : root.sumi
                        font.pixelSize: 12

                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.visible = false
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 2. Telemetry Section ─────────────────────────────
                Item {
                    width: parent.width
                    height: 28
                    visible: root.connectedNetwork !== null

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        text: root.ethernetConnected ? "Ethernet Connected" : (root.wifiSignal + "%")
                        color: root.seal
                        font.family: root.mono
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 6
                        radius: 3
                        color: root.fillActive

                        Rectangle {
                            width: Math.max(0, Math.min(parent.width, parent.width * (root.ethernetConnected ? 1.0 : (root.wifiSignal / 100.0))))
                            height: parent.height
                            radius: 3
                            color: root.seal
                            Behavior on width { NumberAnimation { duration: 250 } }
                        }
                    }
                }

                // Telemetry Details Grid
                Column {
                    width: parent.width
                    spacing: 3
                    visible: root.ethernetConnected || root.connectedNetwork !== null

                    Repeater {
                        model: root.ethernetConnected ? [
                            { label: "Connection", val: root.ethernetName || "Wired" },
                            { label: "Type", val: "Ethernet" },
                            { label: "Interface", val: root.ethernetInterface },
                            { label: "IP", val: root.ethernetIp },
                            { label: "Link speed", val: root.ethernetSpeed }
                        ] : [
                            { label: "SSID", val: root.connectedNetwork ? root.connectedNetwork.name : "None" },
                            { label: "Type", val: "Wi-Fi" },
                            { label: "Interface", val: root.wifiInterface },
                            { label: "IP", val: root.wifiIp },
                            { label: "Frequency", val: root.wifiFreq },
                            { label: "Link speed", val: root.wifiLinkSpeed }
                        ]

                        delegate: Row {
                            id: rowDel
                            required property var modelData
                            width: parent.width

                            Text {
                                width: 90
                                text: rowDel.modelData.label
                                color: root.sumi
                                font.family: root.mono
                                font.pixelSize: 10
                            }

                            Text {
                                text: rowDel.modelData.val
                                color: root.ink
                                font.family: root.mono
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 3. Speed Test Row ────────────────────────────────
                Item {
                    width: parent.width
                    height: 24

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "SPEED TEST"
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 10
                        font.letterSpacing: 1
                        font.weight: Font.Medium
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: speedTester.running || speedTester.phase === "success" || speedTester.phase === "error" || speedTester.phase === "timeout"
                            text: {
                                if (speedTester.running) {
                                    return speedTester.phase + "…"
                                }
                                if (speedTester.phase === "success") {
                                    return Math.round(speedTester.downloadMbps) + "M ↓  " + Math.round(speedTester.uploadMbps) + "M ↑"
                                }
                                if (speedTester.phase === "timeout") {
                                    return "timeout"
                                }
                                if (speedTester.phase === "error") {
                                    return "failed"
                                }
                                return ""
                            }
                            color: (speedTester.phase === "error" || speedTester.phase === "timeout") ? NexaUI.NexaColors.error : root.seal
                            font.family: root.mono
                            font.pixelSize: 9
                        }

                        Rectangle {
                            height: 22
                            width: stText.implicitWidth + 14
                            radius: 4
                            color: stMouse.containsMouse ? root.fillHover : root.fillIdle
                            border.color: root.sep
                            border.width: 1

                            Text {
                                id: stText
                                anchors.centerIn: parent
                                text: speedTester.running ? "stop" : (speedTester.phase === "success" ? "again" : "start")
                                color: root.ink
                                font.family: root.mono
                                font.pixelSize: 9
                            }

                            MouseArea {
                                id: stMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (speedTester.running) speedTester.cancel()
                                    else speedTester.start()
                                }
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 4. DNS Provider Section ──────────────────────────
                DnsProviderSection {
                    id: dnsSection
                    width: parent.width
                    buttonRadius: 5
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 4b. Ethernet Switch Row (Shown whenever wired cable is plugged in) ──
                Item {
                    width: parent.width
                    height: 26
                    visible: root.ethernetPlugged

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Ethernet (" + root.ethernetInterface + ")"
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        height: 22
                        radius: 11
                        color: root.ethernetConnected ? root.fillActive : root.fillIdle
                        border.color: root.ethernetConnected ? root.seal : root.sep
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: root.ethernetConnected ? "ON" : "OFF"
                            color: root.ethernetConnected ? root.seal : root.sumi
                            font.family: root.mono
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.ethernetInterface.length > 0) {
                                    if (root.ethernetConnected) {
                                        Quickshell.execDetached(["nmcli", "device", "disconnect", root.ethernetInterface])
                                        root.ethernetConnected = false
                                    } else {
                                        Quickshell.execDetached(["nmcli", "device", "connect", root.ethernetInterface])
                                    }
                                    ethRefreshTimer.restart()
                                }
                            }
                        }
                    }
                }

                // ── 5. Wi-Fi Switch Row ──────────────────────────────
                Item {
                    width: parent.width
                    height: 26

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Wi-Fi"
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        height: 22
                        radius: 11
                        color: root.wifiEnabled ? root.fillActive : root.fillIdle
                        border.color: root.wifiEnabled ? root.seal : root.sep
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: root.wifiEnabled ? "ON" : "OFF"
                            color: root.wifiEnabled ? root.seal : root.sumi
                            font.family: root.mono
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleWifi()
                        }
                    }
                }

                // ── 6. Subtabs (Available vs Saved) ──────────────────
                Row {
                    width: parent.width
                    height: 26
                    spacing: 6
                    visible: root.wifiEnabled

                    Rectangle {
                        width: Math.floor((parent.width - 6) / 2)
                        height: parent.height
                        radius: 5
                        color: !root.savedOnly ? root.fillActive : root.fillIdle
                        border.color: !root.savedOnly ? root.seal : root.sep
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "Available"
                            color: !root.savedOnly ? root.seal : root.ink
                            font.family: root.mono
                            font.pixelSize: 10
                            font.weight: !root.savedOnly ? Font.Bold : Font.Normal
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.savedOnly = false
                        }
                    }

                    Rectangle {
                        width: Math.floor((parent.width - 6) / 2)
                        height: parent.height
                        radius: 5
                        color: root.savedOnly ? root.fillActive : root.fillIdle
                        border.color: root.savedOnly ? root.seal : root.sep
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "Saved (" + root.savedCount + ")"
                            color: root.savedOnly ? root.seal : root.ink
                            font.family: root.mono
                            font.pixelSize: 10
                            font.weight: root.savedOnly ? Font.Bold : Font.Normal
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.savedOnly = true
                        }
                    }
                }

                // ── 7. Available Networks Header ─────────────────────
                Item {
                    width: parent.width
                    height: 20
                    visible: root.wifiEnabled

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.savedOnly ? "SAVED NETWORKS" : "AVAILABLE NETWORKS"
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 9
                        font.letterSpacing: 1
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isScanning ? "scanning…" : "rescan"
                        color: rescanMouse.containsMouse ? root.seal : root.sumi
                        font.family: root.mono
                        font.pixelSize: 9

                        MouseArea {
                            id: rescanMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.scan()
                        }
                    }
                }

                // ── 8. SCROLLABLE NETWORK LIST (ONLY THIS SCROLLS!) ──
                Flickable {
                    id: networkFlick
                    width: parent.width
                    height: Math.min(netListCol.implicitHeight, 180)
                    contentHeight: netListCol.implicitHeight
                    clip: true
                    visible: root.wifiEnabled
                    boundsBehavior: Flickable.StopAtBounds

                    NexaUI.NexaSmoothScroll {}

                    Column {
                        id: netListCol
                        width: networkFlick.width
                        spacing: 4

                        Repeater {
                            model: root.availableList

                            delegate: Rectangle {
                                id: netItem
                                required property var modelData

                                readonly property string ssidName: modelData.name || ""
                                readonly property bool isCurrent: !!modelData.connected
                                readonly property bool isKnown: !!modelData.known || isCurrent
                                readonly property bool isBusy: root.wifiBusySsid !== "" && root.wifiBusySsid === ssidName
                                readonly property bool isSelected: root.selectedNetwork !== null && root.selectedNetwork.name === ssidName

                                width: netListCol.width
                                height: isSelected ? 68 : 34
                                radius: 6
                                color: isCurrent ? root.fillActive : (rowHeaderMouse.containsMouse ? root.fillHover : root.fillIdle)
                                border.color: (isCurrent || isSelected) ? root.seal : root.sep
                                border.width: 1
                                clip: true

                                Behavior on height {
                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                }

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 6

                                    // Main clickable header row (does NOT block buttons/inputs below!)
                                    Item {
                                        width: parent.width
                                        height: 22

                                        RowLayout {
                                            anchors.fill: parent
                                            spacing: 6

                                            // Lock icon
                                            Text {
                                                text: "🔒"
                                                font.pixelSize: 9
                                                color: netItem.isCurrent ? root.seal : root.sumi
                                            }

                                            // SSID Name
                                            Text {
                                                Layout.fillWidth: true
                                                text: netItem.ssidName || "Hidden"
                                                color: netItem.isCurrent ? root.seal : root.ink
                                                font.family: root.mono
                                                font.pixelSize: 10
                                                font.weight: netItem.isCurrent ? Font.Bold : Font.Normal
                                                elide: Text.ElideRight
                                            }

                                            // Status badge
                                            Text {
                                                visible: netItem.isBusy || netItem.isCurrent || netItem.isKnown
                                                text: netItem.isBusy
                                                    ? root.wifiBusyLabel
                                                    : (netItem.isCurrent ? "· Connected" : "saved")
                                                color: (netItem.isCurrent || netItem.isBusy) ? root.seal : root.sumi
                                                font.family: root.mono
                                                font.pixelSize: 9
                                            }

                                            // Signal Bars Icon (properly bottom-aligned inside fixed 11px container)
                                            Row {
                                                height: 11
                                                spacing: 1
                                                Layout.alignment: Qt.AlignVCenter
                                                Repeater {
                                                    model: 4
                                                    delegate: Rectangle {
                                                        required property int index
                                                        width: 2
                                                        height: 3 + index * 2
                                                        anchors.bottom: parent.bottom
                                                        radius: 1
                                                        color: (index / 4.0 <= netItem.modelData.signalStrength)
                                                            ? (netItem.isCurrent ? root.seal : root.ink)
                                                            : root.sep
                                                    }
                                                }
                                            }

                                            // Expand chevron
                                            Text {
                                                text: netItem.isSelected ? "⌄" : ">"
                                                font.family: root.mono
                                                font.pixelSize: 11
                                                color: (netItem.isCurrent || netItem.isSelected) ? root.seal : root.sumi
                                            }
                                        }

                                        MouseArea {
                                            id: rowHeaderMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (netItem.isSelected) {
                                                    root.selectedNetwork = null
                                                    root.passwordText = ""
                                                } else {
                                                    root.selectedNetwork = netItem.modelData
                                                    root.passwordText = ""
                                                    if (!netItem.isCurrent && !netItem.isKnown) {
                                                        Qt.callLater(() => pwdInput.forceActiveFocus())
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // A) Action Drawer for Connected OR Saved Networks (Connect / Disconnect / Forget)
                                    RowLayout {
                                        width: parent.width
                                        height: 26
                                        visible: netItem.isSelected && (netItem.isCurrent || netItem.isKnown)
                                        spacing: 6

                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 24
                                            radius: 4
                                            color: primaryActMa.containsMouse
                                                ? (netItem.isCurrent ? root.fillHover : Qt.lighter(root.seal, 1.08))
                                                : (netItem.isCurrent ? root.bg : root.seal)
                                            border.width: 1
                                            border.color: netItem.isCurrent ? root.sep : root.seal

                                            Text {
                                                anchors.centerIn: parent
                                                text: netItem.isCurrent ? "Disconnect" : "Connect"
                                                color: netItem.isCurrent ? root.ink : NexaUI.NexaColors.onPrimary
                                                font.family: root.mono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }

                                            MouseArea {
                                                id: primaryActMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (netItem.isCurrent) {
                                                        root.disconnectWifi(netItem.ssidName)
                                                    } else {
                                                        root.connectNetwork(netItem.modelData, "")
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            width: 68
                                            height: 24
                                            radius: 4
                                            color: forgetActMa.containsMouse
                                                ? Qt.rgba(0.9, 0.25, 0.25, 0.22)
                                                : root.bg
                                            border.width: 1
                                            border.color: forgetActMa.containsMouse
                                                ? NexaUI.NexaColors.error
                                                : root.sep

                                            Text {
                                                anchors.centerIn: parent
                                                text: "Forget"
                                                color: forgetActMa.containsMouse ? NexaUI.NexaColors.error : root.sumi
                                                font.family: root.mono
                                                font.pixelSize: 9
                                                font.weight: Font.Medium
                                            }

                                            MouseArea {
                                                id: forgetActMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.forgetWifi(netItem.ssidName)
                                            }
                                        }
                                    }

                                    // B) Password Drawer for Unsaved Networks
                                    RowLayout {
                                        width: parent.width
                                        height: 26
                                        visible: netItem.isSelected && !netItem.isCurrent && !netItem.isKnown
                                        spacing: 4

                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 24
                                            radius: 4
                                            color: root.bg
                                            border.color: pwdInput.activeFocus ? root.seal : root.sep
                                            border.width: 1

                                            TextInput {
                                                id: pwdInput
                                                anchors.fill: parent
                                                anchors.margins: 4
                                                verticalAlignment: TextInput.AlignVCenter
                                                echoMode: TextInput.Password
                                                color: root.ink
                                                font.family: root.mono
                                                font.pixelSize: 9
                                                clip: true
                                                onTextEdited: root.passwordText = text
                                                onAccepted: root.connectNetwork(netItem.modelData, pwdInput.text)
                                            }

                                            Text {
                                                anchors.left: parent.left
                                                anchors.leftMargin: 6
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: pwdInput.text.length === 0
                                                text: "Password (blank if open)…"
                                                color: root.sumi
                                                font.family: root.mono
                                                font.pixelSize: 9
                                            }
                                        }

                                        Rectangle {
                                            width: 52
                                            height: 24
                                            radius: 4
                                            color: joinMa.containsMouse ? Qt.lighter(root.seal, 1.08) : root.seal

                                            Text {
                                                anchors.centerIn: parent
                                                text: "Join"
                                                color: NexaUI.NexaColors.onPrimary
                                                font.family: root.mono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }

                                            MouseArea {
                                                id: joinMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.connectNetwork(netItem.modelData, pwdInput.text)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── 9. Connect to hidden network link ────────────────
                Item {
                    width: parent.width
                    height: 20
                    visible: root.wifiEnabled

                    Text {
                        anchors.centerIn: parent
                        text: "Connect to a hidden network"
                        color: hiddenMouse.containsMouse ? root.seal : root.sumi
                        font.family: root.mono
                        font.pixelSize: 10

                        MouseArea {
                            id: hiddenMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openNetworkSettings()
                        }
                    }
                }

                // ── 10. Bottom Action Button ─────────────────────────
                Rectangle {
                    width: parent.width
                    height: 30
                    radius: 6
                    color: netSetMouse.containsMouse ? root.fillHover : root.seal

                    Text {
                        anchors.centerIn: parent
                        text: "Network settings"
                        color: NexaUI.NexaColors.onPrimary
                        font.family: root.mono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        id: netSetMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openNetworkSettings()
                    }
                }
            }
        }
    }
}
