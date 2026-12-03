// pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI

Scope {
    id: root

    property bool active: false

    function showBadges() {
        root.active = true;
        hideTimer.restart();
    }

    function hideBadges() {
        hideTimer.stop();
        root.active = false;
    }

    Timer {
        id: hideTimer
        interval: 3200
        repeat: false
        onTriggered: root.active = false
    }

    IpcHandler {
        target: "displayIdentify"
        function show() { root.showBadges(); }
        function hide() { root.hideBadges(); }
        function toggle() {
            if (root.active) root.hideBadges();
            else root.showBadges();
        }
    }

    Variants {
        model: Quickshell.screens

        delegate: PanelWindow {
            id: win
            required property var modelData
            readonly property int screenIndex: Math.max(0, Quickshell.screens.indexOf(modelData))

            screen: modelData
            visible: root.active
            focusable: false
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Rectangle {
                id: badge
                anchors.centerIn: parent
                width: Math.max(250, badgeCol.implicitWidth + 56)
                height: badgeCol.implicitHeight + 40
                radius: 18
                color: Qt.rgba(NexaUI.NexaColors.surface.r, NexaUI.NexaColors.surface.g, NexaUI.NexaColors.surface.b, 0.92)
                border.width: 2
                border.color: NexaUI.NexaColors.primary

                scale: root.active ? 1.0 : 0.90
                opacity: root.active ? 1.0 : 0.0

                Behavior on scale {
                    NumberAnimation { duration: 180; easing.type: Easing.OutBack }
                }
                Behavior on opacity {
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }

                Column {
                    id: badgeCol
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: String(win.screenIndex + 1)
                        font.family: NexaUI.NexaTypography.familyDisplay
                        font.pixelSize: 54
                        font.weight: Font.Black
                        color: NexaUI.NexaColors.primary
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: win.modelData ? win.modelData.name : ("Display " + (win.screenIndex + 1))
                        font.family: NexaUI.NexaTypography.familyDisplay
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        color: NexaUI.NexaColors.text
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: win.modelData
                            ? (win.modelData.width + " \u00d7 " + win.modelData.height)
                            : ""
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 12
                        color: NexaUI.NexaColors.mutedText
                    }
                }
            }
        }
    }
}
