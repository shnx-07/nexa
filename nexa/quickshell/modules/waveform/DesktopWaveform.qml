import QtQuick
import "../../services" as Services

Loader {
    id: root
    active: Services.WidgetsConfig.waveformEnabled
    asynchronous: true
    source: {
        switch (Services.WidgetsConfig.waveformStyle) {
        case "bars":
            return Qt.resolvedUrl("BarsWaveform.qml")
        case "ribbon":
            return Qt.resolvedUrl("RibbonWaveform.qml")
        case "aura":
            return Qt.resolvedUrl("AuraWaveform.qml")
        case "wave":
        default:
            return Qt.resolvedUrl("WaveWaveform.qml")
        }
    }
}
