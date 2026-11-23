pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    // Primary
    property color primary: "#d3869b"
    property color on_primary: "#282828"
    property color primaryContainer: "#3c3836"
    property color on_primary_container: "#d3869b"

    // Secondary
    property color secondary: "#83a598"
    property color on_secondary: "#282828"
    property color secondaryContainer: "#3c3836"
    property color on_secondary_container: "#83a598"

    // Tertiary
    property color tertiary: "#8ec07c"
    property color on_tertiary: "#282828"
    property color tertiaryContainer: "#504945"
    property color on_tertiary_container: "#8ec07c"

    // Background
    property color background: "#282828"
    property color on_background: "#ebdbb2"

    // Surface hierarchy
    property color surface: "#282828"
    property color surfaceDim: "#1d2021"
    property color surfaceBright: "#665c54"

    property color surfaceContainerLowest: "#1d2021"
    property color surfaceContainerLow: "#282828"
    property color surfaceContainer: "#3c3836"
    property color surfaceContainerHigh: "#504945"
    property color surfaceContainerHighest: "#665c54"

    // Surface content
    property color on_surface: "#ebdbb2"
    property color on_surface_variant: "#a89984"

    property color inverseSurface: "#ebdbb2"
    property color inverse_on_surface: "#282828"
    property color inversePrimary: "#b16286"

    // Outline
    property color outline: "#928374"
    property color outlineVariant: "#504945"
    property color shadow: "#000000"
    property color scrim: "#000000"

    // Error
    property color error: "#fb4934"
    property color on_error: "#282828"
    property color errorContainer: "#3c3836"
    property color on_error_container: "#fb4934"

    // Success
    property color success: "#b8bb26"
    property color on_success: "#282828"
    property color successContainer: "#3c3836"
    property color on_success_container: "#b8bb26"

    // Warning
    property color warning: "#fabd2f"
    property color on_warning: "#282828"
    property color warningContainer: "#3c3836"
    property color on_warning_container: "#fabd2f"

    // Info
    property color info: "#458588"
    property color on_info: "#282828"
    property color infoContainer: "#3c3836"
    property color on_info_container: "#83a598"

    // Compatibility aliases
    readonly property color text: on_background
    readonly property color mutedText: on_surface_variant

    // Keep current NEXA compatibility (map to proper surface container, not text)
    readonly property color surfaceVariant: surfaceContainerHigh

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
