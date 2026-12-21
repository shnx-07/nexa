import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-brightness-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    readonly property string nexadPath: Services.SystemState.nexadPath

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1
    property int brightnessPct: Services.SystemState.brightness !== undefined ? Services.SystemState.brightness : 100

    Connections {
        target: Services.SystemState
        function onBrightnessChanged() {
            root.brightnessPct = Services.SystemState.brightness;
        }
    }

    function refresh() {
        Services.SystemState.sync();
    }

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) {
            refresh();
            card.forceActiveFocus();
        }
    }

    function close() { open = false; }

    function setBrightness(pct) {
        brightnessPct = Math.max(1, Math.min(100, Math.round(pct)));
        Quickshell.execDetached([nexadPath, "brightness", "set", String(brightnessPct)]);
    }

    visible: root.open || card.opacity > 0.001

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    Rectangle {
        id: card
        width: 280
        height: col.implicitHeight + 32
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.open ? 1.0 : 0.0
        focus: root.open

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : (root.anchorX >= 0
                    ? Math.max(12, Math.min(parent.width - width - 12, Math.round(root.anchorX - width / 2)))
                    : Math.round((parent.width - width) / 2)))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? (root.anchorY >= 0
                ? Math.max(12, Math.min(parent.height - height - 12, Math.round(root.anchorY - height / 2)))
                : Math.round((parent.height - height) / 2))
            : (Services.BarConfig.position === "bottom"
                ? (parent.height - root.barOffset - height) + (root.open ? 0 : 8)
                : root.barOffset - (root.open ? 0 : 8))

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        NexaUI.NexaShadow { targetItem: card; elevation: 3; spread: 0.12 }
        NexaUI.NexaShaderSubstrate { anchors.fill: parent; radius: parent.radius }
        Keys.onEscapePressed: root.close()
        MouseArea { anchors.fill: parent; onClicked: {} }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Brightness"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 13; font.weight: Font.Medium
                    color: NexaUI.NexaColors.text; Layout.fillWidth: true
                }
                Text {
                    text: "✕"
                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 13
                    color: closeMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                    MouseArea { id: closeMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.close() }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35 }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.brightnessPct + "%"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 12; font.weight: Font.Medium
                color: NexaUI.NexaColors.text
            }

            // Rounded pill brightness slider
            Item {
                Layout.fillWidth: true
                height: 16
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 8
                    radius: 4
                    color: NexaUI.NexaColors.surfaceContainerHigh
                    Rectangle {
                        height: parent.height
                        radius: 4
                        width: Math.max(0, Math.min(parent.width, parent.width * (root.brightnessPct / 100.0)))
                        color: NexaUI.NexaColors.text
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    function emitAt(mx) {
                        const frac = Math.max(0.01, Math.min(1.0, mx / Math.max(1, width)));
                        root.setBrightness(Math.round(frac * 100));
                    }
                    onPressed: mouse => emitAt(mouse.x)
                    onPositionChanged: mouse => { if (pressed) emitAt(mouse.x); }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35 }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                NexaUI.NexaButton {
                    Layout.fillWidth: true
                    customHeight: 34
                    variant: "outline"
                    text: "- 5%"
                    onClicked: root.setBrightness(root.brightnessPct - 5)
                }

                NexaUI.NexaButton {
                    Layout.fillWidth: true
                    customHeight: 34
                    variant: "outline"
                    text: "+ 5%"
                    onClicked: root.setBrightness(root.brightnessPct + 5)
                }
            }
        }
    }
}
