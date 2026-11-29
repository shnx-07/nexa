pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "."

Singleton {
    id: theme

    property color _primary: Tokens.sun
    property color _onPrimary: Tokens.paper
    property color _surfaceContainer: Tokens.paper
    property color _surfaceContainerHigh: Tokens.paperLift
    property color _outlineVariant: Tokens.lineSoft
    property color _onSurface: Tokens.ink
    property color _onSurfaceVariant: Tokens.inkDim
    property color _error: Tokens.alert

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.cache/nexa/theme/palette"
        watchChanges: true
        onFileChanged: paletteFile.reload()
        onLoaded: {
            const lines = text().split("\n");
            const map = {};
            for (let i = 0; i < lines.length; i++) {
                const m = lines[i].match(/^\s*([A-Z0-9_]+)\s*=\s*["']?([^"'\s#]+|#[0-9a-fA-F]{6,8})["']?/);
                if (m) map[m[1]] = m[2];
            }
            if (map.PRIMARY) theme._primary = map.PRIMARY;
            if (map.PRIMARY_TEXT) theme._onPrimary = map.PRIMARY_TEXT;
            if (map.SURFACE_CONTAINER) theme._surfaceContainer = map.SURFACE_CONTAINER;
            if (map.SURFACE_CONTAINER_HIGH) theme._surfaceContainerHigh = map.SURFACE_CONTAINER_HIGH;
            if (map.OUTLINE_VARIANT) theme._outlineVariant = map.OUTLINE_VARIANT;
            else if (map.SURFACE_VARIANT) theme._outlineVariant = Qt.rgba(Qt.color(map.SURFACE_VARIANT).r, Qt.color(map.SURFACE_VARIANT).g, Qt.color(map.SURFACE_VARIANT).b, 0.22);
            if (map.BACKGROUND_TEXT) theme._onSurface = map.BACKGROUND_TEXT;
            if (map.SURFACE_VARIANT) theme._onSurfaceVariant = map.SURFACE_VARIANT;
            if (map.ERROR) theme._error = map.ERROR;
        }
    }

    readonly property color accent: _primary
    readonly property color accentInk: _onPrimary
    readonly property color panel: Qt.rgba(_surfaceContainer.r, _surfaceContainer.g, _surfaceContainer.b, 0.94)
    readonly property color panelSolid: _surfaceContainerHigh
    readonly property color hair: _outlineVariant

    readonly property color ink: _onSurface
    readonly property color inkDim: _onSurfaceVariant
    readonly property color inkFaint: Qt.rgba(_onSurfaceVariant.r, _onSurfaceVariant.g, _onSurfaceVariant.b, 0.55)

    readonly property color scrim: Qt.rgba(0, 0, 0, 0.62)
    readonly property color danger: _error

    readonly property color hover: Qt.rgba(_onSurface.r, _onSurface.g, _onSurface.b, 0.10)
    readonly property color press: Qt.rgba(_onSurface.r, _onSurface.g, _onSurface.b, 0.16)
    readonly property color field: Qt.rgba(_onSurface.r, _onSurface.g, _onSurface.b, 0.05)

    // An annotation ink must stay recognisable whatever the wallpaper palette is,
    // so the fixed marker inks are literals rather than palette-derived.
    readonly property var swatches: [_primary, "#ffffff", "#111111", "#e23b3b", "#f2c14e", "#5bbf73", "#4f8fe0", "#b06fe0"]

    // A redaction must not retint with the palette, or a screenshot shared later
    // would read differently from the one the user checked before sending.
    readonly property color redactSolid: "#121216"

    readonly property string ui: Tokens.ui
    readonly property string mono: Tokens.mono
    readonly property string jp: Tokens.jp

    readonly property int radius: Tokens.radius * 2
    readonly property int snap: Tokens.snap
    readonly property int move: Tokens.move
}
