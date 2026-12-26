import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root
    width: 0
    height: 0
    visible: false

    property bool online: true
    readonly property string phase: internalPhase
    readonly property bool running: internalPhase === "latency"
                                    || internalPhase === "download"
                                    || internalPhase === "upload"
    readonly property string edgeCode: internalEdgeCode
    readonly property string countryCode: internalCountryCode
    readonly property real pingMs: internalPingMs
    readonly property real downloadMbps: internalDownloadMbps
    readonly property real uploadMbps: internalUploadMbps
    readonly property string errorText: internalErrorText

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    property string internalPhase: online ? "idle" : "offline"
    property string internalEdgeCode: ""
    property string internalCountryCode: ""
    property real internalPingMs: 0
    property real internalDownloadMbps: 0
    property real internalUploadMbps: 0
    property string internalErrorText: ""
    property bool userCancelled: false
    property bool sawTerminal: false

    function handleLine(line) {
        var raw = (line || "").trim()
        if (!raw) return
        try {
            var ev = JSON.parse(raw)
            if (ev.edge) internalEdgeCode = String(ev.edge).toUpperCase()
            if (ev.country) internalCountryCode = String(ev.country).toUpperCase()
            if (typeof ev.ping_ms === "number" && isFinite(ev.ping_ms)) internalPingMs = ev.ping_ms
            if (typeof ev.download_mbps === "number" && isFinite(ev.download_mbps)) internalDownloadMbps = ev.download_mbps
            if (typeof ev.upload_mbps === "number" && isFinite(ev.upload_mbps)) internalUploadMbps = ev.upload_mbps

            if (ev.phase === "error") {
                overallTimer.stop()
                sawTerminal = true
                internalErrorText = ev.error || "Speed test failed"
                internalPhase = "error"
            } else if (ev.phase === "success") {
                overallTimer.stop()
                sawTerminal = true
                internalErrorText = ""
                internalPhase = "success"
            } else if (ev.phase === "latency" || ev.phase === "download" || ev.phase === "upload") {
                internalPhase = ev.phase
            }
        } catch (e) {}
    }

    function start() {
        if (running) return
        if (!online) {
            internalPhase = "offline"
            internalErrorText = "Offline"
            return
        }

        userCancelled = false
        sawTerminal = false
        internalEdgeCode = ""
        internalCountryCode = ""
        internalPingMs = 0
        internalDownloadMbps = 0
        internalUploadMbps = 0
        internalErrorText = ""
        internalPhase = "latency"

        overallTimer.restart()
        speedProc.running = false
        speedProc.running = true
    }

    function cancel() {
        if (!running && !speedProc.running) return
        userCancelled = true
        sawTerminal = true
        overallTimer.stop()
        speedProc.running = false
        internalErrorText = ""
        internalPhase = "cancelled"
    }

    Process {
        id: speedProc
        command: [root.nexadBin, "network", "speedtest"]
        stdout: SplitParser {
            onRead: data => root.handleLine(data)
        }
        onExited: function(code) {
            overallTimer.stop()
            if (root.userCancelled || root.sawTerminal) return
            if (code !== 0) {
                root.internalErrorText = "Speed test failed"
                root.internalPhase = "error"
            } else if (root.internalDownloadMbps > 0 || root.internalUploadMbps > 0) {
                root.internalErrorText = ""
                root.internalPhase = "success"
            } else {
                root.internalErrorText = "No result returned"
                root.internalPhase = "error"
            }
        }
    }

    Timer {
        id: overallTimer
        interval: 90000
        repeat: false
        onTriggered: {
            root.sawTerminal = true
            speedProc.running = false
            root.internalErrorText = "Test timed out"
            root.internalPhase = "timeout"
        }
    }

    onOnlineChanged: {
        if (!online) {
            if (running || speedProc.running) {
                sawTerminal = true
                overallTimer.stop()
                speedProc.running = false
                internalErrorText = "Offline"
            }
            internalPhase = "offline"
        } else if (internalPhase === "offline") {
            internalErrorText = ""
            internalPhase = "idle"
        }
    }
}
