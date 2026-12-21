import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../appLauncher" as AppLauncher

PanelWindow {
    id: root

    property var activeToasts: []
    property int lastSeenId: -1
    property bool initialized: false

    readonly property string nexad: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"
    readonly property int topOffset: Services.BarConfig.position === "top"
        ? ((Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 10)
        : 16

    visible: activeToasts.length > 0

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-notification-toast"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        top: true
        right: true
    }
    margins {
        top: topOffset
        right: 16
    }

    implicitWidth: 350
    implicitHeight: Math.max(1, toastCol.implicitHeight + 8)

    function dismissToast(id, alsoDismissBackend) {
        activeToasts = activeToasts.filter(t => t.id !== id);
        if (alsoDismissBackend) {
            Quickshell.execDetached([root.nexad, "notifications", "dismiss", String(id)]);
        }
    }

    function iconSource(rawIcon) {
        if (!rawIcon || rawIcon.length === 0) return "";
        if (rawIcon.startsWith("file://") || rawIcon.startsWith("/")) {
            return rawIcon.startsWith("/") ? ("file://" + rawIcon) : rawIcon;
        }
        return AppLauncher.AppRegistry.resolveAppIcon(rawIcon) || "";
    }

    function isShot(item) {
        const name = String(item.appName || "").toLowerCase();
        const icon = String(item.appIcon || "").toLowerCase();
        return name === "screenshot" || name === "snipping" || icon.includes("screenshot") || icon.includes("snip");
    }

    function shotPath(item) {
        if (!isShot(item)) return "";
        let s = String(item.appIcon || "");
        return s.startsWith("file://") ? s.slice(7) : s;
    }

    FileView {
        id: notifFile
        path: Quickshell.env("HOME") + "/.cache/nexa/notifications.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const raw = notifFile.text();
                if (!raw || raw.trim().length === 0) return;
                const parsed = JSON.parse(raw);
                const list = Array.isArray(parsed) ? parsed : (parsed && Array.isArray(parsed.notifications) ? parsed.notifications : []);

                let maxId = root.lastSeenId;
                for (let i = 0; i < list.length; i++) {
                    if (list[i] && list[i].id > maxId) maxId = list[i].id;
                }

                if (!root.initialized) {
                    root.lastSeenId = maxId;
                    root.initialized = true;
                    return;
                }

                if (Services.SystemState.dnd) {
                    root.lastSeenId = maxId;
                    return;
                }

                let added = [];
                for (let i = 0; i < list.length; i++) {
                    const n = list[i];
                    if (n && n.id > root.lastSeenId && !n.read) {
                        added.push(n);
                    }
                }
                root.lastSeenId = maxId;

                if (added.length > 0) {
                    const merged = added.concat(root.activeToasts).slice(0, 3);
                    root.activeToasts = merged;
                }
            } catch (_) {}
        }
    }

    ColumnLayout {
        id: toastCol
        width: parent.width
        spacing: 8

        Repeater {
            model: root.activeToasts

            delegate: Rectangle {
                id: card
                required property var modelData
                readonly property bool isScreenshot: root.isShot(modelData)
                readonly property string imgSrc: root.iconSource(modelData.appIcon || "")

                Layout.fillWidth: true
                implicitHeight: cardInner.implicitHeight + 24
                radius: NexaUI.NexaTokens.radiusLg
                color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.96)
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.activeBorder
                clip: true

                NexaUI.NexaShaderSubstrate {
                    anchors.fill: parent
                    radius: parent.radius
                }

                Timer {
                    interval: (card.modelData.expireTimeout && card.modelData.expireTimeout > 0)
                        ? card.modelData.expireTimeout
                        : 4500
                    running: !cardMa.containsMouse && !closeMa.containsMouse
                    repeat: false
                    onTriggered: root.dismissToast(card.modelData.id, false)
                }

                MouseArea {
                    id: cardMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const sp = root.shotPath(card.modelData);
                        if (sp.length > 0) {
                            Quickshell.execDetached(["xdg-open", sp]);
                        }
                        root.dismissToast(card.modelData.id, false);
                    }
                }

                ColumnLayout {
                    id: cardInner
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                        margins: 12
                    }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: String(card.modelData.appName || "Notification")
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.primary
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            width: 20; height: 20; radius: 5
                            color: closeMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }
                            MouseArea {
                                id: closeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.dismissToast(card.modelData.id, true)
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.borderSubtle
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            visible: card.imgSrc !== ""
                            Layout.preferredWidth: card.isScreenshot ? 64 : 34
                            Layout.preferredHeight: card.isScreenshot ? 44 : 34
                            Layout.alignment: Qt.AlignTop
                            radius: NexaUI.NexaTokens.radiusSm
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle
                            clip: true

                            Image {
                                anchors.fill: parent
                                anchors.margins: card.isScreenshot ? 0 : 4
                                source: card.imgSrc
                                sourceSize: card.isScreenshot ? Qt.size(128, 88) : Qt.size(64, 64)
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: String(card.modelData.summary || "Notification")
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: NexaUI.NexaColors.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                visible: String(card.modelData.body || "").length > 0
                                text: String(card.modelData.body || "")
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                                wrapMode: Text.WordWrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
