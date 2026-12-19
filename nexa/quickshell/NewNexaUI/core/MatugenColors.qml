pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    // Primary
    property color primary: "#ffb784"
    property color on_primary: "#4f2500"
    property color primaryContainer: "#713700"
    property color on_primary_container: "#ffdcc6"

    // Secondary
    property color secondary: "#eabf8f"
    property color on_secondary: "#452b07"
    property color secondaryContainer: "#5e411c"
    property color on_secondary_container: "#ffddb9"

    // Tertiary
    property color tertiary: "#e7c177"
    property color on_tertiary: "#402d00"
    property color tertiaryContainer: "#5c4201"
    property color on_tertiary_container: "#ffdea2"

    // Background
    property color background: "#1d1108"
    property color on_background: "#f7decf"

    // Surface hierarchy
    property color surface: "#1d1108"
    property color surfaceDim: "#1d1108"
    property color surfaceBright: "#46362c"

    property color surfaceContainerLowest: "#170c05"
    property color surfaceContainerLow: "#261910"
    property color surfaceContainer: "#2a1d13"
    property color surfaceContainerHigh: "#35271d"
    property color surfaceContainerHighest: "#413227"

    // Surface content
    property color on_surface: "#f7decf"
    property color on_surface_variant: "#dac2b3"

    property color inverseSurface: "#f7decf"
    property color inverse_on_surface: "#3c2d23"
    property color inversePrimary: "#944a00"

    // Outline
    property color outline: "#a28d7f"
    property color outlineVariant: "#544338"
    property color shadow: "#000000"
    property color scrim: "#000000"

    // Error
    property color error: "#f0757f"
    property color on_error: "#37060a"
    property color errorContainer: "#541c21"
    property color on_error_container: "#f8aab1"

    // Success
    property color success: "#78e29c"
    property color on_success: "#083617"
    property color successContainer: "#1c4a2b"
    property color on_success_container: "#a6f2bf"

    // Warning
    property color warning: "#efc36c"
    property color on_warning: "#372706"
    property color warningContainer: "#4d3c19"
    property color on_warning_container: "#f7daa1"

    // Info
    property color info: "#79cfec"
    property color on_info: "#062b37"
    property color infoContainer: "#1c3e4a"
    property color on_info_container: "#a3e0f5"

    // Compatibility aliases
    readonly property color text: on_background
    readonly property color mutedText: on_surface_variant

    // Keep current NEXA compatibility (map to proper surface container, not text)
    readonly property color surfaceVariant: surfaceContainerHigh

    // Backup snapshot for dynamic media colors
    property var _savedThemeColors: null

    function updateMediaColors(data) {
        if (!data || !data.primary) return;
        if (!_savedThemeColors) {
            _savedThemeColors = {
                primary: root.primary,
                on_primary: root.on_primary,
                secondary: root.secondary,
                tertiary: root.tertiary
            };
        }
    }

    function resetMediaColors() {
        _savedThemeColors = null;
    }

    Component.onCompleted: {
        _paletteWatcher.reload();
    }

    property FileView _paletteWatcher: FileView {
        path: Quickshell.env("HOME") + "/.cache/nexa/theme/palette"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const lines = text().split("\n");
                for (let i = 0; i < lines.length; ++i) {
                    const line = lines[i].trim();
                    if (!line || line.startsWith("#")) continue;
                    const eq = line.indexOf("=");
                    if (eq < 0) continue;
                    const key = line.substring(0, eq).trim();
                    const val = line.substring(eq + 1).trim().replace(/^["']|["']$/g, '');
                    if (!val) continue;

                    switch (key) {
                        case "PRIMARY": root.primary = val; break;
                        case "PRIMARY_TEXT": root.on_primary = val; break;
                        case "PRIMARY_CONTAINER": root.primaryContainer = val; break;
                        case "PRIMARY_CONTAINER_TEXT": root.on_primary_container = val; break;

                        case "SECONDARY": root.secondary = val; break;
                        case "SECONDARY_TEXT": root.on_secondary = val; break;
                        case "SECONDARY_CONTAINER": root.secondaryContainer = val; break;
                        case "SECONDARY_CONTAINER_TEXT": root.on_secondary_container = val; break;

                        case "TERTIARY": root.tertiary = val; break;
                        case "TERTIARY_TEXT": root.on_tertiary = val; break;
                        case "TERTIARY_CONTAINER": root.tertiaryContainer = val; break;
                        case "TERTIARY_CONTAINER_TEXT": root.on_tertiary_container = val; break;

                        case "BACKGROUND": root.background = val; break;
                        case "BACKGROUND_TEXT": root.on_background = val; break;

                        case "SURFACE": root.surface = val; break;
                        case "SURFACE_DIM": root.surfaceDim = val; break;
                        case "SURFACE_BRIGHT": root.surfaceBright = val; break;

                        case "SURFACE_CONTAINER_LOWEST": root.surfaceContainerLowest = val; break;
                        case "SURFACE_CONTAINER_LOW": root.surfaceContainerLow = val; break;
                        case "SURFACE_CONTAINER": root.surfaceContainer = val; break;
                        case "SURFACE_CONTAINER_HIGH": root.surfaceContainerHigh = val; break;
                        case "SURFACE_CONTAINER_HIGHEST": root.surfaceContainerHighest = val; break;

                        case "TEXT": root.on_surface = val; break;
                        case "MUTED_TEXT": root.on_surface_variant = val; break;

                        case "INVERSE_SURFACE": root.inverseSurface = val; break;
                        case "INVERSE_ON_SURFACE": root.inverse_on_surface = val; break;
                        case "INVERSE_PRIMARY": root.inversePrimary = val; break;

                        case "OUTLINE": root.outline = val; break;
                        case "OUTLINE_VARIANT": root.outlineVariant = val; break;
                        case "SHADOW": root.shadow = val; break;
                        case "SCRIM": root.scrim = val; break;

                        case "ERROR": root.error = val; break;
                        case "ERROR_TEXT": root.on_error = val; break;
                        case "ERROR_CONTAINER": root.errorContainer = val; break;

                        case "SUCCESS": root.success = val; break;
                        case "SUCCESS_TEXT": root.on_success = val; break;
                        case "SUCCESS_CONTAINER": root.successContainer = val; break;

                        case "WARNING": root.warning = val; break;
                        case "WARNING_TEXT": root.on_warning = val; break;
                        case "WARNING_CONTAINER": root.warningContainer = val; break;

                        case "INFO": root.info = val; break;
                        case "INFO_TEXT": root.on_info = val; break;
                        case "INFO_CONTAINER": root.infoContainer = val; break;
                    }
                }
            } catch (e) {}
        }
    }
}
