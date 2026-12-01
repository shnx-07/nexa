pragma Singleton
import QtQuick
import Quickshell
import "../../../services" as Services
import "." as VizCfg

Singleton {
    id: root

    readonly property bool active: VizCfg.Config.enabled && VizCfg.Performance.visualizerResident
        && VizCfg.Config.anyLine && (!VizCfg.Performance.visualizerFrozen || VizCfg.Spectrum.placementHolds > 0)
    readonly property var samples: root.active ? (Services.AudioVisualizer.waveProfile || []) : []
    readonly property bool running: root.active
    readonly property bool silent: (Services.AudioVisualizer.energy || 0) < 0.005
}
