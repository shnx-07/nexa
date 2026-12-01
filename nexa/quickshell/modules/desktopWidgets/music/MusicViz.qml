pragma ComponentBehavior: Bound
import QtQuick
import "../../waveform" as WaveformLib
import "../Singletons"

Item {
    id: viz

    property real s: 1
    property color accent: Theme.accent
    property bool live: false
    property string look: "bars"          // bars | wave

    WaveformLib.ShaderVisualizer {
        anchors.fill: parent
        active: viz.live && viz.visible
        continuous: viz.look === "wave"
        alignment: "center"
        mirrored: false
        count: 32
        spacing: Math.max(2, Math.round(3 * viz.s))
        minLength: Math.max(2, Math.round(3 * viz.s))
        radiusRatio: 0.5
        color: viz.accent
        edgeFade: true
        tintStrength: 0.25
        rise: 0.72
        fall: 0.34
    }
}
