import QtQuick
import Quickshell
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    signal triggered()
    property bool handleClickLocally: true

    // ============================================================
    // SIZE
    // ============================================================
    implicitWidth: NexaUI.NexaTokens.controlHeightSm
    implicitHeight: NexaUI.NexaTokens.controlHeightSm

    // ============================================================
    // POWER BUTTON
    // ============================================================
    Text {
        anchors.centerIn: parent
        text: "⏻"
        font.family: NexaUI.NexaTypography.familyMono
        font.pixelSize: 14
        color: NexaUI.NexaColors.error
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            root.triggered()
            if (root.handleClickLocally) {
                Quickshell.execDetached([
                    "qs",
                    "-p",
                    Quickshell.env("HOME") + "/.config/nexa/quickshell",
                    "ipc",
                    "call",
                    "nexaIsland",
                    "openPower"
                ])
            }
        }
    }
}
