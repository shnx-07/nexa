import QtQuick
import "../../../services" as Services
import "." as DepthMod

Item {
    id: root
    anchors.fill: parent
    z: 100

    // Do not recompute during active drag frames — keeps widget dragging effortless
    readonly property real legibilityOpacity: {
        const svc = DepthMod.DepthService
        if (!svc.subjectOverlayActive) return 0.0
        if (svc.activeWidgetDragCount > 0) return 0.72
        const sw = root.width > 0 ? root.width : 1920
        const sh = root.height > 0 ? root.height : 1080
        let worstOcc = 0.0
        let worstTop = 0.0

        function check(enabled, wx, wy, ww, wh) {
            if (!enabled) return
            const m = svc.sampleRectDepth(wx, wy, ww, wh, sw, sh)
            if (m.occlusionRatio > worstOcc) worstOcc = m.occlusionRatio
            if (m.topOcclusionRatio > worstTop) worstTop = m.topOcclusionRatio
        }

        check(Services.WidgetsConfig.clockEnabled, Services.WidgetsConfig.clockX, Services.WidgetsConfig.clockY, 240 * Services.WidgetsConfig.clockScale, 120 * Services.WidgetsConfig.clockScale)
        check(Services.WidgetsConfig.calendarEnabled, Services.WidgetsConfig.calendarX, Services.WidgetsConfig.calendarY, 280 * Services.WidgetsConfig.calendarScale, 290 * Services.WidgetsConfig.calendarScale)
        check(Services.WidgetsConfig.weatherEnabled, Services.WidgetsConfig.weatherX, Services.WidgetsConfig.weatherY, 280 * Services.WidgetsConfig.weatherScale, 180 * Services.WidgetsConfig.weatherScale)
        check(Services.WidgetsConfig.musicEnabled, Services.WidgetsConfig.musicX, Services.WidgetsConfig.musicY, 300 * Services.WidgetsConfig.musicScale, 150 * Services.WidgetsConfig.musicScale)

        if (worstOcc > 0.62 || worstTop > 0.42) return 0.18
        if (worstOcc > 0.48 || worstTop > 0.30) return 0.62
        return 1.0
    }

    Loader {
        anchors.fill: parent
        active: DepthMod.DepthService.subjectOverlayActive

        sourceComponent: Item {
            id: occludeScene
            anchors.fill: parent

            readonly property bool readyToRender: DepthMod.DepthService.subjectOverlayActive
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
                id: occludeShader
                anchors.fill: parent
                opacity: occludeScene.readyToRender ? root.legibilityOpacity : 0.0
                visible: opacity > 0.005

                Behavior on opacity {
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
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
                property real subjectThreshold: DepthMod.DepthService.effectiveSubjectThreshold
                property real feather: 0.032

                property var wallTex: wallImage
                property var depthTex: depthImage

                fragmentShader: Qt.resolvedUrl("shaders/subject_occlude.frag.qsb")
            }
        }
    }
}
