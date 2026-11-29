import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

Item {
    id: root
    implicitHeight: mainCol.implicitHeight + 32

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

                Text { text: "DESKTOP WIDGETS"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.letterSpacing: 1.2; color: NexaUI.NexaColors.primary }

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
    }
}
