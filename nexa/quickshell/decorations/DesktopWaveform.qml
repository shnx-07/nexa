import QtQuick
import Quickshell
import Quickshell.Wayland
import "../services" as Services
import "../NewNexaUI" as NexaUI

PanelWindow {
    id: root

    // Sits in desktop bottom layer (behind active windows, above wallpaper)
    WlrLayershell.layer: WlrLayer.Bottom
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        bottom: true
        left: true
        right: true
    }
    implicitHeight: 150

    readonly property bool isPlaying: Services.Media.isPlaying
    visible: isPlaying

    Item {
        id: container
        anchors.fill: parent
        opacity: root.isPlaying ? 0.85 : 0.0

        Behavior on opacity {
            NumberAnimation {
                duration: 450
                easing.type: Easing.OutCubic
            }
        }

        Item {
            anchors {
                bottom: parent.bottom
                bottomMargin: 16
                horizontalCenter: parent.horizontalCenter
            }
            width: Math.min(parent.width - 60, 24 * 26)
            height: 110

            Row {
                anchors.centerIn: parent
                spacing: 5

                Repeater {
                    model: 24

                    Rectangle {
                        id: bar
                        width: 12
                        radius: 6

                        // Direct hook into 60fps smoothed acoustic bars
                        readonly property real rawVal: (Services.AudioVisualizer.bars && Services.AudioVisualizer.bars.length > index)
                            ? Number(Services.AudioVisualizer.bars[index])
                            : 0.0

                        height: Math.max(4, Math.round(4 + rawVal * 95))
                        anchors.bottom: parent.bottom

                        // Dynamic Matugen Gradient
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Qt.lighter(NexaUI.NexaColors.primary, 1.30)
                            }
                            GradientStop {
                                position: 0.65
                                color: NexaUI.NexaColors.primary
                            }
                            GradientStop {
                                position: 1.0
                                color: Qt.darker(NexaUI.NexaColors.primary, 1.20)
                            }
                        }

                        Behavior on height {
                            NumberAnimation {
                                duration: 50
                                easing.type: Easing.OutQuad
                            }
                        }
                    }
                }
            }
        }
    }
}
