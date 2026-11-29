import QtQuick
import Quickshell
import Quickshell.Wayland
import "../services" as Services
import "../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    required property var island

    readonly property bool osdActive: island ? island.osdActive : false
    readonly property string osdType: island ? island.osdType : "none"
    readonly property bool isRichOsd:
        osdType === "bluetooth"
        || osdType === "wifi"
        || osdType === "battery"
        || osdType === "battery_low"

    property real reveal: osdActive ? 1.0 : 0.0
    Behavior on reveal {
        NumberAnimation {
            duration: root.osdActive ? NexaUI.NexaMotion.durationFast : NexaUI.NexaMotion.durationInstant
            easing.type: root.osdActive ? NexaUI.NexaMotion.decelerateEasing : NexaUI.NexaMotion.accelerationEasing
        }
    }

    visible: reveal > 0.005

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-osd-overlay"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors { bottom: true }
    margins {
        bottom: Services.BarConfig.position === "bottom"
            ? ((Services.BarConfig.height || 44) + Services.BarConfig.gapBottom + 14)
            : 28
    }

    implicitWidth: isRichOsd ? 340 : 280
    implicitHeight: isRichOsd ? 54 : 46

    Rectangle {
        id: pill
        anchors.fill: parent
        radius: NexaUI.NexaTokens.islandRounding === 0
            ? 0
            : (NexaUI.NexaTokens.islandRounding >= 999
                ? Math.round(height / 2)
                : Math.min(Math.round(height / 2), NexaUI.NexaTokens.islandRounding))
        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.96)
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        opacity: root.reveal
        scale: 0.92 + 0.08 * root.reveal
        transformOrigin: Item.Bottom
        clip: true

        IslandOsd {
            anchors.fill: parent
            osdType: root.osdType
            value: root.island ? root.island.osdValue : 0.0
            muted: root.island ? (root.osdType === "mic" ? root.island.osdMicMuted : root.island.osdMuted) : false
            airplaneEnabled: root.island ? root.island.osdAirplaneEnabled : false
            title: root.island ? root.island.osdTitle : ""
            subtitle: root.island ? root.island.osdSubtitle : ""
            icon: root.island ? root.island.osdIcon : ""
            batteryCharging: root.island ? root.island.osdBatteryCharging : false
            hasInternet: root.island ? root.island.osdHasInternet : true
            lockEnabled: root.island ? root.island.osdLockEnabled : false
        }
    }
}
