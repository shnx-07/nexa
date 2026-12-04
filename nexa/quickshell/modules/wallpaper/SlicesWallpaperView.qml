import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import QtMultimedia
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
    readonly property real cardH: Math.max(270, Math.min(380, height * 0.60))
    readonly property real selW: small ? 640 : 760
    readonly property real sideW: small ? 176 : 210
    readonly property real skewPx: small ? 76 : 96

    property bool instantPositioning: false
    property real scrollBend: 0.0
    property real _lastContentX: 0.0
    property bool _hasLastX: false

    FrameAnimation {
        id: bendDriver
        running: Math.abs(root.scrollBend) > 0.002
        onTriggered: {
            const decay = Math.exp(-10.0 * Math.min(0.05, Math.max(0.004, frameTime)))
            root.scrollBend *= decay
            if (Math.abs(root.scrollBend) <= 0.002) {
                root.scrollBend = 0.0
            }
        }
    }

    Timer {
        id: slicesPostPolishTimer
        interval: 16
        repeat: false
        onTriggered: {
            if (root.wallModel && root.wallModel.count > 0 && root.currentIndex >= 0 && list.width > 0) {
                list.forceLayout()
                list.positionViewAtIndex(root.currentIndex, ListView.Center)
                list.forceLayout()
            }
            root.instantPositioning = false
        }
    }

    function centerOnCurrent() {
        if (!root.wallModel || root.wallModel.count === 0 || root.currentIndex < 0 || list.width <= 0) return
        root.instantPositioning = true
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
        spacing: -Math.round(root.skewPx * 0.94)
        clip: true
        model: root.wallModel
        currentIndex: root.currentIndex
        cacheBuffer: 800
        keyNavigationWraps: true
        interactive: false
        highlightRangeMode: root.instantPositioning ? ListView.NoHighlightRange : ListView.StrictlyEnforceRange
        preferredHighlightBegin: (width / 2) - (root.selW / 2)
        preferredHighlightEnd: (width / 2) + (root.selW / 2)
        highlightMoveDuration: root.instantPositioning ? 0 : 260
        header: Item { width: Math.max(0, (list.width / 2) - (root.selW / 2) - list.spacing) }
        footer: Item { width: Math.max(0, (list.width / 2) - (root.selW / 2) - list.spacing) }
        onWidthChanged: if (width > 0 && root.currentIndex >= 0) Qt.callLater(root.centerOnCurrent)
        onContentXChanged: {
            if (root.instantPositioning) {
                root._lastContentX = contentX
                root._hasLastX = true
                root.scrollBend = 0.0
                return
            }
            if (!root._hasLastX) {
                root._lastContentX = contentX
                root._hasLastX = true
                return
            }
            const dx = contentX - root._lastContentX
            root._lastContentX = contentX
            if (Math.abs(dx) > 0.5) {
                const kick = Math.max(-2.0, Math.min(2.0, dx / 42.0))
                root.scrollBend = Math.max(-2.2, Math.min(2.2, root.scrollBend * 0.65 + kick * 0.55))
            }
        }
        Component.onCompleted: root.centerOnCurrent()

        delegate: Item {
            id: sliceWrap
            required property int index
            required property var model

            readonly property bool sel: root.currentIndex === index
            readonly property int dist: Math.abs(index - root.currentIndex)
            readonly property bool isApplied: root.activeWallpaperPath.length > 0 && model.wallPath === root.activeWallpaperPath
            readonly property string wallTypeLower: String(model.wallType || "image").toLowerCase()
            readonly property bool isGif: wallTypeLower === "gif"
            readonly property bool isVideo: wallTypeLower === "video"
            readonly property string mediaSrc: root.fileUrlFn(model.wallProxy && model.wallProxy.length > 0 ? model.wallProxy : model.wallPath)
            readonly property bool useVideoPlayer: sliceWrap.sel && (isVideo || (isGif && (mediaSrc.toLowerCase().endsWith(".mp4") || mediaSrc.toLowerCase().endsWith(".webm") || mediaSrc.toLowerCase().endsWith(".mkv"))))
            readonly property bool useGifPlayer: sliceWrap.sel && isGif && !useVideoPlayer

            width: sel ? root.selW : root.sideW
            height: list.height
            z: sel ? 10 : (sliceMouse.containsMouse ? 5 : Math.max(1, 4 - Math.min(3, dist)))

            Behavior on width { enabled: !root.instantPositioning; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            Item {
                id: cardBody
                anchors.centerIn: parent
                width: parent.width + 12
                height: (sliceWrap.sel ? root.cardH : (sliceWrap.dist === 1 ? root.cardH * 0.94 : (sliceWrap.dist === 2 ? root.cardH * 0.88 : root.cardH * 0.82))) + 12
                opacity: sliceWrap.sel ? 1.0 : (sliceMouse.containsMouse && sliceWrap.dist <= 3 ? 0.94 : (sliceWrap.dist === 1 ? 0.80 : (sliceWrap.dist === 2 ? 0.45 : (sliceWrap.dist === 3 ? 0.18 : 0.0))))
                visible: opacity > 0.01

                Behavior on height { enabled: !root.instantPositioning; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180 } }

                Item {
                    id: cardMedia
                    anchors.fill: parent
                    anchors.margins: 6

                    Image {
                        anchors.fill: parent
                        source: root.fileUrlFn(sliceWrap.model.wallThumb && sliceWrap.model.wallThumb.length > 0 ? sliceWrap.model.wallThumb : sliceWrap.model.wallPath)
                        sourceSize: Qt.size(960, 540)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                    }

                    AnimatedImage {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        source: sliceWrap.useGifPlayer ? sliceWrap.mediaSrc : ""
                        playing: sliceWrap.useGifPlayer
                        visible: sliceWrap.useGifPlayer && status === AnimatedImage.Ready
                    }

                    Loader {
                        anchors.fill: parent
                        active: sliceWrap.useVideoPlayer
                        visible: active
                        sourceComponent: Component {
                            Item {
                                anchors.fill: parent
                                MediaPlayer {
                                    id: slicePlayer
                                    source: sliceWrap.mediaSrc
                                    loops: MediaPlayer.Infinite
                                    audioOutput: AudioOutput { muted: true }
                                    videoOutput: sliceVidOut
                                    autoPlay: true
                                    Component.onCompleted: play()
                                }
                                VideoOutput {
                                    id: sliceVidOut
                                    anchors.fill: parent
                                    fillMode: VideoOutput.PreserveAspectCrop
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 36
                        visible: sliceWrap.sel
                        color: Qt.rgba(0, 0, 0, 0.52)
                    }
                }

                ShaderEffectSource {
                    id: cardTex
                    sourceItem: cardMedia
                    live: true
                    hideSource: true
                    visible: false
                }

                ShaderEffect {
                    anchors.fill: parent
                    property variant source: cardTex
                    property real itemWidth: width
                    property real itemHeight: height
                    property real skewPx: root.skewPx
                    property real radius: sliceWrap.sel ? 16 : 12
                    property real borderWidth: sliceWrap.sel ? 1.8 : (sliceMouse.containsMouse ? 1.0 : 0.0)
                    property real bend: root.scrollBend
                    property color borderColor: sliceWrap.isApplied ? NexaUI.NexaColors.primary
                        : (sliceWrap.sel ? Qt.rgba(1, 1, 1, 0.85) : Qt.rgba(1, 1, 1, 0.45))

                    fragmentShader: Qt.resolvedUrl("../../shaders/wallpaperShaders/slice_card.frag.qsb")
                }

                // Top-left type badge on selected slice (offset inside skewed corner)
                Rectangle {
                    visible: sliceWrap.sel
                    x: Math.round(root.skewPx) + 16
                    y: 18
                    width: sliceTypeTxt.implicitWidth + 12
                    height: 18
                    radius: 5
                    color: Qt.rgba(0.06, 0.07, 0.08, 0.78)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.22)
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

                // Active badge
                Rectangle {
                    visible: sliceWrap.isApplied && sliceWrap.sel
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 18
                    anchors.rightMargin: 24
                    width: activeTxt.implicitWidth + 14
                    height: 18
                    radius: 5
                    color: NexaUI.NexaColors.primary
                    Text {
                        id: activeTxt
                        anchors.centerIn: parent
                        text: "ACTIVE"
                        color: NexaUI.NexaColors.onPrimary
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }

                // Bottom filename on selected slice
                Text {
                    visible: sliceWrap.sel
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 30
                    anchors.rightMargin: Math.round(root.skewPx) + 20
                    anchors.bottomMargin: 16
                    text: sliceWrap.model.wallName || ""
                    color: "#f0f2f5"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    font.italic: true
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: sliceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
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
