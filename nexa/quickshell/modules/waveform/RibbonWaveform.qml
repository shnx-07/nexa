import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "../../services" as Services
import "../../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    WlrLayershell.layer: WlrLayer.Bottom
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region {}

    anchors {
        bottom: true
        left: true
        right: true
    }
    implicitHeight: Math.round((Screen.height || 1080) * 0.28)

    readonly property bool isPlaying: Services.Media.isPlaying
    property bool waveformActive: isPlaying
    onIsPlayingChanged: {
        if (isPlaying) {
            stopDelayTimer.stop();
            waveformActive = true;
        } else {
            stopDelayTimer.restart();
        }
    }
    Timer {
        id: stopDelayTimer
        interval: 6000
        repeat: false
        onTriggered: root.waveformActive = false
    }

    visible: reveal > 0.005

    property real reveal: waveformActive ? 1.0 : 0.0
    Behavior on reveal {
        NumberAnimation {
            duration: root.waveformActive ? NexaUI.NexaMotion.durationSlow : NexaUI.NexaMotion.durationNormal
            easing.type: root.waveformActive ? NexaUI.NexaMotion.decelerateEasing : Easing.InOutCubic
        }
    }

    // Trailing secondary silk layer
    ShaderVisualizer {
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: 42
        }
        height: parent.height * 0.72
        opacity: root.reveal * 0.42
        active: root.isPlaying
        rustShaped: true
        continuous: true
        mirrored: true
        curve: 1.35
        alignment: "end"
        count: 48
        rise: 0.38
        fall: root.isPlaying ? 0.14 : 0.04
        color: NexaUI.NexaColors.secondary
    }

    // Primary flowing silk ribbon
    ShaderVisualizer {
        id: primaryRibbon
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: 42
        }
        height: parent.height * 0.62
        opacity: root.reveal * 0.88
        active: root.isPlaying
        rustShaped: true
        continuous: true
        mirrored: true
        curve: 1.15
        alignment: "end"
        count: 56
        rise: 0.50
        fall: root.isPlaying ? 0.24 : 0.06
        color: NexaUI.NexaColors.primary
    }

    MultiEffect {
        anchors.fill: primaryRibbon
        source: primaryRibbon
        z: -1
        visible: root.reveal > 0.01
        opacity: root.reveal * 0.60
        blurEnabled: true
        blur: 0.85
        blurMax: 28
        autoPaddingEnabled: false
        brightness: 0.22
    }
}
