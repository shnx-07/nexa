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
    WlrLayershell.keyboardFocus: openState ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    focusable: true
    color: "transparent"

    property bool openState: false
    property real reveal: openState ? 1.0 : 0.0

    Behavior on reveal {
        NumberAnimation {
            duration: root.openState ? NexaUI.NexaMotion.durationNormal : NexaUI.NexaMotion.durationFast
            easing.type: root.openState ? NexaUI.NexaMotion.emphasizedEasing : NexaUI.NexaMotion.accelerationEasing
        }
    }

    visible: reveal > 0.005

    function openLauncher() {
        openState = true
        Qt.callLater(() => launcherView.activate())
    }

    function closeLauncher() {
        openState = false
    }

    function toggleLauncher() {
        if (openState) closeLauncher()
        else openLauncher()
    }

    // Pure transparent click-outside catcher (NO fullscreen scrim, NO background blur)
    MouseArea {
        anchors.fill: parent
        enabled: root.openState
        onClicked: root.closeLauncher()
    }

    // Elevated floating shadow strictly under the launcher card
    NexaUI.NexaShadow {
        targetItem: launcherFrame
        elevation: 3
        spread: 0.15
    }

    // Modern Crisp Floating Launcher Frame
    Rectangle {
        id: launcherFrame
        anchors.centerIn: parent
        width: Math.min(860, parent.width - 48)
        height: Math.min(580, parent.height - 80)
        radius: NexaUI.NexaTokens.nexaRounding > 0
            ? Math.max(16, NexaUI.NexaTokens.nexaRounding)
            : 0
        color: NexaUI.MatugenColors.surface
        border.width: 1
        border.color: NexaUI.NexaColors.alpha(NexaUI.MatugenColors.on_surface, 0.14)
        clip: true
        opacity: root.reveal
        scale: 0.96 + 0.04 * root.reveal

        NexaUI.NexaShaderSubstrate {
            anchors.fill: parent
            radius: parent.radius
        }

        // Prevent clicks inside card from propagating to click-outside catcher
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        AppLauncherIsland {
            id: launcherView
            anchors.fill: parent
            visible: root.visible
            onRequestClose: root.closeLauncher()
        }

        // Subtle outer specular rim
        Rectangle {
            anchors.fill: parent
            radius: launcherFrame.radius
            color: "transparent"
            border.width: 1
            border.color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.22)
            enabled: false
            z: 50
        }
    }
}
