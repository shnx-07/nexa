import QtQuick
import "../../services" as Services
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    property bool active: false
    property bool rustShaped: false
    property bool continuous: false
    property bool vertical: false
    property string alignment: "end" // "start" | "center" | "end"
    property int count: 64
    property color color: NexaUI.NexaColors.primary
    property real gain: 1.0

    property bool mirrored: false
    property real curve: 0.75
    property bool interpolate: true
    property real threshold: 0.015
    property real gamma: 1.05

    property real rise: 0.45
    property real fall: 0.20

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
    readonly property int _srcLen: Math.max(1, root.sourceBars.length || 48)

    // Pre-allocated reusable buffers (zero per-frame GC allocations)
    property var _mappedBuf: new Array(128).fill(0.0)
    property var _targetBuf: new Array(128).fill(0.0)
    property var _curBuf: new Array(128).fill(0.0)
    property int _matrixCount: Math.ceil(levelCount / 16)

    readonly property var sourceMap: {
        const n = root.levelCount;
        const srcLen = root._srcLen;
        const half = (n - 1) / 2;
        const ring = root.continuous && root.ringRadius > 0;
        const map = new Array(n);
        for (let i = 0; i < n; i++) {
            const norm = ring
                ? Math.abs(i - n / 2) / (n / 2)
                : (root.mirrored ? (half > 0 ? Math.abs(i - half) / half : 0) : i / (n - 1));
            const pos = Math.pow(norm, root.curve) * (srcLen - 1);
            const idx0 = Math.floor(pos);
            map[i] = { idx0: idx0, idx1: Math.min(srcLen - 1, idx0 + 1), frac: root.interpolate ? pos - idx0 : 0 };
        }
        return map;
    }

    readonly property var waveEdge: {
        const n = root.levelCount;
        const edges = new Array(n);
        for (let i = 0; i < n; i++) {
            const edge = Math.min(1.0, Math.sin((i / (n - 1)) * Math.PI) * 2.0);
            edges[i] = edge * edge * (3.0 - 2.0 * edge);
        }
        return edges;
    }

    property bool settling: false

    function updateTargetsInPlace() {
        const map = root.sourceMap;
        const mapped = root._mappedBuf;
        const target = root._targetBuf;
        if (!map || !mapped || !target) return;
        const n = map.length;
        const src = root.active ? root.sourceBars : null;

        if (!src || src.length === 0) {
            for (let i = 0; i < n; i++) {
                mapped[i] = 0.0;
                target[i] = 0.0;
            }
            root.settling = true;
            return;
        }

        const thr = root.threshold;
        const gam = root.gamma;
        const gainVal = root.gain;
        const invThr = 1.0 / (1.0 - thr);
        const preShaped = root.rustShaped;

        if (preShaped) {
            // Fast path: threshold, gamma, and spatial smoothing already computed in Rust
            for (let i = 0; i < n; i++) {
                const m = map[i];
                const v0 = src[m.idx0] || 0.0;
                const v1 = src[m.idx1] || 0.0;
                const v = (v0 + (v1 - v0) * m.frac) * gainVal;
                mapped[i] = v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
            }
            if (root.continuous) {
                const edges = root.waveEdge;
                const ring = root.ringRadius > 0;
                for (let i = 0; i < n; i++) {
                    target[i] = mapped[i] * (ring ? 1.0 : edges[i]);
                }
            } else {
                for (let i = 0; i < n; i++) {
                    target[i] = mapped[i];
                }
            }
            root.settling = true;
            return;
        }

        for (let i = 0; i < n; i++) {
            const m = map[i];
            const v0 = src[m.idx0] || 0.0;
            const v1 = src[m.idx1] || 0.0;
            const raw = Math.min(1.0, (v0 + (v1 - v0) * m.frac) * gainVal);
            const val = raw < thr ? 0.0 : Math.pow((raw - thr) * invThr, gam);
            mapped[i] = val < 0.0 ? 0.0 : (val > 1.0 ? 1.0 : val);
        }

        if (root.continuous) {
            const edges = root.waveEdge;
            const ring = root.ringRadius > 0;
            const side = ring ? 0.14 : 0.25;
            const centerW = 1.0 - 2.0 * side;
            for (let i = 0; i < n; i++) {
                const prev = i > 0 ? mapped[i - 1] : (ring ? mapped[n - 1] : mapped[i]);
                const next = i < n - 1 ? mapped[i + 1] : (ring ? mapped[0] : mapped[i]);
                target[i] = (prev * side + mapped[i] * centerW + next * side) * (ring ? 1.0 : edges[i]);
            }
        } else {
            for (let i = 0; i < n; i++) {
                const prev = i > 0 ? mapped[i - 1] : mapped[i];
                const next = i < n - 1 ? mapped[i + 1] : mapped[i];
                target[i] = prev * 0.12 + mapped[i] * 0.76 + next * 0.12;
            }
        }

        root.settling = true;
    }

    onActiveChanged: updateTargetsInPlace()
    onContinuousChanged: updateTargetsInPlace()
    onGainChanged: updateTargetsInPlace()
    onLevelCountChanged: updateTargetsInPlace()

    Connections {
        target: Services.AudioVisualizer
        function onFrameTick() {
            root.updateTargetsInPlace();
        }
    }

    function uploadLevels(v) {
        const mats = root._matrixCount;
        if (mats > 0) effect.levels0 = Qt.matrix4x4(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11], v[12], v[13], v[14], v[15]);
        if (mats > 1) effect.levels1 = Qt.matrix4x4(v[16], v[17], v[18], v[19], v[20], v[21], v[22], v[23], v[24], v[25], v[26], v[27], v[28], v[29], v[30], v[31]);
        if (mats > 2) effect.levels2 = Qt.matrix4x4(v[32], v[33], v[34], v[35], v[36], v[37], v[38], v[39], v[40], v[41], v[42], v[43], v[44], v[45], v[46], v[47]);
        if (mats > 3) effect.levels3 = Qt.matrix4x4(v[48], v[49], v[50], v[51], v[52], v[53], v[54], v[55], v[56], v[57], v[58], v[59], v[60], v[61], v[62], v[63]);
        if (mats > 4) effect.levels4 = Qt.matrix4x4(v[64], v[65], v[66], v[67], v[68], v[69], v[70], v[71], v[72], v[73], v[74], v[75], v[76], v[77], v[78], v[79]);
        if (mats > 5) effect.levels5 = Qt.matrix4x4(v[80], v[81], v[82], v[83], v[84], v[85], v[86], v[87], v[88], v[89], v[90], v[91], v[92], v[93], v[94], v[95]);
        if (mats > 6) effect.levels6 = Qt.matrix4x4(v[96], v[97], v[98], v[99], v[100], v[101], v[102], v[103], v[104], v[105], v[106], v[107], v[108], v[109], v[110], v[111]);
        if (mats > 7) effect.levels7 = Qt.matrix4x4(v[112], v[113], v[114], v[115], v[116], v[117], v[118], v[119], v[120], v[121], v[122], v[123], v[124], v[125], v[126], v[127]);
    }

    Component.onCompleted: {
        uploadLevels(root._curBuf);
        updateTargetsInPlace();
    }

    FrameAnimation {
        running: root.settling && root.visible
        onTriggered: {
            const n = root.levelCount;
            const target = root._targetBuf;
            const cur = root._curBuf;
            const dtRatio = Math.min(3.0, Math.max(0.1, frameTime / 0.016667));
            const r = 1.0 - Math.pow(1.0 - root.rise, dtRatio);
            const f = 1.0 - Math.pow(1.0 - root.fall, dtRatio);
            let moving = false;
            let sum = 0.0;

            for (let i = 0; i < n; i++) {
                const t = target[i];
                let c = cur[i];
                const diff = t - c;
                if (diff > 0.0002 || diff < -0.0002) {
                    c += diff * (diff > 0.0 ? r : f);
                    moving = true;
                } else {
                    c = t;
                }
                cur[i] = c;
                sum += c;
            }

            root.energy = sum / n;
            root.uploadLevels(cur);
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
