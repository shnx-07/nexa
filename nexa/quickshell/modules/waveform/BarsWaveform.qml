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
        interval: 60000
        repeat: false
        onTriggered: root.waveformActive = false
    }

    visible: reveal > 0.005

    property real reveal: waveformActive ? 1.0 : 0.0
    Behavior on reveal {
        NumberAnimation {
            duration: NexaUI.NexaMotion.durationNormal
            easing.type: NexaUI.NexaMotion.decelerateEasing
        }
    }

    // Main GPU-shaded bars raised slightly above bottom edge
    ShaderVisualizer {
        id: mainBars
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: 42
            leftMargin: 0
            rightMargin: 0
        }
        height: parent.height * 0.65
        opacity: root.reveal * 0.90
        active: root.isPlaying
        continuous: false
        mirrored: false
        curve: 1.0
        alignment: "end"
        count: 64
        spacing: 10
        minLength: 3
        radiusRatio: 0.5
        rise: 0.65
        fall: root.isPlaying ? 0.35 : 0.06
        edgeFade: false
        tintStrength: 0.22
        color: NexaUI.NexaColors.primary
    }

    // Soft GPU Glow behind bars
    MultiEffect {
        anchors.fill: mainBars
        source: mainBars
        z: -1
        opacity: root.reveal * 0.65
        blurEnabled: true
        blur: 0.8
        blurMax: 28
        brightness: 0.2
    }

    // Mirrored reflection underneath
    ShaderVisualizer {
        anchors {
            left: mainBars.left
            right: mainBars.right
            top: mainBars.bottom
            topMargin: 2
        }
        height: 36
        opacity: root.reveal * 0.18
        active: root.isPlaying
        continuous: false
        mirrored: false
        curve: 1.0
        alignment: "start"
        count: 64
        spacing: 10
        minLength: 2
        radiusRatio: 0.5
        rise: 0.65
        fall: root.isPlaying ? 0.35 : 0.06
        edgeFade: false
        tintStrength: 0.10
        color: NexaUI.NexaColors.primary
    }
}
