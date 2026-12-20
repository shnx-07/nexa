import QtQuick
import "." as DepthMod

Item {
    id: root
    anchors.fill: parent
    z: -100

    Loader {
        anchors.fill: parent
        active: DepthMod.DepthService.spatialLayerActive

        sourceComponent: Item {
            id: scene
            anchors.fill: parent

            readonly property bool readyToRender: DepthMod.DepthService.spatialLayerActive
                && !DepthMod.DepthService.transitionHoldActive
                && wallImage.status === Image.Ready
                && depthImage.status === Image.Ready

            Image {
                id: wallImage
                visible: false
                source: DepthMod.DepthService.wallpaperUrl
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                sourceSize.width: Math.max(1920, root.width)
                sourceSize.height: Math.max(1080, root.height)
            }

            Image {
                id: depthImage
                visible: false
                source: DepthMod.DepthService.depthPngUrl
                asynchronous: true
                cache: false
                smooth: true
            }

            ShaderEffect {
                id: parallaxShader
                anchors.fill: parent
                opacity: scene.readyToRender ? 1.0 : 0.0
                visible: opacity > 0.005

                Behavior on opacity {
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }

                property real itemWidth: Math.max(1, width)
                property real itemHeight: Math.max(1, height)
                property real texWidth: Math.max(1, wallImage.implicitWidth)
                property real texHeight: Math.max(1, wallImage.implicitHeight)
                property real offsetX: DepthMod.DepthService.smoothOffsetX
                property real offsetY: DepthMod.DepthService.smoothOffsetY
                property real strength: DepthMod.DepthService.effectiveStrength
                property real tiltStrength: DepthMod.DepthService.effectiveTilt
                property real lightStrength: DepthMod.DepthService.effectiveSheen
                property real overscan: DepthMod.DepthService.effectiveOverscan
                property real focusX: DepthMod.DepthService.focusCenterX
                property real focusY: DepthMod.DepthService.focusCenterY

                property var wallTex: wallImage
                property var depthTex: depthImage

                fragmentShader: Qt.resolvedUrl("shaders/parallax_depth.frag.qsb")
            }
        }
    }
}
