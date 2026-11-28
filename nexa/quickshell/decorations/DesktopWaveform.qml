import QtQuick
import Quickshell
import Quickshell.Wayland
import "../services" as Services
import "../NewNexaUI" as NexaUI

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
    implicitHeight: 220

    property string style: "wave" // "bars", "wave", "orb"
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
        interval: 3000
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

    Canvas {
        id: vizCanvas
        anchors.fill: parent
        opacity: root.reveal * 0.85

        readonly property var bars: Services.AudioVisualizer.bars || []
        onBarsChanged: if (root.visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const raw = vizCanvas.bars;
            const n = raw ? raw.length : 0;
            if (n === 0 || width <= 0 || height <= 0) return;

            const p = NexaUI.NexaColors.primary;
            const s = NexaUI.NexaColors.secondary;
            const pr = Math.round(p.r * 255), pg = Math.round(p.g * 255), pb = Math.round(p.b * 255);
            const sr = Math.round(s.r * 255), sg = Math.round(s.g * 255), sb = Math.round(s.b * 255);

            if (root.style === "wave") {
                const count = Math.min(48, n);
                const step = width / Math.max(1, count - 1);
                const grad = ctx.createLinearGradient(0, height * 0.25, 0, height);
                grad.addColorStop(0.0, "rgba(" + pr + "," + pg + "," + pb + ",0.55)");
                grad.addColorStop(0.6, "rgba(" + sr + "," + sg + "," + sb + ",0.22)");
                grad.addColorStop(1.0, "rgba(" + sr + "," + sg + "," + sb + ",0.0)");

                ctx.beginPath();
                ctx.moveTo(0, height);
                for (let i = 0; i < count; i++) {
                    const v = Math.max(0, Math.min(1, Number(raw[i]) || 0));
                    const x = i * step;
                    const y = height - (8 + v * (height * 0.72));
                    if (i === 0) {
                        ctx.lineTo(x, y);
                    } else {
                        const prevV = Math.max(0, Math.min(1, Number(raw[i - 1]) || 0));
                        const prevX = (i - 1) * step;
                        const prevY = height - (8 + prevV * (height * 0.72));
                        const cx = (prevX + x) * 0.5;
                        ctx.bezierCurveTo(cx, prevY, cx, y, x, y);
                    }
                }
                ctx.lineTo(width, height);
                ctx.closePath();
                ctx.fillStyle = grad;
                ctx.fill();

                ctx.strokeStyle = "rgba(" + pr + "," + pg + "," + pb + ",0.85)";
                ctx.lineWidth = 2;
                ctx.stroke();
            } else {
                const count = Math.min(48, n);
                const gap = 4;
                const barW = Math.max(4, Math.min(14, (width - 80 - (count - 1) * gap) / count));
                const totalW = count * barW + (count - 1) * gap;
                const startX = (width - totalW) * 0.5;

                const grad = ctx.createLinearGradient(0, height * 0.2, 0, height);
                grad.addColorStop(0.0, "rgba(" + pr + "," + pg + "," + pb + ",0.95)");
                grad.addColorStop(1.0, "rgba(" + sr + "," + sg + "," + sb + ",0.35)");
                ctx.fillStyle = grad;

                for (let i = 0; i < count; i++) {
                    const v = Math.max(0, Math.min(1, Number(raw[i]) || 0));
                    const bh = Math.max(4, 4 + v * (height * 0.75));
                    const x = startX + i * (barW + gap);
                    const y = height - bh;
                    ctx.beginPath();
                    ctx.roundedRect(x, y, barW, bh, barW / 2, barW / 2);
                    ctx.fill();
                }
            }
        }
    }
}
