import QtQuick
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    property var wallModel: null
    property int currentIndex: 0
    property string activeWallpaperPath: ""
    property var fileUrlFn: function(p) { return p || "" }

    signal selectIndex(int idx)
    signal applyPath(string path)

    readonly property int poolSize: 9
    readonly property int winStart: root.currentIndex - 6

    function centerOnCurrent() {}

    WheelHandler {
        onWheel: event => {
            if (!root.wallModel || root.wallModel.count === 0) return
            if (event.angleDelta.y > 0 || event.angleDelta.x > 0)
                root.selectIndex(Math.max(0, root.currentIndex - 1))
            else
                root.selectIndex(Math.min(root.wallModel.count - 1, root.currentIndex + 1))
        }
    }

    Repeater {
        model: root.poolSize
        delegate: Item {
            id: cardSlot
            required property int index

            readonly property int rem: (((index - (root.winStart % root.poolSize)) % root.poolSize) + root.poolSize) % root.poolSize
            readonly property int itemIndex: root.winStart + rem
            readonly property bool validItem: root.wallModel !== null && itemIndex >= 0 && itemIndex < root.wallModel.count
            readonly property var itemData: validItem ? root.wallModel.get(itemIndex) : null

            readonly property int delta: root.currentIndex - itemIndex
            readonly property bool inStack: validItem && delta >= 0 && delta <= 5
            readonly property string wPath: itemData ? (itemData.wallPath || "") : ""
            readonly property string wThumb: itemData ? (itemData.wallThumb || "") : ""
            readonly property string wProxy: itemData ? (itemData.wallProxy || "") : ""
            readonly property string wType: itemData ? (itemData.wallType || "image") : "image"
            readonly property bool isApplied: inStack && root.activeWallpaperPath.length > 0 && wPath === root.activeWallpaperPath

            visible: inStack
            width: Math.min(600, root.width - 120)
            height: Math.min(340, root.height * 0.62)
            x: (root.width / 2) - (width / 2)
            y: (root.height * 0.44) - (delta * 54)
            z: 60 - delta
            scale: Math.max(0.68, 1.0 - (delta * 0.06))
            opacity: delta === 0 ? 1.0 : Math.max(0.35, 0.92 - (delta * 0.12))

            Behavior on y { enabled: cardSlot.inStack; SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on scale { enabled: cardSlot.inStack; SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on opacity { enabled: cardSlot.inStack; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            WallpaperCardContent {
                anchors.fill: parent
                thumbSource: cardSlot.inStack ? root.fileUrlFn(cardSlot.wThumb.length > 0 ? cardSlot.wThumb : cardSlot.wPath) : ""
                mediaSource: cardSlot.inStack ? root.fileUrlFn(cardSlot.wProxy.length > 0 ? cardSlot.wProxy : cardSlot.wPath) : ""
                wallType: cardSlot.wType
                selected: cardSlot.inStack && cardSlot.delta === 0
                isApplied: cardSlot.isApplied
                topScale: 0.78
                bottomScale: 1.0
                decodeWidth: 680
                decodeHeight: 400

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (cardSlot.validItem) root.selectIndex(cardSlot.itemIndex)
                    onDoubleClicked: {
                        if (cardSlot.validItem) {
                            root.selectIndex(cardSlot.itemIndex)
                            root.applyPath(cardSlot.wPath)
                        }
                    }
                }
            }
        }
    }
}
