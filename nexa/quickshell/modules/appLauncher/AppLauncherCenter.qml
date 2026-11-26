import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-launcher"
    WlrLayershell.keyboardFocus: windowAlive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    focusable: true
    color: "transparent"

    property bool windowAlive: false
    visible: windowAlive

    function openLauncher() {
        windowAlive = true;
        launcherView.activate();
    }

    function closeLauncher() {
        windowAlive = false;
    }

    function toggleLauncher() {
        if (windowAlive) closeLauncher();
        else openLauncher();
    }

    // Scrim backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeLauncher()
        }
    }

    // Centered Launcher Card
    Rectangle {
        id: launcherFrame
        anchors.centerIn: parent
        width: Math.min(780, parent.width - 48)
        height: Math.min(640, parent.height - 80)
        radius: NexaUI.NexaTokens.nexaRounding > 0 ? NexaUI.NexaTokens.nexaRounding : NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true

        NexaUI.NexaShadow {
            targetItem: launcherFrame
            elevation: 3
            spread: 0.16
        }

        // Prevent clicks inside card from closing backdrop
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        AppLauncherIsland {
            id: launcherView
            anchors.fill: parent
            visible: root.windowAlive
            onRequestClose: root.closeLauncher()
        }
    }
}
