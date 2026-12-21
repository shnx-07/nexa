// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../../NewNexaUI" as NexaUI
import "../../NewNexaUI/core" as Core
import "../../NewNexaUI/controls" as Controls

Item {
    id: root

    implicitHeight: Math.max(leftCol.implicitHeight, rightCol.implicitHeight) + 40
    height: implicitHeight

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    readonly property string uiConfigPath: Quickshell.env("HOME") + "/.config/nexa/config/ui.json"
    readonly property string shapesPath: Quickshell.env("HOME") + "/.config/nexa/config/shapes.json"
    readonly property string islandPath: Quickshell.env("HOME") + "/.config/nexa/config/island.json"

    // ────────────────────────────────────────────────────────────
    // LIVE CONFIGURABLE STATE
    // ────────────────────────────────────────────────────────────

    // Dynamic Island
    property int islandRadius: NexaUI.NexaTokens.islandRounding
    property int islandBorder: NexaUI.NexaTokens.islandBorderWidth
    property int islandCompWidth: NexaUI.NexaTokens.islandCompactWidth
    property int islandCompHeight: NexaUI.NexaTokens.islandCompactHeight
    property int islandExpWidth: NexaUI.NexaTokens.islandExpandedWidth

    // Buttons & Controls
    property int btnRadius: NexaUI.NexaTokens.buttonRadius
    property string sliderStyle: NexaUI.NexaTokens.sliderStyle || "bold"
    property int btnBorder: NexaUI.NexaTokens.buttonBorderWidth
    property string btnRadiusMode: {
        if (btnRadius === -1) return "auto";
        if (btnRadius === 0) return "square";
        if (btnRadius === 4) return "subtle";
        if (btnRadius === 8) return "medium";
        if (btnRadius === 12) return "round";
        if (btnRadius >= 999) return "pill";
        return "custom";
    }

    // Surface & Cards
    property int shellRadius: NexaUI.NexaTokens.nexaRounding
    property int shellBorder: NexaUI.NexaTokens.borderThin
    property real borderOpacityVal: (NexaUI.NexaTokens && NexaUI.NexaTokens.borderOpacity !== undefined) ? NexaUI.NexaTokens.borderOpacity : 0.50

    // Typography
    property real fontScaleVal: Core.NexaTypography.fontScale
    property string fontBody: Core.NexaTypography.familyBody
    property string fontDisplay: Core.NexaTypography.familyDisplay
    property string fontMono: Core.NexaTypography.familyMono

    // Shell Shadows
    property bool shellShadows: NexaUI.NexaTokens.shellShadowsEnabled
    property int shellShadowRangeVal: NexaUI.NexaTokens.shellShadowRange
    property real shellShadowOpacityVal: NexaUI.NexaTokens.shellShadowOpacity

    // Dirty & Status
    property bool isDirty: false
    property var originalSnapshot: null

    function notifyChange() {
        isDirty = true;
        // Live update active singletons
        NexaUI.NexaTokens.islandRounding = root.islandRadius;
        NexaUI.NexaTokens.islandBorderWidth = root.islandBorder;
        NexaUI.NexaTokens.islandCompactWidth = root.islandCompWidth;
        NexaUI.NexaTokens.islandCompactHeight = root.islandCompHeight;
        NexaUI.NexaTokens.islandExpandedWidth = root.islandExpWidth;

        NexaUI.NexaTokens.buttonRadius = root.btnRadius;
        NexaUI.NexaTokens.sliderStyle = root.sliderStyle;
        NexaUI.NexaTokens.buttonBorderWidth = root.btnBorder;

        NexaUI.NexaTokens.nexaRounding = root.shellRadius;
        NexaUI.NexaTokens.borderThin = root.shellBorder;
        NexaUI.NexaTokens.borderOpacity = root.borderOpacityVal;

        Core.NexaTypography.fontScale = root.fontScaleVal;
        Core.NexaTypography.familyBody = root.fontBody;
        Core.NexaTypography.familyDisplay = root.fontDisplay;
        Core.NexaTypography.familyMono = root.fontMono;

        NexaUI.NexaTokens.shellShadowsEnabled = root.shellShadows;
        NexaUI.NexaTokens.shellShadowRange = root.shellShadowRangeVal;
        NexaUI.NexaTokens.shellShadowOpacity = root.shellShadowOpacityVal;
    }

    function captureSnapshot() {
        return {
            islandRadius: root.islandRadius,
            islandBorder: root.islandBorder,
            islandCompWidth: root.islandCompWidth,
            islandCompHeight: root.islandCompHeight,
            islandExpWidth: root.islandExpWidth,
            btnRadius: root.btnRadius,
            sliderStyle: root.sliderStyle,
            btnBorder: root.btnBorder,
            shellRadius: root.shellRadius,
            shellBorder: root.shellBorder,
            borderOpacityVal: root.borderOpacityVal,
            fontScaleVal: root.fontScaleVal,
            fontBody: root.fontBody,
            fontDisplay: root.fontDisplay,
            fontMono: root.fontMono,
            shellShadows: root.shellShadows,
            shellShadowRangeVal: root.shellShadowRangeVal,
            shellShadowOpacityVal: root.shellShadowOpacityVal
        };
    }

    function restoreSnapshot(snap) {
        if (!snap) return;
        for (var k in snap) {
            if (root[k] !== undefined) root[k] = snap[k];
        }
        root.notifyChange();
        root.isDirty = false;
    }

    FileView {
        id: uiFileView
        path: root.uiConfigPath
        atomicWrites: true
        printErrors: false
    }

    FileView {
        id: shapesFileView
        path: root.shapesPath
        atomicWrites: true
        printErrors: false
    }

    FileView {
        id: islandFileView
        path: root.islandPath
        atomicWrites: true
        printErrors: false
    }

    function _cleanFont(name, fallback) {
        if (!name || typeof name !== "string") return fallback;
        var primary = name.split(",")[0].trim().replace(/^["']|["']$/g, "");
        return primary.length > 0 ? primary : fallback;
    }

    function saveAll(skipShapes) {
        // 1. Build ui.json payload (normalized single Qt font family names)
        var uiData = {
            font_scale: root.fontScaleVal,
            family_body: root._cleanFont(root.fontBody, "Space Grotesk"),
            family_display: root._cleanFont(root.fontDisplay, "Fraunces"),
            family_mono: root._cleanFont(root.fontMono, "JetBrains Mono"),
            button_radius: root.btnRadius,
            slider_style: root.sliderStyle,
            button_border_width: root.btnBorder,
            shell_border_size: root.shellBorder,
            border_opacity: root.borderOpacityVal,
            island_compact_width: root.islandCompWidth,
            island_compact_height: root.islandCompHeight,
            island_expanded_width: root.islandExpWidth,
            island_border_width: root.islandBorder,
            shell_shadows_enabled: root.shellShadows,
            shell_shadow_range: root.shellShadowRangeVal,
            shell_shadow_opacity: root.shellShadowOpacityVal
        };
        uiFileView.setText(JSON.stringify(uiData, null, 2));

        // Sync system-wide app fonts (fontconfig, GTK 3/4, gsettings, Qt5ct/Qt6ct)
        Quickshell.execDetached([
            Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad",
            "theme",
            "sync-fonts",
            uiData.family_body,
            uiData.family_mono,
            String(uiData.font_scale)
        ]);

        // 2. Atomically update shapes.json (.nexa_rounding only — never overwrite app window .border_size!)
        if (!skipShapes) {
            var shapesObj = {};
            try {
                shapesFileView.reload();
                shapesObj = JSON.parse(shapesFileView.text() || "{}");
            } catch (_) {}
            shapesObj.nexa_rounding = root.shellRadius;
            shapesFileView.setText(JSON.stringify(shapesObj, null, 2));
        }

        // 3. Atomically update island.json
        var islandObj = {};
        try {
            islandFileView.reload();
            islandObj = JSON.parse(islandFileView.text() || "{}");
        } catch (_) {}
        islandObj.rounding = root.islandRadius;
        islandFileView.setText(JSON.stringify(islandObj, null, 2));

        root.originalSnapshot = root.captureSnapshot();
        root.isDirty = false;
    }

    Component.onCompleted: {
        root.originalSnapshot = root.captureSnapshot();
    }

    // ────────────────────────────────────────────────────────────
    // 2-COLUMN VIEW LAYOUT
    // ────────────────────────────────────────────────────────────
    Row {
        id: mainRow
        width: parent.width
        spacing: 16

        readonly property real colW: Math.max(340, Math.floor((width - 16) / 2))

        // ════════════════════════════════════════════════════════════
        // LEFT COLUMN: Dynamic Island, Buttons & Controls, Surfaces
        // ════════════════════════════════════════════════════════════
        Column {
            id: leftCol
            width: mainRow.colW
            spacing: 16

            // 1. DYNAMIC ISLAND CARD
            SettingCard {
                title: "DYNAMIC ISLAND"

                SettingRow {
                    label: "Corner radius"
                    desc: "0 keeps square, 14 is default, 999 creates a full pill"
                    controlType: "step"
                    stepValue: root.islandRadius
                    from: 0; to: 999
                    stepBy: root.islandRadius >= 26 ? (root.islandRadius >= 999 ? 973 : 2) : 2
                    unit: root.islandRadius >= 999 ? "pill" : "px"
                    divider: false
                    onModified: v => { root.islandRadius = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Border thickness"
                    desc: "Width of the hairline rim framing the island"
                    controlType: "step"
                    stepValue: root.islandBorder
                    from: 0; to: 3
                    unit: "px"
                    divider: true
                    onModified: v => { root.islandBorder = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Compact width"
                    desc: "Resting width of the dynamic island when idle"
                    controlType: "slider"
                    sliderValue: root.islandCompWidth
                    from: 140; to: 240
                    unit: "px"
                    divider: true
                    onModified: v => { root.islandCompWidth = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Compact height"
                    desc: "Resting height inside the top status bar"
                    controlType: "step"
                    stepValue: root.islandCompHeight
                    from: 24; to: 36
                    unit: "px"
                    divider: true
                    onModified: v => { root.islandCompHeight = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Expanded width"
                    desc: "Full width when media or notification is active"
                    controlType: "slider"
                    sliderValue: root.islandExpWidth
                    from: 360; to: 520
                    unit: "px"
                    divider: true
                    onModified: v => { root.islandExpWidth = Math.round(v); root.notifyChange(); }
                }

                // Mini Island Live Visualizer
                Item {
                    width: parent.width
                    height: 80

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 14
                        radius: root.rad(4)
                        color: NexaUI.NexaColors.surfaceContainerLowest
                        border.width: 1
                        border.color: NexaUI.NexaColors.border
                        clip: true

                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 24, root.islandCompWidth * 0.75)
                            height: Math.min(32, root.islandCompHeight)
                            radius: root.islandRadius >= 999 ? height / 2 : Math.min(height / 2, root.islandRadius)
                            color: NexaUI.NexaColors.islandBackground
                            border.width: root.islandBorder
                            border.color: NexaUI.NexaColors.borderStrong

                            Row {
                                anchors.centerIn: parent
                                spacing: 8

                                Rectangle {
                                    width: 6; height: 6; radius: 3
                                    color: NexaUI.NexaColors.primary
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "09:41 · Dynamic Island"
                                    font.family: Core.NexaTypography.familyMono
                                    font.pixelSize: 10
                                    color: NexaUI.NexaColors.text
                                }
                            }
                        }
                    }
                }
            }

            // 2. BUTTONS & CONTROLS CARD
            SettingCard {
                title: "BUTTONS & CONTROLS"

                SettingRow {
                    label: "Button corner radius"
                    desc: "Shape of buttons across all Nexa dialogs and surfaces"
                    controlType: "seg"
                    banded: true
                    current: root.btnRadiusMode
                    options: ["auto", "square", "subtle", "medium", "round", "pill"]
                    labels: ({
                        "auto": "Auto",
                        "square": "0px",
                        "subtle": "4px",
                        "medium": "8px",
                        "round": "12px",
                        "pill": "Pill"
                    })
                    divider: false
                    onChose: k => {
                        if (k === "auto") root.btnRadius = -1;
                        else if (k === "square") root.btnRadius = 0;
                        else if (k === "subtle") root.btnRadius = 4;
                        else if (k === "medium") root.btnRadius = 8;
                        else if (k === "round") root.btnRadius = 12;
                        else if (k === "pill") root.btnRadius = 999;
                        root.notifyChange();
                    }
                }

                SettingRow {
                    label: "Button border thickness"
                    desc: "Hairline border drawn around buttons"
                    controlType: "step"
                    stepValue: root.btnBorder
                    from: 0; to: 3
                    unit: "px"
                    divider: true
                    onModified: v => { root.btnBorder = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Slider style"
                    desc: "Visual style of sliders across all Nexa popups and settings"
                    controlType: "seg"
                    banded: true
                    current: root.sliderStyle
                    options: ["bold", "slim", "pill", "minimal"]
                    labels: ({
                        "bold": "Bold",
                        "slim": "Slim",
                        "pill": "Pill",
                        "minimal": "Minimal"
                    })
                    divider: true
                    onChose: k => { root.sliderStyle = k; root.notifyChange(); }
                }

                // Live Button Sample Preview
                Item {
                    width: parent.width
                    height: 72

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 14
                        radius: root.rad(4)
                        color: NexaUI.NexaColors.surfaceContainerLowest
                        border.width: 1
                        border.color: NexaUI.NexaColors.border

                        Row {
                            anchors.centerIn: parent
                            spacing: 12

                            Controls.NexaButton {
                                text: "Primary Action"
                                variant: "filled"
                                customHeight: 32
                            }

                            Controls.NexaButton {
                                text: "Secondary"
                                variant: "outline"
                                customHeight: 32
                            }
                        }
                    }
                }
            }

            // 3. SURFACE & CARDS CARD
            SettingCard {
                title: "SURFACE & CARDS"

                SettingRow {
                    label: "Shell corner radius"
                    desc: "Corner curvature of panels, sheets, and menus (nexaRounding)"
                    controlType: "step"
                    stepValue: root.shellRadius
                    from: 0; to: 24
                    unit: "px"
                    divider: false
                    onModified: v => { root.shellRadius = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Shell border thickness"
                    desc: "Global border frame width for all Nexa shell containers"
                    controlType: "step"
                    stepValue: root.shellBorder
                    from: 0; to: 4
                    unit: "px"
                    divider: true
                    onModified: v => { root.shellBorder = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Shell border opacity"
                    desc: "Solidness and contrast of hairline frames around shell surfaces"
                    controlType: "slider"
                    sliderValue: root.borderOpacityVal
                    from: 0.15; to: 1.0
                    isPercent: true
                    divider: true
                    onModified: v => { root.borderOpacityVal = v; root.notifyChange(); }
                }

                SettingRow {
                    label: "Border contrast preset"
                    desc: "Quick presets for subtle ink or solid high-contrast borders"
                    controlType: "seg"
                    banded: true
                    current: Math.abs(root.borderOpacityVal - 0.25) < 0.06 ? "subtle" : (Math.abs(root.borderOpacityVal - 0.50) < 0.06 ? "standard" : (Math.abs(root.borderOpacityVal - 0.75) < 0.06 ? "contrast" : (root.borderOpacityVal >= 0.95 ? "solid" : "custom")))
                    options: ["subtle", "standard", "contrast", "solid"]
                    labels: ({
                        "subtle": "Subtle 25%",
                        "standard": "Clean 50%",
                        "contrast": "Bold 75%",
                        "solid": "Solid 100%"
                    })
                    divider: true
                    onChose: k => {
                        if (k === "subtle") root.borderOpacityVal = 0.25;
                        else if (k === "standard") root.borderOpacityVal = 0.50;
                        else if (k === "contrast") root.borderOpacityVal = 0.75;
                        else if (k === "solid") root.borderOpacityVal = 1.0;
                        root.notifyChange();
                    }
                }

                // Live Surface & Card Frame Preview
                Item {
                    width: parent.width
                    height: 80

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 14
                        radius: root.rad(4)
                        color: NexaUI.NexaColors.surfaceContainerLowest
                        border.width: root.shellBorder
                        border.color: NexaUI.NexaColors.border

                        Row {
                            anchors.centerIn: parent
                            spacing: 12

                            Rectangle {
                                width: 22; height: 22
                                radius: root.rad(3)
                                color: NexaUI.NexaColors.primary
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3

                                Text {
                                    text: "Surface & Card Frame Preview"
                                    font.family: Core.NexaTypography.familyDisplay
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: NexaUI.NexaColors.text
                                }

                                Text {
                                    text: "Width: " + root.shellBorder + "px · Opacity: " + Math.round(root.borderOpacityVal * 100) + "% · Radius: " + root.shellRadius + "px"
                                    font.family: Core.NexaTypography.familyMono
                                    font.pixelSize: 10
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }
                        }
                    }
                }
            }
        }

        // ════════════════════════════════════════════════════════════
        // RIGHT COLUMN: Typography, Shell Shadows & Glow
        // ════════════════════════════════════════════════════════════
        Column {
            id: rightCol
            width: mainRow.colW
            spacing: 16

            // 1. TYPOGRAPHY CARD
            SettingCard {
                title: "TYPOGRAPHY"

                SettingRow {
                    label: "Fluid font scale"
                    desc: "Scale factor applied across all UI text elements"
                    controlType: "slider"
                    sliderValue: root.fontScaleVal
                    from: 0.75; to: 1.35
                    isPercent: true
                    divider: false
                    onModified: v => { root.fontScaleVal = v; root.notifyChange(); }
                }

                SettingRow {
                    label: "Body font family"
                    desc: "Font used for settings, labels, and dialog copy"
                    controlType: "seg"
                    banded: true
                    current: root.fontBody.indexOf("Outfit") >= 0 ? "outfit" : (root.fontBody.indexOf("Comfortaa") >= 0 ? "comfortaa" : (root.fontBody.indexOf("Roboto") >= 0 ? "roboto" : "inter"))
                    options: ["inter", "outfit", "comfortaa", "roboto"]
                    labels: ({
                        "inter": "Inter",
                        "outfit": "Outfit",
                        "comfortaa": "Comfortaa",
                        "roboto": "Roboto"
                    })
                    divider: true
                    onChose: k => {
                        if (k === "inter") root.fontBody = "Inter, sans-serif";
                        else if (k === "outfit") root.fontBody = "Outfit, sans-serif";
                        else if (k === "comfortaa") root.fontBody = "Comfortaa, sans-serif";
                        else if (k === "roboto") root.fontBody = "Roboto, sans-serif";
                        root.notifyChange();
                    }
                }

                SettingRow {
                    label: "Display / Heading font"
                    desc: "Typeface for titles, hero headers, and clock dials"
                    controlType: "seg"
                    banded: true
                    current: root.fontDisplay.indexOf("Inter") === 0 ? "inter" : (root.fontDisplay.indexOf("Comfortaa") >= 0 ? "comfortaa" : "outfit")
                    options: ["outfit", "inter", "comfortaa"]
                    labels: ({
                        "outfit": "Outfit",
                        "inter": "Inter",
                        "comfortaa": "Comfortaa"
                    })
                    divider: true
                    onChose: k => {
                        if (k === "outfit") root.fontDisplay = "Outfit, sans-serif";
                        else if (k === "inter") root.fontDisplay = "Inter, sans-serif";
                        else if (k === "comfortaa") root.fontDisplay = "Comfortaa, sans-serif";
                        root.notifyChange();
                    }
                }

                SettingRow {
                    label: "Monospace font"
                    desc: "Typeface for technical readouts, counters, and status badges"
                    controlType: "seg"
                    banded: true
                    current: root.fontMono.indexOf("Fira") >= 0 ? "fira" : (root.fontMono.indexOf("mono") === 0 ? "system" : "jetbrains")
                    options: ["jetbrains", "fira", "system"]
                    labels: ({
                        "jetbrains": "JetBrains Mono",
                        "fira": "Fira Code",
                        "system": "System Mono"
                    })
                    divider: true
                    onChose: k => {
                        if (k === "jetbrains") root.fontMono = "JetBrains Mono, monospace";
                        else if (k === "fira") root.fontMono = "Fira Code, monospace";
                        else if (k === "system") root.fontMono = "monospace";
                        root.notifyChange();
                    }
                }

                // Live Typography Preview Sample
                Item {
                    width: parent.width
                    height: 84

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 14
                        radius: root.rad(4)
                        color: NexaUI.NexaColors.surfaceContainerLowest
                        border.width: 1
                        border.color: NexaUI.NexaColors.border

                        Column {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 4

                            Text {
                                text: "The Quick Brown Fox Jumps Over 12345"
                                font.family: root.fontDisplay
                                font.pixelSize: Core.NexaTypography.sizeLg
                                font.weight: Font.DemiBold
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Fluid UI typography rendering live across all shell components."
                                font.family: root.fontBody
                                font.pixelSize: Core.NexaTypography.sizeSm
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }
                }
            }

            // 2. SHELL SHADOWS & GLOW CARD
            SettingCard {
                title: "SHELL SHADOWS & GLOW"

                SettingRow {
                    label: "Shell surface shadows"
                    desc: "Soft shadow elevation beneath panels and dropdown sheets"
                    controlType: "switch"
                    switchChecked: root.shellShadows
                    divider: false
                    onToggled: v => { root.shellShadows = v; root.notifyChange(); }
                }

                SettingRow {
                    label: "Shadow blur range"
                    desc: "Diffusion extent of shell card drop shadows"
                    controlType: "step"
                    stepValue: root.shellShadowRangeVal
                    from: 0; to: 60
                    unit: "px"
                    divider: true
                    enabled: root.shellShadows
                    onModified: v => { root.shellShadowRangeVal = Math.round(v); root.notifyChange(); }
                }

                SettingRow {
                    label: "Shadow opacity"
                    desc: "Density and darkness of shell drop shadows"
                    controlType: "slider"
                    sliderValue: root.shellShadowOpacityVal
                    from: 0.10; to: 0.80
                    isPercent: true
                    divider: true
                    enabled: root.shellShadows
                    onModified: v => { root.shellShadowOpacityVal = v; root.notifyChange(); }
                }
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // REUSABLE SettingCard and SettingRow
    // ────────────────────────────────────────────────────────────
    component SettingCard: Rectangle {
        id: card
        property string title: ""
        default property alias cardContent: cardBodyCol.data
        width: parent ? parent.width : 360
        implicitHeight: cardHeader.height + cardBodyCol.implicitHeight + 8
        radius: root.rad(4)
        color: NexaUI.NexaColors.surfaceContainer
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.border

        Item {
            id: cardHeader
            width: parent.width
            height: 40

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: card.title
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.1
                color: NexaUI.NexaColors.mutedText
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                height: 1
                color: NexaUI.NexaColors.border
                opacity: 0.4
            }
        }

        Column {
            id: cardBodyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: cardHeader.bottom
            spacing: 0
        }
    }

    component SettingRow: Item {
        id: sRow

        property string label: ""
        property string desc: ""
        property string controlType: "switch"
        property bool banded: false
        property bool divider: true

        property bool switchChecked: false
        signal toggled(bool v)

        property real stepValue: 0
        property real from: 0
        property real to: 100
        property real stepBy: 1
        property string unit: ""
        signal modified(real v)

        property real sliderValue: 0
        property bool isPercent: false

        property var options: []
        property var labels: ({})
        property string current: ""
        signal chose(string k)

        width: parent ? parent.width : 360
        implicitHeight: sRow.banded
            ? (bandLabelCol.implicitHeight + 14 + 28 + 14)
            : Math.max(50, inlineLabelCol.implicitHeight + 20)
        height: implicitHeight

        opacity: enabled ? 1.0 : 0.4
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Rectangle {
            visible: sRow.divider
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            height: 1
            color: NexaUI.NexaColors.border
            opacity: 0.35
        }

        Item {
            visible: !sRow.banded
            anchors.fill: parent

            Column {
                id: inlineLabelCol
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.right: inlineControlCluster.left
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: parent.width
                    text: sRow.label
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.text
                    elide: Text.ElideRight
                }

                Text {
                    visible: sRow.desc.length > 0
                    width: parent.width
                    text: sRow.desc
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                    wrapMode: Text.WordWrap
                }
            }

            Row {
                id: inlineControlCluster
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Text {
                    visible: sRow.controlType === "step" || sRow.controlType === "slider"
                    text: sRow.controlType === "slider"
                        ? (sRow.isPercent ? (Math.round(sRow.sliderValue * 100) + " %") : (sRow.unit ? (Math.round(sRow.sliderValue) + " " + sRow.unit) : sRow.sliderValue.toFixed(2)))
                        : (sRow.stepValue + (sRow.unit ? (" " + sRow.unit) : ""))
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    visible: sRow.controlType === "switch"
                    width: 44
                    height: 22
                    radius: 11
                    anchors.verticalCenter: parent.verticalCenter
                    color: sRow.switchChecked ? NexaUI.NexaColors.text : NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: sRow.switchChecked ? NexaUI.NexaColors.text : NexaUI.NexaColors.border

                    Rectangle {
                        width: 16
                        height: 16
                        radius: 8
                        anchors.verticalCenter: parent.verticalCenter
                        x: sRow.switchChecked ? parent.width - width - 3 : 3
                        color: sRow.switchChecked ? NexaUI.NexaColors.surface : NexaUI.NexaColors.mutedText
                        Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sRow.toggled(!sRow.switchChecked)
                    }
                }

                Row {
                    visible: sRow.controlType === "step"
                    spacing: 3
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        width: 26
                        height: 24
                        radius: root.rad(4)
                        readonly property bool spent: sRow.stepValue <= sRow.from
                        opacity: spent ? 0.35 : 1.0
                        color: minusArea.pressed ? NexaUI.NexaColors.surfaceContainerHighest : (minusArea.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
                        border.width: 1
                        border.color: NexaUI.NexaColors.border

                        Text {
                            anchors.centerIn: parent
                            text: "−"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.text
                        }

                        MouseArea {
                            id: minusArea
                            anchors.fill: parent
                            enabled: !parent.spent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sRow.modified(Math.max(sRow.from, sRow.stepValue - sRow.stepBy))
                        }
                    }

                    Rectangle {
                        width: 26
                        height: 24
                        radius: root.rad(4)
                        readonly property bool spent: sRow.stepValue >= sRow.to
                        opacity: spent ? 0.35 : 1.0
                        color: plusArea.pressed ? NexaUI.NexaColors.surfaceContainerHighest : (plusArea.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")
                        border.width: 1
                        border.color: NexaUI.NexaColors.border

                        Text {
                            anchors.centerIn: parent
                            text: "+"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.text
                        }

                        MouseArea {
                            id: plusArea
                            anchors.fill: parent
                            enabled: !parent.spent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sRow.modified(Math.min(sRow.to, sRow.stepValue + sRow.stepBy))
                        }
                    }
                }

                Item {
                    visible: sRow.controlType === "slider"
                    width: 130
                    height: 24
                    anchors.verticalCenter: parent.verticalCenter

                    readonly property real frac: sRow.to > sRow.from ? Math.max(0.0, Math.min(1.0, (sRow.sliderValue - sRow.from) / (sRow.to - sRow.from))) : 0.0

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 3
                        radius: 1.5
                        color: NexaUI.NexaColors.surfaceContainerHighest
                        border.width: 1
                        border.color: NexaUI.NexaColors.border
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * parent.frac
                        height: 3
                        radius: 1.5
                        color: NexaUI.NexaColors.text
                    }

                    Rectangle {
                        x: Math.max(0, Math.min(parent.width - width, parent.width * parent.frac - width / 2))
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6
                        height: 16
                        radius: 2
                        color: sliderArea.containsMouse || sliderArea.pressed ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                    }

                    MouseArea {
                        id: sliderArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        function updatePos(mx) {
                            var f = Math.max(0.0, Math.min(1.0, mx / width));
                            var v = sRow.from + f * (sRow.to - sRow.from);
                            sRow.modified(v);
                        }
                        onPressed: p => updatePos(p.x)
                        onPositionChanged: p => { if (pressed) updatePos(p.x) }
                    }
                }
            }
        }

        Item {
            visible: sRow.banded
            anchors.fill: parent

            Column {
                id: bandLabelCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 12
                spacing: 2

                Text {
                    width: parent.width
                    text: sRow.label
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.text
                }

                Text {
                    visible: sRow.desc.length > 0
                    width: parent.width
                    text: sRow.desc
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                }
            }

            Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: bandLabelCol.bottom
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 8
                height: 28
                spacing: 6

                Repeater {
                    model: sRow.options
                    Rectangle {
                        required property string modelData
                        readonly property bool on: sRow.current === modelData
                        readonly property string shown: sRow.labels && sRow.labels[modelData] !== undefined ? sRow.labels[modelData] : modelData
                        width: Math.max(54, bandSegTxt.implicitWidth + 20)
                        height: 26
                        radius: root.rad(4)
                        color: on ? NexaUI.NexaColors.text : (bandSegMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerLowest)
                        border.width: 1
                        border.color: on ? NexaUI.NexaColors.text : NexaUI.NexaColors.border

                        Text {
                            id: bandSegTxt
                            anchors.centerIn: parent
                            text: parent.shown
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.weight: parent.on ? Font.Bold : Font.Medium
                            color: parent.on ? NexaUI.NexaColors.surface : NexaUI.NexaColors.mutedText
                        }

                        MouseArea {
                            id: bandSegMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sRow.chose(parent.modelData)
                        }
                    }
                }
            }
        }
    }
}
