import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

Item {
    id: root
    implicitHeight: mainCol.implicitHeight + 32

    component SegChip: Rectangle {
        required property string label
        required property bool on
        signal clicked()
        width: Math.max(44, chipTxt.implicitWidth + 18)
        height: 28
        radius: NexaUI.NexaTokens.radiusSm
        color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
        border.width: 1
        border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: parent.label
            font.family: NexaUI.NexaTypography.familyMono
            font.pixelSize: 10
            font.weight: parent.on ? Font.Bold : Font.Normal
            color: parent.on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }

    component CardBox: Rectangle {
        default property alias content: innerCol.data
        property string heading: ""
        property string subtitle: ""
        Layout.fillWidth: true
        implicitHeight: innerCol.implicitHeight + 32
        radius: NexaUI.NexaTokens.radiusMd
        color: NexaUI.NexaColors.surfaceContainer
        border.width: 1
        border.color: NexaUI.NexaColors.borderSubtle

        ColumnLayout {
            id: innerCol
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                visible: heading !== ""
                Text { text: heading; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.letterSpacing: 1.2; color: NexaUI.NexaColors.primary }
                Text { visible: subtitle !== ""; text: subtitle; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            }
        }
    }

    ColumnLayout {
        id: mainCol
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 24 }
        spacing: 16

        // Top Action Bar
        Rectangle {
            Layout.fillWidth: true
            height: 58
            radius: NexaUI.NexaTokens.radiusMd
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Screen Recording"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 14; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                    Text { text: "Powered by gpu-screen-recorder · Saved to " + (Services.RecorderConfig.saveDir || "~/Videos/Recordings"); font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText; elide: Text.ElideMiddle; Layout.fillWidth: true }
                }

                NexaUI.NexaButton {
                    customHeight: 30
                    variant: "outline"
                    text: "Open Folder"
                    onClicked: Quickshell.execDetached(["xdg-open", Services.RecorderConfig.saveDir || (Quickshell.env("HOME") + "/Videos/Recordings")])
                }

                NexaUI.NexaButton {
                    customHeight: 30
                    variant: "filled"
                    text: "Record Screen"
                    onClicked: Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/nexa-record", "start"])
                }
            }
        }

        // 2-Column Bento Grid
        GridLayout {
            Layout.fillWidth: true
            columns: width > 680 ? 2 : 1
            columnSpacing: 16
            rowSpacing: 16

            // LEFT COLUMN: QUALITY + FILE
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 16

                CardBox {
                    heading: "QUALITY"
                    subtitle: "Higher framerate and quality look better but make larger files."

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Framerate"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "Frames per second; higher is smoother"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        Row {
                            spacing: 8
                            NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "−"; onClicked: Services.RecorderConfig.setProp("framerate", Math.max(15, Services.RecorderConfig.framerate - 15)) }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Services.RecorderConfig.framerate + " fps"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                            NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "+"; onClicked: Services.RecorderConfig.setProp("framerate", Math.min(240, Services.RecorderConfig.framerate + 15)) }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Framerate mode"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "Constant plays anywhere; variable is smaller"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["cfr", "vfr"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.framerateMode === modelData; onClicked: Services.RecorderConfig.setProp("framerateMode", modelData) }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text { text: "Quality"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["medium", "high", "very_high", "ultra"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.quality === modelData; onClicked: Services.RecorderConfig.setProp("quality", modelData) }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Rate control"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                        Row {
                            spacing: 6
                            Repeater {
                                model: [{ id: "quality", l: "Quality" }, { id: "constant", l: "Constant" }]
                                delegate: SegChip { required property var modelData; label: modelData.l; on: Services.RecorderConfig.rateControl === modelData.id; onClicked: Services.RecorderConfig.setProp("rateControl", modelData.id) }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text { text: "Maximum resolution"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                        Row {
                            spacing: 6
                            Repeater {
                                model: [{ id: "native", l: "Native" }, { id: "1080p", l: "1080p" }, { id: "1440p", l: "1440p" }, { id: "4k", l: "4K" }]
                                delegate: SegChip { required property var modelData; label: modelData.l; on: Services.RecorderConfig.maxResolution === modelData.id; onClicked: Services.RecorderConfig.setProp("maxResolution", modelData.id) }
                            }
                        }
                    }
                }

                CardBox {
                    heading: "FILE"
                    subtitle: "The wrapper format and where finished recordings land."

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Container"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["mp4", "mkv", "webm"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.container === modelData; onClicked: Services.RecorderConfig.setProp("container", modelData) }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text { text: "Save recordings to"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                        Rectangle {
                            Layout.fillWidth: true; height: 34; radius: NexaUI.NexaTokens.radiusSm
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1; border.color: dirInput.activeFocus ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                            TextInput {
                                id: dirInput
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                text: Services.RecorderConfig.saveDir
                                color: NexaUI.NexaColors.text
                                font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11
                                onEditingFinished: Services.RecorderConfig.setProp("saveDir", text.trim())
                            }
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                text: Quickshell.env("HOME") + "/Videos/Recordings"
                                font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                                visible: dirInput.text.length === 0
                            }
                        }
                    }
                }
            }

            // RIGHT COLUMN: ENCODER + AUDIO
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 16

                CardBox {
                    heading: "ENCODER"
                    subtitle: "GPU encoding is fast; CPU is the fallback if it misbehaves."

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Codec"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "H.264 plays anywhere; HEVC is smaller"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["h264", "hevc"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.codec === modelData; onClicked: Services.RecorderConfig.setProp("codec", modelData) }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Encoder"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "GPU offloads the CPU"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["gpu", "cpu"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.encoder === modelData; onClicked: Services.RecorderConfig.setProp("encoder", modelData) }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Show the cursor"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "Draws the mouse pointer into the video"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        NexaUI.NexaToggle { checked: Services.RecorderConfig.showCursor; onToggled: v => Services.RecorderConfig.setProp("showCursor", v) }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Color range"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "Limited matches most players"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["limited", "full"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.colorRange === modelData; onClicked: Services.RecorderConfig.setProp("colorRange", modelData) }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { Layout.fillWidth: true; text: "Keyframe interval"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { Layout.fillWidth: true; text: "Seconds between keyframes"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                        }
                        Row {
                            spacing: 8
                            NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "−"; onClicked: Services.RecorderConfig.setProp("keyframeInterval", Math.max(1, Services.RecorderConfig.keyframeInterval - 1)) }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Services.RecorderConfig.keyframeInterval + " s"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                            NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "+"; onClicked: Services.RecorderConfig.setProp("keyframeInterval", Math.min(10, Services.RecorderConfig.keyframeInterval + 1)) }
                        }
                    }
                }

                CardBox {
                    heading: "AUDIO"
                    subtitle: "The codec and bitrate for captured sound."

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Audio codec"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["opus", "aac"]
                                delegate: SegChip { required property string modelData; label: modelData; on: Services.RecorderConfig.audioCodec === modelData; onClicked: Services.RecorderConfig.setProp("audioCodec", modelData) }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Audio bitrate"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                        Row {
                            spacing: 6
                            Repeater {
                                model: [{ v: 0, l: "Auto" }, { v: 128, l: "128k" }, { v: 192, l: "192k" }, { v: 320, l: "320k" }]
                                delegate: SegChip { required property var modelData; label: modelData.l; on: Services.RecorderConfig.audioBitrate === modelData.v; onClicked: Services.RecorderConfig.setProp("audioBitrate", modelData.v) }
                            }
                        }
                    }
                }

                CardBox {
                    heading: "SNIPPING"
                    subtitle: "Choose which tool launches when pressing Super + Shift + S."

                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout { Layout.fillWidth: true; spacing: 1
                            Text { text: "Snipping tool"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                            Text { text: "Simple uses slurp + grim; Nexashot adds annotation, blur & OCR"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        }
                        Row {
                            spacing: 6
                            Repeater {
                                model: [{ id: "simple", l: "Simple" }, { id: "nexashot", l: "Nexashot" }]
                                delegate: SegChip { required property var modelData; label: modelData.l; on: Services.RecorderConfig.snippingTool === modelData.id; onClicked: Services.RecorderConfig.setProp("snippingTool", modelData.id) }
                            }
                        }
                    }
                }
            }
        }
    }
}
