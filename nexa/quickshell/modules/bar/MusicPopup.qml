import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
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
    WlrLayershell.namespace: "nexa-music-popup"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    property bool open: false
    property real anchorX: -1
    property real anchorY: -1
    function toggle(ax, ay) {
        if (!open) {
            anchorX = (ax !== undefined && ax >= 0) ? ax : -1;
            anchorY = (ay !== undefined && ay >= 0) ? ay : -1;
        }
        open = !open;
        if (open) card.forceActiveFocus();
    }
    function close() { open = false; }

    function formatTime(secs) {
        if (!secs || secs < 0 || !isFinite(secs)) return "0:00";
        const s = Math.floor(secs);
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + (r < 10 ? "0" + r : String(r));
    }

    visible: root.open || card.opacity > 0.001

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8
    readonly property var player: Services.Media.activePlayer
    readonly property real trackPos: player && player.positionSupported ? (player.position || 0) : 0
    readonly property real trackLen: player ? (player.length || 0) : 0
    readonly property string playerName: player ? (player.identity || "Player") : "No Player"
    property bool seeking: false
    property real seekPos: 0
    property real livePos: 0
    property bool seekGrace: false
    readonly property real shownPos: seeking ? seekPos : livePos

    onTrackPosChanged: {
        if (!seeking && !seekGrace) {
            livePos = trackPos;
        }
    }
    onPlayerChanged: {
        seekGrace = false;
        livePos = trackPos;
    }

    Timer {
        id: seekGraceTimer
        interval: 1500
        repeat: false
        onTriggered: {
            root.seekGrace = false;
            if (!posPollProc.running) posPollProc.running = true;
        }
    }

    Process {
        id: posPollProc
        command: ["playerctl", "position"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = parseFloat(this.text.trim());
                if (!isNaN(v) && v >= 0 && !root.seeking && !root.seekGrace) {
                    root.livePos = root.trackLen > 0 ? Math.min(root.trackLen, v) : v;
                }
            }
        }
    }

    property int _pollTick: 0
    Timer {
        interval: 500
        repeat: true
        running: root.visible && Services.Media.isPlaying && root.player !== null && !root.seeking
        onTriggered: {
            if (!root.seekGrace && root.trackLen > 0) {
                root.livePos = Math.min(root.trackLen, root.livePos + 0.5);
            }
            root._pollTick++;
            if (root._pollTick % 6 === 0 && !root.seekGrace && !posPollProc.running) {
                posPollProc.running = true;
            }
        }
    }

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        anchorX: root.anchorX
        anchorY: root.anchorY
    }

    Rectangle {
        id: card
        width: 520
        height: Math.max(248, popupCol.implicitHeight + 28)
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
            id: popupCol
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 18 }
            spacing: 12

            // Header
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "NOW PLAYING"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 12
                    font.letterSpacing: 2.5
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.text
                    Layout.fillWidth: true
                }
                Text {
                    visible: root.player !== null
                    text: root.playerName
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                    rightPadding: 8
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

            // Body
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 22

                // Vinyl / Album Disc with animated circular waveform ring
                Item {
                    id: waveDiscContainer
                    width: 132; height: 132
                    Layout.alignment: Qt.AlignVCenter

                    // Circular dotted waveform ring
                    Repeater {
                        id: waveRing
                        model: 36
                        delegate: Rectangle {
                            required property int index
                            readonly property real angle: (index / 36) * Math.PI * 2
                            readonly property real pulse: Services.Media.isPlaying
                                ? (0.4 + 0.6 * Math.abs(Math.sin(waveDiscContainer.waveTick * 0.18 + index * 0.55)))
                                : 0.25
                            width: 3 + (Services.Media.isPlaying ? pulse * 2.5 : 0)
                            height: 3 + (Services.Media.isPlaying ? pulse * 2.5 : 0)
                            radius: width / 2
                            color: NexaUI.NexaColors.primary
                            opacity: 0.35 + pulse * 0.55
                            x: 66 + Math.cos(angle) * 62 - width / 2
                            y: 66 + Math.sin(angle) * 62 - height / 2
                        }
                    }

                    property int waveTick: 0
                    Timer {
                        interval: 60
                        repeat: true
                        running: root.visible && Services.Media.isPlaying
                        onTriggered: waveDiscContainer.waveTick++
                    }

                    Item {
                        id: vinylDisc
                        anchors.centerIn: parent
                        width: 112; height: 112

                        RotationAnimation on rotation {
                            from: 0; to: 360
                            duration: 18000
                            loops: Animation.Infinite
                            running: root.visible && Services.Media.isPlaying
                        }

                        Rectangle {
                            id: discFallback
                            anchors.fill: parent
                            radius: 56
                            color: NexaUI.NexaColors.surfaceContainerLowest
                        }

                        Image {
                            id: albumImg
                            anchors.fill: parent
                            source: Services.Media.artUrl || ""
                            sourceSize: Qt.size(224, 224)
                            asynchronous: true
                            fillMode: Image.PreserveAspectCrop
                            visible: false
                        }

                        Rectangle {
                            id: discMask
                            anchors.fill: parent
                            radius: 56
                            visible: false
                        }

                        OpacityMask {
                            anchors.fill: parent
                            source: albumImg
                            maskSource: discMask
                            visible: albumImg.status === Image.Ready
                        }

                        // Subtle vinyl grooves
                        Repeater {
                            model: [48, 38, 28]
                            delegate: Rectangle {
                                required property int modelData
                                anchors.centerIn: parent
                                width: modelData * 2; height: modelData * 2; radius: modelData
                                color: "transparent"
                                border.width: 1
                                border.color: Qt.rgba(0, 0, 0, 0.28)
                            }
                        }

                        // Center spindle
                        Rectangle {
                            anchors.centerIn: parent
                            width: 28; height: 28; radius: 14
                            color: NexaUI.NexaColors.surface
                            border.width: 1.5; border.color: NexaUI.NexaColors.border
                            Rectangle {
                                anchors.centerIn: parent
                                width: 8; height: 8; radius: 4
                                color: NexaUI.NexaColors.surfaceContainerHigh
                            }
                        }
                    }
                }

                // Track info + progress + controls
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 8

                    // Marquee Title
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: titleText.implicitHeight
                        clip: true

                        Text {
                            id: titleText
                            text: (root.player && Services.Media.title) ? Services.Media.title : "No song playing"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 16
                            font.weight: Font.Medium
                            color: NexaUI.NexaColors.text
                            readonly property real overflow: Math.max(0, implicitWidth - parent.width)
                            x: 0
                            onTextChanged: x = 0
                            Connections {
                                target: root
                                function onVisibleChanged() {
                                    if (!root.visible) {
                                        titleText.x = 0;
                                        artistText.x = 0;
                                    }
                                }
                            }

                            SequentialAnimation on x {
                                running: root.visible && titleText.overflow > 2
                                loops: Animation.Infinite
                                PauseAnimation { duration: 1200 }
                                NumberAnimation {
                                    to: -titleText.overflow
                                    duration: Math.max(1500, titleText.overflow * 35)
                                    easing.type: Easing.InOutSine
                                }
                                PauseAnimation { duration: 1200 }
                                NumberAnimation {
                                    to: 0
                                    duration: Math.max(1500, titleText.overflow * 35)
                                    easing.type: Easing.InOutSine
                                }
                            }
                        }
                    }

                    // Marquee Artist · Album
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: artistText.implicitHeight
                        clip: true

                        Text {
                            id: artistText
                            text: {
                                if (!root.player) return "no active player";
                                const a = Services.Media.artist || "Unknown Artist";
                                const alb = root.player.trackAlbum || "";
                                return alb.length > 0 ? (a + " · " + alb) : a;
                            }
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 12
                            color: NexaUI.NexaColors.mutedText
                            readonly property real overflow: Math.max(0, implicitWidth - parent.width)
                            x: 0
                            onTextChanged: x = 0
                            Connections {
                                target: root
                                function onVisibleChanged() {
                                    if (!root.visible) {
                                        titleText.x = 0;
                                        artistText.x = 0;
                                    }
                                }
                            }

                            SequentialAnimation on x {
                                running: root.visible && artistText.overflow > 2
                                loops: Animation.Infinite
                                PauseAnimation { duration: 1400 }
                                NumberAnimation {
                                    to: -artistText.overflow
                                    duration: Math.max(1500, artistText.overflow * 35)
                                    easing.type: Easing.InOutSine
                                }
                                PauseAnimation { duration: 1400 }
                                NumberAnimation {
                                    to: 0
                                    duration: Math.max(1500, artistText.overflow * 35)
                                    easing.type: Easing.InOutSine
                                }
                            }
                        }
                    }

                    // Source chip
                    Row {
                        visible: root.player !== null
                        spacing: 6
                        Rectangle {
                            height: 22
                            width: chipText.implicitWidth + 16
                            radius: NexaUI.NexaTokens.radiusSm
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: 1
                            border.color: NexaUI.NexaColors.borderSubtle
                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                text: "via " + root.playerName
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    // Progress bar (interactive seek)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        visible: root.player !== null

                        Item {
                            id: seekBarArea
                            Layout.fillWidth: true
                            height: 16
                            readonly property bool canSeekNow: !!(root.player && root.player.canSeek && root.player.positionSupported && root.trackLen > 0)
                            readonly property real ratio: root.trackLen > 0 ? Math.max(0, Math.min(1, root.shownPos / root.trackLen)) : 0

                            Rectangle {
                                id: seekTrack
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: (seekMouse.containsMouse || root.seeking) ? 6 : 4
                                radius: height / 2
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                Behavior on height { NumberAnimation { duration: NexaUI.NexaMotion.durationInstant } }

                                Rectangle {
                                    width: parent.width * seekBarArea.ratio
                                    height: parent.height
                                    radius: parent.radius
                                    color: NexaUI.NexaColors.primary
                                }
                            }

                            Rectangle {
                                visible: seekBarArea.canSeekNow && (seekMouse.containsMouse || root.seeking)
                                width: 12; height: 12; radius: 6
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * seekBarArea.ratio - width / 2))
                                color: NexaUI.NexaColors.primary
                                border.width: 2
                                border.color: NexaUI.NexaColors.surface
                            }

                            MouseArea {
                                id: seekMouse
                                anchors.fill: parent
                                enabled: seekBarArea.canSeekNow
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                                function updateSeek(mx) {
                                    if (!seekBarArea.canSeekNow) return;
                                    const r = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                                    root.seekPos = r * root.trackLen;
                                }

                                onPressed: mouse => {
                                    root.seeking = true;
                                    updateSeek(mouse.x);
                                }
                                onPositionChanged: mouse => {
                                    if (pressed && root.seeking) updateSeek(mouse.x);
                                }
                                onReleased: mouse => {
                                    if (root.seeking && seekBarArea.canSeekNow) {
                                        updateSeek(mouse.x);
                                        root.livePos = root.seekPos;
                                        root.seekGrace = true;
                                        seekGraceTimer.restart();
                                        Quickshell.execDetached(["playerctl", "position", root.seekPos.toFixed(2)]);
                                    }
                                    root.seeking = false;
                                }
                                onCanceled: root.seeking = false
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: root.formatTime(root.shownPos)
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: root.formatTime(root.trackLen)
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    // Transport buttons
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        visible: root.player !== null
                        spacing: 10
                        NexaUI.NexaButton { customHeight: 32; implicitWidth: 40; variant: "outline"; icon: "󰒮"; onClicked: Services.Media.previous() }
                        NexaUI.NexaButton { customHeight: 34; implicitWidth: 48; variant: "filled";  icon: Services.Media.isPlaying ? "󰏤" : "󰐊"; onClicked: Services.Media.playPause() }
                        NexaUI.NexaButton { customHeight: 32; implicitWidth: 40; variant: "outline"; icon: "󰒭"; onClicked: Services.Media.next() }
                    }
                }
            }
        }
    }
}
