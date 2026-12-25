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

    ShaderVisualizer {
        id: mainWave
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: 42
        }
        height: parent.height * 0.65
        opacity: root.reveal * 0.88
        active: root.isPlaying
        rustShaped: true
        continuous: true
        mirrored: false
        curve: 1.0
        alignment: "end"
        count: 72
        rise: 0.55
        fall: root.isPlaying ? 0.30 : 0.06
        color: NexaUI.NexaColors.primary
    }

    MultiEffect {
        anchors.fill: mainWave
        source: mainWave
        z: -1
        visible: root.reveal > 0.01
        opacity: root.reveal * 0.55
        blurEnabled: true
        blur: 0.75
        blurMax: 24
        autoPaddingEnabled: false
        brightness: 0.2
    }

    ShaderVisualizer {
        anchors {
            left: mainWave.left
            right: mainWave.right
            top: mainWave.bottom
            topMargin: 2
        }
        height: 32
        opacity: root.reveal * 0.16
        active: root.isPlaying
        rustShaped: true
        continuous: true
        mirrored: false
        curve: 1.0
        alignment: "start"
        count: 72
        rise: 0.55
        fall: root.isPlaying ? 0.30 : 0.06
        color: NexaUI.NexaColors.primary
    }
}
