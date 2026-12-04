pragma Singleton
import QtQuick
import Quickshell
import "../../../NewNexaUI" as NexaUI

Singleton {
    id: root

    readonly property color brand: "#e2342a"
    readonly property color sun:   "#e2342a"
    readonly property color gold:  "#d9a441"
    readonly property color accent: NexaUI.NexaColors.primary
    readonly property color bone: NexaUI.NexaColors.primary
    readonly property color inkOnBone: NexaUI.NexaColors.onPrimary
    readonly property color ink: NexaUI.NexaColors.text
    readonly property color inkDim: NexaUI.NexaColors.mutedText
    readonly property color inkSoft: NexaUI.NexaColors.alpha(ink, 0.55)
    readonly property color shadow: Qt.rgba(0, 0, 0, 0.55)
    readonly property color surface: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.86)
    readonly property color tile: NexaUI.NexaColors.surfaceVariant
    readonly property color border: NexaUI.NexaColors.borderSubtle
    readonly property color line: NexaUI.NexaColors.borderSubtle
    readonly property color lineStrong: NexaUI.NexaColors.alpha(NexaUI.NexaColors.text, 0.22)

    readonly property string font: NexaUI.NexaTypography.familyBody
    readonly property string display: NexaUI.NexaTypography.familyDisplay || NexaUI.NexaTypography.familyBody
    readonly property string mono: NexaUI.NexaTypography.familyMono
    readonly property string serif: NexaUI.NexaTypography.familyDisplay || NexaUI.NexaTypography.familyBody
    readonly property int motion: 240
    readonly property int medium: 220
    readonly property int quick: 140
    readonly property int ease: Easing.OutCubic
    readonly property real radius: NexaUI.NexaTokens.radiusMd
    readonly property real radiusWidget: NexaUI.NexaTokens.radiusLg
    readonly property real hair: NexaUI.NexaTokens.borderThin

    function inkOn(l) { return ink }
    function inkDimOn(l) { return inkDim }
    function inkSoftOn(l) { return inkSoft }
    function inkOn2(l, customHex) { return (customHex && customHex.length > 0) ? customHex : ink }
    function inkDimOn2(l, customHex) { return (customHex && customHex.length > 0) ? Qt.rgba(Qt.color(customHex).r, Qt.color(customHex).g, Qt.color(customHex).b, 0.72) : inkDim }
    function inkSoftOn2(l, customHex) { return (customHex && customHex.length > 0) ? Qt.rgba(Qt.color(customHex).r, Qt.color(customHex).g, Qt.color(customHex).b, 0.45) : inkSoft }
    function accentOn2(l, customHex) { return (customHex && customHex.length > 0) ? customHex : accent }
    function fontOf(custom) { return (custom && custom.length > 0) ? custom : font }
}
