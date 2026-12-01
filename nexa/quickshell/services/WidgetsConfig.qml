pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool locked: false
    property bool showSizeOptions: true
    property bool clockEnabled: true
    property int clockX: 80
    property int clockY: 80
    property real clockScale: 1.0
    property bool calendarEnabled: true
    property int calendarX: 80
    property int calendarY: 270
    property real calendarScale: 1.0
    property bool waveformEnabled: true
    property string waveformStyle: "wave"

    property bool musicEnabled: false
    property int musicX: 80
    property int musicY: 570
    property real musicScale: 1.0
    property bool aioEnabled: false
    property int aioX: 420
    property int aioY: 80
    property real aioScale: 0.75
    property bool statsEnabled: false
    property int statsX: 1180
    property int statsY: 80
    property real statsScale: 0.78
    property bool weatherEnabled: false
    property int weatherX: 420
    property int weatherY: 320
    property real weatherScale: 1.0
    property bool notesEnabled: false
    property int notesX: 1180
    property int notesY: 340
    property real notesScale: 1.0
    property bool dayProgressEnabled: false
    property int dayProgressX: 880
    property int dayProgressY: 80
    property real dayProgressScale: 1.0

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/widgets.json"

    FileView {
        id: widgetsFile
        path: root.configPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                if (d.locked !== undefined) root.locked = !!d.locked;
                if (d.showSizeOptions !== undefined) root.showSizeOptions = !!d.showSizeOptions;
                if (d.clockEnabled !== undefined) root.clockEnabled = !!d.clockEnabled;
                if (d.clockX !== undefined) root.clockX = Number(d.clockX);
                if (d.clockY !== undefined) root.clockY = Number(d.clockY);
                if (d.clockScale !== undefined) root.clockScale = Number(d.clockScale);
                if (d.calendarEnabled !== undefined) root.calendarEnabled = !!d.calendarEnabled;
                if (d.calendarX !== undefined) root.calendarX = Number(d.calendarX);
                if (d.calendarY !== undefined) root.calendarY = Number(d.calendarY);
                if (d.calendarScale !== undefined) root.calendarScale = Number(d.calendarScale);
                if (d.waveformEnabled !== undefined) root.waveformEnabled = !!d.waveformEnabled;
                if (d.waveformStyle !== undefined) root.waveformStyle = String(d.waveformStyle);
                if (d.musicEnabled !== undefined) root.musicEnabled = !!d.musicEnabled;
                if (d.musicX !== undefined) root.musicX = Number(d.musicX);
                if (d.musicY !== undefined) root.musicY = Number(d.musicY);
                if (d.musicScale !== undefined) root.musicScale = Number(d.musicScale);
                if (d.aioEnabled !== undefined) root.aioEnabled = !!d.aioEnabled;
                if (d.aioX !== undefined) root.aioX = Number(d.aioX);
                if (d.aioY !== undefined) root.aioY = Number(d.aioY);
                if (d.aioScale !== undefined) root.aioScale = Number(d.aioScale);
                if (d.statsEnabled !== undefined) root.statsEnabled = !!d.statsEnabled;
                if (d.statsX !== undefined) root.statsX = Number(d.statsX);
                if (d.statsY !== undefined) root.statsY = Number(d.statsY);
                if (d.statsScale !== undefined) root.statsScale = Number(d.statsScale);
                if (d.weatherEnabled !== undefined) root.weatherEnabled = !!d.weatherEnabled;
                if (d.weatherX !== undefined) root.weatherX = Number(d.weatherX);
                if (d.weatherY !== undefined) root.weatherY = Number(d.weatherY);
                if (d.weatherScale !== undefined) root.weatherScale = Number(d.weatherScale);
                if (d.notesEnabled !== undefined) root.notesEnabled = !!d.notesEnabled;
                if (d.notesX !== undefined) root.notesX = Number(d.notesX);
                if (d.notesY !== undefined) root.notesY = Number(d.notesY);
                if (d.notesScale !== undefined) root.notesScale = Number(d.notesScale);
                if (d.dayProgressEnabled !== undefined) root.dayProgressEnabled = !!d.dayProgressEnabled;
                if (d.dayProgressX !== undefined) root.dayProgressX = Number(d.dayProgressX);
                if (d.dayProgressY !== undefined) root.dayProgressY = Number(d.dayProgressY);
                if (d.dayProgressScale !== undefined) root.dayProgressScale = Number(d.dayProgressScale);
            } catch (_) {}
        }
    }

    Timer {
        id: saveTimer
        interval: 200
        onTriggered: {
            widgetsFile.setText(JSON.stringify({
                locked: root.locked,
                showSizeOptions: root.showSizeOptions,
                clockEnabled: root.clockEnabled,
                clockX: root.clockX,
                clockY: root.clockY,
                clockScale: root.clockScale,
                calendarEnabled: root.calendarEnabled,
                calendarX: root.calendarX,
                calendarY: root.calendarY,
                calendarScale: root.calendarScale,
                waveformEnabled: root.waveformEnabled,
                waveformStyle: root.waveformStyle,
                musicEnabled: root.musicEnabled,
                musicX: root.musicX,
                musicY: root.musicY,
                musicScale: root.musicScale,
                aioEnabled: root.aioEnabled,
                aioX: root.aioX,
                aioY: root.aioY,
                aioScale: root.aioScale,
                statsEnabled: root.statsEnabled,
                statsX: root.statsX,
                statsY: root.statsY,
                statsScale: root.statsScale,
                weatherEnabled: root.weatherEnabled,
                weatherX: root.weatherX,
                weatherY: root.weatherY,
                weatherScale: root.weatherScale,
                notesEnabled: root.notesEnabled,
                notesX: root.notesX,
                notesY: root.notesY,
                notesScale: root.notesScale,
                dayProgressEnabled: root.dayProgressEnabled,
                dayProgressX: root.dayProgressX,
                dayProgressY: root.dayProgressY,
                dayProgressScale: root.dayProgressScale
            }, null, 2));
        }
    }

    function _clampScale(v) { return Math.max(0.5, Math.min(2.0, Math.round(Number(v) * 20) / 20)); }

    function setLocked(v) { locked = v; saveTimer.restart(); }
    function setShowSizeOptions(v) { showSizeOptions = v; saveTimer.restart(); }
    function setClockEnabled(v) { clockEnabled = v; saveTimer.restart(); }
    function setClockPos(x, y) { clockX = Math.round(x); clockY = Math.round(y); saveTimer.restart(); }
    function setClockScale(v) { clockScale = _clampScale(v); saveTimer.restart(); }
    function setCalendarEnabled(v) { calendarEnabled = v; saveTimer.restart(); }
    function setCalendarPos(x, y) { calendarX = Math.round(x); calendarY = Math.round(y); saveTimer.restart(); }
    function setCalendarScale(v) { calendarScale = _clampScale(v); saveTimer.restart(); }
    function setWaveformEnabled(v) { waveformEnabled = v; saveTimer.restart(); }
    function setWaveformStyle(s) { waveformStyle = s; saveTimer.restart(); }

    function setMusicEnabled(v) { musicEnabled = v; saveTimer.restart(); }
    function setMusicPos(x, y) { musicX = Math.round(x); musicY = Math.round(y); saveTimer.restart(); }
    function setMusicScale(v) { musicScale = _clampScale(v); saveTimer.restart(); }
    function setAioEnabled(v) { aioEnabled = v; saveTimer.restart(); }
    function setAioPos(x, y) { aioX = Math.round(x); aioY = Math.round(y); saveTimer.restart(); }
    function setAioScale(v) { aioScale = _clampScale(v); saveTimer.restart(); }
    function setStatsEnabled(v) { statsEnabled = v; saveTimer.restart(); }
    function setStatsPos(x, y) { statsX = Math.round(x); statsY = Math.round(y); saveTimer.restart(); }
    function setStatsScale(v) { statsScale = _clampScale(v); saveTimer.restart(); }
    function setWeatherEnabled(v) { weatherEnabled = v; saveTimer.restart(); }
    function setWeatherPos(x, y) { weatherX = Math.round(x); weatherY = Math.round(y); saveTimer.restart(); }
    function setWeatherScale(v) { weatherScale = _clampScale(v); saveTimer.restart(); }
    function setNotesEnabled(v) { notesEnabled = v; saveTimer.restart(); }
    function setNotesPos(x, y) { notesX = Math.round(x); notesY = Math.round(y); saveTimer.restart(); }
    function setNotesScale(v) { notesScale = _clampScale(v); saveTimer.restart(); }
    function setDayProgressEnabled(v) { dayProgressEnabled = v; saveTimer.restart(); }
    function setDayProgressPos(x, y) { dayProgressX = Math.round(x); dayProgressY = Math.round(y); saveTimer.restart(); }
    function setDayProgressScale(v) { dayProgressScale = _clampScale(v); saveTimer.restart(); }

    function resetPositions() {
        clockX = 80; clockY = 80;
        calendarX = 80; calendarY = 270;
        musicX = 80; musicY = 570;
        aioX = 420; aioY = 80;
        statsX = 1180; statsY = 80;
        weatherX = 420; weatherY = 320;
        notesX = 1180; notesY = 340;
        dayProgressX = 880; dayProgressY = 80;
        saveTimer.restart();
    }
}
