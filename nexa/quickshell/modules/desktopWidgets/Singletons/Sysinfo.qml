pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property real cpu: 0.0
    property var cpuHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real memUsedGiB: 0.0
    property real tempC: 0.0

    property bool _active: false
    property real _prevTotal: 0
    property real _prevIdle: 0

    function setActive(owner, on) { _active = on }

    Process {
        id: proc
        command: ["bash", "-c", "head -n1 /proc/stat; awk '/MemTotal|MemAvailable/ {print $1,$2}' /proc/meminfo; t=0; for h in /sys/class/hwmon/hwmon*; do n=$(cat \"$h/name\" 2>/dev/null); if [ \"$n\" = 'k10temp' ] || [ \"$n\" = 'coretemp' ] || [ \"$n\" = 'zenpower' ] || [ \"$n\" = 'acpitz' ]; then t=$(cat \"$h/temp1_input\" 2>/dev/null || echo 0); [ \"$t\" -gt 0 ] 2>/dev/null && break; fi; done; [ \"$t\" -eq 0 ] 2>/dev/null && t=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0); echo \"$t\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = (this.text || "").trim().split("\n")
                if (lines.length < 3) return
                const cpuVals = lines[0].trim().split(/\s+/).slice(1).map(Number)
                if (cpuVals.length >= 4) {
                    const idle = cpuVals[3] + (cpuVals[4] || 0)
                    const total = cpuVals.reduce((a, b) => a + b, 0)
                    if (root._prevTotal > 0 && total > root._prevTotal) {
                        const val = Math.max(0, Math.min(1, 1 - (idle - root._prevIdle) / (total - root._prevTotal)))
                        root.cpu = val
                        const h = root.cpuHistory.slice(1)
                        h.push(val)
                        root.cpuHistory = h
                    }
                    root._prevTotal = total
                    root._prevIdle = idle
                }
                let memTotal = 0, memAvail = 0
                for (let i = 1; i < lines.length; i++) {
                    if (lines[i].startsWith("MemTotal:")) memTotal = parseInt(lines[i].split(/\s+/)[1]) || 0
                    else if (lines[i].startsWith("MemAvailable:")) memAvail = parseInt(lines[i].split(/\s+/)[1]) || 0
                }
                if (memTotal > 0) root.memUsedGiB = (memTotal - memAvail) / 1048576.0
                const rawT = parseInt(lines[lines.length - 1]) || 0
                if (rawT > 1000) root.tempC = rawT / 1000.0
            }
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root._active
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }
}
