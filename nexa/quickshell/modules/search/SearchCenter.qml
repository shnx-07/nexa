import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    property bool openState: false

    function open() {
        if (Services.BarConfig.isIslandMode) return;
        openState = true;
        searchBox.activate();
    }
    function close() { openState = false; }
    function toggle() {
        if (openState) close();
        else open();
    }

    onVisibleChanged: {
        if (openState && visible) {
            Qt.callLater(searchBox.activate);
        }
    }

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    focusable: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-search-center"
    WlrLayershell.keyboardFocus: openState ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    property real reveal: openState ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: root.openState ? NexaUI.NexaMotion.durationFast : NexaUI.NexaMotion.durationInstant
            easing.type: root.openState ? NexaUI.NexaMotion.decelerateEasing : NexaUI.NexaMotion.accelerationEasing
        }
    }
    visible: reveal > 0.001

    IpcHandler {
        target: "searchCenter"
        function open() { root.open(); }
        function close() { root.close(); }
        function toggle() { root.toggle(); }
    }

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    Rectangle {
        id: card
        width: Math.min(720, parent.width - 48)
        height: Math.min(480, parent.height - 96)
        anchors.centerIn: parent
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.reveal
        scale: 0.96 + 0.04 * root.reveal

        NexaUI.NexaShaderSubstrate {
            anchors.fill: parent
            radius: parent.radius
        }

        MouseArea { anchors.fill: parent; onClicked: {} }
        Keys.onEscapePressed: root.close()

        SearchIsland {
            id: searchBox
            anchors.fill: parent
            anchors.margins: 12
            onAccepted: root.close()
            onRequestClose: root.close()
        }
    }
}
