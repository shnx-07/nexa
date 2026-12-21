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

    readonly property string nexadPath: Services.SystemState.nexadPath

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1
    property int volumePct: Services.SystemState.volume !== undefined ? Services.SystemState.volume : 85
    property bool muted: Services.SystemState.muted || false
    property int inputVolumePct: Services.SystemState.inputVolume !== undefined ? Services.SystemState.inputVolume : 100
    property bool micMuted: Services.SystemState.inputMuted || false
    property bool boostEnabled: false
    property real micPeak: 0.0

    property var sinks: []
    property var sources: []
    property var apps: []
    property bool sinksExpanded: false
    property bool sourcesExpanded: false

    readonly property string activeSinkLabel: {
        for (let i = 0; i < sinks.length; i++) {
            if (sinks[i].active || sinks[i].isDefault || sinks[i]["default"])
                return sinks[i].description || sinks[i].nick || sinks[i].name || "Default Output";
        }
        return sinks.length > 0 ? (sinks[0].description || sinks[0].name || "Default Output") : "Default Audio Output";
    }

    readonly property string activeSourceLabel: {
        for (let i = 0; i < sources.length; i++) {
            if (sources[i].active)
                return sources[i].description || sources[i].name || "Default Input";
        }
        return sources.length > 0 ? (sources[0].description || sources[0].name || "Default Input") : "Default Microphone";
    }

    Connections {
        target: Services.SystemState
        function onVolumeChanged() {
            if (!root.boostEnabled || root.volumePct <= 100)
                root.volumePct = Services.SystemState.volume;
        }
        function onMutedChanged() { root.muted = Services.SystemState.muted; }
        function onInputVolumeChanged() { root.inputVolumePct = Services.SystemState.inputVolume; }
        function onInputMutedChanged() { root.micMuted = Services.SystemState.inputMuted; }
    }

    Process {
        id: sinksProc
        command: [root.nexadPath, "audio", "sinks"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse((text || "").trim() || "[]");
                    if (Array.isArray(parsed)) root.sinks = parsed;
                } catch (_) {}
            }
        }
    }

    Process {
        id: appsProc
        command: [root.nexadPath, "audio", "apps"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse((text || "").trim() || "[]");
                    if (Array.isArray(parsed)) root.apps = parsed;
                } catch (_) { root.apps = []; }
            }
        }
    }

    function refreshSources() {
        Services.NexaDaemon.call("audio.sources", null, function(res) {
            if (Array.isArray(res)) root.sources = res;
        }, null);
    }

    Process {
        id: micMonitorProc
        running: root.open && !root.micMuted
        command: [root.nexadPath, "audio", "mic-monitor"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                const v = parseFloat(data.trim());
                if (!isNaN(v)) root.micPeak = Math.max(0.0, Math.min(1.0, v));
            }
        }
        onRunningChanged: if (!running) root.micPeak = 0.0
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.open
        onTriggered: {
            if (!appsProc.running) appsProc.running = true;
        }
    }

    function refresh() {
        Services.SystemState.sync();
        if (!sinksProc.running) sinksProc.running = true;
        if (!appsProc.running) appsProc.running = true;
        root.refreshSources();
    }

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) {
            sinksExpanded = false;
            sourcesExpanded = false;
            refresh();
            card.forceActiveFocus();
        }
    }

    function close() { open = false; }

    function setVol(pct) {
        volumePct = Math.max(0, Math.min(boostEnabled ? 150 : 100, Math.round(pct)));
        if (volumePct <= 100) {
            Quickshell.execDetached([nexadPath, "audio", "set", String(volumePct)]);
        } else {
            Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (volumePct / 100.0).toFixed(2)]);
        }
    }

    function setInputVol(pct) {
        inputVolumePct = Math.max(0, Math.min(100, Math.round(pct)));
        Quickshell.execDetached([nexadPath, "audio", "input-set", String(inputVolumePct)]);
    }

    function setAppVol(appId, pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)));
        Quickshell.execDetached([nexadPath, "audio", "app-set", String(appId), String(clamped)]);
    }

    function selectSink(sinkItem) {
        const id = sinkItem.id !== undefined ? String(sinkItem.id) : (sinkItem.name || "");
        if (id.length > 0) {
            Quickshell.execDetached([nexadPath, "audio", "set-sink", id]);
            Qt.callLater(() => { if (!sinksProc.running) sinksProc.running = true; });
        }
        sinksExpanded = false;
    }

    function selectSource(srcName) {
        if (srcName && srcName.length > 0) {
            Quickshell.execDetached(["pactl", "set-default-source", srcName]);
            Qt.callLater(() => { root.refreshSources(); });
        }
        sourcesExpanded = false;
    }

    function toggleMute() {
        muted = !muted;
        Quickshell.execDetached([nexadPath, "audio", "toggle-mute"]);
    }

    function toggleMicMute() {
        micMuted = !micMuted;
        Quickshell.execDetached([nexadPath, "audio", "input-toggle-mute"]);
    }

    // Reusable sleek pill slider matching Ryoku
    component PillSlider: Item {
        id: ps
        property real value: 0
        property real to: 100
        property color fillColor: NexaUI.NexaColors.primary
        signal moved(real newVal)

        height: 16
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 8
            radius: 4
            color: NexaUI.NexaColors.surfaceContainerHigh
            Rectangle {
                height: parent.height
                radius: 4
                width: Math.max(0, Math.min(parent.width, parent.width * (ps.to > 0 ? ps.value / ps.to : 0)))
                color: ps.fillColor
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function emitAt(mx) {
                const frac = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                ps.moved(frac * ps.to);
            }
            onPressed: mouse => emitAt(mouse.x)
            onPositionChanged: mouse => { if (pressed) emitAt(mouse.x); }
        }
    }

    visible: root.open || card.opacity > 0.001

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
        width: 316
        height: Math.min(parent.height - 64, col.implicitHeight + 32)
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.open ? 1.0 : 0.0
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
                ? (parent.height - root.barOffset - height) + (root.open ? 0 : 8)
                : root.barOffset - (root.open ? 0 : 8))

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        NexaUI.NexaShadow { targetItem: card; elevation: 3; spread: 0.12 }
        NexaUI.NexaShaderSubstrate { anchors.fill: parent; radius: parent.radius }
        Keys.onEscapePressed: root.close()
        MouseArea { anchors.fill: parent; onClicked: {} }

        Flickable {
            anchors { fill: parent; margins: 16 }
            contentWidth: width
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: parent.width
                spacing: 10

                // Header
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

                // OUTPUT
                Text { text: "OUTPUT"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; font.letterSpacing: 1.5; color: NexaUI.NexaColors.mutedText }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.muted ? "Muted" : (root.volumePct + "%")
                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; font.weight: Font.Medium
                    color: root.muted ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.text
                }

                PillSlider {
                    Layout.fillWidth: true
                    to: root.boostEnabled ? 150 : 100
                    value: root.volumePct
                    fillColor: root.muted ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.text
                    onMoved: v => root.setVol(Math.round(v))
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 8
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

                // OUTPUT DEVICE
                Text { text: "OUTPUT DEVICE"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; font.letterSpacing: 1.5; color: NexaUI.NexaColors.mutedText }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 8
                    color: NexaUI.NexaColors.surfaceContainer
                    border.width: 1; border.color: root.sinksExpanded ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Rectangle { width: 6; height: 6; radius: 3; color: NexaUI.NexaColors.primary }
                        Text {
                            text: root.activeSinkLabel
                            font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11
                            color: NexaUI.NexaColors.text; elide: Text.ElideRight; Layout.fillWidth: true
                        }
                        Text { text: root.sinksExpanded ? "▴" : "▾"; font.pixelSize: 10; color: NexaUI.NexaColors.mutedText }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: root.sinksExpanded = !root.sinksExpanded
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    visible: root.sinksExpanded && root.sinks.length > 0
                    Repeater {
                        model: root.sinks
                        delegate: Rectangle {
                            id: sinkRow
                            required property var modelData
                            readonly property bool isAct: !!(modelData.active || modelData.isDefault || modelData["default"])
                            Layout.fillWidth: true; height: 28; radius: 6
                            color: isAct ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14) : NexaUI.NexaColors.surfaceContainerLow
                            Text {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                                text: sinkRow.modelData.description || sinkRow.modelData.name || "Output"
                                font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11
                                color: sinkRow.isAct ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                elide: Text.ElideRight
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.selectSink(sinkRow.modelData) }
                        }
                    }
                }

                NexaUI.NexaButton {
                    Layout.fillWidth: true; customHeight: 34; variant: "outline"
                    text: root.muted ? "Unmute volume" : "Mute volume"
                    onClicked: root.toggleMute()
                }

                // APPS (visible when active audio streams exist)
                Rectangle {
                    Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35
                    visible: root.apps.length > 0
                }
                Text {
                    visible: root.apps.length > 0
                    text: "APPS"
                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; font.letterSpacing: 1.5
                    color: NexaUI.NexaColors.mutedText
                }
                Repeater {
                    model: root.apps
                    delegate: ColumnLayout {
                        id: appRow
                        required property var modelData
                        property int localVol: modelData.volume !== undefined ? Math.round(modelData.volume) : 100
                        Layout.fillWidth: true; spacing: 4
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Text { text: ""; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 12; color: NexaUI.NexaColors.primary }
                            Text {
                                text: appRow.modelData.name || appRow.modelData.application || "App"
                                font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11
                                color: NexaUI.NexaColors.text; elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                text: appRow.localVol + "%"
                                font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11
                                color: NexaUI.NexaColors.text
                            }
                        }
                        PillSlider {
                            Layout.fillWidth: true
                            to: 100
                            value: appRow.localVol
                            fillColor: NexaUI.NexaColors.text
                            onMoved: v => {
                                appRow.localVol = Math.round(v);
                                root.setAppVol(appRow.modelData.id, appRow.localVol);
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35 }

                // INPUT
                Text { text: "INPUT"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; font.letterSpacing: 1.5; color: NexaUI.NexaColors.mutedText }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 8
                    color: NexaUI.NexaColors.surfaceContainer
                    border.width: 1; border.color: root.sourcesExpanded ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Rectangle { width: 6; height: 6; radius: 3; color: NexaUI.NexaColors.primary }
                        Text {
                            text: root.activeSourceLabel
                            font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11
                            color: NexaUI.NexaColors.text; elide: Text.ElideRight; Layout.fillWidth: true
                        }
                        Text { text: root.sourcesExpanded ? "▴" : "▾"; font.pixelSize: 10; color: NexaUI.NexaColors.mutedText }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: root.sourcesExpanded = !root.sourcesExpanded
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    visible: root.sourcesExpanded && root.sources.length > 0
                    Repeater {
                        model: root.sources
                        delegate: Rectangle {
                            id: srcRow
                            required property var modelData
                            readonly property bool isAct: !!modelData.active
                            Layout.fillWidth: true; height: 28; radius: 6
                            color: isAct ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14) : NexaUI.NexaColors.surfaceContainerLow
                            Text {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                                text: srcRow.modelData.description || srcRow.modelData.name || "Input"
                                font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11
                                color: srcRow.isAct ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                elide: Text.ElideRight
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.selectSource(srcRow.modelData.name) }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Microphone"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    Text {
                        text: root.micMuted ? "Muted" : (root.inputVolumePct + "%")
                        font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText
                    }
                }

                // Interactive mic gain slider + live incoming mic level bar
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    PillSlider {
                        Layout.fillWidth: true
                        to: 100
                        value: root.inputVolumePct
                        fillColor: root.micMuted ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.text
                        onMoved: v => root.setInputVol(Math.round(v))
                    }
                    // Live incoming mic sound progress bar
                    Rectangle {
                        Layout.fillWidth: true
                        height: 5
                        radius: 2.5
                        color: NexaUI.NexaColors.surfaceContainerHigh
                        Rectangle {
                            height: parent.height
                            radius: 2.5
                            width: root.micMuted ? 0 : Math.max(0, Math.min(parent.width, parent.width * root.micPeak))
                            color: root.micPeak > 0.78 ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary
                            Behavior on width { NumberAnimation { duration: 60; easing.type: Easing.OutQuad } }
                        }
                    }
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
}
