import QtQuick
import "../../services" as Services
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    property bool active: false
    property bool continuous: false
    property bool vertical: false
    property string alignment: "end" // "start" | "center" | "end"
    property int count: 64
    property color color: NexaUI.NexaColors.primary
    property real gain: 1.0

    property bool mirrored: true
    property real curve: 1.25
    property bool interpolate: true
    property real threshold: 0.03
    property real gamma: 1.15

    property real rise: 0.65
    property real fall: 0.35

    property real maxLength: vertical ? width : height
    property real spacing: 4
    property real minLength: 2
    property real radiusRatio: 0.5
    property real opacityBase: 1.0
    property real opacityRange: 0.0
    property bool edgeFade: false
    property real tintStrength: 0.25
    property real ringRadius: 0.0
    property real ringBarWidth: 4
    property real energy: 0.0

    readonly property int levelCount: Math.max(2, Math.min(128, count))
    readonly property var sourceBars: Services.AudioVisualizer.bars || []

    readonly property var sourceMap: {
        const n = root.levelCount;
        const srcLen = Math.max(1, root.sourceBars.length || 48);
        const half = (n - 1) / 2;
        const ring = root.continuous && root.ringRadius > 0;
        const map = [];
        for (let i = 0; i < n; i++) {
            const norm = ring
                ? Math.abs(i - n / 2) / (n / 2)
                : (root.mirrored ? (half > 0 ? Math.abs(i - half) / half : 0) : i / (n - 1));
            const pos = Math.pow(norm, root.curve) * (srcLen - 1);
            const idx0 = Math.floor(pos);
            map.push({ idx0: idx0, idx1: Math.min(srcLen - 1, idx0 + 1), frac: root.interpolate ? pos - idx0 : 0 });
        }
        return map;
    }

    readonly property var waveEdge: {
        const n = root.levelCount;
        const edges = [];
        for (let i = 0; i < n; i++) {
            const edge = Math.min(1.0, Math.sin((i / (n - 1)) * Math.PI) * 2.0);
            edges.push(edge * edge * (3.0 - 2.0 * edge));
        }
        return edges;
    }

    function mapLevels(source) {
        const map = root.sourceMap;
        const out = new Array(map.length).fill(0.0);
        if (!source || source.length === 0) return out;

        const thr = root.threshold;
        const gam = root.gamma;
        for (let i = 0; i < map.length; i++) {
            const v0 = source[map[i].idx0] || 0.0;
            const v1 = source[map[i].idx1] || 0.0;
            const raw = Math.min(1.0, (v0 + (v1 - v0) * map[i].frac) * root.gain);
            const val = raw < thr ? 0.0 : Math.pow((raw - thr) / (1 - thr), gam);
            out[i] = Math.max(0.0, Math.min(1.0, val));
        }
        return out;
    }

    function shapeWave(levels) {
        const edges = root.waveEdge;
        const n = levels.length;
        const ring = root.ringRadius > 0;
        const out = [];
        for (let i = 0; i < n; i++) {
            const prev = i > 0 ? levels[i - 1] : (ring ? levels[n - 1] : levels[i]);
            const next = i < n - 1 ? levels[i + 1] : (ring ? levels[0] : levels[i]);
            const side = ring ? 0.14 : 0.25;
            out.push((prev * side + levels[i] * (1 - 2 * side) + next * side) * (ring ? 1.0 : edges[i]));
        }
        return out;
    }

    readonly property var targets: {
        const src = root.active ? root.sourceBars : null;
        const out = mapLevels(src);
        return root.continuous ? shapeWave(out) : out;
    }

    property var currentLevels: []
    property bool settling: false

    onTargetsChanged: settling = true

    function packLevels(v, o) {
        const m = [];
        for (let k = 0; k < 16; k++) m.push(v[o + k] || 0.0);
        return Qt.matrix4x4(m);
    }

    function uploadLevels(v) {
        for (let m = 0; m < Math.ceil(v.length / 16); m++) {
            effect["levels" + m] = packLevels(v, m * 16);
        }
    }

    Component.onCompleted: {
        uploadLevels(new Array(128).fill(0.0));
        settling = true;
    }

    FrameAnimation {
        running: root.settling && root.visible
        onTriggered: {
            const target = root.targets;
            const cur = root.currentLevels;
            const r = 1 - Math.pow(1 - root.rise, frameTime / 0.016);
            const f = 1 - Math.pow(1 - root.fall, frameTime / 0.016);
            const next = new Array(target.length);
            let moving = false;
            let sum = 0.0;

            for (let i = 0; i < target.length; i++) {
                const t = target[i];
                let c = cur[i] || 0.0;
                if (Math.abs(t - c) > 0.001) {
                    c += (t - c) * (t > c ? r : f);
                    moving = true;
                } else {
                    c = t;
                }
                next[i] = c;
                sum += c;
            }

            root.currentLevels = next;
            root.energy = next.length > 0 ? sum / next.length : 0.0;
            root.uploadLevels(next);
            if (!moving) root.settling = false;
        }
    }

    ShaderEffect {
        id: effect
        anchors.fill: parent

        property matrix4x4 levels0
        property matrix4x4 levels1
        property matrix4x4 levels2
        property matrix4x4 levels3
        property matrix4x4 levels4
        property matrix4x4 levels5
        property matrix4x4 levels6
        property matrix4x4 levels7
        property color color: root.color
        property vector2d itemSize: Qt.vector2d(width, height)
        property real count: root.levelCount
        property real vertical: root.vertical ? 1.0 : 0.0
        property real alignment: root.alignment === "start" ? 0.0 : (root.alignment === "center" ? 1.0 : 2.0)
        property real maxLength: root.maxLength
        property real spacing: root.spacing
        property real minLength: root.minLength
        property real radiusRatio: root.radiusRatio
        property real opacityBase: root.opacityBase
        property real opacityRange: root.opacityRange
        property real edgeFade: root.edgeFade ? 1.0 : 0.0
        property real ringRadius: root.ringRadius
        property real ringBarWidth: root.ringBarWidth
        property real tintStrength: root.tintStrength

        fragmentShader: Qt.resolvedUrl("../../shaders/waveform/" + (root.continuous ? (root.ringRadius > 0 ? "visualizer_ring_wave" : "visualizer_wave") : "visualizer_bars") + ".frag.qsb")
    }
}
