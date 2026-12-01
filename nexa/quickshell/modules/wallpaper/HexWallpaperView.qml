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

    // Viewport-virtualized column window (~48 tiles max regardless of 10,000+ model size)
    readonly property int firstCol: Math.max(0, Math.floor((flick.contentX - root.hexW) / root.stepX) - 2)
    readonly property int colWindow: Math.max(10, Math.ceil(Math.max(800, flick.width) / root.stepX) + 6)
    readonly property int poolSize: colWindow * rows
    readonly property int winStart: firstCol * rows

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
        if (instant || Math.abs(clamped - flick.contentX) > flick.width * 2.5) {
            scrollAnim.stop();
            flick.contentX = clamped;
        } else {
            scrollAnim.to = clamped;
            scrollAnim.restart();
        }
    }

    function centerOnCurrent() {
        centerOnIndex(root.currentIndex, true);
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
            model: root.poolSize

            delegate: Item {
                id: hexTileWrap
                required property int index

                readonly property int rem: (((index - (root.winStart % root.poolSize)) % root.poolSize) + root.poolSize) % root.poolSize
                readonly property int itemIndex: root.winStart + rem
                readonly property bool validItem: root.wallModel !== null && itemIndex >= 0 && itemIndex < root.wallModel.count
                readonly property var itemData: validItem ? root.wallModel.get(itemIndex) : null

                readonly property int col: Math.floor(itemIndex / root.rows)
                readonly property int row: itemIndex % root.rows
                readonly property bool sel: validItem && root.currentIndex === itemIndex
                readonly property string wPath: itemData ? (itemData.wallPath || "") : ""
                readonly property string wThumb: itemData ? (itemData.wallThumb || "") : ""
                readonly property string wProxy: itemData ? (itemData.wallProxy || "") : ""
                readonly property string wType: itemData ? (itemData.wallType || "image") : "image"
                readonly property bool isApplied: validItem && root.activeWallpaperPath.length > 0 && wPath === root.activeWallpaperPath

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

                readonly property bool inViewport: validItem
                    && (baseX + root.hexW >= flick.contentX - root.hexW * 1.5)
                    && (baseX <= flick.contentX + flick.width + root.hexW * 1.5)

                x: baseX + pullX
                y: baseY + pullY
                width: root.hexW
                height: root.hexH
                z: sel ? 10 : (hexMouse.containsMouse ? 5 : Math.max(1, Math.round(4 - normDist * 3)))
                scale: wheelScale
                opacity: sel ? 1.0 : Math.max(0.55, 1.0 - Math.min(1.0, normDist) * 0.38)
                visible: inViewport

                Behavior on scale { enabled: hexTileWrap.inViewport; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                WallpaperCardContent {
                    anchors.fill: parent
                    hexMode: true
                    thumbSource: hexTileWrap.inViewport ? root.fileUrlFn(hexTileWrap.wThumb.length > 0 ? hexTileWrap.wThumb : hexTileWrap.wPath) : ""
                    mediaSource: hexTileWrap.inViewport ? root.fileUrlFn(hexTileWrap.wProxy.length > 0 ? hexTileWrap.wProxy : hexTileWrap.wPath) : ""
                    wallType: hexTileWrap.wType
                    selected: hexTileWrap.sel
                    isApplied: hexTileWrap.isApplied
                    borderColor: "transparent"
                    borderWidth: 0
                    decodeWidth: 300
                    decodeHeight: 260
                }

                Shape {
                    anchors.fill: parent
                    antialiasing: true
                    visible: hexTileWrap.inViewport && (hexTileWrap.sel || hexTileWrap.isApplied || hexMouse.containsMouse)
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
                    onClicked: if (hexTileWrap.validItem) root.selectIndex(hexTileWrap.itemIndex)
                    onDoubleClicked: {
                        if (hexTileWrap.validItem) {
                            root.selectIndex(hexTileWrap.itemIndex)
                            root.applyPath(hexTileWrap.wPath)
                        }
                    }
                }
            }
        }
    }
}
