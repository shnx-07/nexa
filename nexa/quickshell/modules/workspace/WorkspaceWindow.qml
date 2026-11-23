import QtQuick
import Quickshell
import Quickshell.Wayland

import "../../NewNexaUI" as NexaUI
import "../appLauncher" as AppLauncher

Item {
    id: root

    // ============================================================
    // INPUTS
    // ============================================================
    required property var windowData
    required property var overview
    property var toplevel: null
    property int workspaceId: -1
    property string specialName: ""

    readonly property bool isDraggingThis: Boolean(overview && overview.dragActive && overview.dragAddress === root.address)

    // ============================================================
    // IDENTIFIERS & GEOMETRY
    // ============================================================
    readonly property string address: windowData ? String(windowData.address || "") : ""
    readonly property string appClass: windowData ? String(windowData.class || windowData.initialClass || "") : ""
    readonly property string title: windowData ? String(windowData.title || "") : ""
    readonly property bool isFocused: windowData ? (windowData.focused === true) : false

    // Relative fractional position inside the workspace (0.0 to 1.0)
    readonly property real relX: windowData ? (Number(windowData.relX) || 0) : 0
    readonly property real relY: windowData ? (Number(windowData.relY) || 0) : 0
    readonly property real relW: windowData ? (Number(windowData.relWidth) || 0.5) : 0.5
    readonly property real relH: windowData ? (Number(windowData.relHeight) || 0.5) : 0.5

    x: Math.round(relX * parent.width)
    y: Math.round(relY * parent.height)
    width: Math.min(parent.width - x, Math.max(32, Math.round(relW * parent.width)))
    height: Math.min(parent.height - y, Math.max(24, Math.round(relH * parent.height)))

    z: tileMouse.containsMouse ? 10 : (isFocused ? 5 : 2)
    opacity: isDraggingThis ? 0.22 : 1.0

    // Smooth movement animations when window layouts reflow
    Behavior on x { NumberAnimation { duration: NexaUI.NexaMotion.durationNormal; easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: NexaUI.NexaMotion.durationNormal; easing.type: Easing.OutCubic } }
    Behavior on width { NumberAnimation { duration: NexaUI.NexaMotion.durationNormal; easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: NexaUI.NexaMotion.durationNormal; easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }

    // ============================================================
    // WINDOW SURFACE
    // ============================================================
    Rectangle {
        id: tileSurface
        anchors.fill: parent
        radius: 4
        color: NexaUI.NexaColors.surfaceContainerLow
        clip: true

        // App Icon Fallback (shown ONLY when toplevel is not captured)
        Column {
            anchors.centerIn: parent
            spacing: 3
            visible: root.toplevel === null

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(20, Math.min(44, Math.min(root.width, root.height) * 0.45))
                height: width
                source: AppLauncher.AppRegistry.resolveAppIcon(root.appClass)
                fillMode: Image.PreserveAspectFit
                smooth: true
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.appClass || root.title
                color: NexaUI.NexaColors.mutedText
                font.family: NexaUI.NexaTypography.familyBody
                font.pixelSize: NexaUI.NexaTypography.size2Xs
                elide: Text.ElideRight
                maximumLineCount: 1
                width: Math.min(implicitWidth, root.width - 6)
                visible: root.height >= 44
            }
        }

        // Live Window Screencopy Capture (Ryoku One-Shot Pattern)
        ScreencopyView {
            id: screencopy
            anchors.fill: parent
            captureSource: (overview && overview.managerVisible && root.toplevel) ? root.toplevel : null
            live: false
            paintCursor: false
            visible: root.toplevel !== null
        }
    }

    // ============================================================
    // BORDER & FOCUS OUTLINE (Ryoku-grade Razor Hairline)
    // ============================================================
    Rectangle {
        id: outline
        anchors.fill: parent
        radius: 4
        color: "transparent"
        border.width: (root.isFocused || tileMouse.containsMouse) ? 2 : 1
        border.color: (root.isFocused || tileMouse.containsMouse)
            ? NexaUI.NexaColors.primary
            : NexaUI.NexaColors.borderSubtle
        z: 15

        Behavior on border.color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }
    }

    // ============================================================
    // HOVER TOOLTIP BAR (BOTTOM)
    // ============================================================
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Math.min(20, root.height * 0.35)
        visible: tileMouse.containsMouse && root.title !== "" && root.height >= 36
        color: Qt.rgba(0, 0, 0, 0.78)
        radius: 4
        z: 16

        Text {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            verticalAlignment: Text.AlignVCenter
            text: root.title
            color: NexaUI.NexaColors.text
            font.family: NexaUI.NexaTypography.familyBody
            font.pixelSize: NexaUI.NexaTypography.size2Xs
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    // ============================================================
    // HOVER CLOSE BUTTON (TOP-RIGHT)
    // ============================================================
    Rectangle {
        id: closeBtn
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 4
        width: 20
        height: 20
        radius: width / 2
        z: 30
        visible: (tileMouse.containsMouse || closeMa.containsMouse) && !root.isDraggingThis && root.width >= 40

        color: closeMa.containsMouse ? NexaUI.NexaColors.primary : Qt.rgba(0, 0, 0, 0.75)
        border.width: 1
        border.color: closeMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

        Text {
            anchors.centerIn: parent
            text: "✕"
            font.pixelSize: 11
            font.weight: Font.Bold
            color: closeMa.containsMouse ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
        }

        MouseArea {
            id: closeMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton
            onClicked: {
                if (overview) overview.closeWindow(root.address)
            }
        }
    }

    // ============================================================
    // INTERACTION MOUSE AREA (Ryoku PreventStealing Pattern)
    // ============================================================
    MouseArea {
        id: tileMouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        z: 20

        property real downX: 0
        property real downY: 0
        property bool armed: false
        property int btn: Qt.LeftButton

        onPressed: (mouse) => {
            btn = mouse.button
            armed = (mouse.button === Qt.LeftButton)
            downX = mouse.x
            downY = mouse.y
        }

        onPositionChanged: (mouse) => {
            if (!armed || !overview || !overview.rootContainer) return
            if (!overview.dragActive) {
                const dist = Math.abs(mouse.x - downX) + Math.abs(mouse.y - downY)
                if (dist < 6) return
                overview.startDrag(root.address, root.appClass, root.title, root.toplevel, root.workspaceId, root.specialName)
            }
            const glob = tileMouse.mapToItem(overview.rootContainer, mouse.x, mouse.y)
            overview.updateDrag(glob.x, glob.y)
        }

        onReleased: {
            if (overview && overview.dragActive) {
                overview.commitDrop()
                overview.endDrag()
            } else if (btn === Qt.RightButton && overview) {
                overview.switchWorkspace(root.workspaceId)
            } else if (armed && overview) {
                overview.focusWindow(root.address)
            }
            armed = false
        }

        onCanceled: {
            if (overview && overview.dragActive) overview.endDrag()
            armed = false
        }
    }
}
