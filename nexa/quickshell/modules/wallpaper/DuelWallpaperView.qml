import QtQuick
import QtQuick.Shapes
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
    readonly property real selW: small ? 480 : 560
    readonly property real sideW: small ? 180 : 210
    readonly property real skewFactor: -0.26

    property bool smoothJump: true
    property real scrollPos: currentIndex

    onCurrentIndexChanged: {
        if (Math.abs(currentIndex - scrollPos) > 16) {
            smoothJump = false
            scrollPos = currentIndex
            smoothJump = true
        } else {
            scrollPos = currentIndex
        }
    }

    function centerOnCurrent() {
        smoothJump = false
        scrollPos = currentIndex
        smoothJump = true
    }

    Behavior on scrollPos {
        enabled: root.smoothJump
        NumberAnimation { duration: 340; easing.type: Easing.OutCubic }
    }

    readonly property int poolSize: 15
    readonly property int winStart: Math.round(root.scrollPos) - 7

    WheelHandler {
        onWheel: event => {
            if (!root.wallModel || root.wallModel.count === 0) return
            const delta = Math.abs(event.angleDelta.y) >= Math.abs(event.angleDelta.x)
                ? event.angleDelta.y : event.angleDelta.x;
            if (delta > 0)
                root.selectIndex((root.currentIndex - 1 + root.wallModel.count) % root.wallModel.count);
            else if (delta < 0)
                root.selectIndex((root.currentIndex + 1) % root.wallModel.count);
        }
    }

    Item {
        id: stage
        anchors.fill: parent
        clip: true

        Repeater {
            model: root.poolSize

            delegate: Item {
                id: duelCard
                required property int index

                readonly property int rem: (((index - (root.winStart % root.poolSize)) % root.poolSize) + root.poolSize) % root.poolSize
                readonly property int itemIndex: root.winStart + rem
                readonly property bool validItem: root.wallModel !== null && itemIndex >= 0 && itemIndex < root.wallModel.count
                readonly property var itemData: validItem ? root.wallModel.get(itemIndex) : null

                readonly property real d: itemIndex - root.scrollPos
                readonly property real absD: Math.abs(d)
                readonly property real signD: d > 0 ? 1 : (d < 0 ? -1 : 0)
                readonly property bool inView: validItem && absD <= 5.5
                readonly property bool sel: inView && root.currentIndex === itemIndex
                readonly property string wPath: itemData ? (itemData.wallPath || "") : ""
                readonly property string wThumb: itemData ? (itemData.wallThumb || "") : ""
                readonly property string wProxy: itemData ? (itemData.wallProxy || "") : ""
                readonly property string wName: itemData ? (itemData.wallName || "") : ""
                readonly property string wType: itemData ? (itemData.wallType || "image") : "image"
                readonly property bool isApplied: inView && root.activeWallpaperPath.length > 0 && wPath === root.activeWallpaperPath
                readonly property string wallTypeLower: String(wType).toLowerCase()

                readonly property real cardW: root.sideW + Math.max(0.0, 1.0 - absD) * (root.selW - root.sideW)
                readonly property real offsetX: (d * root.sideW * 0.72) + (signD * Math.min(1.0, absD) * (root.selW - root.sideW) * 0.45)

                visible: inView
                x: (stage.width * 0.5) + offsetX - (width * 0.5)
                y: (stage.height * 0.5) - (height * 0.5)
                width: cardW
                height: root.cardH
                scale: Math.max(0.56, 1.0 - absD * 0.10)
                opacity: Math.max(0.0, 1.0 - Math.max(0.0, absD - 0.3) * 0.15)
                z: 100 - Math.round(absD * 15)

                WallpaperCardContent {
                    anchors.fill: parent
                    thumbSource: duelCard.inView ? root.fileUrlFn(duelCard.wThumb.length > 0 ? duelCard.wThumb : duelCard.wPath) : ""
                    mediaSource: duelCard.inView ? root.fileUrlFn(duelCard.wProxy.length > 0 ? duelCard.wProxy : duelCard.wPath) : ""
                    wallType: duelCard.wType
                    selected: duelCard.sel
                    isApplied: duelCard.isApplied
                    skewX: root.skewFactor
                    borderColor: "transparent"
                    borderWidth: 0
                    decodeWidth: duelCard.absD < 1.5 ? 720 : 340
                    decodeHeight: 420
                }

                Shape {
                    id: duelBorder
                    anchors.fill: parent
                    antialiasing: true
                    readonly property real skewPx: duelCard.height * root.skewFactor * 0.5
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: duelCard.isApplied ? NexaUI.NexaColors.primary
                            : (duelCard.sel ? Qt.rgba(1, 1, 1, 0.85) : Qt.rgba(1, 1, 1, 0.16))
                        strokeWidth: duelCard.sel ? 2.0 : 1.0
                        startX: -duelBorder.skewPx; startY: 0
                        PathLine { x: duelCard.width - duelBorder.skewPx; y: 0 }
                        PathLine { x: duelCard.width + duelBorder.skewPx; y: duelCard.height }
                        PathLine { x: duelBorder.skewPx; y: duelCard.height }
                        PathLine { x: -duelBorder.skewPx; y: 0 }
                    }
                }

                Rectangle {
                    visible: duelCard.sel
                    x: Math.round(-duelCard.height * root.skewFactor * 0.5) + 14
                    y: 12
                    width: duelTypeTxt.implicitWidth + 12
                    height: 18
                    radius: 4
                    color: Qt.rgba(0.06, 0.07, 0.08, 0.85)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.2)
                    Text {
                        id: duelTypeTxt
                        anchors.centerIn: parent
                        text: duelCard.wallTypeLower === "video" ? "VID" : (duelCard.wallTypeLower === "gif" ? "GIF" : "PIC")
                        color: "#e6e8ec"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                    }
                }

                Rectangle {
                    visible: duelCard.sel
                    x: Math.round(duelCard.height * root.skewFactor * 0.5) + 16
                    y: duelCard.height - height - 12
                    width: Math.min(duelCard.width - 40, duelNameTxt.implicitWidth + 18)
                    height: 24
                    radius: 5
                    color: Qt.rgba(0.05, 0.06, 0.08, 0.82)
                    Text {
                        id: duelNameTxt
                        anchors.centerIn: parent
                        width: parent.width - 14
                        text: duelCard.wName
                        color: "#f0f2f5"
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (duelCard.validItem) root.selectIndex(duelCard.itemIndex)
                    onDoubleClicked: {
                        if (duelCard.validItem) {
                            root.selectIndex(duelCard.itemIndex)
                            root.applyPath(duelCard.wPath)
                        }
                    }
                }
            }
        }
    }
}
