pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string socketPath:
        (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/nexa/nexad.sock"
    readonly property string nexadBin:
        Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    property bool connected: false
    property int _nextId: 1
    property var _pending: ({})
    property bool _ensuredStart: false

    signal eventReceived(string name, var data)

    function _rejectAll(reason) {
        const p = root._pending;
        root._pending = ({});
        for (const k in p) {
            const entry = p[k];
            if (entry && entry.onErr) {
                try { entry.onErr(reason); } catch (_) {}
            }
        }
    }

    function call(method, params, onOk, onErr) {
        if (!root.connected || !sock.connected) {
            if (onErr) onErr({ code: "disconnected", message: "nexad daemon is not connected" });
            return false;
        }
        const id = root._nextId++;
        const payload = { id: id, method: method };
        if (params !== undefined && params !== null)
            payload.params = params;
        root._pending[id] = { onOk: onOk, onErr: onErr };
        sock.write(JSON.stringify(payload) + "\n");
        sock.flush();
        return true;
    }

    function callAsync(method, params) {
        return new Promise((resolve, reject) => {
            root.call(method, params, resolve, reject);
        });
    }

    Socket {
        id: sock
        path: root.socketPath
        connected: true

        onConnectedChanged: {
            root.connected = sock.connected;
            if (sock.connected) {
                root.call("subscribe", null, null, null);
            } else {
                root._rejectAll({ code: "disconnected", message: "socket closed" });
                reconnectTimer.restart();
            }
        }

        onError: (err) => {
            root.connected = false;
            root._rejectAll({ code: "socket_error", message: String(err) });
            if (!root._ensuredStart) {
                root._ensuredStart = true;
                Quickshell.execDetached([root.nexadBin, "daemon"]);
            }
            reconnectTimer.restart();
        }

        parser: SplitParser {
            onRead: (line) => {
                const s = line.trim();
                if (!s) return;
                let msg;
                try { msg = JSON.parse(s); } catch (_) { return; }

                if (msg.event !== undefined) {
                    root.eventReceived(String(msg.event), msg.data);
                    return;
                }

                if (msg.id !== undefined && msg.id !== null) {
                    const entry = root._pending[msg.id];
                    if (entry) {
                        delete root._pending[msg.id];
                        if (msg.error) {
                            if (entry.onErr) entry.onErr(msg.error);
                        } else {
                            if (entry.onOk) entry.onOk(msg.result);
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: reconnectTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!sock.connected)
                sock.connected = true;
        }
    }
}
