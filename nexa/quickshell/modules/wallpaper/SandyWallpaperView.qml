import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    property var wallModel: null
    property int currentIndex: 0
    property string activeWallpaperPath: ""
    property var fileUrlFn: function(p) { return p || "" }

    signal selectIndex(int idx)
    signal applyPath(string path)

    readonly property var curItem: (wallModel && wallModel.count > 0 && currentIndex >= 0 && currentIndex < wallModel.count)
        ? wallModel.get(currentIndex) : null
    readonly property string curType: root.curItem ? String(root.curItem.wallType || "image").toLowerCase() : "image"
    readonly property bool curApplied: root.curItem && root.activeWallpaperPath.length > 0 && root.curItem.wallPath === root.activeWallpaperPath

    function centerOnCurrent() {
        Qt.callLater(() => {
            if (root.wallModel && root.wallModel.count > 0 && root.currentIndex >= 0) {
                strip.positionViewAtIndex(root.currentIndex, ListView.Center)
                previewFrame.syncCurrent()
            }
        })
    }

    // Center dark stage (Ryoku Sandy style)
    Item {
        id: stageArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: strip.top
        anchors.bottomMargin: 8

        Rectangle {
            id: heroStage
            anchors.centerIn: parent
            readonly property real maxW: Math.min(parent.width - 120, 760)
            readonly property real maxH: Math.min(parent.height - 24, 428)
            width: Math.min(maxW, maxH * 16 / 9)
            height: Math.round(width * 9 / 16)
            radius: 8
            color: "#1b1c1f"
            border.width: 1
            border.color: root.curApplied ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.08)

            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.55)
                shadowBlur: 0.75
                shadowVerticalOffset: 10
            }

            // Top-left type badge ("PIC" / "GIF" / "VID")
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 12
                z: 5
                width: typeTxt.implicitWidth + 14
                height: 20
                radius: 4
                color: Qt.rgba(0.08, 0.08, 0.10, 0.9)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.16)
                Text {
                    id: typeTxt
                    anchors.centerIn: parent
                    text: root.curType === "video" ? "VID" : (root.curType === "gif" ? "GIF" : "PIC")
                    color: Qt.rgba(1, 1, 1, 0.78)
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                }
            }

            // Full-bleed 16:9 wallpaper preview inside the stage card with smooth dual-slot transition
            ClippingRectangle {
                id: previewFrame
                anchors.fill: parent
                radius: 8
                color: "#111215"

                property bool showA: true
                property int prevIdx: -1
                property int slideDir: 1
                property string thumbA: ""
                property string mediaA: ""
                property string typeA: "image"
                property bool appliedA: false
                property string thumbB: ""
                property string mediaB: ""
                property string typeB: "image"
                property bool appliedB: false

                function syncCurrent() {
                    const item = root.curItem;
                    const tSrc = item ? root.fileUrlFn(item.wallThumb && item.wallThumb.length > 0 ? item.wallThumb : item.wallPath) : "";
                    const mSrc = item ? root.fileUrlFn(item.wallProxy && item.wallProxy.length > 0 ? item.wallProxy : item.wallPath) : "";
                    const wType = item ? (item.wallType || "image") : "image";
                    const app = !!root.curApplied;

                    if (prevIdx < 0) {
                        thumbA = tSrc; mediaA = mSrc; typeA = wType; appliedA = app;
                        showA = true;
                        slotA.opacity = 1.0; slotA.x = 0; slotA.scale = 1.0;
                        slotB.opacity = 0.0; slotB.x = 0; slotB.scale = 1.0;
                        prevIdx = root.currentIndex;
                        return;
                    }
                    if (root.currentIndex === prevIdx && (showA ? thumbA === tSrc : thumbB === tSrc)) {
                        if (showA) appliedA = app; else appliedB = app;
                        return;
                    }
                    slideDir = root.currentIndex >= prevIdx ? 1 : -1;
                    prevIdx = root.currentIndex;
                    transAnim.stop();
                    if (showA) {
                        thumbB = tSrc; mediaB = mSrc; typeB = wType; appliedB = app;
                        showA = false;
                        enterAnim.target = slotB;
                        enterXAnim.target = slotB;
                        enterXAnim.from = slideDir * 48;
                        enterScaleAnim.target = slotB;
                        exitAnim.target = slotA;
                        exitXAnim.target = slotA;
                        exitXAnim.to = -slideDir * 32;
                        exitScaleAnim.target = slotA;
                    } else {
                        thumbA = tSrc; mediaA = mSrc; typeA = wType; appliedA = app;
                        showA = true;
                        enterAnim.target = slotA;
                        enterXAnim.target = slotA;
                        enterXAnim.from = slideDir * 48;
                        enterScaleAnim.target = slotA;
                        exitAnim.target = slotB;
                        exitXAnim.target = slotB;
                        exitXAnim.to = -slideDir * 32;
                        exitScaleAnim.target = slotB;
                    }
                    transAnim.start();
                }

                ParallelAnimation {
                    id: transAnim
                    NumberAnimation { id: enterAnim; property: "opacity"; from: 0.0; to: 1.0; duration: 300; easing.type: Easing.OutCubic }
                    NumberAnimation { id: enterXAnim; property: "x"; from: 48; to: 0; duration: 320; easing.type: Easing.OutCubic }
                    NumberAnimation { id: enterScaleAnim; property: "scale"; from: 1.05; to: 1.0; duration: 320; easing.type: Easing.OutCubic }
                    NumberAnimation { id: exitAnim; property: "opacity"; to: 0.0; duration: 260; easing.type: Easing.OutCubic }
                    NumberAnimation { id: exitXAnim; property: "x"; to: -32; duration: 280; easing.type: Easing.OutCubic }
                    NumberAnimation { id: exitScaleAnim; property: "scale"; to: 0.96; duration: 280; easing.type: Easing.OutCubic }
                }

                Component.onCompleted: syncCurrent()
                Connections {
                    target: root
                    function onCurrentIndexChanged() { previewFrame.syncCurrent(); }
                    function onCurItemChanged() { previewFrame.syncCurrent(); }
                    function onCurAppliedChanged() { previewFrame.syncCurrent(); }
                }

                WallpaperCardContent {
                    id: slotA
                    width: parent.width
                    height: parent.height
                    y: 0
                    opacity: 1.0
                    visible: opacity > 0.01
                    z: previewFrame.showA ? 2 : 1
                    thumbSource: previewFrame.thumbA
                    mediaSource: previewFrame.mediaA
                    wallType: previewFrame.typeA
                    selected: previewFrame.showA
                    isApplied: previewFrame.appliedA
                    borderColor: "transparent"
                    borderWidth: 0
                    decodeWidth: 960
                    decodeHeight: 540
                }

                WallpaperCardContent {
                    id: slotB
                    width: parent.width
                    height: parent.height
                    y: 0
                    opacity: 0.0
                    visible: opacity > 0.01
                    z: !previewFrame.showA ? 2 : 1
                    thumbSource: previewFrame.thumbB
                    mediaSource: previewFrame.mediaB
                    wallType: previewFrame.typeB
                    selected: !previewFrame.showA
                    isApplied: previewFrame.appliedB
                    borderColor: "transparent"
                    borderWidth: 0
                    decodeWidth: 960
                    decodeHeight: 540
                }
            }

            // Crisp outer rim
            Rectangle {
                anchors.fill: parent
                z: 4
                radius: 8
                color: "transparent"
                border.width: root.curApplied ? 2 : 1
                border.color: root.curApplied ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.14)
            }

            // Bottom filename bar
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                z: 5
                height: 30
                color: Qt.rgba(0.06, 0.07, 0.08, 0.72)
                radius: 8

                // Square off top corners of bottom bar
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 8
                    color: parent.color
                }

                // Subtle bottom highlight rule
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 2
                    color: root.curApplied ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.35)
                }

                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    text: root.curItem ? root.curItem.wallName : ""
                    color: "#f0f2f5"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onDoubleClicked: if (root.curItem) root.applyPath(root.curItem.wallPath)
            }
        }
    }

    // Bottom curved pill filmstrip
    ListView {
        id: strip
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 6 }
        height: 192
        orientation: ListView.Horizontal
        spacing: 14
        clip: true
        model: root.wallModel
        currentIndex: root.currentIndex
        highlightRangeMode: ListView.ApplyRange
        highlightMoveDuration: 240
        preferredHighlightBegin: width / 2 - 38
        preferredHighlightEnd: width / 2 + 38
        Component.onCompleted: Qt.callLater(() => strip.positionViewAtIndex(root.currentIndex, ListView.Center))

        WheelHandler {
            onWheel: event => {
                if (!root.wallModel || root.wallModel.count === 0) return
                if (event.angleDelta.y > 0 || event.angleDelta.x > 0)
                    root.selectIndex(Math.max(0, root.currentIndex - 1))
                else
                    root.selectIndex(Math.min(root.wallModel.count - 1, root.currentIndex + 1))
            }
        }

        delegate: Item {
            id: pillSlot
            required property int index
            required property var model
            readonly property bool sel: root.currentIndex === index
            readonly property int dist: Math.abs(index - root.currentIndex)
            readonly property bool isApplied: root.activeWallpaperPath.length > 0 && model.wallPath === root.activeWallpaperPath

            width: 76
            height: 184

            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                y: pillSlot.sel ? 14 : Math.min(36, 18 + pillSlot.dist * 3.2)
                width: 76
                height: 144
                scale: pillSlot.sel ? 1.07 : Math.max(0.84, 1.0 - pillSlot.dist * 0.022)
                opacity: pillSlot.sel ? 1.0 : Math.max(0.55, 1.0 - pillSlot.dist * 0.06)

                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // Outer bezel frame for selected card (matching Ryoku)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: pillSlot.sel ? -4 : 0
                    radius: pillSlot.sel ? 15 : 12
                    color: pillSlot.sel ? "#18191d" : "transparent"
                    border.width: pillSlot.sel ? 1.5 : 0
                    border.color: pillSlot.isApplied ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.25)
                }

                ClippingRectangle {
                    anchors.fill: parent
                    radius: 12
                    color: "#111215"

                    WallpaperCardContent {
                        anchors.fill: parent
                        thumbSource: root.fileUrlFn(model.wallThumb && model.wallThumb.length > 0 ? model.wallThumb : model.wallPath)
                        mediaSource: root.fileUrlFn(model.wallProxy && model.wallProxy.length > 0 ? model.wallProxy : model.wallPath)
                        wallType: model.wallType || "image"
                        selected: false
                        isApplied: pillSlot.isApplied
                        borderColor: "transparent"
                        borderWidth: 0
                        decodeWidth: 160
                        decodeHeight: 280
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: "transparent"
                        border.width: 1
                        border.color: pillSlot.isApplied ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.14)
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectIndex(pillSlot.index)
                    onDoubleClicked: {
                        root.selectIndex(pillSlot.index)
                        root.applyPath(pillSlot.model.wallPath)
                    }
                }
            }
        }
    }
}
