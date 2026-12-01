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

    readonly property int hexW: 230
    readonly property int hexH: Math.round(hexW * 0.8660254)
    readonly property real gap: 10
    readonly property real stepX: hexW * 0.75 + gap
    readonly property real stepY: hexH + gap
    readonly property int rows: Math.max(2, Math.min(4, Math.floor((height - 56) / stepY)))
    readonly property int totalCols: wallModel ? Math.ceil(wallModel.count / rows) : 0
    readonly property real topOffset: Math.max(8, (height - (rows * stepY + stepY * 0.5)) * 0.5)

    function navigateDirection(dx, dy) {
        if (!wallModel || wallModel.count === 0)
            return;
        let next = currentIndex;
        if (dx !== 0) {
            const candidate = currentIndex + dx * rows;
            if (candidate >= 0 && candidate < wallModel.count)
                next = candidate;
            else if (dx > 0 && currentIndex + rows >= wallModel.count) {
                const lastCol = Math.floor((wallModel.count - 1) / rows);
                const curCol = Math.floor(currentIndex / rows);
                if (curCol < lastCol)
                    next = wallModel.count - 1;
            }
        } else if (dy !== 0) {
            const curCol = Math.floor(currentIndex / rows);
            const curRow = currentIndex % rows;
            const targetRow = curRow + dy;
            if (targetRow >= 0 && targetRow < rows) {
                const candidate = curCol * rows + targetRow;
                if (candidate >= 0 && candidate < wallModel.count)
                    next = candidate;
            }
        }
        if (next !== currentIndex)
            selectIndex(next);
    }

    function centerOnIndex(idx, instant) {
        if (!wallModel || wallModel.count === 0 || flick.width <= 0)
            return;
        const c = Math.floor(Math.max(0, Math.min(wallModel.count - 1, idx)) / rows);
        const target = c * stepX + hexW * 0.5 - flick.width * 0.5;
        const minX = -flick.leftMargin;
        const maxX = Math.max(minX, flick.contentWidth - flick.width + flick.rightMargin);
        const clamped = Math.max(minX, Math.min(maxX, target));
        if (instant) {
            scrollAnim.stop();
            flick.contentX = clamped;
        } else {
            scrollAnim.to = clamped;
            scrollAnim.restart();
        }
    }

    onCurrentIndexChanged: centerOnIndex(currentIndex, false)
    onWidthChanged: Qt.callLater(() => centerOnIndex(root.currentIndex, true))
    Component.onCompleted: Qt.callLater(() => centerOnIndex(root.currentIndex, true))

    NumberAnimation {
        id: scrollAnim
        target: flick
        property: "contentX"
        duration: 320
        easing.type: Easing.OutCubic
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.DragAndOvershootBounds
        leftMargin: Math.max(40, (width - root.hexW) * 0.5)
        rightMargin: Math.max(40, (width - root.hexW) * 0.5)
        contentWidth: Math.max(1, root.totalCols * root.stepX + root.hexW * 0.25)
        contentHeight: height

        WheelHandler {
            onWheel: event => {
                if (!root.wallModel || root.wallModel.count === 0) return;
                const delta = Math.abs(event.angleDelta.y) >= Math.abs(event.angleDelta.x)
                    ? event.angleDelta.y : event.angleDelta.x;
                if (delta > 0)
                    root.selectIndex(Math.max(0, root.currentIndex - 1));
                else if (delta < 0)
                    root.selectIndex(Math.min(root.wallModel.count - 1, root.currentIndex + 1));
            }
        }

        Repeater {
            model: root.wallModel

            delegate: Item {
                id: hexTileWrap
                required property int index
                required property var model

                readonly property int col: Math.floor(index / root.rows)
                readonly property int row: index % root.rows
                readonly property bool sel: root.currentIndex === index
                readonly property bool isApplied: root.activeWallpaperPath.length > 0 && model.wallPath === root.activeWallpaperPath

                readonly property real baseX: col * root.stepX
                readonly property real baseY: root.topOffset + row * root.stepY + (col % 2 === 1 ? root.stepY * 0.5 : 0)
                readonly property real viewCenterX: flick.contentX + flick.width * 0.5
                readonly property real viewCenterY: flick.height * 0.5
                readonly property real dx: (baseX + root.hexW * 0.5) - viewCenterX
                readonly property real dy: (baseY + root.hexH * 0.5) - viewCenterY
                readonly property real angle: Math.max(-1.15, Math.min(1.15, dx / Math.max(460, flick.width * 0.55)))
                readonly property real normDist: Math.sqrt(dx * dx + dy * dy) / Math.max(320, flick.width * 0.55)
                readonly property real wheelScale: sel ? 1.07 : (hexMouse.containsMouse ? 1.02 : Math.max(0.60, 1.0 - Math.min(1.0, normDist) * 0.36))
                readonly property real pullX: -dx * Math.min(0.14, normDist * 0.08)
                readonly property real wheelArcY: (1.0 - Math.cos(angle)) * 170 - dx * 0.06
                readonly property real pullY: wheelArcY - dy * Math.min(0.08, normDist * 0.05)

                x: baseX + pullX
                y: baseY + pullY
                width: root.hexW
                height: root.hexH
                z: sel ? 10 : (hexMouse.containsMouse ? 5 : Math.max(1, Math.round(4 - normDist * 3)))
                scale: wheelScale
                opacity: sel ? 1.0 : Math.max(0.55, 1.0 - Math.min(1.0, normDist) * 0.38)
                visible: (baseX + root.hexW >= flick.contentX - root.hexW * 1.5)
                      && (baseX <= flick.contentX + flick.width + root.hexW * 1.5)

                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                WallpaperCardContent {
                    anchors.fill: parent
                    hexMode: true
                    thumbSource: root.fileUrlFn(hexTileWrap.model.wallThumb && hexTileWrap.model.wallThumb.length > 0 ? hexTileWrap.model.wallThumb : hexTileWrap.model.wallPath)
                    mediaSource: root.fileUrlFn(hexTileWrap.model.wallProxy && hexTileWrap.model.wallProxy.length > 0 ? hexTileWrap.model.wallProxy : hexTileWrap.model.wallPath)
                    wallType: hexTileWrap.model.wallType || "image"
                    selected: hexTileWrap.sel
                    isApplied: hexTileWrap.isApplied
                    borderColor: "transparent"
                    borderWidth: 0
                    decodeWidth: 300
                    decodeHeight: 260
                }

                // Crisp regular hexagon outline (avoids C++ DrawLineStrip triangle artifact)
                Shape {
                    anchors.fill: parent
                    antialiasing: true
                    visible: hexTileWrap.sel || hexTileWrap.isApplied || hexMouse.containsMouse
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: hexTileWrap.isApplied ? NexaUI.NexaColors.primary
                            : (hexTileWrap.sel ? "#ffffff" : Qt.rgba(1, 1, 1, 0.35))
                        strokeWidth: hexTileWrap.sel ? 2.5 : 1.5
                        startX: root.hexW * 0.25; startY: 0
                        PathLine { x: root.hexW * 0.75; y: 0 }
                        PathLine { x: root.hexW; y: root.hexH * 0.5 }
                        PathLine { x: root.hexW * 0.75; y: root.hexH }
                        PathLine { x: root.hexW * 0.25; y: root.hexH }
                        PathLine { x: 0; y: root.hexH * 0.5 }
                        PathLine { x: root.hexW * 0.25; y: 0 }
                    }
                }

                MouseArea {
                    id: hexMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectIndex(hexTileWrap.index)
                    onDoubleClicked: {
                        root.selectIndex(hexTileWrap.index)
                        root.applyPath(hexTileWrap.model.wallPath)
                    }
                }
            }
        }
    }
}
