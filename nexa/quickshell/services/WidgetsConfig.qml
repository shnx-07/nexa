pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool locked: false
    property bool clockEnabled: true
    property int clockX: 80
    property int clockY: 80
    property bool calendarEnabled: true
    property int calendarX: 80
    property int calendarY: 270
    property bool waveformEnabled: true
    property string waveformStyle: "wave"

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/widgets.json"

    FileView {
        id: widgetsFile
        path: root.configPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                if (d.locked !== undefined) root.locked = !!d.locked;
                if (d.clockEnabled !== undefined) root.clockEnabled = !!d.clockEnabled;
                if (d.clockX !== undefined) root.clockX = Number(d.clockX);
                if (d.clockY !== undefined) root.clockY = Number(d.clockY);
                if (d.calendarEnabled !== undefined) root.calendarEnabled = !!d.calendarEnabled;
                if (d.calendarX !== undefined) root.calendarX = Number(d.calendarX);
                if (d.calendarY !== undefined) root.calendarY = Number(d.calendarY);
                if (d.waveformEnabled !== undefined) root.waveformEnabled = !!d.waveformEnabled;
                if (d.waveformStyle !== undefined) root.waveformStyle = String(d.waveformStyle);
            } catch (_) {}
        }
    }

    Timer {
        id: saveTimer
        interval: 200
        onTriggered: {
            widgetsFile.setText(JSON.stringify({
                locked: root.locked,
                clockEnabled: root.clockEnabled,
                clockX: root.clockX,
                clockY: root.clockY,
                calendarEnabled: root.calendarEnabled,
                calendarX: root.calendarX,
                calendarY: root.calendarY,
                waveformEnabled: root.waveformEnabled,
                waveformStyle: root.waveformStyle
            }, null, 2));
        }
    }

    function setLocked(v) { locked = v; saveTimer.restart(); }
    function setClockEnabled(v) { clockEnabled = v; saveTimer.restart(); }
    function setClockPos(x, y) { clockX = Math.round(x); clockY = Math.round(y); saveTimer.restart(); }
    function setCalendarEnabled(v) { calendarEnabled = v; saveTimer.restart(); }
    function setCalendarPos(x, y) { calendarX = Math.round(x); calendarY = Math.round(y); saveTimer.restart(); }
    function setWaveformEnabled(v) { waveformEnabled = v; saveTimer.restart(); }
    function setWaveformStyle(s) { waveformStyle = s; saveTimer.restart(); }
    function resetPositions() {
        clockX = 80; clockY = 80;
        calendarX = 80; calendarY = 270;
        saveTimer.restart();
    }
}
