// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

Item {
    id: root

    anchors.fill: parent

    signal requestClose()

    property string activeTab: "bar" // "bar" | "identity" | "layout"

    // Layout tab state
    property string selectedWidgetId: ""
    property bool addPickerOpen: false
    property bool armedResetLayout: false
    property int layoutRev: 0

    Connections {
        target: Services.BarConfig
        function onLayoutUpdated() { root.layoutRev = root.layoutRev + 1 }
    }

    Timer {
        id: resetDisarmTimer
        interval: 2600
        onTriggered: root.armedResetLayout = false
    }

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    // Status toast
    property string toastText: ""
    property bool toastVisible: false
    function showToast(msg) {
        toastText = msg;
        toastVisible = true;
        toastTimer.restart();
    }
    Timer {
        id: toastTimer
        interval: 2000
        onTriggered: root.toastVisible = false
    }

    // Helpers for Layout tab
    function laneIds(sec) {
        layoutRev;
        return (Services.BarConfig.lanes && Services.BarConfig.lanes[sec]) ? Services.BarConfig.lanes[sec] : [];
    }
    function nudgeWidget(dir) {
        if (!selectedWidgetId) return;
        const sec = Services.BarConfig.widgetSection(selectedWidgetId);
        if (!sec) return;
        const arr = laneIds(sec);
        const idx = arr.indexOf(selectedWidgetId);
        const to = idx + dir;
        if (to < 0 || to >= arr.length) return;
        Services.BarConfig.moveWidget(selectedWidgetId, sec, to);
    }
    function shiftWidgetLane(dir) {
        if (!selectedWidgetId) return;
        const order = ["left", "center", "right"];
        const sec = Services.BarConfig.widgetSection(selectedWidgetId);
        const i = order.indexOf(sec);
        const to = i + dir;
        if (to < 0 || to >= order.length) return;
        const targetSec = order[to];
        Services.BarConfig.moveWidget(selectedWidgetId, targetSec, laneIds(targetSec).length);
    }

    // Reusable Stepper Control
    component StepperControl: Row {
        id: stp
        property int value: 0
        property int from: 0
        property int to: 100
        property int stepBy: 1
        property string unit: ""
        signal modified(int newVal)

        spacing: 6

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: stp.value + (stp.unit ? " " + stp.unit : "")
            font.family: NexaUI.NexaTypography.familyMono
            font.pixelSize: 12
            font.weight: Font.Medium
            color: NexaUI.NexaColors.text
        }

        Rectangle {
            width: 26; height: 26; radius: root.rad(5)
            color: minusMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
            border.width: 1; border.color: NexaUI.NexaColors.border
            Text { anchors.centerIn: parent; text: "−"; font.pixelSize: 14; color: NexaUI.NexaColors.text }
            MouseArea {
                id: minusMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: stp.modified(Math.max(stp.from, stp.value - stp.stepBy))
            }
        }

        Rectangle {
            width: 26; height: 26; radius: root.rad(5)
            color: plusMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
            border.width: 1; border.color: NexaUI.NexaColors.border
            Text { anchors.centerIn: parent; text: "+"; font.pixelSize: 14; color: NexaUI.NexaColors.text }
            MouseArea {
                id: plusMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: stp.modified(Math.min(stp.to, stp.value + stp.stepBy))
            }
        }
    }

    // Reusable Section Card
    component SectionCard: NexaUI.NexaCard {
        id: sc
        property string title: ""
        property string kana: ""
        default property alias bodyData: innerCol.data

        Layout.fillWidth: true
        customHeight: headerRow.implicitHeight + innerCol.implicitHeight + 36
        customRadius: root.rad(10)
        customColor: NexaUI.NexaColors.surfaceContainer

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                Text {
                    text: sc.title
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: NexaUI.NexaColors.mutedText
                }
                Text {
                    visible: sc.kana !== ""
                    text: sc.kana
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.primary
                    opacity: 0.85
                }
                Item { Layout.fillWidth: true }
            }

            ColumnLayout {
                id: innerCol
                Layout.fillWidth: true
                spacing: 10
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 14

        // ── HEADER & 3-TAB NAVIGATOR ────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                width: 42; height: 42; radius: root.rad(10)
                color: NexaUI.NexaColors.primaryContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border
                Text {
                    anchors.centerIn: parent
                    text: "󰈺"
                    font.family: NexaUI.NexaTypography.familyIcon
                    font.pixelSize: 20
                    color: NexaUI.NexaColors.onPrimaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: "QS Bar & Panels"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                }
                Text {
                    text: "Bar form, identity, and 3-lane widget layout"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    color: NexaUI.NexaColors.mutedText
                }
            }

            // 3 Sub-Tabs: 01 Bar, 02 Identity, 03 Layout
            Row {
                spacing: 6
                Repeater {
                    model: [
                        { id: "bar",      label: "01 // Bar" },
                        { id: "identity", label: "02 // Identity" },
                        { id: "layout",   label: "03 // Layout" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool on: root.activeTab === modelData.id
                        width: tabTxt.implicitWidth + 24
                        height: 32
                        radius: root.rad(6)
                        color: on ? NexaUI.NexaColors.primary : (tabMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer)
                        border.width: 1
                        border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                        Text {
                            id: tabTxt
                            anchors.centerIn: parent
                            text: modelData.label
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                        }
                        MouseArea {
                            id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.activeTab = modelData.id
                        }
                    }
                }
            }

            Rectangle {
                width: rstTxt.implicitWidth + 18
                height: 32
                radius: root.rad(6)
                color: rstMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer
                border.width: 1; border.color: NexaUI.NexaColors.border
                Text {
                    id: rstTxt; anchors.centerIn: parent; text: "Reset"
                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText
                }
                MouseArea {
                    id: rstMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Services.BarConfig.resetDefaults();
                        root.showToast("Bar defaults restored");
                    }
                }
            }
        }

        // ── SCROLLABLE TAB CONTENT ─────────────────────────────────────
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: tabCol.implicitHeight + 24
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            NexaUI.NexaSmoothScroll {}

            ColumnLayout {
                id: tabCol
                width: flick.width
                spacing: 14

                // ========================================================
                // TAB 1: 01 // BAR
                // ========================================================
                ColumnLayout {
                    visible: root.activeTab === "bar"
                    Layout.fillWidth: true
                    spacing: 14

                    // Live Bar Preview Plate
                    NexaUI.NexaCard {
                        Layout.fillWidth: true
                        customHeight: 68
                        customRadius: root.rad(10)
                        customColor: NexaUI.NexaColors.surfaceContainerLowest

                        Rectangle {
                            anchors.centerIn: parent
                            width: {
                                if (Services.BarConfig.form === "fit") return parent.width - 56;
                                if (Services.BarConfig.form === "dock") return parent.width - 96;
                                return parent.width - 24;
                            }
                            height: 28
                            radius: (Services.BarConfig.form === "full" || Services.BarConfig.form === "island") ? 0 : Math.min(14, Services.BarConfig.cornerRadius)
                            color: Services.BarConfig.isIslandMode ? "transparent" : NexaUI.NexaColors.surfaceContainer
                            border.width: (!Services.BarConfig.isIslandMode && Services.BarConfig.barBorder) ? 1 : 0
                            border.color: NexaUI.NexaColors.primary

                            // Left dots
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Repeater {
                                    model: 3
                                    Rectangle { width: 10; height: 4; radius: 2; color: index === 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText }
                                }
                            }
                            // Center Island or Clock pill
                            Rectangle {
                                anchors.centerIn: parent
                                width: Services.BarConfig.isIslandMode ? 90 : 54
                                height: Services.BarConfig.isIslandMode ? 18 : 14
                                radius: Services.BarConfig.isIslandMode ? 9 : 4
                                color: Services.BarConfig.isIslandMode ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.primary
                                opacity: Services.BarConfig.isIslandMode ? 1.0 : 0.85
                                Text {
                                    anchors.centerIn: parent
                                    text: Services.BarConfig.isIslandMode ? "ISLAND" : "21:48"
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 8
                                    color: Services.BarConfig.isIslandMode ? NexaUI.NexaColors.text : NexaUI.NexaColors.onPrimary
                                }
                            }
                            // Right dots
                            Row {
                                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Repeater {
                                    model: 4
                                    Rectangle { width: 6; height: 6; radius: 3; color: NexaUI.NexaColors.mutedText }
                                }
                            }
                        }
                    }

                    // 01 POSITION
                    SectionCard {
                        title: "01 POSITION"
                        kana: "位置"

                        RowLayout {
                            Layout.fillWidth: true
                            opacity: Services.BarConfig.isIslandMode ? 0.45 : 1.0
                            enabled: !Services.BarConfig.isIslandMode
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Edge"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text {
                                    text: Services.BarConfig.isIslandMode ? "Locked to Top in Island mode" : "Screen edge where the bar attaches"
                                    font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText
                                }
                            }
                            Row {
                                spacing: 6
                                Repeater {
                                    model: [
                                        { id: "top", label: "Top" },
                                        { id: "bottom", label: "Bottom" },
                                        { id: "left", label: "Left" },
                                        { id: "right", label: "Right" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool on: Services.BarConfig.position === modelData.id
                                        readonly property bool edgeDisabled: Services.BarConfig.form === "notch" && (modelData.id === "left" || modelData.id === "right")
                                        width: edgeT.implicitWidth + 16; height: 28; radius: root.rad(5)
                                        opacity: edgeDisabled ? 0.35 : 1.0
                                        enabled: !edgeDisabled
                                        color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                                        border.width: 1; border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                        Text { id: edgeT; anchors.centerIn: parent; text: modelData.label; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setPosition(modelData.id) }
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Auto-hide"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text { text: "Reveal on edge hover"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            NexaUI.NexaToggle {
                                checked: Services.BarConfig.autohide
                                onToggled: val => Services.BarConfig.setAutohide(val)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Size"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text { text: "Bar scale, apart from the display"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            StepperControl {
                                value: Math.round((Services.BarConfig.barScale || 1.0) * 100)
                                from: 80; to: 160; stepBy: 10; unit: "%"
                                onModified: v => Services.BarConfig.setBarScale(v / 100.0)
                            }
                        }
                    }

                    // 02 MOTION
                    SectionCard {
                        title: "02 MOTION"
                        kana: "動き"

                        Text { text: "Gap animation"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { text: "Motion in the gaps between widgets"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [
                                    { id: "off", label: "Off" },
                                    { id: "stream", label: "Stream" },
                                    { id: "surge", label: "Surge" },
                                    { id: "bolt", label: "Bolt" },
                                    { id: "bolt2", label: "Bolt-2" },
                                    { id: "reactor", label: "Reactor" },
                                    { id: "quotes", label: "Quotes" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool on: Services.BarConfig.motion === modelData.id
                                    width: motT.implicitWidth + 18; height: 28; radius: root.rad(5)
                                    color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1; border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                    Text { id: motT; anchors.centerIn: parent; text: modelData.label; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setMotion(modelData.id) }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            visible: Services.BarConfig.motion !== "off"
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Drift when silent"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text { text: "Keep it moving with no audio"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            NexaUI.NexaToggle {
                                checked: Services.BarConfig.driftWhenSilent
                                onToggled: val => Services.BarConfig.setDriftWhenSilent(val)
                            }
                        }
                    }

                    // 03 FORM
                    SectionCard {
                        title: "03 FORM"
                        kana: "形"

                        Text {
                            text: Services.BarConfig.isIslandMode
                                ? "Island active: Dynamic Island & Island App Launcher enabled"
                                : "Bar shell active: Island hidden, Launcher centered, Clock opens Weather Dashboard"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.primary
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Repeater {
                                model: [
                                    { id: "island", label: "ISLAND", detail: "Dynamic Island" },
                                    { id: "full",   label: "FULL",   detail: "Edge to edge" },
                                    { id: "fit",    label: "FIT",    detail: "Inset frame" },
                                    { id: "dock",   label: "DOCK",   detail: "Open edge" },
                                    { id: "notch",  label: "NOTCH",  detail: "Flowing shoulders" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool on: Services.BarConfig.form === modelData.id
                                    Layout.fillWidth: true
                                    height: 58
                                    radius: root.rad(7)
                                    color: on ? NexaUI.NexaColors.primary : (fMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                    border.width: 1
                                    border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                                    Column {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 10
                                        anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                        Text {
                                            width: parent.width; text: modelData.label
                                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.weight: Font.Bold
                                            color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width; text: modelData.detail
                                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 9
                                            color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.mutedText
                                            opacity: on ? 0.85 : 1.0
                                            elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        id: fMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: Services.BarConfig.setForm(modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    // 04 SURFACE
                    SectionCard {
                        title: "04 SURFACE"
                        kana: "表面"

                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Bar border"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            NexaUI.NexaToggle { checked: Services.BarConfig.barBorder; onToggled: v => Services.BarConfig.setBarBorder(v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Corners"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            StepperControl { value: Services.BarConfig.cornerRadius; from: 0; to: 40; stepBy: 2; unit: "px"; onModified: v => Services.BarConfig.setCornerRadius(v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Panel + tooltip"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            NexaUI.NexaToggle { checked: Services.BarConfig.panelTooltipBorder; onToggled: v => Services.BarConfig.setPanelTooltipBorder(v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Depth"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                                Text { text: "Lift the bar and its panels"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            NexaUI.NexaToggle { checked: Services.BarConfig.depth; onToggled: v => Services.BarConfig.setDepth(v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Frost"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            NexaUI.NexaToggle { checked: Services.BarConfig.frost; onToggled: v => Services.BarConfig.setFrost(v) }
                        }
                    }

                    // 05 GAPS
                    SectionCard {
                        title: "05 GAPS"
                        kana: "間隔"

                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Top"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            StepperControl { value: Services.BarConfig.gapTop; from: 0; to: 64; stepBy: 1; unit: "px"; onModified: v => Services.BarConfig.setGap("top", v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Bottom"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            StepperControl { value: Services.BarConfig.gapBottom; from: 0; to: 64; stepBy: 1; unit: "px"; onModified: v => Services.BarConfig.setGap("bottom", v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Left"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            StepperControl { value: Services.BarConfig.gapLeft; from: 0; to: 64; stepBy: 1; unit: "px"; onModified: v => Services.BarConfig.setGap("left", v) }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: "Right"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            StepperControl { value: Services.BarConfig.gapRight; from: 0; to: 64; stepBy: 1; unit: "px"; onModified: v => Services.BarConfig.setGap("right", v) }
                        }
                    }

                    // 06 ACCENT
                    SectionCard {
                        title: "06 ACCENT"
                        kana: "色"

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Follow wallpaper"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                                Text { text: "Use the wallpaper's accent"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            NexaUI.NexaToggle { checked: Services.BarConfig.accentFollowsWallpaper; onToggled: v => Services.BarConfig.setAccentFollowsWallpaper(v) }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.4 }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            opacity: Services.BarConfig.accentFollowsWallpaper ? 0.45 : 1.0
                            enabled: !Services.BarConfig.accentFollowsWallpaper

                            Text { text: "Slot — Or pin one palette colour"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }

                            Row {
                                spacing: 6
                                Repeater {
                                    model: [
                                        { id: "primary",   label: "01", col: NexaUI.NexaColors.primary },
                                        { id: "secondary", label: "02", col: NexaUI.NexaColors.secondary },
                                        { id: "tertiary",  label: "03", col: NexaUI.NexaColors.tertiary },
                                        { id: "error",     label: "04", col: NexaUI.NexaColors.error },
                                        { id: "info",      label: "05", col: NexaUI.NexaColors.info },
                                        { id: "success",   label: "06", col: NexaUI.NexaColors.success },
                                        { id: "warning",   label: "07", col: NexaUI.NexaColors.warning },
                                        { id: "text",      label: "FG", col: NexaUI.NexaColors.text }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool on: Services.BarConfig.accentSlot === modelData.id
                                        width: 28; height: 28; radius: root.rad(5)
                                        color: modelData.col
                                        border.width: on ? 2 : 1
                                        border.color: on ? NexaUI.NexaColors.text : NexaUI.NexaColors.border
                                        Text {
                                            anchors.centerIn: parent; text: modelData.label
                                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 9; font.weight: Font.Bold
                                            color: "#0b0b0f"
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setAccentSlot(modelData.id) }
                                    }
                                }
                            }
                        }
                    }

                    // 07 PICKERS
                    SectionCard {
                        title: "07 PICKERS"
                        kana: "選"

                        Text { text: "Picker style"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { text: "How the theme, wallpaper and media pickers are laid out"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }

                        Row {
                            spacing: 6
                            Repeater {
                                model: [
                                    { id: "tanzaku", label: "Tanzaku" },
                                    { id: "hearthstone", label: "Hearthstone" },
                                    { id: "carousel", label: "Carousel" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool on: Services.BarConfig.pickerStyle === modelData.id
                                    width: pkT.implicitWidth + 20; height: 28; radius: root.rad(5)
                                    color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1; border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                    Text { id: pkT; anchors.centerIn: parent; text: modelData.label; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setPickerStyle(modelData.id) }
                                }
                            }
                        }
                    }
                }

                // ========================================================
                // TAB 2: 02 // IDENTITY
                // ========================================================
                ColumnLayout {
                    visible: root.activeTab === "identity"
                    Layout.fillWidth: true
                    spacing: 14

                    // MARK MODE
                    SectionCard {
                        title: "MARK"
                        kana: "印"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Repeater {
                                model: [
                                    { mode: "text", label: "Wordmark", sample: "NEXA" },
                                    { mode: "icon", label: "Glyph",    sample: "󰣇" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool on: Services.BarConfig.launcherLogoMode === modelData.mode
                                    Layout.fillWidth: true
                                    height: 92
                                    radius: root.rad(8)
                                    color: on ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.12) : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: on ? 2 : 1
                                    border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                                    Column {
                                        anchors.centerIn: parent; spacing: 8
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: sampleTxt.implicitWidth + 18; height: 26; radius: 6
                                            color: NexaUI.NexaColors.surfaceContainerLowest
                                            border.width: 1; border.color: NexaUI.NexaColors.border
                                            Text {
                                                id: sampleTxt; anchors.centerIn: parent; text: modelData.sample
                                                font.family: modelData.mode === "icon" ? NexaUI.NexaTypography.familyIcon : NexaUI.NexaTypography.familyMono
                                                font.pixelSize: modelData.mode === "icon" ? 15 : 12
                                                font.weight: Font.Bold; color: NexaUI.NexaColors.primary
                                            }
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData.label
                                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11
                                            color: on ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                                        }
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setLauncherLogoMode(modelData.mode) }
                                }
                            }
                        }
                    }

                    // MARK OPTIONS GRID
                    SectionCard {
                        title: Services.BarConfig.launcherLogoMode === "icon" ? "GLYPH" : "WORDMARK"
                        kana: Services.BarConfig.launcherLogoMode === "icon" ? "紋" : "文字"

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: 10
                            rowSpacing: 10
                            Repeater {
                                model: Services.BarConfig.launcherLogoMode === "icon"
                                    ? Services.BarConfig.launcherLogoIconOptions
                                    : Services.BarConfig.launcherLogoTextOptions
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool isIcon: Services.BarConfig.launcherLogoMode === "icon"
                                    readonly property bool on: (isIcon ? Services.BarConfig.launcherLogoIcon : Services.BarConfig.launcherLogoText) === modelData
                                    Layout.fillWidth: true
                                    height: 54
                                    radius: root.rad(7)
                                    color: on ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14) : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: on ? 2 : 1
                                    border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                    Text {
                                        anchors.centerIn: parent; text: modelData
                                        font.family: isIcon ? NexaUI.NexaTypography.familyIcon : NexaUI.NexaTypography.familyMono
                                        font.pixelSize: isIcon ? 18 : 12
                                        font.weight: Font.Bold
                                        color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (isIcon) Services.BarConfig.setLauncherLogoIcon(modelData);
                                            else Services.BarConfig.setLauncherLogoText(modelData);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // COUNT
                    SectionCard {
                        title: "COUNT"
                        kana: "数"

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Workspaces"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text { text: "Only the active workspace, or a fixed 1-5 / 1-10 row"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            Row {
                                spacing: 6
                                Repeater {
                                    model: [
                                        { id: "active", label: "Active" },
                                        { id: "5",      label: "1-5" },
                                        { id: "10",     label: "1-10" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool on: Services.BarConfig.workspaceCountMode === modelData.id
                                        width: cntT.implicitWidth + 18; height: 28; radius: root.rad(5)
                                        color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                                        border.width: 1; border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                        Text { id: cntT; anchors.centerIn: parent; text: modelData.label; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setWorkspaceCountMode(modelData.id) }
                                    }
                                }
                            }
                        }
                    }

                    // MARKER
                    SectionCard {
                        title: "MARKER"
                        kana: "点"

                        Text { text: "Style"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { text: "How the workspace indicators are drawn"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [
                                    { id: "dots",       label: "Dots" },
                                    { id: "numbers",    label: "Numbers" },
                                    { id: "devanagari", label: "Devanagari" },
                                    { id: "roman",      label: "Roman" },
                                    { id: "kanji",      label: "Kanji" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool on: Services.BarConfig.workspaceStyle === modelData.id
                                    width: stT.implicitWidth + 20; height: 28; radius: root.rad(5)
                                    color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1; border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                    Text { id: stT; anchors.centerIn: parent; text: modelData.label; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.BarConfig.setWorkspaceStyle(modelData.id) }
                                }
                            }
                        }
                    }

                    // ISOLATE
                    SectionCard {
                        title: "ISOLATE"
                        kana: "分"

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Per-monitor"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text { text: "Each bar shows only the workspaces on its own screen"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }
                            NexaUI.NexaToggle { checked: Services.BarConfig.perMonitorWorkspaces; onToggled: v => Services.BarConfig.setPerMonitorWorkspaces(v) }
                        }
                    }
                }

                // ========================================================
                // TAB 3: 03 // LAYOUT
                // ========================================================
                ColumnLayout {
                    visible: root.activeTab === "layout"
                    Layout.fillWidth: true
                    spacing: 14

                    // Toolbar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        NexaUI.NexaButton {
                            customHeight: 34
                            variant: "filled"
                            text: "+ ADD WIDGET"
                            onClicked: root.addPickerOpen = true
                        }

                        NexaUI.NexaButton {
                            customHeight: 34
                            variant: "outline"
                            text: root.armedResetLayout ? "CONFIRM RESET" : "RESET LAYOUT"
                            onClicked: {
                                if (!root.armedResetLayout) {
                                    root.armedResetLayout = true;
                                    resetDisarmTimer.restart();
                                    return;
                                }
                                root.armedResetLayout = false;
                                resetDisarmTimer.stop();
                                root.selectedWidgetId = "";
                                Services.BarConfig.resetLayout();
                                root.showToast("Layout reset to defaults");
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // 3 Lanes: LEFT, CENTER, RIGHT
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Repeater {
                            model: [
                                { key: "left",   caption: "LEFT" },
                                { key: "center", caption: "CENTER" },
                                { key: "right",  caption: "RIGHT" }
                            ]
                            delegate: ColumnLayout {
                                id: laneCol
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                spacing: 6

                                readonly property var ids: root.laneIds(modelData.key)

                                Row {
                                    spacing: 6
                                    Text {
                                        text: laneCol.modelData.caption
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1.4
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                    Text {
                                        text: String(laneCol.ids.length)
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        color: NexaUI.NexaColors.mutedText
                                        opacity: 0.7
                                    }
                                }

                                NexaUI.NexaCard {
                                    Layout.fillWidth: true
                                    customHeight: Math.max(54, laneInner.implicitHeight + 12)
                                    customRadius: root.rad(8)
                                    customColor: NexaUI.NexaColors.surfaceContainer

                                    Column {
                                        id: laneInner
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                        anchors.margins: 6
                                        spacing: 4

                                        Repeater {
                                            model: laneCol.ids
                                            delegate: Rectangle {
                                                id: wRow
                                                required property string modelData
                                                readonly property var meta: Services.BarConfig.widgetEntry(modelData)
                                                readonly property bool isSel: root.selectedWidgetId === modelData
                                                readonly property bool isOn: Services.BarConfig.isWidgetShown(modelData)

                                                width: laneInner.width
                                                height: 36
                                                radius: root.rad(6)
                                                color: isSel ? NexaUI.NexaColors.primary : (wMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8; anchors.rightMargin: 6
                                                    spacing: 6

                                                    Text {
                                                        text: wRow.meta.glyph
                                                        font.family: NexaUI.NexaTypography.familyIcon
                                                        font.pixelSize: 13
                                                        color: wRow.isSel ? NexaUI.NexaColors.onPrimary : (wRow.isOn ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText)
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: wRow.meta.label
                                                        font.family: NexaUI.NexaTypography.familyBody
                                                        font.pixelSize: 12
                                                        color: wRow.isSel ? NexaUI.NexaColors.onPrimary : (wRow.isOn ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText)
                                                        elide: Text.ElideRight
                                                    }
                                                    NexaUI.NexaToggle {
                                                        scale: 0.75
                                                        enabled: wRow.meta.hideable !== false
                                                        checked: wRow.isOn
                                                        onToggled: v => Services.BarConfig.setWidgetShown(wRow.modelData, v)
                                                    }
                                                }

                                                MouseArea {
                                                    id: wMa
                                                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                                    anchors.right: parent.right; anchors.rightMargin: 44
                                                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.selectedWidgetId = wRow.isSel ? "" : wRow.modelData
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: laneCol.ids.length === 0
                                        text: "empty"
                                        font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText
                                    }
                                }
                            }
                        }
                    }

                    // Bottom Reorder Strip
                    NexaUI.NexaCard {
                        Layout.fillWidth: true
                        customHeight: 56
                        customRadius: root.rad(8)
                        customColor: NexaUI.NexaColors.surfaceContainer

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text {
                                    text: root.selectedWidgetId ? Services.BarConfig.widgetEntry(root.selectedWidgetId).label : "Pick a widget"
                                    font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold
                                    color: root.selectedWidgetId ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                                }
                                Text {
                                    text: root.selectedWidgetId ? Services.BarConfig.widgetEntry(root.selectedWidgetId).desc : "Then move it up, down, or across a lane"
                                    font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText
                                }
                            }

                            Row {
                                spacing: 6
                                NexaUI.NexaButton { customHeight: 30; variant: "outline"; text: "▲"; enabled: root.selectedWidgetId !== ""; onClicked: root.nudgeWidget(-1) }
                                NexaUI.NexaButton { customHeight: 30; variant: "outline"; text: "▼"; enabled: root.selectedWidgetId !== ""; onClicked: root.nudgeWidget(1) }
                                NexaUI.NexaButton { customHeight: 30; variant: "outline"; text: "◀ LANE"; enabled: root.selectedWidgetId !== ""; onClicked: root.shiftWidgetLane(-1) }
                                NexaUI.NexaButton { customHeight: 30; variant: "outline"; text: "LANE ▶"; enabled: root.selectedWidgetId !== ""; onClicked: root.shiftWidgetLane(1) }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── + ADD WIDGET OVERLAY ──────────────────────────────────────────────
    Item {
        anchors.fill: parent
        visible: root.addPickerOpen
        z: 50

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.45)
            MouseArea { anchors.fill: parent; onClicked: root.addPickerOpen = false }
        }

        NexaUI.NexaCard {
            anchors.centerIn: parent
            width: Math.min(460, parent.width - 48)
            customHeight: Math.min(420, addCol.implicitHeight + 36)
            customRadius: root.rad(12)
            customColor: NexaUI.NexaColors.surface

            MouseArea { anchors.fill: parent; onClicked: {} }

            ColumnLayout {
                id: addCol
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "ADD WIDGET"
                        font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1.4
                        color: NexaUI.NexaColors.mutedText
                    }
                    Item { Layout.fillWidth: true }
                    NexaUI.NexaButton { customHeight: 26; variant: "ghost"; text: "✕"; onClicked: root.addPickerOpen = false }
                }

                Repeater {
                    model: {
                        root.layoutRev;
                        return Services.BarConfig.hiddenWidgets || [];
                    }
                    delegate: Rectangle {
                        required property string modelData
                        readonly property var meta: Services.BarConfig.widgetEntry(modelData)
                        Layout.fillWidth: true
                        height: 44
                        radius: root.rad(6)
                        color: addMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer
                        border.width: 1; border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                            Text { text: meta.glyph; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.primary }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 0
                                Text { text: meta.label; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                Text { text: meta.desc; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 10; color: NexaUI.NexaColors.mutedText }
                            }
                            Text { text: "+"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 16; color: NexaUI.NexaColors.primary }
                        }
                        MouseArea {
                            id: addMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Services.BarConfig.setWidgetShown(modelData, true);
                                root.selectedWidgetId = modelData;
                                root.addPickerOpen = false;
                            }
                        }
                    }
                }

                Text {
                    visible: { root.layoutRev; return (Services.BarConfig.hiddenWidgets || []).length === 0; }
                    text: "Every built-in widget is already on the bar."
                    font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText
                }
            }
        }
    }

    // Toast
    Rectangle {
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottomMargin: 18
        width: toastLbl.implicitWidth + 24; height: 32; radius: root.rad(8)
        color: NexaUI.NexaColors.primary; visible: root.toastVisible; z: 60
        Text { id: toastLbl; anchors.centerIn: parent; text: root.toastText; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; color: NexaUI.NexaColors.onPrimary }
    }
}
