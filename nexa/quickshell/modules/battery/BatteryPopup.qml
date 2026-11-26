import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../services" as Services
import "../../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    property Item anchorItem: null
    property real targetX: 0

    function updatePosition() {
        if (anchorItem) {
            try {
                let mapped = anchorItem.mapToItem(null, anchorItem.width / 2, 0)
                if (mapped && isFinite(mapped.x) && mapped.x > 0) {
                    root.targetX = mapped.x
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
    WlrLayershell.namespace: "nexa-battery"

    // ────────────────────────────────────────────────────────────
    // THEME COLORS & FONTS (Matching Ryoku 1:1)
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

    // Battery Telemetry
    readonly property int percent: Services.SystemState.batteryPercentage || 0
    readonly property bool charging: Services.SystemState.batteryCharging || false
    readonly property real watts: Services.SystemState.batteryWatts || 0
    readonly property real health: Services.SystemState.batteryHealth || 100
    readonly property int timeToFull: Services.SystemState.batteryTimeToFull || 0
    readonly property int timeToEmpty: Services.SystemState.batteryTimeToEmpty || 0

    property string powerProfile: "balanced" // "power-saver", "balanced", "performance"

    function statusText() {
        if (root.charging) return "Charging"
        if (root.percent >= 100) return "Full"
        return "Discharging"
    }

    function timeRemainingText() {
        let sec = root.charging ? root.timeToFull : root.timeToEmpty
        if (!sec || sec <= 0) return ""
        let h = Math.floor(sec / 3600)
        let m = Math.floor((sec % 3600) / 60)
        if (h > 0) return h + "h " + m + "m"
        return m + "m"
    }

    function setProfile(p) {
        root.powerProfile = p
        Quickshell.execDetached(["powerprofilesctl", "set", p])
    }

    function openPowerSettings() {
        root.visible = false
        Quickshell.execDetached([
            "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
            "ipc", "call", "settings", "openTab", "power"
        ])
    }

    // Dismiss on outside click
    MouseArea {
        anchors.fill: parent
        onClicked: root.visible = false
    }

    // ────────────────────────────────────────────────────────────
    // POPUP CARD
    // ────────────────────────────────────────────────────────────
    Item {
        id: cardContainer
        width: 300
        height: cardColumn.implicitHeight + 24

        readonly property real screenW: (root.screen && root.screen.width > 0) ? root.screen.width : (root.width > 100 ? root.width : 1920)

        x: {
            let tx = root.targetX > 0 ? root.targetX : (screenW - width - 12)
            return Math.round(Math.max(8, Math.min(tx - width / 2, screenW - width - 8)))
        }
        y: root.visible ? 38 : 30
        opacity: root.visible ? 1.0 : 0.0

        Behavior on y {
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        // Top pointer caret
        Rectangle {
            id: caret
            width: 12
            height: 12
            x: {
                let tx = root.targetX > 0 ? root.targetX : (cardContainer.x + cardContainer.width - 40)
                return Math.round(Math.max(16, Math.min(cardContainer.width - 28, tx - cardContainer.x - 6)))
            }
            y: 2
            rotation: 45
            color: root.bg
            border.color: root.cardBorder
            border.width: 1
            z: 2
        }

        Rectangle {
            x: caret.x - 2
            y: 6
            width: 16
            height: 6
            color: root.bg
            z: 3
        }

        // Card Body
        Rectangle {
            id: cardSurface
            anchors.fill: parent
            anchors.topMargin: 6
            radius: NexaUI.NexaTokens.radiusLg
            color: root.bg
            border.color: root.cardBorder
            border.width: 1
            clip: true

            MouseArea {
                anchors.fill: parent
                onClicked: {}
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
                        text: "Battery"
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

                // ── 2. Battery Meter ─────────────────────────────────
                Item {
                    width: parent.width
                    height: 30

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        text: root.percent + "%"
                        color: root.seal
                        font.family: root.mono
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 8
                        radius: 4
                        color: root.fillActive

                        Rectangle {
                            width: Math.max(0, Math.min(parent.width, parent.width * (root.percent / 100.0)))
                            height: parent.height
                            radius: 4
                            color: root.seal
                            Behavior on width { NumberAnimation { duration: 300 } }
                        }
                    }
                }

                // ── 3. Status Rows ───────────────────────────────────
                Column {
                    width: parent.width
                    spacing: 4

                    Row {
                        width: parent.width
                        Text { text: "Status"; color: root.sumi; font.family: root.mono; font.pixelSize: 10; width: parent.width * 0.45 }
                        Text { text: root.statusText(); color: root.charging ? root.seal : root.ink; font.family: root.mono; font.pixelSize: 10; font.weight: Font.Medium }
                    }

                    Row {
                        width: parent.width
                        visible: root.timeRemainingText() !== ""
                        Text { text: root.charging ? "Time to full" : "Time left"; color: root.sumi; font.family: root.mono; font.pixelSize: 10; width: parent.width * 0.45 }
                        Text { text: root.timeRemainingText(); color: root.ink; font.family: root.mono; font.pixelSize: 10 }
                    }

                    Row {
                        width: parent.width
                        visible: root.health > 0
                        Text { text: "Health"; color: root.sumi; font.family: root.mono; font.pixelSize: 10; width: parent.width * 0.45 }
                        Text { text: Math.round(root.health) + "%"; color: root.ink; font.family: root.mono; font.pixelSize: 10 }
                    }

                    Row {
                        width: parent.width
                        visible: root.watts > 0
                        Text { text: root.charging ? "Charge rate" : "Power draw"; color: root.sumi; font.family: root.mono; font.pixelSize: 10; width: parent.width * 0.45 }
                        Text { text: root.watts.toFixed(1) + " W"; color: root.ink; font.family: root.mono; font.pixelSize: 10 }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 4. Power Profile Mode ────────────────────────────
                Column {
                    width: parent.width
                    spacing: 5

                    Text {
                        text: "POWER MODE"
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 9
                        font.letterSpacing: 1
                    }

                    Row {
                        width: parent.width
                        height: 26
                        spacing: 4

                        Repeater {
                            model: [
                                { label: "Eco", value: "power-saver" },
                                { label: "Balanced", value: "balanced" },
                                { label: "Performance", value: "performance" }
                            ]

                            delegate: Rectangle {
                                id: profBtn
                                required property var modelData

                                width: Math.floor((parent.width - 8) / 3)
                                height: parent.height
                                radius: 5
                                readonly property bool active: root.powerProfile === modelData.value
                                color: active ? root.fillActive : (profMouse.containsMouse ? root.fillHover : root.fillIdle)
                                border.color: active ? root.seal : root.sep
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: profBtn.modelData.label
                                    color: profBtn.active ? root.seal : root.ink
                                    font.family: root.mono
                                    font.pixelSize: 9
                                    font.weight: profBtn.active ? Font.Bold : Font.Normal
                                }

                                MouseArea {
                                    id: profMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setProfile(profBtn.modelData.value)
                                }
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                // ── 5. Action Buttons ────────────────────────────────
                Row {
                    width: parent.width
                    height: 28
                    spacing: 6

                    Rectangle {
                        width: Math.floor((parent.width - 6) / 2)
                        height: parent.height
                        radius: 5
                        color: btopMouse.containsMouse ? root.fillHover : root.fillIdle
                        border.color: root.sep
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "Open btop"
                            color: root.ink
                            font.family: root.mono
                            font.pixelSize: 9
                        }

                        MouseArea {
                            id: btopMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.visible = false
                                Quickshell.execDetached(["kitty", "btop"])
                            }
                        }
                    }

                    Rectangle {
                        width: Math.floor((parent.width - 6) / 2)
                        height: parent.height
                        radius: 5
                        color: pwrSetMouse.containsMouse ? root.fillHover : root.seal

                        Text {
                            anchors.centerIn: parent
                            text: "Settings"
                            color: NexaUI.NexaColors.onPrimary
                            font.family: root.mono
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }

                        MouseArea {
                            id: pwrSetMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openPowerSettings()
                        }
                    }
                }
            }
        }
    }
}
