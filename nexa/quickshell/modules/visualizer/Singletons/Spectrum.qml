pragma Singleton
import QtQuick
import Quickshell
import "../../../services" as Services
import "." as VizCfg

Singleton {
    id: root

    readonly property bool active: VizCfg.Config.enabled && VizCfg.Performance.visualizerResident
    readonly property int bars: VizCfg.Config.maxBars
    readonly property int fps: VizCfg.Config.fps
    property int placementHolds: 0

    readonly property bool analysing: root.active
        && (!VizCfg.Performance.visualizerFrozen || root.placementHolds > 0)
    readonly property var levels: {
        const src = Services.AudioVisualizer.bars || [];
        const n = Math.max(1, root.bars);
        const out = new Array(n);
        if (!root.analysing || src.length === 0) {
            out.fill(0.0);
            return out;
        }
        const last = src.length - 1;
        for (let i = 0; i < n; i++) {
            const p = n > 1 ? (i / (n - 1)) * last : 0;
            const i0 = Math.floor(p);
            const i1 = Math.min(last, i0 + 1);
            const f = p - i0;
            out[i] = (src[i0] || 0) * (1 - f) + (src[i1] || 0) * f;
        }
        return out;
    }
    readonly property real energy: root.analysing ? (Services.AudioVisualizer.energy || 0) : 0
    readonly property bool silent: root.energy < 0.005
    readonly property bool running: root.analysing
}
