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
        model: root.wallModel
        delegate: Item {
            readonly property int delta: index - root.currentIndex
            readonly property bool inWindow: Math.abs(delta) <= 3
            readonly property bool isApplied: root.activeWallpaperPath.length > 0 && model.wallPath === root.activeWallpaperPath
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

            Behavior on x { SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on y { SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on rotation { SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            WallpaperCardContent {
                anchors.fill: parent
                thumbSource: root.fileUrlFn(model.wallThumb && model.wallThumb.length > 0 ? model.wallThumb : model.wallPath)
                mediaSource: root.fileUrlFn(model.wallProxy && model.wallProxy.length > 0 ? model.wallProxy : model.wallPath)
                wallType: model.wallType || "image"
                selected: delta === 0
                isApplied: isApplied
                decodeWidth: 340
                decodeHeight: 520

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectIndex(index)
                    onDoubleClicked: {
                        root.selectIndex(index)
                        root.applyPath(model.wallPath)
                    }
                }
            }
        }
    }
}
