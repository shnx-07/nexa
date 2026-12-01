pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property bool ready: true
    readonly property bool clock24h: true
    readonly property string widgetFont: ""

    readonly property string dayprogressStyle: "ring"
    readonly property bool dayprogressShowDate: true
    readonly property real statsScale: 0.78
    readonly property real notesScale: 1.0
    readonly property int notesWidth: 260
    readonly property int notesHeight: 186
    readonly property real weatherScale: 1.0
    readonly property real aioScale: 0.9
    readonly property real musicScale: 1.0
    readonly property string musicStyle: "card"
    readonly property bool musicShowViz: false
    readonly property bool musicShowSeek: true
    readonly property bool musicShowTransport: true
    readonly property bool musicShowBackdrop: false
}
