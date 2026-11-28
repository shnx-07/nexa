import QtQuick

Canvas {
    id: root
    property var source: null
    property bool active: false
    property var channels: ["cpu", "memory", "gpu"]
    property var colors: ["#ffab40", "#80deea", "#ff80ab"]
    property bool fill: true
    property bool showGrid: false
    property real lineWidth: 1.5

    readonly property var cpuH: source ? (source.cpuHistory || []) : []
    readonly property var memH: source ? (source.memoryHistory || []) : []
    readonly property var gpuH: source ? (source.gpuHistory || []) : []

    onCpuHChanged: if (active) requestPaint()
    onMemHChanged: if (active) requestPaint()
    onGpuHChanged: if (active) requestPaint()
    onActiveChanged: if (active) requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        if (!source || width <= 0 || height <= 0) return;

        const series = [
            { data: cpuH, col: colors[0] || "#ffab40" },
            { data: memH, col: colors[1] || "#80deea" },
            { data: gpuH, col: colors[2] || "#ff80ab" }
        ];

        for (let s = 0; s < series.length; s++) {
            const arr = series[s].data;
            if (!arr || arr.length < 2) continue;
            const c = Qt.color(series[s].col);
            const r = Math.round(c.r * 255), g = Math.round(c.g * 255), b = Math.round(c.b * 255);
            const step = width / Math.max(1, arr.length - 1);

            ctx.beginPath();
            for (let i = 0; i < arr.length; i++) {
                const x = i * step;
                const y = height - 4 - (Math.max(0, Math.min(100, arr[i])) / 100.0) * (height - 8);
                if (i === 0) ctx.moveTo(x, y);
                else ctx.lineTo(x, y);
            }
            ctx.strokeStyle = "rgba(" + r + "," + g + "," + b + ",0.9)";
            ctx.lineWidth = root.lineWidth;
            ctx.stroke();

            if (root.fill) {
                ctx.lineTo(width, height);
                ctx.lineTo(0, height);
                ctx.closePath();
                ctx.fillStyle = "rgba(" + r + "," + g + "," + b + ",0.12)";
                ctx.fill();
            }
        }
    }
}
