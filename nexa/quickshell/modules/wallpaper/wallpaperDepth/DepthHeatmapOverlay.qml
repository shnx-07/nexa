import QtQuick
import "../../../NewNexaUI" as NexaUI
import "." as DepthMod

Item {
    id: root
    anchors.fill: parent
    z: -50

    readonly property bool activeGuide: DepthMod.DepthService.depthEnabled
        && DepthMod.DepthService.showDragDepthGuide
        && DepthMod.DepthService.depthReady
        && DepthMod.DepthService.activeWidgetDragCount > 0

    opacity: activeGuide ? 1.0 : 0.0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

    // 1. Zero-allocation GPU Focal Silhouette Preview (shows detected character / mountain / tree focus cleanly)
    Image {
        anchors.fill: parent
        visible: root.visible
        source: DepthMod.DepthService.depthPngUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        opacity: 0.22
    }

    // 2. Top Recommended Smart Anchor Pockets (Max 4 lightweight rectangles)
    Repeater {
        model: root.visible ? Math.min(4, DepthMod.DepthService.recommendedZones.length) : 0
        delegate: Rectangle {
            required property int index
            readonly property var zone: DepthMod.DepthService.recommendedZones[index]
            readonly property bool isHero: zone && zone.role === "hero_occlude"

            x: zone ? Math.round(zone.xNorm * root.width) : 0
            y: zone ? Math.round(zone.yNorm * root.height) : 0
            width: zone ? Math.round(zone.wNorm * root.width) : 160
            height: zone ? Math.round(zone.hNorm * root.height) : 100
            radius: 10

            color: isHero
                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.tertiary, 0.12)
                : NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.08)
            border.width: 1
            border.color: isHero
                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.tertiary, 0.72)
                : NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.55)

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 8
                width: zoneTag.implicitWidth + 12
                height: 20
                radius: 4
                color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.88)
                border.width: 1
                border.color: parent.border.color

                Text {
                    id: zoneTag
                    anchors.centerIn: parent
                    text: parent.parent.isHero ? "BEHIND-FOCUS ZONE" : "CLEAN BACKGROUND POCKET"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                    color: parent.parent.isHero ? NexaUI.NexaColors.tertiary : NexaUI.NexaColors.primary
                }
            }
        }
    }

    // 3. Live Focal Sensor HUD Pill at Top-Center while Dragging
    Rectangle {
        anchors.top: parent.top
        anchors.topMargin: 64
        anchors.horizontalCenter: parent.horizontalCenter
        width: hudRow.implicitWidth + 24
        height: 32
        radius: 8
        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.92)
        border.width: 1
        border.color: NexaUI.NexaColors.primary

        Row {
            id: hudRow
            anchors.centerIn: parent
            spacing: 8

            Rectangle {
                width: 8
                height: 8
                radius: 4
                anchors.verticalCenter: parent.verticalCenter
                color: DepthMod.DepthService.draggedWidgetOcclusion > 0.48
                    ? NexaUI.NexaColors.error
                    : (DepthMod.DepthService.draggedWidgetOcclusion > 0.08
                        ? NexaUI.NexaColors.tertiary
                        : NexaUI.NexaColors.primary)
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    const occ = Math.round(DepthMod.DepthService.draggedWidgetOcclusion * 100)
                    const plane = occ > 48
                        ? "OVER MAIN SUBJECT (AUTO-LIFT)"
                        : (occ >= 8 ? ("BEHIND FOCUS SUBJECT · " + occ + "% OVERLAP") : "CLEAR BACKGROUND AREA")
                    return DepthMod.DepthService.draggedWidgetName.toUpperCase() + "  ·  " + plane
                }
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 10
                font.weight: Font.DemiBold
                color: NexaUI.NexaColors.text
            }
        }
    }
}
