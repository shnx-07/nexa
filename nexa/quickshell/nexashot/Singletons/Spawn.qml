pragma Singleton
import QtQuick
import Quickshell

QtObject {
    readonly property var env: ({})
    readonly property var environment: ({})
    function run(cmd) {
        if (Array.isArray(cmd) && cmd.length > 0) Quickshell.execDetached(cmd);
    }
    function exec(cmd) {
        run(cmd);
    }
    function runApp(cmd) {
        run(Array.isArray(cmd) ? cmd : [cmd]);
    }
}
