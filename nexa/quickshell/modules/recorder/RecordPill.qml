import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    property bool recording: false
    property bool paused: false
    property real startedAt: 0
    property int elapsed: 0

    visible: recording
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-record-pill"
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors { top: true }
    margins { top: 54 }
    implicitWidth: pill.width + 16
    implicitHeight: 40

    function formatElapsed(sec) {
        const m = Math.floor(sec / 60);
        const s = sec % 60;
        return (m < 10 ? "0" + m : String(m)) + ":" + (s < 10 ? "0" + s : String(s));
    }

    FileView {
        id: statusFile
        path: Quickshell.env("HOME") + "/.cache/nexa/recorder-status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                root.recording = !!d.recording;
                root.paused = !!d.paused;
                root.startedAt = Number(d.startedAt) || 0;
                if (root.recording && root.startedAt > 0) {
                    root.elapsed = Math.max(0, Math.floor(Date.now() / 1000) - root.startedAt);
                } else if (!root.recording) {
                    root.elapsed = 0;
                }
            } catch (_) {}
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.recording && !root.paused
        onTriggered: root.elapsed++
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: row.implicitWidth + 24
        height: 34
        radius: NexaUI.NexaTokens.radiusPill
        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.94)
        border.width: 1
        border.color: NexaUI.NexaColors.error

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 10

            Rectangle {
                width: 8; height: 8; radius: 4
                color: root.paused ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.error
                SequentialAnimation on opacity {
                    running: root.recording && !root.paused
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.3; duration: 600 }
                    NumberAnimation { to: 1.0; duration: 600 }
                }
            }

            Text {
                text: (root.paused ? "PAUSED " : "REC ") + root.formatElapsed(root.elapsed)
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                font.weight: Font.Bold
                color: NexaUI.NexaColors.text
            }

            Rectangle { width: 1; height: 14; color: NexaUI.NexaColors.borderSubtle }

            Text {
                text: root.paused ? "▶" : "⏸"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 12
                color: NexaUI.NexaColors.text
                MouseArea {
                    anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached([
                        Quickshell.env("HOME") + "/.local/bin/nexa-record",
                        root.paused ? "resume" : "pause"
                    ])
                }
            }

            Text {
                text: "⏹"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 12
                color: NexaUI.NexaColors.error
                MouseArea {
                    anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached([
                        Quickshell.env("HOME") + "/.local/bin/nexa-record",
                        "stop"
                    ])
                }
            }
        }
    }
}
