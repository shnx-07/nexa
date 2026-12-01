import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    property var wallModel: null
    property int currentIndex: 0
    property string activeWallpaperPath: ""
    property var fileUrlFn: function(p) { return p || "" }

    signal selectIndex(int idx)
    signal applyPath(string path)

    readonly property bool small: width < 1400
    readonly property real cardH: Math.max(250, Math.min(350, height * 0.56))
    readonly property real selW: small ? 520 : 620
    readonly property real sideW: small ? 132 : 156
    readonly property real skewFactor: -0.26

    property bool instantPositioning: false

    Timer {
        id: slicesPostPolishTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (root.wallModel && root.wallModel.count > 0 && root.currentIndex >= 0) {
                list.currentIndex = root.currentIndex
                list.forceLayout()
                list.positionViewAtIndex(root.currentIndex, ListView.Center)
                list.forceLayout()
            }
            root.instantPositioning = false
        }
    }

    function centerOnCurrent() {
        if (!root.wallModel || root.wallModel.count === 0 || root.currentIndex < 0) return
        root.instantPositioning = true
        list.currentIndex = root.currentIndex
        list.forceLayout()
        list.positionViewAtIndex(root.currentIndex, ListView.Center)
        list.forceLayout()
        list.positionViewAtIndex(root.currentIndex, ListView.Center)
        slicesPostPolishTimer.restart()
    }

    WheelHandler {
        onWheel: event => {
            if (!root.wallModel || root.wallModel.count === 0) return
            if (event.angleDelta.y > 0 || event.angleDelta.x > 0)
                root.selectIndex((root.currentIndex - 1 + root.wallModel.count) % root.wallModel.count)
            else
                root.selectIndex((root.currentIndex + 1) % root.wallModel.count)
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: 18
        clip: true
        model: root.wallModel
        currentIndex: root.currentIndex
        cacheBuffer: 800
        keyNavigationWraps: true
        interactive: false
        highlightRangeMode: root.instantPositioning ? ListView.NoHighlightRange : ListView.StrictlyEnforceRange
        preferredHighlightBegin: (width / 2) - (root.selW / 2)
        preferredHighlightEnd: (width / 2) + (root.selW / 2)
        highlightMoveDuration: root.instantPositioning ? 0 : 300
        header: Item { width: Math.max(0, (list.width / 2) - (root.selW / 2)) }
        footer: Item { width: Math.max(0, (list.width / 2) - (root.selW / 2)) }
        Component.onCompleted: root.centerOnCurrent()

        delegate: Item {
            id: sliceWrap
            required property int index
            required property var model

            readonly property bool sel: root.currentIndex === index
            readonly property int dist: Math.abs(index - root.currentIndex)
            readonly property bool isApplied: root.activeWallpaperPath.length > 0 && model.wallPath === root.activeWallpaperPath
            readonly property string wallTypeLower: String(model.wallType || "image").toLowerCase()

            width: sel ? root.selW : root.sideW
            height: list.height
            z: sel ? 10 : (sliceMouse.containsMouse ? 5 : Math.max(1, 4 - Math.min(3, dist)))

            Behavior on width { enabled: !root.instantPositioning; SpringAnimation { spring: 3.6; damping: 0.48 } }

            // Jiggle state triggered on hover enter or selection
            property real jiggleTilt: 0
            function triggerJiggle(dir) {
                jiggleTilt = dir * 2.2;
                jiggleReset.restart();
            }
            Timer {
                id: jiggleReset
                interval: 60
                onTriggered: sliceWrap.jiggleTilt = 0
            }
            onSelChanged: if (sel) triggerJiggle(1)

            Item {
                id: cardBody
                anchors.centerIn: parent
                width: parent.width
                height: root.cardH
                scale: sliceWrap.sel ? 1.05 : (sliceMouse.containsMouse ? 1.04 : Math.max(0.92, 0.96 - sliceWrap.dist * 0.015))
                rotation: sliceWrap.jiggleTilt
                opacity: sliceWrap.sel ? 1.0 : (sliceMouse.containsMouse ? 0.94 : Math.max(0.45, 0.80 - sliceWrap.dist * 0.08))

                Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.30 } }
                Behavior on rotation { SpringAnimation { spring: 6.0; damping: 0.25 } }
                Behavior on opacity { NumberAnimation { duration: 180 } }

                WallpaperCardContent {
                    anchors.fill: parent
                    thumbSource: root.fileUrlFn(sliceWrap.model.wallThumb && sliceWrap.model.wallThumb.length > 0 ? sliceWrap.model.wallThumb : sliceWrap.model.wallPath)
                    mediaSource: root.fileUrlFn(sliceWrap.model.wallProxy && sliceWrap.model.wallProxy.length > 0 ? sliceWrap.model.wallProxy : sliceWrap.model.wallPath)
                    wallType: sliceWrap.model.wallType || "image"
                    selected: sliceWrap.sel
                    isApplied: sliceWrap.isApplied
                    skewX: root.skewFactor
                    borderColor: "transparent"
                    borderWidth: 0
                    decodeWidth: sliceWrap.sel ? 960 : 320
                    decodeHeight: 460
                }

                // Crisp parallelogram border matching NexaPerspectiveCard's exact centered skew vertices
                Shape {
                    id: sliceBorder
                    anchors.fill: parent
                    antialiasing: true
                    readonly property real skewPx: cardBody.height * root.skewFactor * 0.5
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: sliceWrap.isApplied ? NexaUI.NexaColors.primary
                            : (sliceWrap.sel ? Qt.rgba(1, 1, 1, 0.85)
                            : (sliceMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.16)))
                        strokeWidth: sliceWrap.sel ? 2.0 : 1.0
                        startX: -sliceBorder.skewPx; startY: 0
                        PathLine { x: cardBody.width - sliceBorder.skewPx; y: 0 }
                        PathLine { x: cardBody.width + sliceBorder.skewPx; y: cardBody.height }
                        PathLine { x: sliceBorder.skewPx; y: cardBody.height }
                        PathLine { x: -sliceBorder.skewPx; y: 0 }
                    }
                }

                // Top-left type badge on selected slice (aligned inside top-left skewed corner)
                Rectangle {
                    visible: sliceWrap.sel
                    x: Math.round(-cardBody.height * root.skewFactor * 0.5) + 14
                    y: 12
                    width: sliceTypeTxt.implicitWidth + 12
                    height: 18
                    radius: 4
                    color: Qt.rgba(0.06, 0.07, 0.08, 0.85)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.2)
                    Text {
                        id: sliceTypeTxt
                        anchors.centerIn: parent
                        text: sliceWrap.wallTypeLower === "video" ? "VID" : (sliceWrap.wallTypeLower === "gif" ? "GIF" : "PIC")
                        color: "#e6e8ec"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                    }
                }

                // Bottom filename pill on selected slice (aligned inside bottom-left skewed corner)
                Rectangle {
                    visible: sliceWrap.sel
                    x: Math.round(cardBody.height * root.skewFactor * 0.5) + 16
                    y: cardBody.height - height - 12
                    width: Math.min(cardBody.width - 40, sliceNameTxt.implicitWidth + 18)
                    height: 24
                    radius: 5
                    color: Qt.rgba(0.05, 0.06, 0.08, 0.82)
                    Text {
                        id: sliceNameTxt
                        anchors.centerIn: parent
                        width: parent.width - 14
                        text: sliceWrap.model.wallName || ""
                        color: "#f0f2f5"
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: sliceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: sliceWrap.triggerJiggle(sliceWrap.index >= root.currentIndex ? 1 : -1)
                    onClicked: root.selectIndex(sliceWrap.index)
                    onDoubleClicked: {
                        root.selectIndex(sliceWrap.index)
                        root.applyPath(sliceWrap.model.wallPath)
                    }
                }
            }
        }
    }
}
