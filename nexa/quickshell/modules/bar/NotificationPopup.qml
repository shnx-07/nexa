import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-notifications-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1
    property var items: []
    readonly property int unreadCount: items.length
    readonly property string nexad: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    function refresh() {
        notifStateFile.reload();
    }

    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) {
            refresh();
            Quickshell.execDetached([nexad, "notifications", "read-all"]);
            card.forceActiveFocus();
        }
    }

    function close() { open = false; }

    function dismissOne(id) {
        Quickshell.execDetached([nexad, "notifications", "dismiss", String(id)]);
        items = items.filter(n => n.id !== id);
    }

    function clearAll() {
        Quickshell.execDetached([nexad, "notifications", "clear"]);
        items = [];
    }

    function loadState() {
        try {
            const raw = notifStateFile.text();
            if (!raw || raw.length === 0) return;
            const parsed = JSON.parse(raw);
            if (Array.isArray(parsed)) {
                root.items = parsed;
            } else if (parsed && Array.isArray(parsed.notifications)) {
                root.items = parsed.notifications;
            }
        } catch (_) {}
    }

    Component.onCompleted: loadState()

    FileView {
        id: notifStateFile
        path: Quickshell.env("HOME") + "/.cache/nexa/notifications.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.loadState()
    }

    visible: root.open || card.opacity > 0.001

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    Rectangle {
        id: card
        width: 340
        height: Math.min(540, Math.max(220, headerRow.height + listArea.contentHeight + clearBtn.height + 64))
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.open ? 1.0 : 0.0
        focus: root.open

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : (root.anchorX >= 0
                    ? Math.max(12, Math.min(parent.width - width - 12, Math.round(root.anchorX - width / 2)))
                    : Math.round((parent.width - width) / 2)))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? (root.anchorY >= 0
                ? Math.max(12, Math.min(parent.height - height - 12, Math.round(root.anchorY - height / 2)))
                : Math.round((parent.height - height) / 2))
            : (Services.BarConfig.position === "bottom"
                ? (parent.height - root.barOffset - height) + (root.open ? 0 : 8)
                : root.barOffset - (root.open ? 0 : 8))

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        NexaUI.NexaShadow { targetItem: card; elevation: 3; spread: 0.12 }
        NexaUI.NexaShaderSubstrate { anchors.fill: parent; radius: parent.radius }
        Keys.onEscapePressed: root.close()
        MouseArea { anchors.fill: parent; onClicked: {} }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                Text {
                    text: "Notifications · " + root.items.length
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.text
                    Layout.fillWidth: true
                }
                Text {
                    text: "✕"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 13
                    color: closeMa.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                    MouseArea { id: closeMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.close() }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.border; opacity: 0.35 }

            ListView {
                id: listArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: root.items
                NexaUI.NexaSmoothScroll {}
                delegate: Rectangle {
                    required property var modelData
                    width: listArea.width
                    height: nCol.implicitHeight + 18
                    radius: 8
                    color: NexaUI.NexaColors.surfaceContainer
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    ColumnLayout {
                        id: nCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: modelData.app_name || modelData.summary || "Notification"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.text
                                elide: Text.ElideRight
                            }
                            Text {
                                text: "×"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 13
                                color: NexaUI.NexaColors.mutedText
                                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.dismissOne(modelData.id) }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: modelData.summary || ""
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: NexaUI.NexaColors.text
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: modelData.body || ""
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.mutedText
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            Text {
                visible: root.items.length === 0
                Layout.alignment: Qt.AlignHCenter
                text: "No notifications"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 12
                color: NexaUI.NexaColors.mutedText
            }

            Rectangle {
                id: clearBtn
                Layout.fillWidth: true
                height: 34
                radius: 8
                visible: root.items.length > 0
                color: clrMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer
                border.width: 1
                border.color: NexaUI.NexaColors.border
                Text {
                    anchors.centerIn: parent
                    text: "Clear all"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 12
                    color: NexaUI.NexaColors.text
                }
                MouseArea { id: clrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clearAll() }
            }
        }
    }
}
