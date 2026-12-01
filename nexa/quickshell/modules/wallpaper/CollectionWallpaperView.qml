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
            readonly property int delta: root.currentIndex - index
            readonly property bool inStack: delta >= 0 && delta <= 5
            readonly property bool isApplied: root.activeWallpaperPath.length > 0 && model.wallPath === root.activeWallpaperPath
            visible: inStack
            width: Math.min(600, root.width - 120)
            height: Math.min(340, root.height * 0.62)
            x: (root.width / 2) - (width / 2)
            y: (root.height * 0.44) - (delta * 54)
            z: 60 - delta
            scale: Math.max(0.68, 1.0 - (delta * 0.06))
            opacity: delta === 0 ? 1.0 : Math.max(0.35, 0.92 - (delta * 0.12))

            Behavior on y { SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on scale { SpringAnimation { spring: NexaUI.NexaMotion.effectiveSpring; damping: NexaUI.NexaMotion.effectiveDamping } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            WallpaperCardContent {
                anchors.fill: parent
                thumbSource: root.fileUrlFn(model.wallThumb && model.wallThumb.length > 0 ? model.wallThumb : model.wallPath)
                mediaSource: root.fileUrlFn(model.wallProxy && model.wallProxy.length > 0 ? model.wallProxy : model.wallPath)
                wallType: model.wallType || "image"
                selected: delta === 0
                isApplied: isApplied
                topScale: 0.78
                bottomScale: 1.0
                decodeWidth: 680
                decodeHeight: 400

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
