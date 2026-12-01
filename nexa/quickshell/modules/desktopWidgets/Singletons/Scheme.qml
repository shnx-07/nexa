pragma Singleton
import QtQuick
import Quickshell
import "../../../NewNexaUI" as NexaUI

Singleton {
    id: root
    readonly property real wallLstar: 18
    readonly property color accent: NexaUI.NexaColors.primary
    readonly property color surfaceText: NexaUI.NexaColors.text
    readonly property color onSurfaceVariant: NexaUI.NexaColors.mutedText
    readonly property color surface: NexaUI.NexaColors.surfaceContainer

    function inkOn(l) { return NexaUI.NexaColors.text }
    function inkDimOn(l) { return NexaUI.NexaColors.mutedText }
    function inkSoftOn(l) { return NexaUI.NexaColors.alpha(NexaUI.NexaColors.text, 0.55) }
}
