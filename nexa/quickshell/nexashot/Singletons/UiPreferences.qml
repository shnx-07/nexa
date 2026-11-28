pragma Singleton
import QtQuick

QtObject {
    readonly property bool rounded: true
    readonly property bool showHints: true
    readonly property string barStyle: "nexa"
    function brandMark(raw) {
        return raw || "力";
    }
}
