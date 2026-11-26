import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-volume-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1
    property int volumePct: 85
    property bool muted: false
    property bool micMuted: false
    property bool boostEnabled: false
    property string sinkName: "Default Audio Output"
    property string sourceName: "Default Microphone"

    function refresh() {
        if (!volProc.running) volProc.running = true;
    }

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) {
            refresh();
            card.forceActiveFocus();
        }
    }

    function close() { open = false; }

    function setVol(pct) {
        volumePct = Math.max(0, Math.min(boostEnabled ? 150 : 100, pct));
        Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (volumePct / 100.0).toFixed(2)]);
    }

    function toggleMute() {
        muted = !muted;
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
    }

    function toggleMicMute() {
        micMuted = !micMuted;
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]);
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 2500
        repeat: true
        running: !Services.BarConfig.isIslandMode
        onTriggered: root.refresh()
    }

    Process {
        id: volProc
        command: ["bash", "-c", "wpctl get-volume @DEFAULT_AUDIO_SINK@; wpctl get-volume @DEFAULT_AUDIO_SOURCE@"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 1) {
                    const m = lines[0].match(/Volume:\s*([0-9.]+)/);
                    if (m) root.volumePct = Math.round(parseFloat(m[1]) * 100);
                    root.muted = lines[0].indexOf("[MUTED]") >= 0;
                }
                if (lines.length >= 2) {
                    root.micMuted = lines[1].indexOf("[MUTED]") >= 0;
                }
            }
        }
    }

    property real reveal: open ? 1 : 0
    Behavior on reveal { NumberAnimation { duration: root.open ? NexaUI.NexaMotion.durationFast : NexaUI.NexaMotion.durationInstant; easing.type: root.open ? NexaUI.NexaMotion.decelerateEasing : NexaUI.NexaMotion.accelerationEasing } }
    visible: reveal > 0.001

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    Rectangle {
        id: card
        width: 310
        height: col.implicitHeight + 32
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        opacity: root.reveal
        focus: root.open

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : (root.anchorX >= 0
                    ? Math.max(12, Math.min(parent.width - width - 12, Math.round(root.anchorX - width / 2)))
                    : Math.round((parent.width - width) / 2)))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? (root.anchorY >= 0
                ? Math.max(12, Math.min(parent.height - height - 12, Math.round(root.anchorY - height / 2)))
                : Math.round((parent.height - height) / 2))
            : (Services.BarConfig.position === "bottom"
                ? parent.height - root.barOffset - height
                : root.barOffset)

        NexaUI.NexaShadow { targetItem: card; elevation: 3; spread: 0.12 }
        Keys.onEscapePressed: root.close()
        MouseArea { anchors.fill: parent; onClicked: {} }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Volume"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 13; font.weight: Font.Medium
                    color: NexaUI.NexaColors.text; Layout.fillWidth: true
                }
                Text {
                    text: "✕"
                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 13
                    color: closeMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                    MouseArea { id: closeMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.close() }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35 }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "OUTPUT"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; font.letterSpacing: 1.5; color: NexaUI.NexaColors.mutedText; Layout.fillWidth: true }
                Text { text: root.volumePct + "%"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; color: NexaUI.NexaColors.text }
            }

            NexaUI.NexaSlider {
                Layout.fillWidth: true
                from: 0
                to: root.boostEnabled ? 150 : 100
                value: root.volumePct
                onMoved: v => root.setVol(Math.round(v))
            }

            Rectangle {
                Layout.fillWidth: true; height: 32; radius: 6
                color: NexaUI.NexaColors.surfaceContainer
                border.width: 1; border.color: NexaUI.NexaColors.borderSubtle
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                    Text { text: "BOOST ABOVE 100%"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; color: NexaUI.NexaColors.mutedText; Layout.fillWidth: true }
                    Text { text: root.boostEnabled ? "ON" : "OFF"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; color: root.boostEnabled ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.boostEnabled = !root.boostEnabled;
                        if (!root.boostEnabled && root.volumePct > 100) root.setVol(100);
                    }
                }
            }

            NexaUI.NexaButton {
                Layout.fillWidth: true; customHeight: 34; variant: "outline"
                text: root.muted ? "Unmute volume" : "Mute volume"
                onClicked: root.toggleMute()
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35 }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Microphone"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                Text { text: root.micMuted ? "Muted" : "Active"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
            }

            NexaUI.NexaButton {
                Layout.fillWidth: true; customHeight: 34; variant: "outline"
                text: root.micMuted ? "Unmute mic" : "Mute mic"
                onClicked: root.toggleMicMute()
            }

            NexaUI.NexaButton {
                Layout.fillWidth: true; customHeight: 36; variant: "filled"
                text: "Open audio"
                onClicked: {
                    root.close();
                    Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell", "ipc", "call", "settings", "open", "sound"]);
                }
            }
        }
    }
}
