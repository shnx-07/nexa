pragma Singleton
import QtQuick

QtObject {
    readonly property color sun: "#FFB4A2"
    readonly property color paper: "#121016"
    readonly property color paperLift: "#1D1B22"
    readonly property color lineSoft: "#2E2B36"
    readonly property color ink: "#F4EFF6"
    readonly property color inkDim: "#A69FB0"
    readonly property color inkFaint: Qt.rgba(0.65, 0.62, 0.69, 0.55)
    readonly property color alert: "#FF6B6B"
    readonly property color tint5: Qt.rgba(1, 1, 1, 0.05)
    readonly property color tint10: Qt.rgba(1, 1, 1, 0.10)
    readonly property color tint16: Qt.rgba(1, 1, 1, 0.16)
    readonly property string ui: "Inter"
    readonly property string mono: "JetBrains Mono"
    readonly property string jp: "Inter"
    readonly property int radius: 6
    readonly property int snap: 120
    readonly property int move: 180
}
