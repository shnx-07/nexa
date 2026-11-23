// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../../../services" as Services
import "../../../NewNexaUI" as NexaUI

Item {
    id: root

    anchors.fill: parent

    signal requestClose()

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/power.json"

    // Configuration state
    property int screenOffBattery: 300
    property int screenOffAc: 600
    property int lockBattery: 180
    property int lockAc: 300
    property int sleepBattery: 900
    property int sleepAc: 1800
    property bool batterySaverEnabled: true
    property int batterySaverThreshold: 20
    property bool lowBatteryAlerts: true
    property int warningPercent: 25
    property int criticalPercent: 10

    // Toast status
    property string toastMessage: ""
    property bool toastVisible: false

    function showToast(msg) {
        toastMessage = msg;
        toastVisible = true;
        toastTimer.restart();
    }

    Timer {
        id: toastTimer
        interval: 2200
        repeat: false
        onTriggered: root.toastVisible = false
    }

    // Live battery / power readings
    readonly property bool isCharging: Services.Battery ? Services.Battery.charging : false
    readonly property int batteryPercent: Services.Battery ? Math.round(Services.Battery.percentage) : 100

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    function loadConfig() {
        loadProcess.running = true;
    }

    function saveConfig() {
        var cfg = {
            "screen_off_battery": root.screenOffBattery,
            "screen_off_ac": root.screenOffAc,
            "lock_battery": root.lockBattery,
            "lock_ac": root.lockAc,
            "sleep_battery": root.sleepBattery,
            "sleep_ac": root.sleepAc,
            "battery_saver_enabled": root.batterySaverEnabled,
            "battery_saver_threshold": root.batterySaverThreshold,
            "low_battery_alerts": root.lowBatteryAlerts,
            "warning_percent": root.warningPercent,
            "critical_percent": root.criticalPercent
        };
        var jsonStr = JSON.stringify(cfg);
        saveProcess.command = [NexaUI.NexaTokens.nexadBin, "hypr", "idle", "set", jsonStr];
        saveProcess.running = true;
        showToast("Power settings saved & synced");
    }

    Process {
        id: loadProcess
        command: [NexaUI.NexaTokens.nexadBin, "hypr", "idle", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text && this.text.trim() !== "") {
                    try {
                        var c = JSON.parse(this.text);
                        root.screenOffBattery = c.screen_off_battery !== undefined ? c.screen_off_battery : 300;
                        root.screenOffAc = c.screen_off_ac !== undefined ? c.screen_off_ac : 600;
                        root.lockBattery = c.lock_battery !== undefined ? c.lock_battery : 180;
                        root.lockAc = c.lock_ac !== undefined ? c.lock_ac : 300;
                        root.sleepBattery = c.sleep_battery !== undefined ? c.sleep_battery : 900;
                        root.sleepAc = c.sleep_ac !== undefined ? c.sleep_ac : 1800;
                        root.batterySaverEnabled = c.battery_saver_enabled !== undefined ? c.battery_saver_enabled : true;
                        root.batterySaverThreshold = c.battery_saver_threshold !== undefined ? c.battery_saver_threshold : 20;
                        root.lowBatteryAlerts = c.low_battery_alerts !== undefined ? c.low_battery_alerts : true;
                        root.warningPercent = c.warning_percent !== undefined ? c.warning_percent : 25;
                        root.criticalPercent = c.critical_percent !== undefined ? c.critical_percent : 10;
                    } catch (e) {
                        console.warn("PowerSettings: failed to parse JSON", e);
                    }
                }
            }
        }
    }

    Process {
        id: saveProcess
        command: ["true"]
    }

    Component.onCompleted: {
        loadConfig();
    }

    // ────────────────────────────────────────────────────────────
    // REUSABLE INVERTED BONE CHIP
    // ────────────────────────────────────────────────────────────
    component PowerChip: Rectangle {
        id: pc
        property string chipText: ""
        property string iconText: ""
        property bool isSelected: false
        signal clicked()

        implicitWidth: pcLayout.implicitWidth + 24
        height: 30
        radius: root.rad(15)

        // Ryoku-style Inverted Bone plate when selected
        color: pc.isSelected
            ? NexaUI.NexaColors.text
            : (pcHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
        border.width: pc.isSelected ? 0 : 1
        border.color: pc.isSelected ? "transparent" : NexaUI.NexaColors.border

        Behavior on color { ColorAnimation { duration: 140 } }

        RowLayout {
            id: pcLayout
            anchors.centerIn: parent
            spacing: 6

            Text {
                visible: pc.iconText !== ""
                text: pc.iconText
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 13
                color: pc.isSelected ? NexaUI.NexaColors.surface : NexaUI.NexaColors.primary
            }

            Text {
                text: pc.chipText
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                font.weight: pc.isSelected ? Font.Bold : Font.Normal
                color: pc.isSelected ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
            }
        }

        MouseArea {
            id: pcHov
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pc.clicked()
        }
    }

    // ────────────────────────────────────────────────────────────
    // MAIN SCROLLABLE CONTENT
    // ────────────────────────────────────────────────────────────
    Flickable {
        anchors.fill: parent
        anchors.margins: 18
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 40
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        NexaUI.NexaSmoothScroll {}

        ColumnLayout {
            id: contentCol
            width: parent.width
            spacing: 16

            // ────────────────────────────────────────────────────────
            // 1. LIVE POWER & BATTERY TELEMETRY HERO CARD
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: heroCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: heroCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        Rectangle {
                            width: 44
                            height: 44
                            radius: root.rad(22)
                            color: root.isCharging ? NexaUI.NexaColors.primaryContainer : (root.batteryPercent <= 20 ? NexaUI.NexaColors.errorContainer : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: root.isCharging ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: root.isCharging ? "󱐋" : (root.batteryPercent > 20 ? "󰁹" : "󰂃")
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 20
                                color: root.isCharging ? NexaUI.NexaColors.primary : (root.batteryPercent <= 20 ? NexaUI.NexaColors.error : NexaUI.NexaColors.text)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            RowLayout {
                                spacing: 8

                                Text {
                                    text: root.isCharging ? "Plugged In & Charging (" + root.batteryPercent + "%)" : "Running on Battery (" + root.batteryPercent + "%)"
                                    font.family: NexaUI.NexaTypography.familyDisplay
                                    font.pixelSize: 16
                                    font.bold: true
                                    color: NexaUI.NexaColors.text
                                }

                                Rectangle {
                                    visible: root.batterySaverEnabled && !root.isCharging && root.batteryPercent <= root.batterySaverThreshold
                                    height: 20
                                    width: bSaverTxt.implicitWidth + 14
                                    radius: root.rad(10)
                                    color: NexaUI.NexaColors.errorContainer
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.error

                                    Text {
                                        id: bSaverTxt
                                        anchors.centerIn: parent
                                        text: "󰂃 Safe Mode Active"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: NexaUI.NexaColors.onErrorContainer
                                    }
                                }
                            }

                            Text {
                                text: Services.SystemState.powerSaverActive
                                    ? "Active Profile: Dynamic Power-Saver Active (GPU Shaders & Blurs Throttled)"
                                    : (root.isCharging ? "Active Profile: AC High Performance & Full Visual Fidelity" : "Active Profile: Balanced Battery Mode")
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        // Sync Daemon Pill
                        Rectangle {
                            implicitWidth: syncTxt.implicitWidth + 28
                            height: 32
                            radius: root.rad(16)
                            color: syncHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6

                                Text {
                                    text: "󰑐"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 13
                                    color: NexaUI.NexaColors.primary
                                }

                                Text {
                                    id: syncTxt
                                    text: "Sync Daemon"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                            }

                            MouseArea {
                                id: syncHov
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.saveConfig()
                            }
                        }
                    }

                    // Battery Level Visual Bar
                    Rectangle {
                        Layout.fillWidth: true
                        height: 6
                        radius: 3
                        color: NexaUI.NexaColors.surfaceContainerHighest

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(8, parent.width * (Math.min(100, Math.max(0, root.batteryPercent)) / 100.0))
                            radius: 3
                            color: root.isCharging ? NexaUI.NexaColors.primary : (root.batteryPercent <= 20 ? NexaUI.NexaColors.error : NexaUI.NexaColors.primary)

                            Behavior on width {
                                NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
                            }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────
            // 2. DYNAMIC POWER-SAVER & VISUAL OPTIMIZATION
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: dynSaverCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: dynSaverCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    // Header Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: root.rad(20)
                            color: Services.SystemState.powerSaverActive ? Qt.rgba(0.2, 0.8, 0.4, 0.15) : NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: Services.SystemState.powerSaverActive ? "󰌪" : "󱐋"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 18
                                color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: "Dynamic Power-Saver & Visual Optimization"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Toggles off heavy QML blurs and multi-pass shaders when on battery or saver mode"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        // Status Badge
                        Rectangle {
                            height: 26
                            implicitWidth: statusBadgeText.implicitWidth + 20
                            radius: root.rad(13)
                            color: Services.SystemState.powerSaverActive ? Qt.rgba(0.2, 0.8, 0.4, 0.15) : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.border

                            Text {
                                id: statusBadgeText
                                anchors.centerIn: parent
                                text: Services.SystemState.powerSaverActive ? "🌿 Power-Saver Active" : "⚡ Standard / Performance"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.bold: true
                                color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.primary
                            }
                        }
                    }

                    // Live Status Banner
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: root.rad(8)
                        color: Services.SystemState.powerSaverActive ? Qt.rgba(0.2, 0.8, 0.4, 0.08) : NexaUI.NexaColors.surfaceContainerHigh
                        border.width: 1
                        border.color: Services.SystemState.powerSaverActive ? Qt.rgba(0.2, 0.8, 0.4, 0.25) : NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            Text {
                                text: Services.SystemState.powerSaverActive ? "󰂄" : "󱐋"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 14
                                color: Services.SystemState.powerSaverActive ? "#4ade80" : NexaUI.NexaColors.primary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: Services.SystemState.powerSaverActive
                                    ? "Power saving engaged: Multi-pass shaders, ambient blurs, and frame animations are throttled."
                                    : "Full fidelity active: All multi-pass shaders, directional shadows, and glass optics rendering."
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.text
                            }
                        }
                    }

                    // Policy Selector
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "DYNAMIC POWER-SAVER MODE"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 8

                            PowerChip {
                                chipText: "Auto (When on Battery)"
                                iconText: "󰁹"
                                isSelected: Services.SystemState.powerSaverMode === "auto"
                                onClicked: {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "saver", "auto"]);
                                    root.showToast("Dynamic Power-Saver: Auto");
                                }
                            }

                            PowerChip {
                                chipText: "Always Enabled"
                                iconText: "🌿"
                                isSelected: Services.SystemState.powerSaverMode === "enabled"
                                onClicked: {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "saver", "enabled"]);
                                    root.showToast("Dynamic Power-Saver: Always Enabled");
                                }
                            }

                            PowerChip {
                                chipText: "Disabled (Full Fidelity)"
                                iconText: "󰓅"
                                isSelected: Services.SystemState.powerSaverMode === "disabled"
                                onClicked: {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "saver", "disabled"]);
                                    root.showToast("Dynamic Power-Saver: Disabled");
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }
                    }

                    // CPU Governor Profile Selector
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "HARDWARE POWER PROFILE (CPU FREQUENCY SCALING)"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 8

                            PowerChip {
                                chipText: "Power Saver"
                                iconText: "󰌪"
                                isSelected: Services.SystemState.powerProfile === "power-saver"
                                onClicked: {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", "power-saver"]);
                                    root.showToast("CPU Profile: Power Saver");
                                }
                            }

                            PowerChip {
                                chipText: "Balanced"
                                iconText: "󰾅"
                                isSelected: Services.SystemState.powerProfile === "balanced"
                                onClicked: {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", "balanced"]);
                                    root.showToast("CPU Profile: Balanced");
                                }
                            }

                            PowerChip {
                                chipText: "Performance"
                                iconText: "󰓅"
                                isSelected: Services.SystemState.powerProfile === "performance"
                                onClicked: {
                                    Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", "performance"]);
                                    root.showToast("CPU Profile: Performance");
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.border
                        opacity: 0.5
                    }

                    // Dynamic GPU Optics Throttling Toggle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Dynamic GPU Optics & Shader Throttling"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: "Automatically bypass multi-pass shaders and contact shadow blurs when power-saver is active"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        NexaUI.NexaToggle {
                            checked: Services.SystemState.dynamicOpticsReduction
                            onToggled: {
                                Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "optics", "toggle"]);
                                root.showToast("Dynamic GPU optics throttling updated");
                            }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────
            // 3. SCREEN LIGHT & DISPLAY TIMEOUT
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: lightCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: lightCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: root.rad(20)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: "󰌵"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 18
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: "Screen Light & Backlight Timeout"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Turns off display backlight when idle to preserve power and panel life"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    // On Battery Chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "WHEN RUNNING ON BATTERY"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "1 min", secs: 60 },
                                    { label: "2 min", secs: 120 },
                                    { label: "3 min", secs: 180 },
                                    { label: "5 min", secs: 300 },
                                    { label: "10 min", secs: 600 },
                                    { label: "15 min", secs: 900 },
                                    { label: "Never", secs: 0 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.screenOffBattery === modelData.secs
                                    onClicked: {
                                        root.screenOffBattery = modelData.secs;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }

                    // When Plugged In AC Chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "WHEN PLUGGED INTO POWER (AC)"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "3 min", secs: 180 },
                                    { label: "5 min", secs: 300 },
                                    { label: "10 min", secs: 600 },
                                    { label: "15 min", secs: 900 },
                                    { label: "30 min", secs: 1800 },
                                    { label: "Never", secs: 0 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.screenOffAc === modelData.secs
                                    onClicked: {
                                        root.screenOffAc = modelData.secs;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────
            // 4. SLEEP & SYSTEM SUSPEND
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: sleepCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: sleepCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: root.rad(20)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: "󰤄"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 18
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: "Sleep & Suspend Device"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Places device into low-power RAM suspend state after inactivity"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    // On Battery Sleep Chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "ON BATTERY, SUSPEND AFTER"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "5 min", secs: 300 },
                                    { label: "10 min", secs: 600 },
                                    { label: "15 min", secs: 900 },
                                    { label: "30 min", secs: 1800 },
                                    { label: "1 hour", secs: 3600 },
                                    { label: "Never", secs: 0 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.sleepBattery === modelData.secs
                                    onClicked: {
                                        root.sleepBattery = modelData.secs;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }

                    // When Plugged In AC Sleep Chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "WHEN PLUGGED IN, SUSPEND AFTER"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "15 min", secs: 900 },
                                    { label: "30 min", secs: 1800 },
                                    { label: "1 hour", secs: 3600 },
                                    { label: "2 hours", secs: 7200 },
                                    { label: "Never", secs: 0 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.sleepAc === modelData.secs
                                    onClicked: {
                                        root.sleepAc = modelData.secs;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────
            // 5. SAFE MODE & BATTERY SAVER
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: safeCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: safeCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: root.rad(20)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: "󰂎"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 18
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: "Safe Mode (Battery Saver)"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Extends battery longevity by engaging conservative power policies under threshold"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        NexaUI.NexaToggle {
                            checked: root.batterySaverEnabled
                            onToggled: {
                                root.batterySaverEnabled = !root.batterySaverEnabled;
                                root.saveConfig();
                            }
                        }
                    }

                    // Threshold selector chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        opacity: root.batterySaverEnabled ? 1.0 : 0.45
                        enabled: root.batterySaverEnabled

                        Text {
                            text: "ENGAGE SAFE MODE AUTOMATICALLY WHEN BATTERY DROPS BELOW"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "10% Battery", pct: 10 },
                                    { label: "15% Battery", pct: 15 },
                                    { label: "20% Battery", pct: 20 },
                                    { label: "25% Battery", pct: 25 },
                                    { label: "30% Battery", pct: 30 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.batterySaverThreshold === modelData.pct
                                    onClicked: {
                                        root.batterySaverThreshold = modelData.pct;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────
            // 6. INACTIVITY SCREEN LOCK
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: lockCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: lockCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: root.rad(20)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: "󰌾"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 18
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: "Inactivity Screen Lock"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Locks session and protects privacy after a period of idle inactivity"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    // Lock Battery Chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "ON BATTERY, LOCK AFTER"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "1 min", secs: 60 },
                                    { label: "2 min", secs: 120 },
                                    { label: "3 min", secs: 180 },
                                    { label: "5 min", secs: 300 },
                                    { label: "10 min", secs: 600 },
                                    { label: "Never", secs: 0 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.lockBattery === modelData.secs
                                    onClicked: {
                                        root.lockBattery = modelData.secs;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }

                    // Lock AC Chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "WHEN PLUGGED IN, LOCK AFTER"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [
                                    { label: "2 min", secs: 120 },
                                    { label: "5 min", secs: 300 },
                                    { label: "10 min", secs: 600 },
                                    { label: "15 min", secs: 900 },
                                    { label: "30 min", secs: 1800 },
                                    { label: "Never", secs: 0 }
                                ]
                                PowerChip {
                                    required property var modelData
                                    chipText: modelData.label
                                    isSelected: root.lockAc === modelData.secs
                                    onClicked: {
                                        root.lockAc = modelData.secs;
                                        root.saveConfig();
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────
            // 7. BATTERY ALERTS & THRESHOLD CALIBRATION
            // ────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: batAlertsCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: batAlertsCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    // Card Title Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: root.rad(20)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: "󰂃"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 18
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: "Low-Battery & Charging Alerts"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Discharge warnings, threshold calibration & test notifications"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        NexaUI.NexaToggle {
                            checked: root.lowBatteryAlerts
                            onToggled: (chk) => {
                                root.lowBatteryAlerts = chk;
                                root.saveConfig();
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.border
                        opacity: 0.5
                    }

                    // Warning Threshold Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        opacity: root.lowBatteryAlerts ? 1.0 : 0.45
                        enabled: root.lowBatteryAlerts

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "First Warning Threshold"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: "Send a reminder to plug in when battery drops below this level"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [15, 20, 25, 30]
                                PowerChip {
                                    required property int modelData
                                    chipText: modelData + "%"
                                    isSelected: root.warningPercent === modelData
                                    onClicked: {
                                        root.warningPercent = modelData;
                                        root.saveConfig();
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.border
                        opacity: 0.5
                    }

                    // Critical Threshold Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        opacity: root.lowBatteryAlerts ? 1.0 : 0.45
                        enabled: root.lowBatteryAlerts

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Critical Battery Threshold"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: "Urgent audio chime and notification before imminent power-off"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        RowLayout {
                            spacing: 6
                            Repeater {
                                model: [5, 8, 10, 12]
                                PowerChip {
                                    required property int modelData
                                    chipText: modelData + "%"
                                    isSelected: root.criticalPercent === modelData
                                    onClicked: {
                                        root.criticalPercent = modelData;
                                        root.saveConfig();
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.border
                        opacity: 0.5
                    }

                    // Test Notification Row
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            Layout.fillWidth: true
                            text: "Verify notification & chime delivery"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.mutedText
                        }

                        Rectangle {
                            implicitWidth: testAlertTxt.implicitWidth + 24
                            height: 32
                            radius: root.rad(16)
                            color: testHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6

                                Text {
                                    text: "󰂃"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 13
                                    color: NexaUI.NexaColors.primary
                                }

                                Text {
                                    id: testAlertTxt
                                    text: "Send Test Alert"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                            }

                            MouseArea {
                                id: testHov
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Quickshell.execDetached(["notify-send", "-a", "NEXA Power", "-i", "battery-low", "Battery Alert (Test)", "Your battery is currently at " + root.batteryPercent + "%. Please connect AC charger."]);
                                    root.showToast("Test notification dispatched");
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // FLOATING TOAST POPUP
    // ────────────────────────────────────────────────────────────
    Rectangle {
        id: toast
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        anchors.horizontalCenter: parent.horizontalCenter
        width: toastTextItem.implicitWidth + 36
        height: 38
        radius: root.rad(19)
        color: NexaUI.NexaColors.surfaceContainerHighest
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.border
        opacity: root.toastVisible ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        Row {
            anchors.centerIn: parent
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰄬"
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 14
                color: NexaUI.NexaColors.primary
            }

            Text {
                id: toastTextItem
                anchors.verticalCenter: parent.verticalCenter
                text: root.toastMessage
                font.family: NexaUI.NexaTypography.familyBody
                font.pixelSize: 12
                font.weight: Font.Medium
                color: NexaUI.NexaColors.text
            }
        }
    }
}
