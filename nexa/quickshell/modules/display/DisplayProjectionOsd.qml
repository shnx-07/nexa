// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    visible: false
    focusable: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Always attach to the currently focused active monitor (never stay stuck on a disabled panel)
    screen: {
        const fm = Hyprland.focusedMonitor;
        if (fm && fm.name) {
            for (let i = 0; i < Quickshell.screens.length; ++i) {
                if (Quickshell.screens[i].name === fm.name) return Quickshell.screens[i];
            }
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"
    property int currentIndex: 2
    property string activeMode: "extend"

    readonly property var projectionItems: [
        { mode: "internal-only", icon: "󰌢", title: "PC Screen Only", subtitle: "Use built-in display and power off external outputs" },
        { mode: "mirror",        icon: "󰍹", title: "Duplicate / Mirror", subtitle: "Show identical desktop across all connected displays" },
        { mode: "extend",        icon: "󰍺", title: "Extend Desktop", subtitle: "Independent workspaces and 2D layout across screens" },
        { mode: "external-only", icon: "󰶐", title: "Second Screen Only", subtitle: "Clamshell / external monitor focus; evacuate internal workspaces" }
    ]

    function openOsd() {
        statusProc.running = false;
        statusProc.running = true;
        root.visible = true;
        Qt.callLater(() => keyScope.forceActiveFocus());
        autoCloseTimer.restart();
    }

    function closeOsd() {
        autoCloseTimer.stop();
        root.visible = false;
    }

    function toggleOsd() {
        if (root.visible) {
            // Pressing Super+Alt+P / XF86Display while open cycles to next option like Windows/macOS!
            root.currentIndex = (root.currentIndex + 1) % root.projectionItems.length;
            autoCloseTimer.restart();
        } else {
            root.openOsd();
        }
    }

    function applySelected(idx) {
        if (idx < 0 || idx >= root.projectionItems.length) return;
        const item = root.projectionItems[idx];
        root.activeMode = item.mode;
        Quickshell.execDetached([root.nexadBin, "display", "mode", item.mode]);
        root.closeOsd();
    }

    Timer {
        id: autoCloseTimer
        interval: 6000
        repeat: false
        onTriggered: root.closeOsd()
    }

    Process {
        id: statusProc
        command: [root.nexadBin, "display", "info", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d && d.current_mode) {
                        root.activeMode = d.current_mode;
                        for (let i = 0; i < root.projectionItems.length; ++i) {
                            if (root.projectionItems[i].mode === d.current_mode) {
                                root.currentIndex = i;
                                break;
                            }
                        }
                    }
                } catch (_) {}
            }
        }
    }

    IpcHandler {
        target: "displayProjection"
        function open() { root.openOsd(); }
        function close() { root.closeOsd(); }
        function toggle() { root.toggleOsd(); }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeOsd()
    }

    FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: true

        Keys.onPressed: (event) => {
            autoCloseTimer.restart();
            if (event.key === Qt.Key_Escape) {
                root.closeOsd();
                event.accepted = true;
            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || event.key === Qt.Key_J) {
                root.currentIndex = (root.currentIndex + 1) % root.projectionItems.length;
                event.accepted = true;
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                root.currentIndex = (root.currentIndex - 1 + root.projectionItems.length) % root.projectionItems.length;
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.applySelected(root.currentIndex);
                event.accepted = true;
            }
        }

        Rectangle {
            id: osdCard
            anchors.centerIn: parent
            width: 396
            height: cardCol.implicitHeight + 36
            radius: NexaUI.NexaTokens.radiusLg
            color: NexaUI.NexaColors.surface
            border.width: NexaUI.NexaTokens.borderThin
            border.color: NexaUI.NexaColors.activeBorder
            clip: true

            NexaUI.NexaShadow {
                targetItem: osdCard
                elevation: 3
                spread: 0.14
            }

            NexaUI.NexaShaderSubstrate {
                anchors.fill: parent
                anchors.margins: osdCard.border.width
                radius: Math.max(0, osdCard.radius - osdCard.border.width)
            }

            MouseArea {
                anchors.fill: parent
                onClicked: (mouse) => { mouse.accepted = true; }
            }

            Column {
                id: cardCol
                anchors.centerIn: parent
                width: parent.width - 36
                spacing: 10

                RowLayout {
                    width: parent.width
                    Text {
                        text: "Project Display"
                        font.family: NexaUI.NexaTypography.familyDisplay
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        color: NexaUI.NexaColors.text
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "↑↓ · Enter"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 10
                        color: NexaUI.NexaColors.mutedText
                    }
                }

                Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.borderSubtle }

                Repeater {
                    model: root.projectionItems.length

                    delegate: Rectangle {
                        id: rowCard
                        required property int index
                        readonly property var itemData: root.projectionItems[index]
                        readonly property bool isSel: root.currentIndex === index
                        readonly property bool isLive: root.activeMode === itemData.mode

                        width: cardCol.width
                        height: 58
                        radius: NexaUI.NexaTokens.radiusMd
                        color: isSel
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                            : (rowHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer)
                        border.width: 1
                        border.color: isSel ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                        Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationInstant } }
                        Behavior on border.color { ColorAnimation { duration: NexaUI.NexaMotion.durationInstant } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            Text {
                                text: rowCard.itemData.icon
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 20
                                color: rowCard.isSel ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 2
                                Row {
                                    spacing: 6
                                    Text {
                                        text: rowCard.itemData.title
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: NexaUI.NexaColors.text
                                    }
                                    Text {
                                        visible: rowCard.isLive
                                        text: "ACTIVE"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: NexaUI.NexaColors.primary
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: rowCard.itemData.subtitle
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }
                        }

                        MouseArea {
                            id: rowHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.currentIndex = rowCard.index
                            onClicked: root.applySelected(rowCard.index)
                        }
                    }
                }
            }
        }
    }
}
