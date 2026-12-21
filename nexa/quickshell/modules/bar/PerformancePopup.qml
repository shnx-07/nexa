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
    WlrLayershell.namespace: "nexa-performance-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    // Theme tokens matching WifiPopup.qml 1:1
    readonly property color bg: NexaUI.NexaColors.surfaceContainerLow
    readonly property color cardBorder: NexaUI.NexaColors.border
    readonly property color ink: NexaUI.NexaColors.text
    readonly property color sumi: NexaUI.NexaColors.mutedText
    readonly property color sep: NexaUI.NexaColors.borderSubtle
    readonly property color fillIdle: NexaUI.NexaColors.surfaceContainerHigh
    readonly property color fillHover: NexaUI.NexaColors.surfaceContainerHighest
    readonly property color fillActive: NexaUI.NexaColors.primaryContainer
    readonly property color seal: NexaUI.NexaColors.primary
    readonly property string mono: NexaUI.NexaTypography.familyMono

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1

    property real cpuPct: 0
    property real cpuTemp: 0
    property int cpuFreqMhz: 0
    property int ramUsedMb: 0
    property int ramTotalMb: 0
    property real ramPct: 0
    property int swapUsedMb: 0
    property int swapTotalMb: 0
    property real swapPct: 0
    property real diskUsedGb: 0
    property real diskTotalGb: 0
    property real diskPct: 0
    property real netRxKbps: 0
    property real netTxKbps: 0
    property var topProcesses: []

    function parseHistory(raw) {
        if (!raw || !raw.trim()) return;
        try {
            const parsed = JSON.parse(raw);
            const cur = parsed && parsed.current ? parsed.current : parsed;
            if (!cur) return;
            root.cpuPct = Number(cur.cpu_pct) || 0;
            root.cpuTemp = Number(cur.cpu_temp) || 0;
            root.cpuFreqMhz = Math.round(Number(cur.cpu_freq_mhz) || 0);
            root.ramUsedMb = Math.round(Number(cur.ram_used_mb) || 0);
            root.ramTotalMb = Math.round(Number(cur.ram_total_mb) || 0);
            root.ramPct = Number(cur.ram_pct) || 0;
            root.swapUsedMb = Math.round(Number(cur.swap_used_mb) || 0);
            root.swapTotalMb = Math.round(Number(cur.swap_total_mb) || 0);
            root.swapPct = Number(cur.swap_pct) || 0;
            root.diskUsedGb = Number(cur.disk_used_gb) || 0;
            root.diskTotalGb = Number(cur.disk_total_gb) || 0;
            root.diskPct = Number(cur.disk_pct) || 0;
            root.netRxKbps = Number(cur.net_rx_kbps) || 0;
            root.netTxKbps = Number(cur.net_tx_kbps) || 0;
            root.topProcesses = Array.isArray(cur.top_processes) ? cur.top_processes.slice(0, 5) : [];
        } catch (_) {}
    }

    function formatMem(mb) {
        return mb >= 1024 ? (mb / 1024).toFixed(1) + " GB" : mb + " MB";
    }

    function formatRate(kbps) {
        return kbps >= 1024 ? (kbps / 1024).toFixed(1) + " MB/s" : kbps.toFixed(0) + " KB/s";
    }

    function setPowerProfile(profile) {
        Services.SystemState.powerProfile = profile;
        if (!Services.NexaDaemon.call("power.setProfile", { profile: profile }, null, null)) {
            Quickshell.execDetached([Services.SystemState.nexadPath, "power", "profile", profile]);
        }
    }

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) {
            historyFile.reload();
            card.forceActiveFocus();
        }
    }

    function close() { open = false; }

    FileView {
        id: historyFile
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/nexa/system-history.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.parseHistory(text())
    }

    Timer {
        interval: 1500
        repeat: true
        running: root.open
        onTriggered: historyFile.reload()
    }

    visible: root.open || card.opacity > 0.001

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8

    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    Rectangle {
        id: card
        width: 312
        height: contentCol.implicitHeight + NexaUI.NexaTokens.spacingXl + NexaUI.NexaTokens.spacingSm
        radius: NexaUI.NexaTokens.radiusLg
        color: root.bg
        border.width: NexaUI.NexaTokens.borderThin
        border.color: root.cardBorder
        clip: true

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : (root.anchorX >= 0
                    ? Math.max(12, Math.min(parent.width - width - 12, Math.round(root.anchorX - width / 2)))
                    : parent.width - width - 16))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? (root.anchorY >= 0
                ? Math.max(12, Math.min(parent.height - height - 12, Math.round(root.anchorY - height / 2)))
                : Math.round((parent.height - height) / 2))
            : (Services.BarConfig.position === "bottom"
                ? (parent.height - root.barOffset - height) + (root.open ? 0 : 8)
                : root.barOffset - (root.open ? 0 : 8))
        opacity: root.open ? 1.0 : 0.0

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        focus: true
        Keys.onEscapePressed: root.close()

        NexaUI.NexaShaderSubstrate { anchors.fill: parent; radius: parent.radius }

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: contentCol
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                margins: NexaUI.NexaTokens.spacingLg
            }
            spacing: NexaUI.NexaTokens.spacingMd

            // Header
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Performance"
                    font.family: root.mono
                    font.pixelSize: 15
                    font.weight: Font.Medium
                    color: root.ink
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "✕"
                    font.pixelSize: 13
                    color: root.sumi
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.close()
                    }
                }
            }

            // Hero CPU % + progress bar (matching WifiPopup signal bar)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Math.round(root.cpuPct) + "%"
                    font.family: root.mono
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: root.ink
                }
                Rectangle {
                    Layout.fillWidth: true
                    height: 6
                    radius: NexaUI.NexaTokens.radiusPill
                    color: root.fillIdle
                    Rectangle {
                        height: parent.height
                        width: Math.max(6, parent.width * Math.min(1, Math.max(0, root.cpuPct / 100)))
                        radius: NexaUI.NexaTokens.radiusPill
                        color: root.seal
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                }
            }

            // Key-value metrics table
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 16
                rowSpacing: 5

                Text { text: "CPU"; font.family: root.mono; font.pixelSize: 12; color: root.sumi }
                Text {
                    text: root.cpuPct.toFixed(1) + "% · " + root.cpuFreqMhz + " MHz · " + root.cpuTemp.toFixed(0) + "°C"
                    font.family: root.mono; font.pixelSize: 12; color: root.ink
                }

                Text { text: "Memory"; font.family: root.mono; font.pixelSize: 12; color: root.sumi }
                Text {
                    text: root.formatMem(root.ramUsedMb) + " / " + root.formatMem(root.ramTotalMb) + " (" + Math.round(root.ramPct) + "%)"
                    font.family: root.mono; font.pixelSize: 12; color: root.ink
                }

                Text { text: "Swap"; font.family: root.mono; font.pixelSize: 12; color: root.sumi }
                Text {
                    text: root.formatMem(root.swapUsedMb) + " / " + root.formatMem(root.swapTotalMb) + " (" + Math.round(root.swapPct) + "%)"
                    font.family: root.mono; font.pixelSize: 12; color: root.ink
                }

                Text { text: "Disk"; font.family: root.mono; font.pixelSize: 12; color: root.sumi }
                Text {
                    text: root.diskUsedGb.toFixed(1) + " / " + root.diskTotalGb.toFixed(0) + " GB (" + Math.round(root.diskPct) + "%)"
                    font.family: root.mono; font.pixelSize: 12; color: root.ink
                }

                Text { text: "Network"; font.family: root.mono; font.pixelSize: 12; color: root.sumi }
                Text {
                    text: "↓ " + root.formatRate(root.netRxKbps) + "  ↑ " + root.formatRate(root.netTxKbps)
                    font.family: root.mono; font.pixelSize: 12; color: root.ink
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

            // Power profile selector (matching DNS PROVIDER section)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: "POWER PROFILE"
                    font.family: root.mono
                    font.pixelSize: 11
                    font.letterSpacing: 1.0
                    color: root.sumi
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            { id: "power-saver", label: "Saver" },
                            { id: "balanced", label: "Balanced" },
                            { id: "performance", label: "Performance" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: Services.SystemState.powerProfile === modelData.id
                            Layout.fillWidth: true
                            height: 30
                            radius: NexaUI.NexaTokens.radiusSm
                            color: active ? root.fillActive : (profHover.containsMouse ? root.fillHover : "transparent")
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: active ? root.seal : root.cardBorder

                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                font.family: root.mono
                                font.pixelSize: 11
                                font.weight: active ? Font.Medium : Font.Normal
                                color: root.ink
                            }
                            MouseArea {
                                id: profHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.setPowerProfile(modelData.id)
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

            // Top processes list (matching AVAILABLE NETWORKS list)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "TOP PROCESSES"
                        font.family: root.mono
                        font.pixelSize: 11
                        font.letterSpacing: 1.0
                        color: root.sumi
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "CPU / MEM"
                        font.family: root.mono
                        font.pixelSize: 10
                        color: root.sumi
                    }
                }

                Repeater {
                    model: root.topProcesses
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        height: 34
                        radius: NexaUI.NexaTokens.radiusSm
                        color: procHover.containsMouse ? root.fillHover : root.fillIdle
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: root.sep

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 8
                            Text {
                                text: modelData.name || "process"
                                font.family: root.mono
                                font.pixelSize: 12
                                color: root.ink
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: Number(modelData.cpu_pct || 0).toFixed(1) + "% · " + Number(modelData.mem_pct || 0).toFixed(1) + "%"
                                font.family: root.mono
                                font.pixelSize: 11
                                color: root.sumi
                            }
                        }
                        MouseArea {
                            id: procHover
                            anchors.fill: parent
                            hoverEnabled: true
                        }
                    }
                }
            }

            // Bottom button (matching "Network settings" in WifiPopup.qml)
            Rectangle {
                Layout.fillWidth: true
                height: 36
                radius: NexaUI.NexaTokens.buttonRadius
                color: btnHover.containsMouse ? Qt.lighter(root.seal, 1.08) : root.seal
                Text {
                    anchors.centerIn: parent
                    text: "Performance settings"
                    font.family: root.mono
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.onPrimary
                }
                MouseArea {
                    id: btnHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.close();
                        Quickshell.execDetached([
                            "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                            "ipc", "call", "settings", "toggle"
                        ]);
                    }
                }
            }
        }
    }
}
