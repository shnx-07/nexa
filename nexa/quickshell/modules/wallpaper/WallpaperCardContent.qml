import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtMultimedia
import Nexa.Picker
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    property string thumbSource: ""
    property string mediaSource: ""
    property string wallType: "image"
    property bool selected: false
    property bool isApplied: false
    property bool hexMode: false

    property real topScale: 1.0
    property real bottomScale: 1.0
    property real skewX: 0.0
    property color borderColor: selected ? NexaUI.NexaColors.primary : Qt.rgba(1, 1, 1, 0.16)
    property real borderWidth: selected ? 2.5 : 1.0
    property int decodeWidth: 640
    property int decodeHeight: 420

    readonly property bool isGif: wallType.toLowerCase() === "gif"
    readonly property bool isVideo: wallType.toLowerCase() === "video"

    // 1. Native C++ GPU Card (Hex or Perspective/Skewed)
    NexaHexTile {
        anchors.fill: parent
        visible: root.hexMode && !(root.selected && (root.isGif || root.isVideo))
        source: root.thumbSource
        borderColor: root.borderColor
        borderWidth: root.borderWidth
        decodeWidth: root.decodeWidth
        decodeHeight: root.decodeHeight
    }

    NexaPerspectiveCard {
        anchors.fill: parent
        visible: !root.hexMode && !(root.selected && (root.isGif || root.isVideo))
        source: root.thumbSource
        topScale: root.topScale
        bottomScale: root.bottomScale
        skewX: root.skewX
        borderColor: root.borderColor
        borderWidth: root.borderWidth
        decodeWidth: root.decodeWidth
        decodeHeight: root.decodeHeight
    }

    readonly property bool needsShapeMask: root.hexMode || root.skewX !== 0.0 || root.topScale !== 1.0 || root.bottomScale !== 1.0

    Shape {
        id: hexMask
        anchors.fill: parent
        visible: false
        layer.enabled: root.hexMode && root.selected && (root.isGif || root.isVideo)
        antialiasing: true
        ShapePath {
            fillColor: "#ffffff"
            strokeColor: "transparent"
            strokeWidth: 0
            startX: hexMask.width * 0.25; startY: 0
            PathLine { x: hexMask.width * 0.75; y: 0 }
            PathLine { x: hexMask.width; y: hexMask.height * 0.5 }
            PathLine { x: hexMask.width * 0.75; y: hexMask.height }
            PathLine { x: hexMask.width * 0.25; y: hexMask.height }
            PathLine { x: 0; y: hexMask.height * 0.5 }
            PathLine { x: hexMask.width * 0.25; y: 0 }
        }
    }

    Shape {
        id: perspMask
        readonly property real topInset: root.width * (1.0 - root.topScale) * 0.5
        readonly property real botInset: root.width * (1.0 - root.bottomScale) * 0.5
        readonly property real skewPx: root.height * root.skewX * 0.5
        readonly property real padX: Math.abs(skewPx) + 4
        x: -padX
        y: 0
        width: root.width + padX * 2
        height: root.height
        visible: false
        layer.enabled: !root.hexMode && root.needsShapeMask && root.selected && (root.isGif || root.isVideo)
        antialiasing: true
        ShapePath {
            fillColor: "#ffffff"
            strokeColor: "transparent"
            strokeWidth: 0
            startX: perspMask.padX + perspMask.topInset - perspMask.skewPx; startY: 0
            PathLine { x: perspMask.padX + root.width - perspMask.topInset - perspMask.skewPx; y: 0 }
            PathLine { x: perspMask.padX + root.width - perspMask.botInset + perspMask.skewPx; y: root.height }
            PathLine { x: perspMask.padX + perspMask.botInset + perspMask.skewPx; y: root.height }
            PathLine { x: perspMask.padX + perspMask.topInset - perspMask.skewPx; y: 0 }
        }
    }

    Item {
        id: liveMediaLayer
        readonly property real padX: root.hexMode ? 0 : (Math.abs(root.height * root.skewX * 0.5) + 4)
        x: -padX
        y: 0
        width: root.width + padX * 2
        height: root.height
        visible: root.selected && (root.isGif || root.isVideo)
        layer.enabled: root.needsShapeMask && visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: root.hexMode ? hexMask : perspMask
        }

        // 2. Animated GIF Preview (only when selected)
        AnimatedImage {
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            source: (root.isGif && root.selected && !root.mediaSource.toLowerCase().endsWith(".mp4") && !root.mediaSource.toLowerCase().endsWith(".webm")) ? root.mediaSource : ""
            playing: root.selected && root.isGif
            visible: root.selected && root.isGif
        }

        // 3. Video Preview (on-demand Loader when selected)
        Loader {
            anchors.fill: parent
            active: root.isVideo && root.selected
            visible: active
            sourceComponent: Component {
                Item {
                    anchors.fill: parent
                    MediaPlayer {
                        id: player
                        source: root.mediaSource
                        loops: MediaPlayer.Infinite
                        audioOutput: AudioOutput { muted: true }
                        videoOutput: vidOut
                        autoPlay: true
                        Component.onCompleted: play()
                    }
                    VideoOutput {
                        id: vidOut
                        anchors.fill: parent
                        fillMode: VideoOutput.PreserveAspectCrop
                    }
                }
            }
        }
    }

    // 4. Unified ACTIVE Badge (horizontally centered so it always fits inside skewed/hex/trapezoid cards)
    Rectangle {
        visible: root.isApplied
        z: 10
        anchors.top: parent.top
        anchors.topMargin: root.hexMode ? 14 : 10
        anchors.horizontalCenter: parent.horizontalCenter
        width: activeTxt.implicitWidth + 14
        height: 20
        radius: 6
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
}
