import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Bluetooth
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
        if (visible) updatePosition()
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
    WlrLayershell.namespace: "nexa-bluetooth"

    // ────────────────────────────────────────────────────────────
    // THEME COLORS & FONTS (Matching Ryoku qsbar 1:1)
    // ────────────────────────────────────────────────────────────
    readonly property color bg: NexaUI.NexaColors.surfaceContainerLow
    readonly property color cardBorder: NexaUI.NexaColors.border
    readonly property color ink: NexaUI.NexaColors.text
    readonly property color sumi: NexaUI.NexaColors.mutedText
    readonly property color sep: NexaUI.NexaColors.borderSubtle
    readonly property color fillIdle: NexaUI.NexaColors.surfaceContainerHigh
    readonly property color fillHover: NexaUI.NexaColors.surfaceContainerHighest
    readonly property color fillActive: NexaUI.NexaColors.primaryContainer
    readonly property color seal: NexaUI.NexaColors.primary
    readonly property string mono: NexaUI.NexaTypography.familyMono

    readonly property string nexad: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    // ────────────────────────────────────────────────────────────
    // STATE & BLUETOOTH
    // ────────────────────────────────────────────────────────────
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool btOn: adapter !== null && adapter.enabled
    readonly property bool scanning: btOn && adapter.discovering

    readonly property var allDevices: (btOn && Bluetooth.devices) ? Bluetooth.devices.values : []
    readonly property var devices: {
        var out = []
        for (var i = 0; i < allDevices.length; i++) {
            var d = allDevices[i]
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

    property string btBusyAddr: ""
    property string btBusyLabel: ""

    Process {
        id: btActionProc
        onExited: function(code) {
            root.btBusyAddr = ""
            root.btBusyLabel = ""
        }
    }

    function togglePower() {
        const next = !btOn
        if (adapter) adapter.enabled = next
        Quickshell.execDetached([root.nexad, "network", "bluetooth", next ? "on" : "off"])
    }

    function toggleScan() {
        if (!btOn) return
        const next = !scanning
        if (adapter) adapter.discovering = next
        Quickshell.execDetached([root.nexad, "network", "bluetooth", "scan", next ? "on" : "off"])
    }

    function activateDevice(device) {
        if (!device || !device.address || btActionProc.running) return
        root.btBusyAddr = device.address
        if (device.connected) {
            root.btBusyLabel = "Disconnecting…"
            btActionProc.command = [root.nexad, "network", "bluetooth", "disconnect", device.address]
        } else if (!device.paired && !device.bonded) {
            root.btBusyLabel = "Pairing…"
            btActionProc.command = [root.nexad, "network", "bluetooth", "pair", device.address]
        } else {
            root.btBusyLabel = "Connecting…"
            btActionProc.command = [root.nexad, "network", "bluetooth", "connect", device.address]
        }
        btActionProc.running = true
    }

    function openBtSettings() {
        root.visible = false
        Quickshell.execDetached([
            "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
            "ipc", "call", "settings", "openTab", "connections"
        ])
    }

    function deviceBatteryPercent(dev) {
        if (!dev || !dev.connected) return -1
        if (dev.batteryAvailable && dev.battery !== undefined && dev.battery !== null && dev.battery >= 0) {
            return dev.battery <= 1.0 ? Math.round(dev.battery * 100) : Math.round(dev.battery)
        }
        if (dev.batteryPercentage !== undefined && dev.batteryPercentage !== null && dev.batteryPercentage >= 0) {
            return Math.round(dev.batteryPercentage)
        }
        return -1
    }

    function batteryGlyph(pct) {
        if (pct >= 90) return "󰁹"
        if (pct >= 70) return "󰂀"
        if (pct >= 50) return "󰁾"
        if (pct >= 30) return "󰁼"
        if (pct >= 15) return "󰁺"
        return "󰂎"
    }

    function statusText(dev) {
        if (!dev) return "Available"
        if (root.btBusyAddr === dev.address && root.btBusyLabel.length > 0) return root.btBusyLabel
        if (dev.connected) return "Connected"
        if (dev.paired || dev.bonded) return "Paired"
        return "Available"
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
                spacing: 9

                // ── 1. Header: Bluetooth + Switch + [x] ──────────────
                Item {
                    width: parent.width
                    height: 24

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Bluetooth"
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 12
                        font.letterSpacing: 1.5
                        font.weight: Font.Medium
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        // Toggle Switch Pill
                        Rectangle {
                            width: 36
                            height: 20
                            radius: 10
                            color: root.btOn ? root.fillActive : root.fillIdle
                            border.color: root.btOn ? root.seal : root.sep
                            border.width: 1

                            Rectangle {
                                width: 14
                                height: 14
                                radius: 7
                                anchors.verticalCenter: parent.verticalCenter
                                x: root.btOn ? parent.width - width - 3 : 3
                                color: root.btOn ? root.seal : root.sumi

                                Behavior on x {
                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.togglePower()
                            }
                        }

                        // Close button
                        Text {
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
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 2. Scan Button ───────────────────────────────────
                Rectangle {
                    width: parent.width
                    height: 28
                    radius: 5
                    color: scanMouse.containsMouse ? root.fillHover : root.fillIdle
                    border.color: root.sep
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: root.scanning ? "Scanning…" : "Scan for devices"
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 10
                    }

                    MouseArea {
                        id: scanMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleScan()
                    }
                }

                // ── 3. Device List ───────────────────────────────────
                Flickable {
                    id: deviceFlick
                    width: parent.width
                    height: Math.min(deviceListCol.implicitHeight, 220)
                    contentHeight: deviceListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: deviceListCol
                        width: deviceFlick.width
                        spacing: 6

                        Repeater {
                            model: root.devices

                            delegate: Rectangle {
                                id: devItem
                                required property var modelData

                                width: deviceListCol.width
                                height: 48
                                radius: 6
                                color: devItem.modelData.connected ? root.fillActive : root.fillIdle
                                border.color: devItem.modelData.connected ? root.seal : root.sep
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 8

                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            width: parent.width
                                            text: devItem.modelData.name || devItem.modelData.deviceName || "Unknown device"
                                            color: root.ink
                                            font.family: root.mono
                                            font.pixelSize: 10
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Row {
                                            spacing: 4
                                            readonly property int btPct: root.deviceBatteryPercent(devItem.modelData)

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: root.statusText(devItem.modelData)
                                                color: devItem.modelData.connected ? root.seal : root.sumi
                                                font.family: root.mono
                                                font.pixelSize: 9
                                            }

                                            Text {
                                                visible: parent.btPct >= 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "·"
                                                color: root.sumi
                                                font.family: root.mono
                                                font.pixelSize: 9
                                            }

                                            Text {
                                                visible: parent.btPct >= 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: root.batteryGlyph(Math.max(0, parent.btPct))
                                                color: parent.btPct <= 20 ? NexaUI.NexaColors.error : root.seal
                                                font.family: NexaUI.NexaTypography.familyIcon
                                                font.pixelSize: 10
                                            }

                                            Text {
                                                visible: parent.btPct >= 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.btPct + "%"
                                                color: parent.btPct <= 20 ? NexaUI.NexaColors.error : root.ink
                                                font.family: root.mono
                                                font.pixelSize: 9
                                                font.weight: Font.Medium
                                            }
                                        }
                                    }

                                    // Connect / Disconnect button
                                    Rectangle {
                                        readonly property bool isBusy: root.btBusyAddr === devItem.modelData.address
                                        width: actText.implicitWidth + 16
                                        height: 24
                                        radius: 4
                                        opacity: btActionProc.running && !isBusy ? 0.5 : 1.0
                                        color: (devItem.modelData.connected || isBusy)
                                            ? root.fillIdle
                                            : (actMouse.containsMouse ? root.fillHover : root.seal)
                                        border.color: root.seal
                                        border.width: 1

                                        Text {
                                            id: actText
                                            anchors.centerIn: parent
                                            text: parent.isBusy
                                                ? root.btBusyLabel
                                                : (devItem.modelData.connected ? "Disconnect" : "Connect")
                                            color: (devItem.modelData.connected || parent.isBusy) ? root.ink : NexaUI.NexaColors.onPrimary
                                            font.family: root.mono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }

                                        MouseArea {
                                            id: actMouse
                                            anchors.fill: parent
                                            enabled: !btActionProc.running
                                            hoverEnabled: true
                                            cursorShape: btActionProc.running ? Qt.ArrowCursor : Qt.PointingHandCursor
                                            onClicked: root.activateDevice(devItem.modelData)
                                        }
                                    }
                                }
                            }
                        }

                        // Empty placeholder
                        Item {
                            width: parent.width
                            height: 36
                            visible: root.devices.length === 0

                            Text {
                                anchors.centerIn: parent
                                text: root.btOn ? "No Bluetooth devices found" : "Bluetooth is disabled"
                                color: root.sumi
                                font.family: root.mono
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                // ── 4. Bottom Button ─────────────────────────────────
                Rectangle {
                    width: parent.width
                    height: 30
                    radius: 6
                    color: btSetMouse.containsMouse ? root.fillHover : root.seal

                    Text {
                        anchors.centerIn: parent
                        text: "Bluetooth settings"
                        color: NexaUI.NexaColors.onPrimary
                        font.family: root.mono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        id: btSetMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openBtSettings()
                    }
                }
            }
        }
    }
}
