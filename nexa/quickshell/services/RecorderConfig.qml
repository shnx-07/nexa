pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property int framerate: 60
    property string framerateMode: "cfr" // "cfr", "vfr"
    property string quality: "very_high" // "medium", "high", "very_high", "ultra"
    property string rateControl: "quality" // "quality", "constant"
    property string maxResolution: "native" // "native", "1080p", "1440p", "4k"
    property string codec: "h264" // "h264", "hevc"
    property string encoder: "gpu" // "gpu", "cpu"
    property bool showCursor: true
    property string colorRange: "limited" // "limited", "full"
    property int keyframeInterval: 2
    property string container: "mp4" // "mp4", "mkv", "webm"
    property string saveDir: ""
    property string audioCodec: "opus" // "opus", "aac"
    property int audioBitrate: 0 // 0 = Auto
    property string snippingTool: "simple" // "simple", "nexashot"

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/recorder.json"

    FileView {
        id: recFile
        path: root.configPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                if (d.framerate !== undefined) root.framerate = Math.max(15, Math.min(240, Number(d.framerate) || 60));
                if (d.framerateMode) root.framerateMode = d.framerateMode;
                if (d.quality) root.quality = d.quality;
                if (d.rateControl) root.rateControl = d.rateControl;
                if (d.maxResolution) root.maxResolution = d.maxResolution;
                if (d.codec) root.codec = d.codec;
                if (d.encoder) root.encoder = d.encoder;
                if (d.showCursor !== undefined) root.showCursor = !!d.showCursor;
                if (d.colorRange) root.colorRange = d.colorRange;
                if (d.keyframeInterval !== undefined) root.keyframeInterval = Math.max(1, Math.min(10, Number(d.keyframeInterval) || 2));
                if (d.container) root.container = d.container;
                if (d.saveDir !== undefined) root.saveDir = String(d.saveDir || "");
                if (d.audioCodec) root.audioCodec = d.audioCodec;
                if (d.audioBitrate !== undefined) root.audioBitrate = Math.max(0, Number(d.audioBitrate) || 0);
                if (d.snippingTool === "nexashot" || d.snippingTool === "simple") root.snippingTool = d.snippingTool;
            } catch (_) {}
        }
    }

    Timer {
        id: saveTimer
        interval: 150
        onTriggered: {
            recFile.setText(JSON.stringify({
                framerate: root.framerate,
                framerateMode: root.framerateMode,
                quality: root.quality,
                rateControl: root.rateControl,
                maxResolution: root.maxResolution,
                codec: root.codec,
                encoder: root.encoder,
                showCursor: root.showCursor,
                colorRange: root.colorRange,
                keyframeInterval: root.keyframeInterval,
                container: root.container,
                saveDir: root.saveDir,
                audioCodec: root.audioCodec,
                audioBitrate: root.audioBitrate,
                snippingTool: root.snippingTool
            }, null, 2));
        }
    }

    function setProp(name, val) {
        root[name] = val;
        saveTimer.restart();
    }
}
