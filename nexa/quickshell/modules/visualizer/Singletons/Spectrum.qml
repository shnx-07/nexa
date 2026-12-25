pragma Singleton
import QtQuick
import Quickshell
import "../../../services" as Services
import "." as VizCfg

Singleton {
    id: root

    property int placementHolds: 0
    property int visibleViews: 0
    readonly property bool active: (VizCfg.Config.enabled || root.placementHolds > 0 || root.visibleViews > 0) && VizCfg.Performance.visualizerResident
    readonly property int bars: VizCfg.Config.maxBars
    readonly property int fps: VizCfg.Config.fps

    property var _bufA: []
    property var _bufB: []
    property bool _flip: false
    property var levels: []

    readonly property bool analysing: root.active
        && (!VizCfg.Performance.visualizerFrozen || root.placementHolds > 0)

    function _update() {
        const src = Services.AudioVisualizer.bars || [];
        const n = Math.max(1, root.bars);
        root._flip = !root._flip;
        let out = root._flip ? root._bufA : root._bufB;
        if (!out || out.length !== n) {
            out = new Array(n).fill(0.0);
            if (root._flip) root._bufA = out;
            else root._bufB = out;
        }
        if (!root.analysing || src.length === 0) {
            out.fill(0.0);
        } else {
            const last = src.length - 1;
            for (let i = 0; i < n; i++) {
                const p = n > 1 ? (i / (n - 1)) * last : 0;
                const i0 = Math.floor(p);
                const i1 = Math.min(last, i0 + 1);
                const f = p - i0;
                out[i] = (src[i0] || 0) * (1 - f) + (src[i1] || 0) * f;
            }
        }
        root.levels = out;
    }

    onAnalysingChanged: root._update()
    onBarsChanged: root._update()
    Component.onCompleted: root._update()

    Connections {
        target: Services.AudioVisualizer
        function onFrameTick() {
            if (root.analysing) root._update();
        }
    }
    readonly property real energy: root.analysing ? (Services.AudioVisualizer.energy || 0) : 0
    readonly property bool silent: root.energy < 0.005
    readonly property bool running: root.analysing
}
