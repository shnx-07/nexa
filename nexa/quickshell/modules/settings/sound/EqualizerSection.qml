import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../../../NewNexaUI" as NexaUI

ColumnLayout {
    id: root

    spacing: NexaUI.NexaTokens.spacingMd
    Layout.fillWidth: true

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    property var bandFrequencies: ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    property var presets: ["Flat", "Bass", "Treble", "Vocal", "Pop", "Rock", "Jazz", "Classic"]
    property var gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property string activePreset: "Flat"
    property bool eqOn: false
    property bool eqRunning: false

    readonly property var presetGains: ({
        "Flat": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "Bass": [5, 4, 3, 1, 0, 0, 0, 0, 0, 0],
        "Treble": [0, 0, 0, 0, 0, 1, 2, 4, 5, 5],
        "Vocal": [-2, -1, 0, 2, 4, 3, 2, 0, -1, -2],
        "Pop": [-1, 1, 3, 4, 4, 2, 0, 1, 2, 2],
        "Rock": [4, 3, 2, 0, -1, 0, 1, 3, 4, 4],
        "Jazz": [3, 2, 1, 2, -1, -1, 0, 1, 2, 3],
        "Classic": [4, 3, 2, 1, -1, -1, 0, 2, 3, 3]
    })

    function refresh() {
        eqStatusProcess.running = false
        eqStatusProcess.running = true
    }

    function setBand(index, db) {
        let val = Math.max(-12, Math.min(12, Math.round(db)))
        let nextGains = gains.slice()
        nextGains[index] = val
        gains = nextGains
        activePreset = "Custom"
        eqOn = true
        Quickshell.execDetached([root.nexadBin, "audio", "eq", "set-band", "" + (index + 1), "" + val])
    }

    function applyPreset(name) {
        activePreset = name
        if (presetGains[name]) {
            gains = presetGains[name].slice()
        }
        eqOn = true
        Quickshell.execDetached([root.nexadBin, "audio", "eq", "preset", name])
    }

    function toggleOn(enable) {
        eqOn = enable
        Quickshell.execDetached([root.nexadBin, "audio", "eq", enable ? "on" : "off"])
    }

    Process {
        id: eqExecProcess
        running: false
    }

    Process {
        id: eqStatusProcess
        command: [root.nexadBin, "audio", "eq", "get"]
        running: true

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                const text = data.trim()
                if (!text) return
                try {
                    const d = JSON.parse(text)
                    let g = []
                    for (let i = 1; i <= 10; i++) {
                        g.push(Number(d["b" + i]) || 0)
                    }
                    root.gains = g
                    root.activePreset = d.preset || "Flat"
                    root.eqOn = (d.on === true)
                    root.eqRunning = (d.running === true)
                } catch(e) {}
            }
        }
    }

    // ── Header Card ─────────────────────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        height: 60
        radius: 12
        color: NexaUI.NexaColors.surfaceContainer
        border.width: 1
        border.color: NexaUI.NexaColors.outlineVariant

        RowLayout {
            anchors.fill: parent
            anchors.margins: NexaUI.NexaTokens.spacingMd
            spacing: NexaUI.NexaTokens.spacingSm

            ColumnLayout {
                spacing: 2
                Layout.fillWidth: true

                Text {
                    text: "10-Band Equalizer"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 15
                    font.bold: true
                    color: NexaUI.NexaColors.onSurface
                }

                Text {
                    text: !root.eqOn
                        ? "Bypassed · " + root.activePreset
                        : (root.eqRunning ? "Active · " + root.activePreset : "Starting audio graph...")
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    color: root.eqOn ? NexaUI.NexaColors.primary : NexaUI.NexaColors.onSurfaceVariant
                }
            }

            // Power Switch
            Rectangle {
                width: 48
                height: 26
                radius: 13
                color: root.eqOn ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                border.width: 1
                border.color: NexaUI.NexaColors.outline

                Rectangle {
                    width: 20
                    height: 20
                    radius: 10
                    color: root.eqOn ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.outline
                    anchors.verticalCenter: parent.verticalCenter
                    x: root.eqOn ? parent.width - width - 3 : 3

                    Behavior on x {
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleOn(!root.eqOn)
                }
            }
        }
    }

    // ── Presets Bar ─────────────────────────────────────────────────────────────
    Flow {
        Layout.fillWidth: true
        spacing: 8

        Repeater {
            model: root.presets

            Rectangle {
                id: presetChip
                height: 30
                width: chipText.implicitWidth + 24
                radius: 15
                readonly property bool active: root.activePreset === modelData
                color: active
                    ? NexaUI.NexaColors.primaryContainer
                    : (chipMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer)
                border.width: 1
                border.color: active
                    ? NexaUI.NexaColors.primary
                    : NexaUI.NexaColors.outlineVariant

                Text {
                    id: chipText
                    anchors.centerIn: parent
                    text: modelData
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    font.bold: presetChip.active
                    color: presetChip.active
                        ? NexaUI.NexaColors.onPrimaryContainer
                        : NexaUI.NexaColors.onSurface
                }

                MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.applyPreset(modelData)
                }
            }
        }
    }

    // ── 10 Sliders Card ─────────────────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        height: 210
        radius: 14
        color: NexaUI.NexaColors.surfaceContainerLow
        border.width: 1
        border.color: NexaUI.NexaColors.outlineVariant

        RowLayout {
            anchors.fill: parent
            anchors.margins: NexaUI.NexaTokens.spacingMd
            spacing: 4

            Repeater {
                model: 10

                Item {
                    id: bandCol
                    Layout.fillHeight: true
                    Layout.fillWidth: true

                    readonly property int bandIndex: index
                    readonly property real gainVal: root.gains[index] || 0

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 4

                        // Gain dB readout
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (bandCol.gainVal > 0 ? "+" : "") + bandCol.gainVal
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 10
                            color: bandCol.gainVal !== 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.onSurfaceVariant
                        }

                        // Slider Track
                        Item {
                            id: trackArea
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Rectangle {
                                anchors.centerIn: parent
                                width: 4
                                height: parent.height - 12
                                radius: 2
                                color: NexaUI.NexaColors.surfaceContainerHighest

                                // Center zero line marker
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 10
                                    height: 1
                                    color: NexaUI.NexaColors.outline
                                }
                            }

                            // Thumb knob
                            Rectangle {
                                id: thumb
                                width: 14
                                height: 14
                                radius: 7
                                color: bandCol.gainVal !== 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.onSurfaceVariant
                                border.width: 2
                                border.color: NexaUI.NexaColors.surface
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: {
                                    const h = trackArea.height - height
                                    // Range is -12 to +12
                                    const norm = (12 - bandCol.gainVal) / 24.0
                                    return Math.max(0, Math.min(h, norm * h))
                                }

                                Behavior on y {
                                    enabled: !sliderDrag.drag.active
                                    NumberAnimation { duration: 90; easing.type: Easing.OutQuad }
                                }
                            }

                            MouseArea {
                                id: sliderDrag
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                preventStealing: true

                                function updatePos(mouseY) {
                                    const h = trackArea.height - thumb.height
                                    const clampedY = Math.max(0, Math.min(h, mouseY - thumb.height / 2))
                                    const norm = clampedY / h
                                    const db = Math.round(12 - norm * 24)
                                    root.setBand(bandCol.bandIndex, db)
                                }

                                onPressed: mouse => updatePos(mouse.y)
                                onPositionChanged: mouse => {
                                    if (pressed) updatePos(mouse.y)
                                }
                                onDoubleClicked: {
                                    root.setBand(bandCol.bandIndex, 0)
                                }
                            }
                        }

                        // Frequency Label
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.bandFrequencies[index]
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.onSurface
                        }
                    }
                }
            }
        }
    }
}
