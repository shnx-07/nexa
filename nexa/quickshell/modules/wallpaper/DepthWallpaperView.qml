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

    readonly property real baseCardH: Math.max(280, Math.min(400, height * 0.62))
    readonly property real cardH: Math.round(baseCardH * 1.20)
    readonly property real cardW: Math.round(baseCardH * 0.62 * 1.07)
    readonly property real stepX: cardW * 0.68

    property bool smoothJump: true
    property real scrollPos: currentIndex
    property int modelRev: 0

    onWallModelChanged: modelRev++
    onFileUrlFnChanged: modelRev++

    Connections {
        target: root.wallModel
        function onCountChanged() { root.modelRev++ }
        function onDataChanged() { root.modelRev++ }
        function onModelReset() { root.modelRev++ }
    }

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
        modelRev++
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
                id: depthCard
                required property int index

                readonly property int rem: (((index - (root.winStart % root.poolSize)) % root.poolSize) + root.poolSize) % root.poolSize
                readonly property int itemIndex: root.winStart + rem
                readonly property bool validItem: root.wallModel !== null && itemIndex >= 0 && itemIndex < root.wallModel.count
                readonly property var itemData: (validItem && root.modelRev >= 0) ? root.wallModel.get(itemIndex) : null

                readonly property real d: itemIndex - root.scrollPos
                readonly property real absD: Math.abs(d)
                readonly property bool inView: validItem && absD <= 4.5
                readonly property bool sel: inView && root.currentIndex === itemIndex
                readonly property string wPath: itemData ? (itemData.wallPath || "") : ""
                readonly property string wThumb: itemData ? (itemData.wallThumb || "") : ""
                readonly property string wProxy: itemData ? (itemData.wallProxy || "") : ""
                readonly property string wName: itemData ? (itemData.wallName || "") : ""
                readonly property string wType: itemData ? (itemData.wallType || "image") : "image"
                readonly property bool isApplied: inView && root.activeWallpaperPath.length > 0 && wPath === root.activeWallpaperPath
                readonly property string wallTypeLower: String(wType).toLowerCase()

                readonly property real offsetX: d * root.stepX * (1.0 - Math.min(0.18, absD * 0.04))

                visible: inView
                x: (stage.width * 0.5) + offsetX - (width * 0.5)
                y: (stage.height * 0.5) - (height * 0.5)
                width: root.cardW
                height: root.cardH
                scale: Math.max(0.56, 1.0 - absD * 0.12)
                opacity: Math.max(0.0, 1.0 - Math.max(0, absD - 0.3) * 0.22)
                z: 100 - Math.round(absD * 15)

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -2
                    radius: 11
                    color: Qt.rgba(0, 0, 0, Math.max(0, 0.45 - depthCard.absD * 0.12))
                    z: -1
                }

                ClippingRectangle {
                    anchors.fill: parent
                    radius: 10
                    color: "#111215"

                    WallpaperCardContent {
                        anchors.fill: parent
                        thumbSource: depthCard.inView ? root.fileUrlFn(depthCard.wThumb.length > 0 ? depthCard.wThumb : depthCard.wPath) : ""
                        mediaSource: depthCard.inView ? root.fileUrlFn(depthCard.wProxy.length > 0 ? depthCard.wProxy : depthCard.wPath) : ""
                        wallType: depthCard.wType
                        selected: depthCard.sel
                        isApplied: depthCard.isApplied
                        borderColor: "transparent"
                        borderWidth: 0
                        decodeWidth: depthCard.absD < 1.5 ? 520 : 280
                        decodeHeight: depthCard.absD < 1.5 ? 820 : 440
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: "#000000"
                        opacity: Math.min(0.48, Math.max(0, depthCard.absD - 0.15) * 0.16)
                    }

                    Rectangle {
                        visible: depthCard.sel
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 10
                        z: 5
                        width: typeLbl.implicitWidth + 10
                        height: 18
                        radius: 4
                        color: Qt.rgba(0.06, 0.07, 0.08, 0.85)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.2)
                        Text {
                            id: typeLbl
                            anchors.centerIn: parent
                            text: depthCard.wallTypeLower === "video" ? "VID" : (depthCard.wallTypeLower === "gif" ? "GIF" : "PIC")
                            color: "#e6e8ec"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        visible: depthCard.sel
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        z: 5
                        height: 26
                        color: Qt.rgba(0.05, 0.06, 0.08, 0.78)
                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            text: depthCard.wName
                            color: "#f0f2f5"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: "transparent"
                    border.width: depthCard.isApplied ? 2.0 : (depthCard.sel ? 1.5 : 1.0)
                    border.color: depthCard.isApplied ? NexaUI.NexaColors.primary
                        : (depthCard.sel ? Qt.rgba(1, 1, 1, 0.75) : Qt.rgba(1, 1, 1, 0.10))
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (depthCard.validItem) root.selectIndex(depthCard.itemIndex)
                    onDoubleClicked: {
                        if (depthCard.validItem) {
                            root.selectIndex(depthCard.itemIndex)
                            root.applyPath(depthCard.wPath)
                        }
                    }
                }
            }
        }
    }
}
