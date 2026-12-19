pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    // ============================================================
    // FONT FAMILIES (Live configurable & persisted)
    // ============================================================
    property string familyBody: "Space Grotesk"
    property string familyDisplay: "Fraunces"
    property string familyRounded: "Space Grotesk"
    property string familyMono: "JetBrains Mono"
    readonly property string familyIcon: "Symbols Nerd Font Mono"

    // Tabular numbers font feature map for clock/timer alignment
    readonly property var fontFeaturesTnum: ({ "tnum": 1 })

    // ============================================================
    // FLUID FONT SCALE
    // ============================================================
    property real fontScale: 1.0

    // Fluid Scaled Pixel Sizes
    readonly property int size2Xs: Math.round(9 * fontScale)
    readonly property int sizeXs: Math.round(10 * fontScale)
    readonly property int sizeSm: Math.round(12 * fontScale)
    readonly property int sizeMd: Math.round(14 * fontScale)
    readonly property int sizeLg: Math.round(16 * fontScale)
    readonly property int sizeXl: Math.round(18 * fontScale)
    readonly property int size2Xl: Math.round(20 * fontScale)
    readonly property int sizeTitle: Math.round(24 * fontScale)
    readonly property int sizeDisplay: Math.round(32 * fontScale)

    // ============================================================
    // FONT WEIGHTS
    // ============================================================
    readonly property int weightLight: Font.Light
    readonly property int weightNormal: Font.Normal
    readonly property int weightRegular: Font.Normal
    readonly property int weightMedium: Font.Medium
    readonly property int weightSemiBold: Font.DemiBold
    readonly property int weightBold: Font.Bold

    function _cleanFamily(raw, fallback) {
        if (!raw || typeof raw !== "string") return fallback;
        const primary = raw.split(",")[0].trim().replace(/^["']|["']$/g, "");
        if (!primary || primary === "sans-serif" || primary === "serif" || primary === "monospace") {
            return fallback;
        }
        return primary;
    }

    function setFontScale(newScale) {
        root.fontScale = Math.max(0.7, Math.min(1.6, newScale));
        let data = {};
        try {
            const raw = _uiWatcher.text();
            if (raw && raw.trim().length > 0) data = JSON.parse(raw);
        } catch (_) {}
        data.font_scale = root.fontScale;
        if (!data.family_body) data.family_body = root.familyBody;
        if (!data.family_display) data.family_display = root.familyDisplay;
        if (!data.family_mono) data.family_mono = root.familyMono;
        _uiWatcher.setText(JSON.stringify(data, null, 2));
    }

    // ============================================================
    // UI CONFIG WATCHER (~/.config/nexa/config/ui.json)
    // ============================================================
    property FileView _uiWatcher: FileView {
        path: Quickshell.env("HOME") + "/.config/nexa/config/ui.json"
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text())
                if (data) {
                    if (data.font_scale !== undefined) root.fontScale = data.font_scale
                    if (data.family_body) {
                        root.familyBody = root._cleanFamily(data.family_body, "Space Grotesk")
                        root.familyRounded = root.familyBody
                    }
                    if (data.family_display) root.familyDisplay = root._cleanFamily(data.family_display, "Fraunces")
                    if (data.family_mono) root.familyMono = root._cleanFamily(data.family_mono, "JetBrains Mono")
                }
            } catch (e) {}
        }
    }
}
