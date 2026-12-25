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

    readonly property int autoCount: Math.max(16, Math.min(128, Math.round((mainBars.width > 0 ? mainBars.width : (Screen.width || 1920)) / 25.2)))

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
        height: parent.height * 0.65 + 36
        maxLength: parent.height * 0.65
        opacity: root.reveal * 0.92
        active: root.isPlaying
        rustShaped: true
        continuous: false
        mirrored: false
        curve: 0.75
        alignment: "end"
        count: root.autoCount
        spacing: 12
        minLength: 8
        radiusRatio: 0.5
        rise: 0.42
        fall: root.isPlaying ? 0.18 : 0.06
        edgeFade: false
        tintStrength: 0.18
        color: NexaUI.NexaColors.primary
    }

    // Soft GPU Glow behind bars
    MultiEffect {
        anchors.fill: mainBars
        source: mainBars
        z: -1
        visible: root.reveal > 0.01
        opacity: root.reveal * 0.34
        blurEnabled: true
        blur: 0.45
        blurMax: 16
        autoPaddingEnabled: false
        brightness: 0.0
    }

    // Mirrored reflection underneath
    ShaderVisualizer {
        anchors {
            left: mainBars.left
            right: mainBars.right
            top: mainBars.bottom
            topMargin: 2
        }
        height: 28
        opacity: root.reveal * 0.16
        active: root.isPlaying
        rustShaped: true
        continuous: false
        mirrored: false
        curve: 0.75
        alignment: "start"
        count: root.autoCount
        spacing: 12
        minLength: 4
        radiusRatio: 0.5
        rise: 0.42
        fall: root.isPlaying ? 0.18 : 0.06
        edgeFade: false
        tintStrength: 0.08
        color: NexaUI.NexaColors.primary
    }
}
