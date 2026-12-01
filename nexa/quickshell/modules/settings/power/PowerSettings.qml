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

    // ────────────────────────────────────────────────────────────
    // WIFI-POPUP THEME PALETTE (1:1 Ryoku Amber / Obsidian Tokens)
    // ────────────────────────────────────────────────────────────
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
    readonly property string bodyFont: NexaUI.NexaTypography.familyBody
    readonly property string displayFont: NexaUI.NexaTypography.familyDisplay
    readonly property string iconFont: NexaUI.NexaTypography.familyIcon

    // Active subtab: 0 = Screen & Sleep, 1 = Power & Performance, 2 = Alerts & Health
    property int activeTab: 0

    // ────────────────────────────────────────────────────────────
    // PERSISTED POWER & SLEEP CONFIG STATE
    // ────────────────────────────────────────────────────────────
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

    // Extended Native Rust Engine Options
    property bool dimEnabled: true
    property int dimPercent: 10
    property bool lockOnSleep: true
    property string sleepMode: "suspend"
    property string lidBattery: "sleep"
    property string lidAc: "clamshell"
    property bool mediaInhibit: true
    property bool stayAwake: false
    property double stayAwakeUntil: 0

    // Live Hardware Capabilities & Engine Telemetry
    property bool canSuspend: true
    property bool canHibernate: false
    property bool canSuspendThenHibernate: false
    property bool hasLidSwitch: true
    property bool daemonRunning: true

    // Live Battery Readings
    readonly property bool isCharging: Services.SystemState.batteryCharging
    readonly property bool onBattery: Services.SystemState.onBattery
    readonly property int batteryPercent: Math.round(Services.SystemState.batteryPercentage)
    readonly property real batteryWatts: Services.SystemState.batteryWatts
    readonly property int batteryHealth: Math.round(Services.SystemState.batteryHealth)
    readonly property int timeToFull: Services.SystemState.batteryTimeToFull
    readonly property int timeToEmpty: Services.SystemState.batteryTimeToEmpty

    // Toast Notification
    property string toastMessage: ""
    property bool toastVisible: false
    property bool savingInFlight: false

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    function showToast(msg) {
        toastMessage = msg;
        toastVisible = true;
        toastTimer.restart();
    }

    function formatTimeout(sec) {
        if (sec <= 0) return "Never";
        if (sec < 60) return sec + "s";
        if (sec % 3600 === 0) {
            var h = sec / 3600;
            return h === 1 ? "1 hr" : h + " hrs";
        }
        return Math.round(sec / 60) + " min";
    }

    function formatMinutesEta(mins) {
        if (!mins || mins <= 0) return "Calculating...";
        var h = Math.floor(mins / 60);
        var m = mins % 60;
        if (h > 0) return h + "h " + m + "m";
        return m + " min";
    }

    Timer {
        id: toastTimer
        interval: 2200
        repeat: false
        onTriggered: root.toastVisible = false
    }

    Timer {
        id: saveGuardTimer
        interval: 600
        repeat: false
        onTriggered: root.savingInFlight = false
    }

    function applyIdleConfig(c) {
        if (!c) return;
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

        root.dimEnabled = c.dim_enabled !== undefined ? c.dim_enabled : true;
        root.dimPercent = c.dim_percent !== undefined ? c.dim_percent : 10;
        root.lockOnSleep = c.lock_on_sleep !== undefined ? c.lock_on_sleep : true;
        root.sleepMode = c.sleep_mode !== undefined ? c.sleep_mode : "suspend";
        root.lidBattery = c.lid_battery !== undefined ? c.lid_battery : "sleep";
        root.lidAc = c.lid_ac !== undefined ? c.lid_ac : "clamshell";
        root.mediaInhibit = c.media_inhibit !== undefined ? c.media_inhibit : true;
        root.stayAwake = c.stay_awake_active !== undefined ? !!c.stay_awake_active : (c.stay_awake !== undefined ? !!c.stay_awake : false);
        root.stayAwakeUntil = c.stay_awake_until !== undefined ? c.stay_awake_until : 0;

        if (c.can_suspend !== undefined) root.canSuspend = !!c.can_suspend;
        if (c.can_hibernate !== undefined) root.canHibernate = !!c.can_hibernate;
        if (c.can_suspend_then_hibernate !== undefined) root.canSuspendThenHibernate = !!c.can_suspend_then_hibernate;
        if (c.has_lid_switch !== undefined) root.hasLidSwitch = !!c.has_lid_switch;
        if (c.daemon_running !== undefined) root.daemonRunning = !!c.daemon_running;
    }

    function loadConfig() {
        loadProcess.running = true;
    }

    function saveConfig(customToast) {
        root.savingInFlight = true;
        saveGuardTimer.restart();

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
            "critical_percent": root.criticalPercent,
            "dim_enabled": root.dimEnabled,
            "dim_percent": root.dimPercent,
            "lock_on_sleep": root.lockOnSleep,
            "sleep_mode": root.sleepMode,
            "lid_battery": root.lidBattery,
            "lid_ac": root.lidAc,
            "media_inhibit": root.mediaInhibit,
            "stay_awake": root.stayAwake,
            "stay_awake_until": Math.floor(root.stayAwakeUntil)
        };

        saveProcess.command = [NexaUI.NexaTokens.nexadBin, "hypr", "idle", "set", JSON.stringify(cfg)];
        saveProcess.running = true;
        root.showToast(customToast ? customToast : "Saved & hot-reloaded in Rust engine");
    }

    function setStayAwakeDuration(seconds, label) {
        root.stayAwake = true;
        if (seconds <= 0) {
            root.stayAwakeUntil = 0;
        } else {
            root.stayAwakeUntil = Math.floor(Date.now() / 1000) + seconds;
        }
        root.saveConfig("Stay Awake: " + label);
    }

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/power.json"

    FileView {
        id: powerConfigWatcher
        path: root.configPath
        watchChanges: true
        onFileChanged: {
            if (!root.savingInFlight) {
                loadProcess.running = true;
            }
        }
    }

    Process {
        id: loadProcess
        command: [NexaUI.NexaTokens.nexadBin, "hypr", "idle", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text && this.text.trim() !== "") {
                    try {
                        root.applyIdleConfig(JSON.parse(this.text));
                    } catch (e) {
                        console.warn("PowerSettings: failed to parse config JSON", e);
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
    // REUSABLE WIFI-THEME COMPONENTS
    // ────────────────────────────────────────────────────────────

    component PowerChip: Rectangle {
        id: pc
        property string chipText: ""
        property string iconText: ""
        property bool isSelected: false
        property bool chipEnabled: true
        property string disabledHint: ""
        signal clicked()

        implicitWidth: pcLayout.implicitWidth + 22
        height: 30
        radius: root.rad(5)
        opacity: pc.chipEnabled ? 1.0 : 0.48

        color: pc.isSelected
            ? root.fillActive
            : (pcHov.containsMouse && pc.chipEnabled ? root.fillHover : "transparent")
        border.width: 1
        border.color: pc.isSelected ? root.seal : root.cardBorder

        Behavior on color { ColorAnimation { duration: 130 } }

        RowLayout {
            id: pcLayout
            anchors.centerIn: parent
            spacing: 6

            Text {
                visible: pc.iconText !== ""
                text: pc.iconText
                font.family: root.iconFont
                font.pixelSize: 13
                color: pc.isSelected ? root.seal : root.sumi
            }

            Text {
                text: pc.chipText
                font.family: root.mono
                font.pixelSize: 11
                font.weight: pc.isSelected ? Font.Bold : Font.Normal
                color: pc.isSelected ? root.seal : root.ink
            }
        }

        MouseArea {
            id: pcHov
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pc.chipEnabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
            onClicked: {
                if (pc.chipEnabled) {
                    pc.clicked();
                } else if (pc.disabledHint !== "") {
                    root.showToast(pc.disabledHint);
                }
            }
        }
    }

    component SectionCard: Rectangle {
        id: sc
        property string iconGlyph: ""
        property string titleText: ""
        property string subtitleText: ""
        property bool hasHeaderToggle: false
        property bool headerChecked: false
        signal headerToggled()
        default property alias bodyContent: bodyCol.data

        Layout.fillWidth: true
        implicitHeight: outerCardCol.implicitHeight + 28
        radius: root.rad(8)
        color: root.bg
        border.width: 1
        border.color: root.cardBorder

        ColumnLayout {
            id: outerCardCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    width: 36
                    height: 36
                    radius: root.rad(6)
                    color: root.fillActive
                    border.width: 1
                    border.color: root.seal

                    Text {
                        anchors.centerIn: parent
                        text: sc.iconGlyph
                        font.family: root.iconFont
                        font.pixelSize: 17
                        color: root.seal
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: sc.titleText
                        font.family: root.displayFont
                        font.pixelSize: 14
                        font.bold: true
                        color: root.ink
                    }

                    Text {
                        text: sc.subtitleText
                        font.family: root.bodyFont
                        font.pixelSize: 11
                        color: root.sumi
                    }
                }

                NexaUI.NexaToggle {
                    visible: sc.hasHeaderToggle
                    checked: sc.headerChecked
                    onToggled: sc.headerToggled()
                }
            }

            ColumnLayout {
                id: bodyCol
                Layout.fillWidth: true
                spacing: 12
            }
        }
    }

    component SubLabel: RowLayout {
        property string labelText: ""
        property bool isActiveSource: false
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: parent.labelText
            font.family: root.mono
            font.pixelSize: 10
            font.bold: true
            color: root.sumi
        }

        Rectangle {
            visible: parent.isActiveSource
            height: 16
            width: activeTagTxt.implicitWidth + 10
            radius: root.rad(4)
            color: root.fillActive
            border.width: 1
            border.color: root.seal

            Text {
                id: activeTagTxt
                anchors.centerIn: parent
                text: "ACTIVE"
                font.family: root.mono
                font.pixelSize: 8
                font.bold: true
                color: root.seal
            }
        }

        Item { Layout.fillWidth: true }
    }

    component CardDivider: Rectangle {
        Layout.fillWidth: true
        height: 1
        color: root.sep
        opacity: 0.65
    }

    component InlineToggleRow: RowLayout {
        id: itr
        property string titleText: ""
        property string descText: ""
        property bool checked: false
        signal toggled()

        Layout.fillWidth: true
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: itr.titleText
                font.family: root.bodyFont
                font.pixelSize: 12
                font.bold: true
                color: root.ink
            }

            Text {
                text: itr.descText
                font.family: root.bodyFont
                font.pixelSize: 11
                color: root.sumi
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        NexaUI.NexaToggle {
            checked: itr.checked
            onToggled: itr.toggled()
        }
    }

    component TelemetryRow: RowLayout {
        property string keyLabel: ""
        property string valLabel: ""
        property bool highlightVal: false
        Layout.fillWidth: true

        Text {
            text: parent.keyLabel
            font.family: root.bodyFont
            font.pixelSize: 12
            color: root.sumi
            Layout.preferredWidth: 160
        }

        Text {
            text: parent.valLabel
            font.family: root.mono
            font.pixelSize: 12
            font.bold: parent.highlightVal
            color: parent.highlightVal ? root.seal : root.ink
            Layout.fillWidth: true
        }
    }

    // ────────────────────────────────────────────────────────────
    // MAIN PAGE STRUCTURE: PINNED HEADER + SUBTABS + CONTENT
    // ────────────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        // ── 1. Pinned Live Telemetry & Stay-Awake Card ───────────
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroCol.implicitHeight + 24
            radius: root.rad(8)
            color: root.bg
            border.width: 1
            border.color: root.stayAwake ? root.seal : root.cardBorder

            ColumnLayout {
                id: heroCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // Status Icon Box
                    Rectangle {
                        width: 40
                        height: 40
                        radius: root.rad(6)
                        color: (root.isCharging || !root.onBattery)
                            ? root.fillActive
                            : (root.batteryPercent <= 20 ? NexaUI.NexaColors.errorContainer : root.fillIdle)
                        border.width: 1
                        border.color: (root.isCharging || !root.onBattery) ? root.seal : root.cardBorder

                        Text {
                            anchors.centerIn: parent
                            text: root.stayAwake
                                ? "󰅶"
                                : ((root.isCharging || !root.onBattery) ? "󱐋" : (root.batteryPercent <= 20 ? "󰂃" : "󰁹"))
                            font.family: root.iconFont
                            font.pixelSize: 18
                            color: (root.isCharging || !root.onBattery || root.stayAwake)
                                ? root.seal
                                : (root.batteryPercent <= 20 ? NexaUI.NexaColors.error : root.ink)
                        }
                    }

                    // Live Summary Text
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            spacing: 8

                            Text {
                                text: root.onBattery
                                    ? ("Running on Battery (" + root.batteryPercent + "%)")
                                    : (root.isCharging
                                        ? ("Plugged In & Charging (" + root.batteryPercent + "%)")
                                        : ("Plugged Into AC (" + root.batteryPercent + "%)"))
                                font.family: root.displayFont
                                font.pixelSize: 15
                                font.bold: true
                                color: root.ink
                            }

                            Rectangle {
                                visible: root.batteryWatts > 0.1
                                height: 18
                                width: wattTxt.implicitWidth + 12
                                radius: root.rad(4)
                                color: root.fillIdle
                                border.width: 1
                                border.color: root.sep

                                Text {
                                    id: wattTxt
                                    anchors.centerIn: parent
                                    text: root.batteryWatts.toFixed(1) + " W"
                                    font.family: root.mono
                                    font.pixelSize: 9
                                    color: root.sumi
                                }
                            }

                            Rectangle {
                                visible: root.batterySaverEnabled && root.onBattery && root.batteryPercent <= root.batterySaverThreshold
                                height: 18
                                width: safeBadgeTxt.implicitWidth + 12
                                radius: root.rad(4)
                                color: NexaUI.NexaColors.errorContainer
                                border.width: 1
                                border.color: NexaUI.NexaColors.error

                                Text {
                                    id: safeBadgeTxt
                                    anchors.centerIn: parent
                                    text: "SAFE MODE"
                                    font.family: root.mono
                                    font.pixelSize: 9
                                    font.bold: true
                                    color: NexaUI.NexaColors.onErrorContainer
                                }
                            }
                        }

                        Text {
                            text: root.stayAwake
                                ? "Stay Awake Override Engaged · Screen light, lock & sleep timers paused"
                                : ("Native Rust Engine · "
                                    + (root.onBattery ? "Battery" : "AC") + " Rules · "
                                    + "Screen: " + root.formatTimeout(root.onBattery ? root.screenOffBattery : root.screenOffAc)
                                    + " · Lock: " + root.formatTimeout(root.onBattery ? root.lockBattery : root.lockAc)
                                    + " · Sleep: " + root.formatTimeout(root.onBattery ? root.sleepBattery : root.sleepAc))
                            font.family: root.mono
                            font.pixelSize: 10
                            color: root.stayAwake ? root.seal : root.sumi
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    // Stay Awake (Caffeine) Quick Toggle Pill
                    Rectangle {
                        implicitWidth: awakeRow.implicitWidth + 20
                        height: 30
                        radius: root.rad(5)
                        color: root.stayAwake
                            ? root.fillActive
                            : (awakeHov.containsMouse ? root.fillHover : root.fillIdle)
                        border.width: 1
                        border.color: root.stayAwake ? root.seal : root.cardBorder

                        RowLayout {
                            id: awakeRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                text: "󰅶"
                                font.family: root.iconFont
                                font.pixelSize: 13
                                color: root.stayAwake ? root.seal : root.sumi
                            }

                            Text {
                                text: root.stayAwake ? "Awake: ON" : "Stay Awake"
                                font.family: root.mono
                                font.pixelSize: 10
                                font.weight: root.stayAwake ? Font.Bold : Font.Medium
                                color: root.stayAwake ? root.seal : root.ink
                            }
                        }

                        MouseArea {
                            id: awakeHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.stayAwake = !root.stayAwake;
                                root.stayAwakeUntil = 0;
                                root.saveConfig(root.stayAwake ? "Stay Awake enabled (timers paused)" : "Stay Awake disabled (timers active)");
                            }
                        }
                    }

                    // Sync Engine Pill
                    Rectangle {
                        implicitWidth: syncRow.implicitWidth + 18
                        height: 30
                        radius: root.rad(5)
                        color: syncHov.containsMouse ? root.fillHover : root.fillIdle
                        border.width: 1
                        border.color: root.cardBorder

                        RowLayout {
                            id: syncRow
                            anchors.centerIn: parent
                            spacing: 5

                            Text {
                                text: "󰑐"
                                font.family: root.iconFont
                                font.pixelSize: 13
                                color: root.seal
                            }

                            Text {
                                text: "Sync"
                                font.family: root.mono
                                font.pixelSize: 10
                                color: root.ink
                            }
                        }

                        MouseArea {
                            id: syncHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.saveConfig("Synced Native Rust Power Engine");
                                root.loadConfig();
                            }
                        }
                    }
                }

                // Stay Awake Duration Selector Strip (shown when Stay Awake is ON)
                RowLayout {
                    visible: root.stayAwake
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "KEEP AWAKE DURATION:"
                        font.family: root.mono
                        font.pixelSize: 9
                        font.bold: true
                        color: root.sumi
                    }

                    PowerChip {
                        chipText: "Indefinite"
                        isSelected: root.stayAwake && root.stayAwakeUntil === 0
                        onClicked: root.setStayAwakeDuration(0, "Indefinite")
                    }

                    PowerChip {
                        chipText: "30 min"
                        isSelected: false
                        onClicked: root.setStayAwakeDuration(1800, "30 minutes")
                    }

                    PowerChip {
                        chipText: "1 hour"
                        isSelected: false
                        onClicked: root.setStayAwakeDuration(3600, "1 hour")
                    }

                    PowerChip {
                        chipText: "2 hours"
                        isSelected: false
                        onClicked: root.setStayAwakeDuration(7200, "2 hours")
                    }

                    Item { Layout.fillWidth: true }
                }

                // Charge Bar
                Rectangle {
                    Layout.fillWidth: true
                    height: 5
                    radius: 2.5
                    color: root.fillIdle

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(6, parent.width * (Math.min(100, Math.max(0, root.batteryPercent)) / 100.0))
                        radius: 2.5
                        color: (!root.onBattery || root.isCharging)
                            ? root.seal
                            : (root.batteryPercent <= 20 ? NexaUI.NexaColors.error : root.seal)

                        Behavior on width {
                            NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
        }

        // ── 2. Segmented Tab Bar (1:1 WifiPopup Subtabs Style) ───
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { idx: 0, icon: "󰒲", label: "Screen & Sleep" },
                    { idx: 1, icon: "󰓅", label: "Power & Performance" },
                    { idx: 2, icon: "󰂄", label: "Alerts & Health" }
                ]

                Rectangle {
                    id: tabBtn
                    required property var modelData
                    readonly property bool selected: root.activeTab === modelData.idx

                    Layout.fillWidth: true
                    height: 32
                    radius: root.rad(6)
                    color: selected
                        ? root.fillActive
                        : (tabMouse.containsMouse ? root.fillHover : root.fillIdle)
                    border.width: 1
                    border.color: selected ? root.seal : root.sep

                    Behavior on color { ColorAnimation { duration: 120 } }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 7

                        Text {
                            text: tabBtn.modelData.icon
                            font.family: root.iconFont
                            font.pixelSize: 13
                            color: tabBtn.selected ? root.seal : root.sumi
                        }

                        Text {
                            text: tabBtn.modelData.label
                            font.family: root.mono
                            font.pixelSize: 11
                            font.weight: tabBtn.selected ? Font.Bold : Font.Normal
                            color: tabBtn.selected ? root.seal : root.ink
                        }
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.activeTab = tabBtn.modelData.idx;
                            tabFlickable.contentY = 0;
                        }
                    }
                }
            }
        }

        // ── 3. Scrollable Tab Content ────────────────────────────
        Flickable {
            id: tabFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: activeTabStack.implicitHeight + 28
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            NexaUI.NexaSmoothScroll {}

            ColumnLayout {
                id: activeTabStack
                width: parent.width
                spacing: 14

                // ════════════════════════════════════════════════
                // TAB 0: SCREEN & SLEEP (TIMEOUTS, LOCK, SLEEP, LID)
                // ════════════════════════════════════════════════
                ColumnLayout {
                    visible: root.activeTab === 0
                    Layout.fillWidth: true
                    spacing: 14

                    // Card A: Screen Light & Smart Pre-Off Dimming
                    SectionCard {
                        iconGlyph: "󰛨"
                        titleText: "Screen Light & Backlight Timeout"
                        subtitleText: "Turns off display backlight & DPMS when idle to preserve panel life"

                        InlineToggleRow {
                            titleText: "Smart Pre-Off Dimming"
                            descText: "Gently dims display before turning off; restores exact brightness on input"
                            checked: root.dimEnabled
                            onToggled: {
                                root.dimEnabled = !root.dimEnabled;
                                root.saveConfig();
                            }
                        }

                        RowLayout {
                            visible: root.dimEnabled
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "DIM LEVEL:"
                                font.family: root.mono
                                font.pixelSize: 10
                                font.bold: true
                                color: root.sumi
                                Layout.rightMargin: 4
                            }

                            Repeater {
                                model: [5, 10, 20, 30]
                                PowerChip {
                                    required property int modelData
                                    chipText: modelData + "%"
                                    isSelected: root.dimPercent === modelData
                                    onClicked: {
                                        root.dimPercent = modelData;
                                        root.saveConfig();
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        CardDivider {}

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "WHEN RUNNING ON BATTERY"
                                isActiveSource: root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "1 min", val: 60 },
                                        { label: "2 min", val: 120 },
                                        { label: "3 min", val: 180 },
                                        { label: "5 min", val: 300 },
                                        { label: "10 min", val: 600 },
                                        { label: "15 min", val: 900 },
                                        { label: "Never", val: 0 }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        isSelected: root.screenOffBattery === modelData.val
                                        onClicked: {
                                            root.screenOffBattery = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "WHEN PLUGGED INTO POWER (AC)"
                                isActiveSource: !root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "3 min", val: 180 },
                                        { label: "5 min", val: 300 },
                                        { label: "10 min", val: 600 },
                                        { label: "15 min", val: 900 },
                                        { label: "30 min", val: 1800 },
                                        { label: "Never", val: 0 }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        isSelected: root.screenOffAc === modelData.val
                                        onClicked: {
                                            root.screenOffAc = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Card B: Inactivity Screen Lock
                    SectionCard {
                        iconGlyph: "󰌾"
                        titleText: "Inactivity Screen Lock"
                        subtitleText: "Locks session automatically after idle inactivity or before system sleep"

                        InlineToggleRow {
                            titleText: "Lock Automatically on Sleep & Lid Close"
                            descText: "Secures your session via logind PrepareForSleep before RAM suspend"
                            checked: root.lockOnSleep
                            onToggled: {
                                root.lockOnSleep = !root.lockOnSleep;
                                root.saveConfig();
                            }
                        }

                        CardDivider {}

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "ON BATTERY, LOCK AFTER"
                                isActiveSource: root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "1 min", val: 60 },
                                        { label: "2 min", val: 120 },
                                        { label: "3 min", val: 180 },
                                        { label: "5 min", val: 300 },
                                        { label: "10 min", val: 600 },
                                        { label: "Never", val: 0 }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        isSelected: root.lockBattery === modelData.val
                                        onClicked: {
                                            root.lockBattery = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "WHEN PLUGGED IN, LOCK AFTER"
                                isActiveSource: !root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "2 min", val: 120 },
                                        { label: "5 min", val: 300 },
                                        { label: "10 min", val: 600 },
                                        { label: "15 min", val: 900 },
                                        { label: "30 min", val: 1800 },
                                        { label: "Never", val: 0 }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        isSelected: root.lockAc === modelData.val
                                        onClicked: {
                                            root.lockAc = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Card C: Sleep & Suspend Device
                    SectionCard {
                        iconGlyph: "󰤄"
                        titleText: "Sleep & Suspend Device"
                        subtitleText: "Places laptop into low-power sleep state after extended inactivity"

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "SLEEP ACTION MODE"
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                PowerChip {
                                    chipText: "Suspend (RAM)"
                                    iconText: "󰤄"
                                    isSelected: root.sleepMode === "suspend"
                                    onClicked: {
                                        root.sleepMode = "suspend";
                                        root.saveConfig();
                                    }
                                }

                                PowerChip {
                                    chipText: "Suspend → Hibernate"
                                    iconText: "󰋊"
                                    isSelected: root.sleepMode === "suspend-then-hibernate"
                                    chipEnabled: root.canSuspendThenHibernate
                                    disabledHint: "Unavailable: requires a disk swap partition/file (zram-only detected)"
                                    onClicked: {
                                        root.sleepMode = "suspend-then-hibernate";
                                        root.saveConfig();
                                    }
                                }

                                PowerChip {
                                    chipText: "Hibernate (Disk)"
                                    iconText: "󰋊"
                                    isSelected: root.sleepMode === "hibernate"
                                    chipEnabled: root.canHibernate
                                    disabledHint: "Unavailable: requires a disk swap partition/file (zram-only detected)"
                                    onClicked: {
                                        root.sleepMode = "hibernate";
                                        root.saveConfig();
                                    }
                                }
                            }
                        }

                        CardDivider {}

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "ON BATTERY, SUSPEND AFTER"
                                isActiveSource: root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "5 min", val: 300 },
                                        { label: "10 min", val: 600 },
                                        { label: "15 min", val: 900 },
                                        { label: "30 min", val: 1800 },
                                        { label: "1 hour", val: 3600 },
                                        { label: "Never", val: 0 }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        isSelected: root.sleepBattery === modelData.val
                                        onClicked: {
                                            root.sleepBattery = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "WHEN PLUGGED IN, SUSPEND AFTER"
                                isActiveSource: !root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "15 min", val: 900 },
                                        { label: "30 min", val: 1800 },
                                        { label: "1 hour", val: 3600 },
                                        { label: "2 hours", val: 7200 },
                                        { label: "Never", val: 0 }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        isSelected: root.sleepAc === modelData.val
                                        onClicked: {
                                            root.sleepAc = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Card D: Laptop Lid Close & Media Inhibitors
                    SectionCard {
                        iconGlyph: "󰌢"
                        titleText: "Lid Close & Media Inhibitors"
                        subtitleText: "Independent AC vs. Battery lid behavior and active playback protection"

                        ColumnLayout {
                            visible: root.hasLidSwitch
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "WHEN LID CLOSES ON BATTERY"
                                isActiveSource: root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "Sleep", val: "sleep", icon: "󰤄" },
                                        { label: "Lock Only", val: "lock", icon: "󰌾" },
                                        { label: "Do Nothing", val: "ignore", icon: "󰒲" }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        iconText: modelData.icon
                                        isSelected: root.lidBattery === modelData.val
                                        onClicked: {
                                            root.lidBattery = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            visible: root.hasLidSwitch
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel {
                                labelText: "WHEN LID CLOSES PLUGGED IN (AC)"
                                isActiveSource: !root.onBattery
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "Clamshell (Ext. Display)", val: "clamshell", icon: "󰍹" },
                                        { label: "Sleep", val: "sleep", icon: "󰤄" },
                                        { label: "Lock Only", val: "lock", icon: "󰌾" },
                                        { label: "Do Nothing", val: "ignore", icon: "󰒲" }
                                    ]
                                    PowerChip {
                                        required property var modelData
                                        chipText: modelData.label
                                        iconText: modelData.icon
                                        isSelected: root.lidAc === modelData.val
                                        onClicked: {
                                            root.lidAc = modelData.val;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: root.lidAc === "clamshell"
                                text: "Clamshell disables the internal laptop panel when an external monitor is attached, or safely sleeps if none is connected."
                                font.family: root.bodyFont
                                font.pixelSize: 10
                                color: root.sumi
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }

                        CardDivider { visible: root.hasLidSwitch }

                        InlineToggleRow {
                            titleText: "Keep Awake During Active Media Playback"
                            descText: "Prevents dim, screen-off, lock, and suspend while audio/video players report Playing"
                            checked: root.mediaInhibit
                            onToggled: {
                                root.mediaInhibit = !root.mediaInhibit;
                                root.saveConfig();
                            }
                        }
                    }
                }

                // ════════════════════════════════════════════════
                // TAB 1: POWER & PERFORMANCE
                // ════════════════════════════════════════════════
                ColumnLayout {
                    visible: root.activeTab === 1
                    Layout.fillWidth: true
                    spacing: 14

                    // Card A: Dynamic Power-Saver & CPU Governor
                    SectionCard {
                        iconGlyph: "󰌪"
                        titleText: "Dynamic Power-Saver & CPU Scaling"
                        subtitleText: "Controls QML shader throttling and hardware CPU frequency governor"

                        // Status Banner
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: saverBannerRow.implicitHeight + 16
                            radius: root.rad(5)
                            color: Services.SystemState.powerSaverActive
                                ? root.fillActive
                                : root.fillIdle
                            border.width: 1
                            border.color: Services.SystemState.powerSaverActive ? root.seal : root.sep

                            RowLayout {
                                id: saverBannerRow
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 8

                                Text {
                                    text: Services.SystemState.powerSaverActive ? "󰌪" : "󰓅"
                                    font.family: root.iconFont
                                    font.pixelSize: 14
                                    color: Services.SystemState.powerSaverActive ? root.seal : root.sumi
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: Services.SystemState.powerSaverActive
                                        ? "Power-Saver Engaged: Multi-pass shaders, ambient blurs & animations are throttled."
                                        : "Full Visual Fidelity: All multi-pass shaders, shadows & glass optics are active."
                                    font.family: root.bodyFont
                                    font.pixelSize: 11
                                    color: root.ink
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel { labelText: "DYNAMIC POWER-SAVER MODE" }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                PowerChip {
                                    chipText: "Auto (When on Battery)"
                                    iconText: "󰁹"
                                    isSelected: Services.SystemState.powerSaverMode === "auto"
                                    onClicked: {
                                        Services.SystemState.powerSaverMode = "auto";
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "saver", "auto"]);
                                        root.showToast("Dynamic Power-Saver: Auto");
                                    }
                                }

                                PowerChip {
                                    chipText: "Always Enabled"
                                    iconText: "󰌪"
                                    isSelected: Services.SystemState.powerSaverMode === "enabled"
                                    onClicked: {
                                        Services.SystemState.powerSaverMode = "enabled";
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "saver", "enabled"]);
                                        root.showToast("Dynamic Power-Saver: Always Enabled");
                                    }
                                }

                                PowerChip {
                                    chipText: "Disabled (Full Fidelity)"
                                    iconText: "󰓅"
                                    isSelected: Services.SystemState.powerSaverMode === "disabled"
                                    onClicked: {
                                        Services.SystemState.powerSaverMode = "disabled";
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "saver", "disabled"]);
                                        root.showToast("Dynamic Power-Saver: Disabled");
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            SubLabel { labelText: "HARDWARE CPU POWER PROFILE" }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                PowerChip {
                                    chipText: "Power Saver"
                                    iconText: "󰌪"
                                    isSelected: Services.SystemState.powerProfile === "power-saver"
                                    onClicked: {
                                        Services.SystemState.powerProfile = "power-saver";
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", "power-saver"]);
                                        root.showToast("CPU Profile: Power Saver");
                                    }
                                }

                                PowerChip {
                                    chipText: "Balanced"
                                    iconText: "󰾅"
                                    isSelected: Services.SystemState.powerProfile === "balanced"
                                    onClicked: {
                                        Services.SystemState.powerProfile = "balanced";
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", "balanced"]);
                                        root.showToast("CPU Profile: Balanced");
                                    }
                                }

                                PowerChip {
                                    chipText: "Performance"
                                    iconText: "󰓅"
                                    isSelected: Services.SystemState.powerProfile === "performance"
                                    onClicked: {
                                        Services.SystemState.powerProfile = "performance";
                                        Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "profile", "performance"]);
                                        root.showToast("CPU Profile: Performance");
                                    }
                                }
                            }
                        }

                        CardDivider {}

                        InlineToggleRow {
                            titleText: "Dynamic GPU Optics & Shader Throttling"
                            descText: "Bypass multi-pass blurs and contact shadows automatically when Power-Saver is active"
                            checked: Services.SystemState.dynamicOpticsReduction
                            onToggled: {
                                var nextOpt = !Services.SystemState.dynamicOpticsReduction;
                                Services.SystemState.dynamicOpticsReduction = nextOpt;
                                Quickshell.execDetached([NexaUI.NexaTokens.nexadBin, "power", "optics", nextOpt ? "on" : "off"]);
                                root.showToast("GPU optics throttling updated");
                            }
                        }
                    }

                    // Card B: Safe Mode (Auto Battery Saver)
                    SectionCard {
                        iconGlyph: "󰂃"
                        titleText: "Safe Mode (Auto Battery Saver)"
                        subtitleText: "Switches CPU governor to Power Saver below threshold & restores previous profile on AC"
                        hasHeaderToggle: true
                        headerChecked: root.batterySaverEnabled
                        onHeaderToggled: {
                            root.batterySaverEnabled = !root.batterySaverEnabled;
                            root.saveConfig();
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 7
                            opacity: root.batterySaverEnabled ? 1.0 : 0.45

                            SubLabel { labelText: "ENGAGE SAFE MODE AUTOMATICALLY BELOW" }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [10, 15, 20, 25, 30]
                                    PowerChip {
                                        required property int modelData
                                        chipText: modelData + "% Battery"
                                        chipEnabled: root.batterySaverEnabled
                                        isSelected: root.batterySaverThreshold === modelData
                                        onClicked: {
                                            root.batterySaverThreshold = modelData;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ════════════════════════════════════════════════
                // TAB 2: ALERTS & HEALTH
                // ════════════════════════════════════════════════
                ColumnLayout {
                    visible: root.activeTab === 2
                    Layout.fillWidth: true
                    spacing: 14

                    // Card A: Battery Telemetry & Engine Health (WifiPopup KV style)
                    SectionCard {
                        iconGlyph: "󰁹"
                        titleText: "Battery Telemetry & Engine Diagnostics"
                        subtitleText: "Live hardware telemetry reported by nexad sysfs watcher"

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            TelemetryRow {
                                keyLabel: "Power Source"
                                valLabel: root.onBattery ? "Internal Battery" : (root.isCharging ? "AC Mains (Charging)" : "AC Mains (Full / Bypass)")
                                highlightVal: !root.onBattery
                            }

                            TelemetryRow {
                                keyLabel: "Charge Level"
                                valLabel: root.batteryPercent + "%"
                            }

                            TelemetryRow {
                                keyLabel: "Battery Health"
                                valLabel: root.batteryHealth + "% of design capacity"
                            }

                            TelemetryRow {
                                keyLabel: "Power Draw / Rate"
                                valLabel: root.batteryWatts > 0.05 ? (root.batteryWatts.toFixed(2) + " W") : "0.0 W (Trickle / Idle)"
                            }

                            TelemetryRow {
                                visible: root.onBattery && root.timeToEmpty > 0
                                keyLabel: "Estimated Runtime"
                                valLabel: root.formatMinutesEta(root.timeToEmpty)
                            }

                            TelemetryRow {
                                visible: root.isCharging && root.timeToFull > 0
                                keyLabel: "Time Until Full"
                                valLabel: root.formatMinutesEta(root.timeToFull)
                            }

                            TelemetryRow {
                                keyLabel: "Idle & Sleep Backend"
                                valLabel: root.daemonRunning ? "Native Rust (Wayland ext-idle-notify-v1)" : "Standby"
                                highlightVal: root.daemonRunning
                            }
                        }
                    }

                    // Card B: Low-Battery & Charging Alerts
                    SectionCard {
                        iconGlyph: "󰂄"
                        titleText: "Low-Battery & Charging Alerts"
                        subtitleText: "Audio chimes, Island OSD warnings, and critical discharge thresholds"
                        hasHeaderToggle: true
                        headerChecked: root.lowBatteryAlerts
                        onHeaderToggled: {
                            root.lowBatteryAlerts = !root.lowBatteryAlerts;
                            root.saveConfig();
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            opacity: root.lowBatteryAlerts ? 1.0 : 0.45
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: "First Warning Threshold"
                                    font.family: root.bodyFont
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: root.ink
                                }

                                Text {
                                    text: "Plays reminder chime and displays Island battery warning"
                                    font.family: root.bodyFont
                                    font.pixelSize: 11
                                    color: root.sumi
                                }
                            }

                            RowLayout {
                                spacing: 6
                                Repeater {
                                    model: [15, 20, 25, 30]
                                    PowerChip {
                                        required property int modelData
                                        chipText: modelData + "%"
                                        chipEnabled: root.lowBatteryAlerts
                                        isSelected: root.warningPercent === modelData
                                        onClicked: {
                                            root.warningPercent = modelData;
                                            if (root.criticalPercent >= modelData) {
                                                root.criticalPercent = Math.max(5, modelData - 5);
                                            }
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }

                        CardDivider {}

                        RowLayout {
                            Layout.fillWidth: true
                            opacity: root.lowBatteryAlerts ? 1.0 : 0.45
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: "Critical Battery Threshold"
                                    font.family: root.bodyFont
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: root.ink
                                }

                                Text {
                                    text: "Urgent notification before imminent power-off"
                                    font.family: root.bodyFont
                                    font.pixelSize: 11
                                    color: root.sumi
                                }
                            }

                            RowLayout {
                                spacing: 6
                                Repeater {
                                    model: [5, 8, 10, 12]
                                    PowerChip {
                                        required property int modelData
                                        chipText: modelData + "%"
                                        chipEnabled: root.lowBatteryAlerts
                                        isSelected: root.criticalPercent === modelData
                                        onClicked: {
                                            root.criticalPercent = modelData;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }
                        }

                        CardDivider {}

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "Verify desktop notification & chime delivery"
                                font.family: root.bodyFont
                                font.pixelSize: 11
                                color: root.sumi
                            }

                            Rectangle {
                                implicitWidth: testBtnRow.implicitWidth + 22
                                height: 30
                                radius: root.rad(5)
                                color: testHov.containsMouse ? root.fillHover : root.fillIdle
                                border.width: 1
                                border.color: root.cardBorder

                                RowLayout {
                                    id: testBtnRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    Text {
                                        text: "󰂃"
                                        font.family: root.iconFont
                                        font.pixelSize: 13
                                        color: root.seal
                                    }

                                    Text {
                                        text: "Send Test Alert"
                                        font.family: root.mono
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                        color: root.ink
                                    }
                                }

                                MouseArea {
                                    id: testHov
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Quickshell.execDetached([
                                            "notify-send", "-a", "NEXA Power", "-i", "battery-low",
                                            "Battery Alert (Test)",
                                            "Current charge: " + root.batteryPercent + "%. Native Rust power alerts are working."
                                        ]);
                                        root.showToast("Test alert dispatched");
                                    }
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
        anchors.bottomMargin: 20
        anchors.horizontalCenter: parent.horizontalCenter
        width: toastRow.implicitWidth + 32
        height: 34
        radius: root.rad(6)
        color: root.fillHover
        border.width: 1
        border.color: root.seal
        opacity: root.toastVisible ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }

        RowLayout {
            id: toastRow
            anchors.centerIn: parent
            spacing: 8

            Text {
                text: "󰄬"
                font.family: root.iconFont
                font.pixelSize: 13
                color: root.seal
            }

            Text {
                text: root.toastMessage
                font.family: root.mono
                font.pixelSize: 11
                color: root.ink
            }
        }
    }
}
