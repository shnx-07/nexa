import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import Quickshell
import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../visualizer/Singletons" as VizCfg

Item {
    id: root
    signal requestClose()

    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 48
        boundsBehavior: Flickable.StopAtBounds
        QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }
        NexaUI.NexaSmoothScroll {}

        ColumnLayout {
            id: mainCol
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 24 }
            spacing: 16

        // Lock & Reset Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: lockCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusMd
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            ColumnLayout {
                id: lockCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Lock Widget Positions"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 14; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Drag widgets anywhere on your desktop when unlocked"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.locked
                        onToggled: v => Services.WidgetsConfig.setLocked(v)
                    }
                }

                NexaUI.NexaButton {
                    text: "Reset Widget Positions"
                    variant: "outline"
                    onClicked: Services.WidgetsConfig.resetPositions()
                }
            }
        }

        // Available Widgets Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: listCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusMd
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            ColumnLayout {
                id: listCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "DESKTOP WIDGETS"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.letterSpacing: 1.2; color: NexaUI.NexaColors.primary }
                    Text { text: "Size Controls"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.showSizeOptions
                        onToggled: v => Services.WidgetsConfig.setShowSizeOptions(v)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Clock & Date"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Large desktop clock with weekday and date"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.clockEnabled
                        onToggled: v => Services.WidgetsConfig.setClockEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.clockEnabled
                    label: "Clock Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.clockScale * 100)
                    onMoved: v => Services.WidgetsConfig.setClockScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Calendar"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Interactive month calendar with today highlight"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.calendarEnabled
                        onToggled: v => Services.WidgetsConfig.setCalendarEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.calendarEnabled
                    label: "Calendar Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.calendarScale * 100)
                    onMoved: v => Services.WidgetsConfig.setCalendarScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Music"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Album artwork and playback controls on desktop"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.musicEnabled
                        onToggled: v => Services.WidgetsConfig.setMusicEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.musicEnabled
                    label: "Music Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.musicScale * 100)
                    onMoved: v => Services.WidgetsConfig.setMusicScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "All-in-one"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Combined clock, weather, media, and battery deck"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.aioEnabled
                        onToggled: v => Services.WidgetsConfig.setAioEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.aioEnabled
                    label: "All-in-one Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.aioScale * 100)
                    onMoved: v => Services.WidgetsConfig.setAioScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "System stats"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Live CPU, RAM, temperature, and battery monitor"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.statsEnabled
                        onToggled: v => Services.WidgetsConfig.setStatsEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.statsEnabled
                    label: "System Stats Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.statsScale * 100)
                    onMoved: v => Services.WidgetsConfig.setStatsScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Weather"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Current temperature, condition, and humidity"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.weatherEnabled
                        onToggled: v => Services.WidgetsConfig.setWeatherEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.weatherEnabled
                    label: "Weather Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.weatherScale * 100)
                    onMoved: v => Services.WidgetsConfig.setWeatherScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Notes"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Editable desktop scratchpad saved to disk"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.notesEnabled
                        onToggled: v => Services.WidgetsConfig.setNotesEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.notesEnabled
                    label: "Notes Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.notesScale * 100)
                    onMoved: v => Services.WidgetsConfig.setNotesScale(v / 100.0)
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: "Day Progress"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { Layout.fillWidth: true; text: "Circular progress ring for elapsed time today"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.dayProgressEnabled
                        onToggled: v => Services.WidgetsConfig.setDayProgressEnabled(v)
                    }
                }
                NexaUI.NexaSlider {
                    Layout.fillWidth: true
                    visible: Services.WidgetsConfig.showSizeOptions && Services.WidgetsConfig.dayProgressEnabled
                    label: "Day Progress Size"; from: 50; to: 180; stepSize: 5; suffix: "%"; decimals: 0
                    value: Math.round(Services.WidgetsConfig.dayProgressScale * 100)
                    onMoved: v => Services.WidgetsConfig.setDayProgressScale(v / 100.0)
                }
            }
        }

        // Waveform Section (matches DESKTOP WIDGETS card)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: wfCardCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusLg > 0 ? NexaUI.NexaTokens.radiusLg : 10
            color: NexaUI.NexaColors.surfaceContainerLow
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            ColumnLayout {
                id: wfCardCol
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: 16
                }
                spacing: 12

                Text {
                    text: "WAVEFORM"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                    color: NexaUI.NexaColors.mutedText
                }

                // Master Waveform Toggle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Waveform"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 14; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                        Text { text: "Enable desktop audio-reactive waveform"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    Item { Layout.fillWidth: true }
                    NexaUI.NexaToggle {
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        checked: Services.WidgetsConfig.waveformEnabled
                        onToggled: v => Services.WidgetsConfig.setWaveformEnabled(v)
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: NexaUI.NexaColors.borderSubtle
                }

                // Waveform Style Preview Cards (Click image to activate)
                Flow {
                    Layout.fillWidth: true
                    spacing: 12
                    opacity: Services.WidgetsConfig.waveformEnabled ? 1.0 : 0.55

                    Repeater {
                        model: [
                            { id: "wave",   name: "Classic" },
                            { id: "bars",   name: "Bars" },
                            { id: "ribbon", name: "Ribbon" },
                            { id: "aura",   name: "Edge Aura" }
                        ]
                        delegate: Rectangle {
                            id: wfStyleCard
                            required property var modelData
                            readonly property bool isActive: Services.WidgetsConfig.waveformEnabled && Services.WidgetsConfig.waveformStyle === modelData.id
                            width: 170
                            height: 92
                            radius: 8
                            color: isActive
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                                : (wfCardMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer)
                            border.width: isActive ? 2 : 1
                            border.color: isActive ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6

                                // Visual Wave Preview
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 6
                                    color: NexaUI.NexaColors.surfaceContainerLowest
                                    clip: true

                                    Canvas {
                                        anchors.fill: parent
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            var h = height
                                            var w = width
                                            var c = NexaUI.NexaColors.primary
                                            var c2 = NexaUI.NexaColors.secondary
                                            var id = wfStyleCard.modelData.id

                                            if (id === "bars") {
                                                var heights = [0.35, 0.65, 0.85, 0.50, 0.90, 0.70, 0.45, 0.80, 0.60, 0.40, 0.75, 0.55]
                                                var slot = w / heights.length
                                                var bw = Math.max(4, slot * 0.55)
                                                ctx.fillStyle = c
                                                for (var bi = 0; bi < heights.length; bi++) {
                                                    var bh = heights[bi] * (h - 8)
                                                    ctx.beginPath()
                                                    ctx.roundedRect(bi * slot + (slot - bw) * 0.5, h - bh, bw, bh, 2, 2)
                                                    ctx.fill()
                                                }
                                            } else if (id === "ribbon") {
                                                var rpts = [0.65, 0.42, 0.60, 0.30, 0.55, 0.38, 0.62, 0.45]
                                                ctx.beginPath()
                                                for (var ri = 0; ri < rpts.length; ri++) {
                                                    var rx = (ri / (rpts.length - 1)) * w
                                                    var ry = rpts[ri] * h
                                                    if (ri === 0) ctx.moveTo(rx, ry)
                                                    else ctx.lineTo(rx, ry)
                                                }
                                                ctx.strokeStyle = Qt.rgba(c2.r, c2.g, c2.b, 0.55)
                                                ctx.lineWidth = 8
                                                ctx.stroke()
                                                ctx.strokeStyle = c
                                                ctx.lineWidth = 2.5
                                                ctx.stroke()
                                            } else if (id === "aura") {
                                                var lg = ctx.createLinearGradient(0, 0, w * 0.4, 0)
                                                lg.addColorStop(0, Qt.rgba(c.r, c.g, c.b, 0.85))
                                                lg.addColorStop(1, "transparent")
                                                ctx.fillStyle = lg
                                                ctx.fillRect(0, 0, w * 0.4, h)
                                                var rg = ctx.createLinearGradient(w, 0, w * 0.6, 0)
                                                rg.addColorStop(0, Qt.rgba(c.r, c.g, c.b, 0.85))
                                                rg.addColorStop(1, "transparent")
                                                ctx.fillStyle = rg
                                                ctx.fillRect(w * 0.6, 0, w * 0.4, h)
                                            } else {
                                                var pts = [0.75, 0.55, 0.30, 0.60, 0.22, 0.48, 0.28, 0.65, 0.40, 0.70]
                                                ctx.beginPath()
                                                ctx.moveTo(0, h)
                                                for (var i = 0; i < pts.length; i++) {
                                                    var x = (i / (pts.length - 1)) * w
                                                    var y = pts[i] * h
                                                    if (i === 0) ctx.lineTo(x, y)
                                                    else {
                                                        var px = ((i - 1) / (pts.length - 1)) * w
                                                        var py = pts[i - 1] * h
                                                        ctx.quadraticCurveTo(px, py, (px + x) / 2, (py + y) / 2)
                                                    }
                                                }
                                                ctx.lineTo(w, h)
                                                ctx.closePath()
                                                ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.35)
                                                ctx.fill()
                                                ctx.strokeStyle = c
                                                ctx.lineWidth = 2
                                                ctx.stroke()
                                            }
                                        }
                                    }
                                }

                                // Label
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: wfStyleCard.modelData.name
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 12
                                    font.weight: wfStyleCard.isActive ? Font.Bold : Font.Medium
                                    color: wfStyleCard.isActive ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                }
                            }

                            MouseArea {
                                id: wfCardMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Services.WidgetsConfig.setWaveformStyle(wfStyleCard.modelData.id)
                                    Services.WidgetsConfig.setWaveformEnabled(true)
                                }
                            }
                        }
                    }
                }
            }
        }

        // Visualizer Section (Ryoku-ported multi-style desktop visualizer)
        Rectangle {
            id: vizCard
            Layout.fillWidth: true
            implicitHeight: vizCardCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusLg > 0 ? NexaUI.NexaTokens.radiusLg : 10
            color: NexaUI.NexaColors.surfaceContainerLow
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            property string vizTab: "Look"
            readonly property var vizCfg: VizCfg.Config
            readonly property var vizInst: VizCfg.Config.instance
            readonly property string vizStyle: vizCfg.styleId
            readonly property bool vizIsAura: vizCfg.isAura
            readonly property bool vizIsPolar: ["radial", "orb", "spiral"].indexOf(vizStyle) >= 0
            readonly property bool vizHasGrow: ["bars", "split", "dots", "segments", "wave", "ribbon", "curtain", "line"].indexOf(vizStyle) >= 0
            readonly property bool vizHasShape: ["bars", "split", "dots", "segments", "frame", "radial", "spiral"].indexOf(vizStyle) >= 0

            onVizIsAuraChanged: if (!vizIsAura && vizTab === "Field") vizTab = "Look"

            ColumnLayout {
                id: vizCardCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 12

                Text {
                    text: "VISUALIZER"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                    color: NexaUI.NexaColors.primary
                }

                // Master Visualizer Toggle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Visualizer"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 14; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                        Text { text: "Desktop audio spectrum & shader visualizer (~/.config/nexa/config/visualizer.json)"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        checked: vizCard.vizCfg.enabled
                        onToggled: v => vizCard.vizCfg.setEnabled(v)
                    }
                }

                // Reposition on Screen Button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Reposition on Screen"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { text: "Drag, resize, or rotate visualizers directly on your desktop"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        NexaUI.NexaButton {
                            text: vizCard.vizCfg.editing ? "Done Editing" : "Edit on Screen"
                            customHeight: 28
                            variant: vizCard.vizCfg.editing ? "filled" : "outline"
                            onClicked: {
                                if (!vizCard.vizCfg.enabled) vizCard.vizCfg.setEnabled(true)
                                const entering = !vizCard.vizCfg.editing
                                vizCard.vizCfg.editing = entering
                                if (entering) root.requestClose()
                            }
                        }
                        NexaUI.NexaButton {
                            text: "Reset"
                            customHeight: 28
                            variant: "outline"
                            onClicked: vizCard.vizCfg.resetBox()
                        }
                    }
                }

                // Instances Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { text: "Instances"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.mutedText }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: vizCard.vizCfg.count
                            delegate: NexaUI.NexaButton {
                                required property int index
                                readonly property string instId: vizCard.vizCfg.idAt(index)
                                text: "" + (index + 1)
                                customHeight: 26
                                implicitWidth: 32
                                variant: vizCard.vizCfg.activeId === instId ? "filled" : "outline"
                                onClicked: vizCard.vizCfg.setActive(instId)
                            }
                        }
                        NexaUI.NexaButton {
                            text: "+ Add"
                            customHeight: 26
                            variant: "outline"
                            enabled: vizCard.vizCfg.count < vizCard.vizCfg.maxVisualizers
                            onClicked: {
                                const id = vizCard.vizCfg.addVisualizer()
                                if (id) {
                                    vizCard.vizCfg.setEnabled(true)
                                    vizCard.vizCfg.setActive(id)
                                }
                            }
                        }
                        NexaUI.NexaButton {
                            text: "Remove"
                            customHeight: 26
                            variant: "outline"
                            visible: vizCard.vizCfg.count > 1
                            onClicked: vizCard.vizCfg.removeVisualizer(vizCard.vizCfg.activeId)
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                // Category Tabs
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: vizCard.vizIsAura
                            ? ["Look", "Place", "Colour", "Motion", "Shape", "Field"]
                            : ["Look", "Place", "Colour", "Motion", "Shape"]
                        delegate: NexaUI.NexaButton {
                            required property string modelData
                            text: modelData
                            customHeight: 28
                            variant: vizCard.vizTab === modelData ? "filled" : "outline"
                            onClicked: vizCard.vizTab = modelData
                        }
                    }
                }

                // TAB: Look (Style Gallery with visual previews)
                ColumnLayout {
                    id: lookTabCol
                    Layout.fillWidth: true
                    spacing: 10
                    visible: vizCard.vizTab === "Look"

                    readonly property var vizStyles: [
                        { key: "bars",     kind: "bar",   label: "Bars",     desc: "Classic vertical frequency bars" },
                        { key: "split",    kind: "bar",   label: "Split",    desc: "Mirrored upper and lower frequency bars" },
                        { key: "dots",     kind: "bar",   label: "Dots",     desc: "Floating dot peaks across frequency bands" },
                        { key: "segments", kind: "bar",   label: "Segments", desc: "Segmented LED-style bar stacks" },
                        { key: "wave",     kind: "wave",  label: "Wave",     desc: "Smooth filled audio spectrum wave" },
                        { key: "ribbon",   kind: "wave",  label: "Ribbon",   desc: "Flowing dual-edge spectrum ribbon" },
                        { key: "curtain",  kind: "wave",  label: "Curtain",  desc: "Top-down hanging spectrum curtain" },
                        { key: "line",     kind: "scope", label: "Line",     desc: "Crisp oscilloscope waveform line" },
                        { key: "frame",    kind: "edge",  label: "Frame",    desc: "Perimeter bar ring around the screen" },
                        { key: "radial",   kind: "polar", label: "Radial",   desc: "Circular starburst bars around a center" },
                        { key: "orb",      kind: "polar", label: "Orb",      desc: "Pulsing concentric audio orb" },
                        { key: "spiral",   kind: "polar", label: "Spiral",   desc: "Twisting spiral frequency ring" },
                        { key: "aura",     kind: "edge",  label: "Aura",     desc: "Ambient edge glow around screen borders" }
                    ]

                    function whatOf(k) {
                        for (let i = 0; i < vizStyles.length; i++)
                            if (vizStyles[i].key === k) return vizStyles[i].desc;
                        return "Audio-reactive desktop spectrum visualizer";
                    }

                    function drawStylePreview(ctx, key, w, h, fg, dim) {
                        ctx.strokeStyle = fg;
                        ctx.fillStyle = fg;
                        ctx.lineWidth = 2;
                        const hs = [0.3, 0.6, 0.85, 0.5, 0.95, 0.7, 0.4, 0.8, 0.65, 0.9, 0.45, 0.3];
                        const n = hs.length, gap = 3, bw = (w - gap * (n + 1)) / n;
                        if (key === "bars") {
                            for (let i = 0; i < n; i++) {
                                const bh = hs[i] * (h * 0.72);
                                ctx.fillRect(gap + i * (bw + gap), h - 5 - bh, bw, bh);
                            }
                        } else if (key === "split") {
                            for (let i = 0; i < n; i++) {
                                const bh = hs[i] * (h * 0.68);
                                ctx.fillRect(gap + i * (bw + gap), (h - bh) * 0.5, bw, bh);
                            }
                        } else if (key === "dots") {
                            for (let i = 0; i < n; i++) {
                                const y = h - 7 - hs[i] * (h * 0.65);
                                ctx.beginPath();
                                ctx.arc(gap + i * (bw + gap) + bw * 0.5, y, Math.max(2, bw * 0.35), 0, Math.PI * 2);
                                ctx.fill();
                            }
                        } else if (key === "segments") {
                            for (let i = 0; i < n; i++) {
                                const segs = Math.max(1, Math.round(hs[i] * 5));
                                for (let s = 0; s < segs; s++)
                                    ctx.fillRect(gap + i * (bw + gap), h - 7 - s * 6, bw, 4);
                            }
                        } else if (key === "wave" || key === "ribbon" || key === "curtain") {
                            ctx.fillStyle = dim;
                            ctx.beginPath();
                            if (key === "curtain") {
                                ctx.moveTo(0, 0);
                                for (let x = 0; x <= w; x += 4)
                                    ctx.lineTo(x, h * 0.45 + Math.sin(x * 0.14) * (h * 0.22));
                                ctx.lineTo(w, 0);
                            } else {
                                ctx.moveTo(0, h);
                                for (let x = 0; x <= w; x += 4)
                                    ctx.lineTo(x, h * 0.5 + Math.sin(x * 0.14) * (h * 0.25));
                                ctx.lineTo(w, h);
                            }
                            ctx.closePath();
                            ctx.fill();
                            ctx.beginPath();
                            for (let x2 = 0; x2 <= w; x2 += 4) {
                                const y2 = h * 0.5 + Math.sin(x2 * 0.14) * (h * 0.25);
                                if (x2 === 0) ctx.moveTo(x2, y2); else ctx.lineTo(x2, y2);
                            }
                            ctx.stroke();
                        } else if (key === "frame" || key === "aura") {
                            ctx.fillStyle = dim;
                            ctx.fillRect(4, 4, w - 8, h - 8);
                            ctx.strokeStyle = fg;
                            ctx.strokeRect(4, 4, w - 8, h - 8);
                        } else if (key === "radial" || key === "orb" || key === "spiral") {
                            const cx = w * 0.5, cy = h * 0.5, r = Math.min(w, h) * 0.3;
                            ctx.beginPath();
                            ctx.arc(cx, cy, r * 0.65, 0, Math.PI * 2);
                            ctx.stroke();
                            for (let a = 0; a < 12; a++) {
                                const ang = (a / 12) * Math.PI * 2 + (key === "spiral" ? 0.35 : 0);
                                const len = r * (0.75 + (a % 3) * 0.25);
                                ctx.beginPath();
                                ctx.moveTo(cx + Math.cos(ang) * r * 0.7, cy + Math.sin(ang) * r * 0.7);
                                ctx.lineTo(cx + Math.cos(ang) * len, cy + Math.sin(ang) * len);
                                ctx.stroke();
                            }
                        } else {
                            ctx.beginPath();
                            for (let x3 = 0; x3 <= w; x3 += 4) {
                                const y3 = h * 0.5 + Math.sin(x3 * 0.14) * (h * 0.26);
                                if (x3 === 0) ctx.moveTo(x3, y3); else ctx.lineTo(x3, y3);
                            }
                            ctx.stroke();
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: lookTabCol.whatOf(vizCard.vizStyle)
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 11
                        color: NexaUI.NexaColors.mutedText
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 10
                        opacity: vizCard.vizCfg.enabled ? 1.0 : 0.6

                        Repeater {
                            model: lookTabCol.vizStyles
                            delegate: Rectangle {
                                id: vizStyleItem
                                required property var modelData
                                readonly property bool active: vizCard.vizStyle === modelData.key
                                width: 156
                                height: 92
                                radius: 8
                                color: active
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                                    : (vizStyleMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer)
                                border.width: active ? 2 : 1
                                border.color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 6

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 6
                                        color: NexaUI.NexaColors.surfaceContainerLowest
                                        clip: true

                                        Canvas {
                                            id: vizPreviewCanvas
                                            anchors.fill: parent
                                            onPaint: {
                                                var ctx = getContext("2d")
                                                ctx.clearRect(0, 0, width, height)
                                                var c = vizStyleItem.active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                                var fg = Qt.rgba(c.r, c.g, c.b, vizStyleItem.active ? 0.95 : 0.72)
                                                var dim = Qt.rgba(c.r, c.g, c.b, vizStyleItem.active ? 0.35 : 0.22)
                                                lookTabCol.drawStylePreview(ctx, vizStyleItem.modelData.key, width, height, fg, dim)
                                            }
                                            Connections {
                                                target: vizCard
                                                function onVizStyleChanged() { vizPreviewCanvas.requestPaint() }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: vizStyleItem.modelData.key
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 12
                                            font.weight: vizStyleItem.active ? Font.Bold : Font.Medium
                                            color: vizStyleItem.active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: vizStyleItem.modelData.kind
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 9
                                            color: NexaUI.NexaColors.mutedText
                                        }
                                    }
                                }

                                MouseArea {
                                    id: vizStyleMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        vizCard.vizCfg.setStyle(vizStyleItem.modelData.key)
                                        vizCard.vizCfg.setEnabled(true)
                                    }
                                }
                            }
                        }
                    }
                }

                // TAB: Place
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: vizCard.vizTab === "Place"

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: vizCard.vizHasGrow
                        Text { text: "Grow"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }
                        Repeater {
                            model: ["up", "down", "left", "right"]
                            delegate: NexaUI.NexaButton {
                                required property string modelData
                                text: modelData
                                customHeight: 26
                                variant: vizCard.vizInst.grow === modelData ? "filled" : "outline"
                                onClicked: vizCard.vizCfg.poke("grow", modelData)
                            }
                        }
                    }

                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Width"
                        from: 0.04; to: 1.0; stepSize: 0.01; suffix: "%"
                        value: vizCard.vizInst.w * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("w", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Height"
                        from: 3; to: 100; stepSize: 1; suffix: "%"
                        value: vizCard.vizInst.h * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("h", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Horizontal (X)"
                        from: -25; to: 100; stepSize: 1; suffix: "%"
                        value: vizCard.vizInst.x * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("x", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Vertical (Y)"
                        from: -25; to: 100; stepSize: 1; suffix: "%"
                        value: vizCard.vizInst.y * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("y", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Angle"
                        from: -180; to: 180; stepSize: 1; suffix: "°"
                        value: vizCard.vizInst.angle
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("angle", v)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Tilt X"
                        from: -35; to: 35; stepSize: 1; suffix: "°"
                        value: vizCard.vizInst.tiltX
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setTiltX(v)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Tilt Y"
                        from: -35; to: 35; stepSize: 1; suffix: "°"
                        value: vizCard.vizInst.tiltY
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setTiltY(v)
                    }
                    NexaUI.NexaButton {
                        text: "Reset Tilt"
                        customHeight: 26
                        variant: "outline"
                        onClicked: vizCard.vizCfg.levelTilt()
                    }
                }

                // TAB: Colour
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: vizCard.vizTab === "Colour"

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.fillWidth: true; text: "Follow Theme Accent"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaToggle {
                            checked: !vizCard.vizCfg.hasCustomColor
                            onToggled: v => {
                                if (v) vizCard.vizCfg.clearColor()
                                else vizCard.vizCfg.setColor(NexaUI.NexaColors.primary.toString())
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: vizCard.vizCfg.hasCustomColor
                        Text { text: "Primary Hex"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }
                        TextInput {
                            Layout.fillWidth: true
                            text: vizCard.vizInst.color || ""
                            color: NexaUI.NexaColors.text
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 12
                            onEditingFinished: vizCard.vizCfg.setColor(text)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.fillWidth: true; text: "Gradient"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaToggle {
                            checked: vizCard.vizInst.gradient
                            onToggled: v => vizCard.vizCfg.setGradient(v)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: vizCard.vizInst.gradient
                        Text { text: "Second Hex"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }
                        TextInput {
                            Layout.fillWidth: true
                            text: vizCard.vizInst.color2 || ""
                            color: NexaUI.NexaColors.text
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 12
                            onEditingFinished: vizCard.vizCfg.setColor2(text)
                        }
                    }
                }

                // TAB: Motion
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: vizCard.vizTab === "Motion"

                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Sensitivity (Gain)"
                        from: 50; to: 200; stepSize: 5; suffix: "%"
                        value: vizCard.vizInst.gain * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setGain(v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Smoothing"
                        from: 0; to: 100; stepSize: 2; suffix: "%"
                        value: vizCard.vizInst.smoothing * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setSmoothing(v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Frame Rate (FPS)"
                        from: 15; to: 144; stepSize: 5; suffix: " fps"
                        value: vizCard.vizCfg.fps
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setFps(v)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        visible: vizCard.vizIsPolar
                        label: "Spin"
                        from: -100; to: 100; stepSize: 5; suffix: "%"
                        value: vizCard.vizInst.spin * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("spin", v / 100.0)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: "Adaptive FPS"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaToggle {
                            checked: vizCard.vizCfg.adaptive
                            onToggled: v => vizCard.vizCfg.setAdaptive(v)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: "Idle Wave"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaToggle {
                            checked: vizCard.vizInst.idleWave
                            onToggled: v => vizCard.vizCfg.poke("idleWave", v)
                        }
                    }
                }

                // TAB: Shape
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: vizCard.vizTab === "Shape"

                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Bars / Bands"
                        from: 16; to: 128; stepSize: 4; suffix: ""
                        value: vizCard.vizInst.bars
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setBars(v)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Thickness"
                        from: 10; to: 100; stepSize: 2; suffix: "%"
                        value: vizCard.vizInst.thickness * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("thickness", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Bloom"
                        from: 0; to: 100; stepSize: 2; suffix: "%"
                        value: vizCard.vizInst.bloom * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("bloom", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        visible: vizCard.vizStyle === "segments"
                        label: "Segments"
                        from: 4; to: 24; stepSize: 1; suffix: ""
                        value: vizCard.vizInst.segments
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("segments", Math.round(v))
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        visible: vizCard.vizHasGrow && vizCard.vizInst.grow === "up"
                        label: "Reflection"
                        from: 0; to: 100; stepSize: 5; suffix: "%"
                        value: vizCard.vizInst.reflection * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("reflection", v / 100.0)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: vizCard.vizHasShape
                        Text { text: "Bar Shape"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }
                        Repeater {
                            model: ["rounded", "sharp", "pill", "diamond"]
                            delegate: NexaUI.NexaButton {
                                required property string modelData
                                text: modelData
                                customHeight: 26
                                variant: vizCard.vizInst.shape === modelData ? "filled" : "outline"
                                onClicked: vizCard.vizCfg.poke("shape", modelData)
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: "Mirror"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaToggle {
                            checked: vizCard.vizInst.mirror
                            onToggled: v => vizCard.vizCfg.poke("mirror", v)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: "Peaks"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaToggle {
                            checked: vizCard.vizInst.peaks
                            onToggled: v => vizCard.vizCfg.poke("peaks", v)
                        }
                    }
                }

                // TAB: Field (Aura)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: vizCard.vizTab === "Field" && vizCard.vizIsAura

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "Edges"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }
                        Repeater {
                            model: ["top", "bottom", "left", "right"]
                            delegate: NexaUI.NexaButton {
                                required property string modelData
                                readonly property var edges: vizCard.vizInst.auraEdges || ["left", "right"]
                                readonly property bool on: edges.indexOf(modelData) >= 0
                                text: modelData
                                customHeight: 26
                                variant: on ? "filled" : "outline"
                                onClicked: {
                                    const next = edges.slice()
                                    const idx = next.indexOf(modelData)
                                    if (idx >= 0 && next.length > 1) next.splice(idx, 1)
                                    else if (idx < 0) next.push(modelData)
                                    vizCard.vizCfg.poke("auraEdges", next)
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "Material"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.mutedText }
                        Repeater {
                            model: vizCard.vizCfg.auraMaterials
                            delegate: NexaUI.NexaButton {
                                required property string modelData
                                text: modelData
                                customHeight: 26
                                variant: vizCard.vizInst.auraMaterial === modelData ? "filled" : "outline"
                                onClicked: vizCard.vizCfg.poke("auraMaterial", modelData)
                            }
                        }
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Depth"
                        from: 24; to: 600; stepSize: 8; suffix: " px"
                        value: vizCard.vizInst.auraDepth
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.setAuraDepth(v)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Body Opacity"
                        from: 0; to: 100; stepSize: 2; suffix: "%"
                        value: vizCard.vizInst.auraBodyOpacity * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("auraBodyOpacity", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Glow"
                        from: 0; to: 100; stepSize: 2; suffix: "%"
                        value: vizCard.vizInst.auraGlow * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("auraGlow", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Bass Drive"
                        from: 0; to: 150; stepSize: 5; suffix: "%"
                        value: vizCard.vizInst.auraBassDrive * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("auraBassDrive", v / 100.0)
                    }
                    NexaUI.NexaSlider {
                        Layout.fillWidth: true
                        label: "Treble Drive"
                        from: 0; to: 150; stepSize: 5; suffix: "%"
                        value: vizCard.vizInst.auraTrebleDrive * 100
                        decimals: 0
                        onMoved: v => vizCard.vizCfg.poke("auraTrebleDrive", v / 100.0)
                    }
                }
            }
        }
        }
    }
}
