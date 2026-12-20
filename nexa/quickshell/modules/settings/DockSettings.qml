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

        // 1. Design Picker Card (Ryoku / Shima / Python)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: designCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusMd
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            ColumnLayout {
                id: designCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { text: "Show Dock"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 14; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                        Text { text: "Uses this design on your desktop"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.DockConfig.enabled
                        onToggled: v => Services.DockConfig.setEnabled(v)
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                Text { text: "DESIGN"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.letterSpacing: 1.2; color: NexaUI.NexaColors.primary }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Repeater {
                        model: [
                            { id: "shima",  name: "Shima",  desc: "Notched capsule" },
                            { id: "ryoku",  name: "Ryoku",  desc: "Paper islands" },
                            { id: "python", name: "Python", desc: "Flowing glass" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool on: Services.DockConfig.design === modelData.id
                            Layout.fillWidth: true
                            height: 76
                            radius: NexaUI.NexaTokens.radiusMd
                            color: on ? NexaUI.NexaColors.primaryContainer : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1.5
                            border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                            Column {
                                anchors.centerIn: parent
                                spacing: 4
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.desc; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                            }

                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.DockConfig.setDesign(modelData.id) }
                        }
                    }
                }
            }
        }

        // 2. Placement & Geometry Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: geoCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusMd
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            ColumnLayout {
                id: geoCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 14

                Text { text: "SCREEN EDGE & SIZING"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.letterSpacing: 1.2; color: NexaUI.NexaColors.primary }

                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text { text: "Screen Edge"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                        Text {
                            visible: Services.DockConfig.effectivePosition !== Services.DockConfig.position
                            text: "Auto-shifted to " + Services.DockConfig.effectivePosition.toUpperCase() + " (Bar occupies " + Services.BarConfig.position.toUpperCase() + ")"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            color: NexaUI.NexaColors.primary
                        }
                    }
                    Row {
                        spacing: 6
                        Repeater {
                            model: ["bottom", "top", "left", "right"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool on: Services.DockConfig.position === modelData
                                width: 62; height: 28; radius: NexaUI.NexaTokens.radiusSm
                                color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1; border.color: on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                                Text { anchors.centerIn: parent; text: modelData.toUpperCase(); font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; color: on ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.DockConfig.setPosition(modelData) }
                            }
                        }
                    }
                }

                // Icon size stepper
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Icon size"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    Row {
                        spacing: 8
                        NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "−"; onClicked: Services.DockConfig.setIconSize(Services.DockConfig.iconSize - 2) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: Services.DockConfig.iconSize + " px"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "+"; onClicked: Services.DockConfig.setIconSize(Services.DockConfig.iconSize + 2) }
                    }
                }

                // Edge gap stepper
                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text { text: "Edge gap"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text }
                        Text { text: "Extra space from the screen edge"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    Row {
                        spacing: 8
                        NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "−"; onClicked: Services.DockConfig.setEdgeGap(Services.DockConfig.edgeGap - 2) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: Services.DockConfig.edgeGap + " px"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "+"; onClicked: Services.DockConfig.setEdgeGap(Services.DockConfig.edgeGap + 2) }
                    }
                }
            }
        }

        // 3. Behavior & Toggles Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: behCol.implicitHeight + 32
            radius: NexaUI.NexaTokens.radiusMd
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            ColumnLayout {
                id: behCol
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
                spacing: 12

                Text { text: "BEHAVIOR"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11; font.letterSpacing: 1.2; color: NexaUI.NexaColors.primary }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Automatically hide"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    NexaUI.NexaToggle { checked: Services.DockConfig.autoHide; onToggled: v => Services.DockConfig.setAutoHide(v) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Magnify on hover"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    NexaUI.NexaToggle { checked: Services.DockConfig.magnify; onToggled: v => Services.DockConfig.setMagnify(v) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: Services.DockConfig.magnify
                    Text { text: "Magnification"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    Row {
                        spacing: 8
                        NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "−"; onClicked: Services.DockConfig.setMagnification(Services.DockConfig.magnification - 10) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: Services.DockConfig.magnification + " %"; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        NexaUI.NexaButton { customHeight: 28; variant: "outline"; text: "+"; onClicked: Services.DockConfig.setMagnification(Services.DockConfig.magnification + 10) }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: Services.DockConfig.design === "shima"
                    Text { text: "Melt into the screen edge"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    NexaUI.NexaToggle { checked: Services.DockConfig.meltEdge; onToggled: v => Services.DockConfig.setMeltEdge(v) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Applications button"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    NexaUI.NexaToggle { checked: Services.DockConfig.appsButton; onToggled: v => Services.DockConfig.setAppsButton(v) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Reserve room for windows"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    NexaUI.NexaToggle { checked: Services.DockConfig.reserveSpace; onToggled: v => Services.DockConfig.setReserveSpace(v) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Stay visible on empty workspace"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; color: NexaUI.NexaColors.text; Layout.fillWidth: true }
                    NexaUI.NexaToggle { checked: Services.DockConfig.stayVisibleEmpty; onToggled: v => Services.DockConfig.setStayVisibleEmpty(v) }
                }
            }
        }
    }
}
