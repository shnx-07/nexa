pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property int gpuPct: 0
    property real gpuPowerW: 0
    property real gpuTempC: 0
    property real downBps: 0
    property real upBps: 0
    property var netDownHist: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var netUpHist: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real diskUsedGiB: 0
    property real diskTotalGiB: 0
    property real fanRpm: 0
    property real chargeRateW: 0

    property bool _active: false
    property real _prevRx: -1
    property real _prevTx: -1

    function setActive(owner, on) { _active = on }

    Process {
        id: proc
        command: ["bash", "-c", "awk 'NR>2 && $1!~/lo:/ {rx+=$2; tx+=$10} END{print rx+0, tx+0}' /proc/net/dev; df -B1 / | awk 'NR==2 {print $3, $2}'; gpct=$(cat /sys/class/drm/card*/device/gpu_busy_percent 2>/dev/null | head -n1); gtmp=0; gpwr=0; for h in /sys/class/hwmon/hwmon*; do if [ \"$(cat \"$h/name\" 2>/dev/null)\" = 'amdgpu' ]; then gtmp=$(cat \"$h/temp1_input\" 2>/dev/null || echo 0); gpwr=$(cat \"$h/power1_average\" \"$h/power1_input\" 2>/dev/null | head -n1); break; fi; done; fan=$(cat /sys/class/hwmon/hwmon*/fan*_input 2>/dev/null | awk '$1>0{print $1; exit}'); bpwr=$(cat /sys/class/power_supply/BAT*/power_now 2>/dev/null | head -n1); echo \"${gpct:-0} ${gpwr:-0} ${gtmp:-0} ${fan:-0} ${bpwr:-0}\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = (this.text || "").trim().split("\n")
                if (lines.length >= 1) {
                    const p = lines[0].trim().split(/\s+/).map(Number)
                    if (p.length >= 2) {
                        if (root._prevRx >= 0) {
                            root.downBps = Math.max(0, (p[0] - root._prevRx) / 2.0)
                            root.upBps = Math.max(0, (p[1] - root._prevTx) / 2.0)
                            const dh = root.netDownHist.slice(1); dh.push(root.downBps); root.netDownHist = dh
                            const uh = root.netUpHist.slice(1); uh.push(root.upBps); root.netUpHist = uh
                        }
                        root._prevRx = p[0]; root._prevTx = p[1]
                    }
                }
                if (lines.length >= 2) {
                    const d = lines[1].trim().split(/\s+/).map(Number)
                    if (d.length >= 2) {
                        root.diskUsedGiB = d[0] / 1073741824.0
                        root.diskTotalGiB = d[1] / 1073741824.0
                    }
                }
                if (lines.length >= 3) {
                    const s = lines[2].trim().split(/\s+/).map(Number)
                    if (s.length >= 5) {
                        root.gpuPct = Math.round(s[0] || 0)
                        root.gpuPowerW = (s[1] || 0) / 1000000.0
                        root.gpuTempC = (s[2] || 0) / 1000.0
                        root.fanRpm = s[3] || 0
                        root.chargeRateW = (s[4] || 0) / 1000000.0
                    }
                }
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
