import QtQuick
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
        top: true
        bottom: true
        left: true
        right: true
    }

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

    readonly property real bassEnergy: {
        if (!root.isPlaying) return 0.0;
        const bars = Services.AudioVisualizer.bars || [];
        if (bars.length === 0) return 0.08;
        let sum = 0;
        const n = Math.min(8, bars.length);
        for (let i = 0; i < n; i++) sum += (bars[i] || 0);
        return Math.min(1.0, (sum / n) * 1.45);
    }

    property real smoothEnergy: 0.0
    Behavior on smoothEnergy {
        NumberAnimation {
            duration: root.isPlaying ? 90 : 500
            easing.type: Easing.OutCubic
        }
    }
    onBassEnergyChanged: smoothEnergy = bassEnergy

    // Left Edge Glow
    Rectangle {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: 70 + root.smoothEnergy * 130
        opacity: root.reveal * (0.14 + root.smoothEnergy * 0.58)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: NexaUI.NexaColors.primary }
            GradientStop { position: 0.45; color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.secondary, 0.35) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    // Right Edge Glow
    Rectangle {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 70 + root.smoothEnergy * 130
        opacity: root.reveal * (0.14 + root.smoothEnergy * 0.58)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.55; color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.secondary, 0.35) }
            GradientStop { position: 1.0; color: NexaUI.NexaColors.primary }
        }
    }

    // Subtle Bottom Edge Glow
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 48 + root.smoothEnergy * 85
        opacity: root.reveal * (0.10 + root.smoothEnergy * 0.45)
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.55; color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.secondary, 0.25) }
            GradientStop { position: 1.0; color: NexaUI.NexaColors.primary }
        }
    }
}
