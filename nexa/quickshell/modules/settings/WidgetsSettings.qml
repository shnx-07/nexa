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
                        Text { text: "Lock Widget Positions"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 14; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                        Text { text: "Drag widgets anywhere on your desktop when unlocked"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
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
                        Text { text: "Clock & Date"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { text: "Large desktop clock with weekday and date"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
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
                        Text { text: "Calendar"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                        Text { text: "Interactive month calendar with today highlight"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                    }
                    NexaUI.NexaToggle {
                        checked: Services.WidgetsConfig.calendarEnabled
                        onToggled: v => Services.WidgetsConfig.setCalendarEnabled(v)
                    }
                }
            }
        }
    }
}
