pragma Singleton
import QtQuick
import Quickshell
import "../../../NewNexaUI" as NexaUI

Singleton {
    readonly property string sans: NexaUI.NexaTypography.familyBody
    readonly property string mono: NexaUI.NexaTypography.familyMono
    readonly property string serif: NexaUI.NexaTypography.familyDisplay || NexaUI.NexaTypography.familyBody
    readonly property string icon: NexaUI.NexaTypography.familyIcon
}
