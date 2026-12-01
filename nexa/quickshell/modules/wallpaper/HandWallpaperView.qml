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

    readonly property int poolSize: 11
    readonly property int winStart: root.currentIndex - 5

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
            id: handSlot
            required property int index

            readonly property int rem: (((index - (root.winStart % root.poolSize)) % root.poolSize) + root.poolSize) % root.poolSize
            readonly property int itemIndex: root.winStart + rem
            readonly property bool validItem: root.wallModel !== null && itemIndex >= 0 && itemIndex < root.wallModel.count
            readonly property var itemData: validItem ? root.wallModel.get(itemIndex) : null

            readonly property int delta: itemIndex - root.currentIndex
            readonly property bool inWindow: validItem && Math.abs(delta) <= 3
            readonly property string wPath: itemData ? (itemData.wallPath || "") : ""
            readonly property string wThumb: itemData ? (itemData.wallThumb || "") : ""
            readonly property string wProxy: itemData ? (itemData.wallProxy || "") : ""
            readonly property string wType: itemData ? (itemData.wallType || "image") : "image"
            readonly property bool isApplied: inWindow && root.activeWallpaperPath.length > 0 && wPath === root.activeWallpaperPath

            visible: inWindow
            width: 230
            height: Math.min(430, root.height - 50)
            x: (root.width / 2) - (width / 2) + (delta * 96)
            y: (root.height / 2) - (height / 2) + (Math.abs(delta) * 20) - (delta === 0 ? 20 : 0)
            z: 50 - Math.abs(delta)
            transformOrigin: Item.Bottom
            rotation: delta * 7.5
            scale: delta === 0 ? 1.04 : Math.max(0.84, 0.96 - Math.abs(delta) * 0.04)
            opacity: delta === 0 ? 1.0 : Math.max(0.55, 0.9 - Math.abs(delta) * 0.1)

            Behavior on x { enabled: handSlot.inWindow; SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on y { enabled: handSlot.inWindow; SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on rotation { enabled: handSlot.inWindow; SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on scale { enabled: handSlot.inWindow; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on opacity { enabled: handSlot.inWindow; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            WallpaperCardContent {
                anchors.fill: parent
                thumbSource: handSlot.inWindow ? root.fileUrlFn(handSlot.wThumb.length > 0 ? handSlot.wThumb : handSlot.wPath) : ""
                mediaSource: handSlot.inWindow ? root.fileUrlFn(handSlot.wProxy.length > 0 ? handSlot.wProxy : handSlot.wPath) : ""
                wallType: handSlot.wType
                selected: handSlot.inWindow && handSlot.delta === 0
                isApplied: handSlot.isApplied
                decodeWidth: 340
                decodeHeight: 520

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (handSlot.validItem) root.selectIndex(handSlot.itemIndex)
                    onDoubleClicked: {
                        if (handSlot.validItem) {
                            root.selectIndex(handSlot.itemIndex)
                            root.applyPath(handSlot.wPath)
                        }
                    }
                }
            }
        }
    }
}
