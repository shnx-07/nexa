import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../bar" as BarModule

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-power-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1

    readonly property string nexadBin:
        Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) card.forceActiveFocus();
    }

    function openAt(ax, ay) {
        anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
        anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        open = true;
        card.forceActiveFocus();
    }

    function close() { open = false; }

    function runPowerAction(action) {
        Quickshell.execDetached([root.nexadBin, "power", action]);
        root.close();
    }

    visible: root.open || card.opacity > 0.001

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    BarModule.PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    Rectangle {
        id: card
        width: 260
        height: col.implicitHeight + 28
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.open ? 1.0 : 0.0
        focus: root.open

        Keys.onEscapePressed: root.close()

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : (root.anchorX >= 0
                    ? Math.max(12, Math.min(parent.width - width - 12, Math.round(root.anchorX - width / 2)))
                    : parent.width - width - 16))
        y: Services.BarConfig.position === "bottom"
            ? (parent.height - height - root.barOffset) + (root.open ? 0 : 8)
            : ((Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
                ? (root.anchorY >= 0
                    ? Math.max(12, Math.min(parent.height - height - 12, Math.round(root.anchorY - height / 2)))
                    : 16)
                : root.barOffset - (root.open ? 0 : 8))

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        NexaUI.NexaShaderSubstrate { anchors.fill: parent; radius: parent.radius }

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: col
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                margins: 14
            }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Power"
                    font.family: NexaUI.NexaTypography.familyDisplay
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                    Layout.fillWidth: true
                }
                Rectangle {
                    width: 24; height: 24; radius: 6
                    color: closeMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        font.pixelSize: 11
                        color: NexaUI.NexaColors.mutedText
                    }
                    MouseArea {
                        id: closeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: NexaUI.NexaColors.borderSubtle
            }

            Repeater {
                model: [
                    { action: "lock",     label: "Lock Screen", icon: "󰌾", danger: false },
                    { action: "suspend",  label: "Suspend",     icon: "󰤄", danger: false },
                    { action: "logout",   label: "Log Out",     icon: "󰍃", danger: false },
                    { action: "reboot",   label: "Restart",     icon: "󰜉", danger: false },
                    { action: "shutdown", label: "Shut Down",   icon: "󰐥", danger: true  }
                ]

                delegate: Rectangle {
                    id: actionBtn
                    required property var modelData
                    property real holdProgress: 0.0
                    property bool holding: false
                    readonly property int holdDurationMs: 900

                    function cancelHold() {
                        holding = false;
                        holdAnim.stop();
                        holdProgress = 0.0;
                    }

                    Layout.fillWidth: true
                    height: 38
                    radius: 6
                    clip: true
                    color: rowMa.containsMouse
                        ? (modelData.danger
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.error, 0.14)
                            : NexaUI.NexaColors.surfaceContainerHigh)
                        : NexaUI.NexaColors.surfaceContainerLow
                    border.width: 1
                    border.color: (holding || rowMa.containsMouse)
                        ? (modelData.danger ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary)
                        : NexaUI.NexaColors.borderSubtle

                    Connections {
                        target: root
                        function onOpenChanged() {
                            if (!root.open) actionBtn.cancelHold();
                        }
                    }

                    // Hold progress fill
                    Rectangle {
                        anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
                        width: parent.width * actionBtn.holdProgress
                        color: actionBtn.modelData.danger
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.error, 0.30)
                            : NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.22)
                    }

                    NumberAnimation {
                        id: holdAnim
                        target: actionBtn
                        property: "holdProgress"
                        from: 0.0
                        to: 1.0
                        duration: actionBtn.holdDurationMs
                        easing.type: Easing.Linear
                        onFinished: {
                            if (actionBtn.holding && root.open) {
                                actionBtn.holding = false;
                                actionBtn.holdProgress = 0.0;
                                root.runPowerAction(actionBtn.modelData.action);
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Text {
                            text: actionBtn.modelData.icon
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 15
                            color: actionBtn.modelData.danger ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary
                        }
                        Text {
                            text: actionBtn.modelData.label
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: actionBtn.modelData.danger ? NexaUI.NexaColors.error : NexaUI.NexaColors.text
                            Layout.fillWidth: true
                        }
                        Text {
                            text: actionBtn.holding ? "Holding..." : "Hold"
                            visible: actionBtn.holding || rowMa.containsMouse
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            color: actionBtn.holding
                                ? (actionBtn.modelData.danger ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary)
                                : NexaUI.NexaColors.mutedText
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: {
                            actionBtn.holding = true;
                            actionBtn.holdProgress = 0.0;
                            holdAnim.restart();
                        }
                        onReleased: actionBtn.cancelHold()
                        onCanceled: actionBtn.cancelHold()
                        onExited: {
                            if (actionBtn.holding) actionBtn.cancelHold();
                        }
                    }
                }
            }
        }
    }
}
