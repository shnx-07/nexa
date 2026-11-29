import QtQuick
import Quickshell
import Quickshell.Io
import "../../services" as Services

QtObject {
    id: root
    property bool active: false
    property int samplePeriodMs: 1500
    property int historyLimit: 48
    property bool includeVirtualNetwork: false

    property real cpuPercent: Services.SystemState.cpuUsage || 0
    property real cpuTemp: Services.SystemState.cpuTemp || 0
    property real cpuFrequencyGhz: Services.SystemState.cpuFreqGhz || 0
    readonly property var coreLoads: []
    property real memoryPercent: Services.SystemState.memoryUsage || 0
    property real memoryUsedGiB: 0
    property real memoryTotalGiB: 0
    readonly property real memoryUsedBytes: memoryUsedGiB * 1073741824
    readonly property real memoryTotalBytes: memoryTotalGiB * 1073741824
    property real swapUsedGiB: 0
    readonly property real gpuPercent: Services.SystemState.gpuUsage || 0
    readonly property real gpuTemp: Services.SystemState.gpuTemp || 0
    property real networkRxBytesPerSec: 0
    property real networkTxBytesPerSec: 0
    readonly property real diskReadBytesPerSec: 0
    readonly property real diskWriteBytesPerSec: 0
    readonly property real batteryPercent: Services.SystemState.batteryPercentage || 0
    readonly property bool batteryCharging: Services.SystemState.batteryCharging || false
    property real loadAverage: 0
    property int uptimeSeconds: 0
    readonly property string userName: Quickshell.env("USER") || "user"
    property string hostName: "nexa"

    property var cpuHistory: []
    property var memoryHistory: []
    property var gpuHistory: []

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    property FileView _hostFile: FileView {
        path: "/etc/hostname"
        printErrors: false
        onLoaded: {
            const h = text().trim();
            if (h.length > 0) root.hostName = h;
        }
    }

    property FileView _uptimeFile: FileView {
        path: "/proc/uptime"
        printErrors: false
        onLoaded: {
            const secs = parseFloat((text().trim().split(/\s+/)[0]) || "0");
            if (!isNaN(secs)) root.uptimeSeconds = Math.floor(secs);
        }
    }

    property FileView _loadFile: FileView {
        path: "/proc/loadavg"
        printErrors: false
        onLoaded: {
            const load = parseFloat((text().trim().split(/\s+/)[0]) || "0");
            if (!isNaN(load)) root.loadAverage = load;
        }
    }

    property Process _pollProc: Process {
        command: [root.nexadBin, "system", "monitor", "current"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const snap = JSON.parse(text.trim());
                    if (snap.cpu_pct !== undefined) root.cpuPercent = Math.round(snap.cpu_pct);
                    if (snap.cpu_temp !== undefined) root.cpuTemp = snap.cpu_temp;
                    if (snap.cpu_freq_mhz !== undefined) root.cpuFrequencyGhz = snap.cpu_freq_mhz / 1000.0;
                    if (snap.ram_pct !== undefined) root.memoryPercent = Math.round(snap.ram_pct);
                    if (snap.ram_used_mb !== undefined) root.memoryUsedGiB = snap.ram_used_mb / 1024.0;
                    if (snap.ram_total_mb !== undefined) root.memoryTotalGiB = snap.ram_total_mb / 1024.0;
                    if (snap.swap_used_mb !== undefined) root.swapUsedGiB = snap.swap_used_mb / 1024.0;
                    if (snap.net_rx_kbps !== undefined) root.networkRxBytesPerSec = snap.net_rx_kbps * 1024.0;
                    if (snap.net_tx_kbps !== undefined) root.networkTxBytesPerSec = snap.net_tx_kbps * 1024.0;

                    function pushHist(arr, v) {
                        const next = arr.slice();
                        next.push(Math.max(0, Math.min(100, v)));
                        if (next.length > root.historyLimit) next.shift();
                        return next;
                    }
                    root.cpuHistory = pushHist(root.cpuHistory, root.cpuPercent);
                    root.memoryHistory = pushHist(root.memoryHistory, root.memoryPercent);
                    root.gpuHistory = pushHist(root.gpuHistory, root.gpuPercent);
                } catch (_) {}
            }
        }
    }

    property Timer _histTimer: Timer {
        interval: root.samplePeriodMs
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: {
            root._uptimeFile.reload();
            root._loadFile.reload();
            if (!root._pollProc.running) root._pollProc.running = true;
        }
    }
}
