// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    anchors.fill: parent

    signal requestClose()

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/window-manager.json"
    readonly property string shapesPath: Quickshell.env("HOME") + "/.config/nexa/config/shapes.json"

    // ────────────────────────────────────────────────────────────
    // ACTIVE TAB STATE: "layout", "look", "borders"
    // ────────────────────────────────────────────────────────────
    property string activeTab: "layout"

    // ────────────────────────────────────────────────────────────
    // TAB 1: LAYOUT PROPERTIES
    // ────────────────────────────────────────────────────────────
    property string layoutMode: "dwindle" // "dwindle", "master", "scrolling"
    property string workspaceSwitcherView: "sideview" // "sideview" | "vertical" (Top-to-Down)
    property bool workspaceSwitcherActiveOnly: true
    property bool workspaceSyncSlide: true
    property string settingsWinSize: "full" // "full", "custom"
    property real settingsWinWidth: 0.80
    property real settingsWinHeight: 0.85

    // Scrolling specifics
    property real scrollingColumnWidth: 0.50
    property bool scrollingFollowFocus: true

    // Gaps
    property int gapsIn: 5
    property int gapsOut: 18
    property int gapsWorkspaces: 0

    // Behaviour
    property bool tameMaximizeOnOpen: true
    property bool resizeOnBorder: true
    property bool snapEnabled: true
    property int extendBorderGrab: 15
    property bool hoverIconOnBorder: true
    property bool noFocusFallback: false
    property int resizeCorner: 0

    // Dwindle
    property bool dwindlePreserveSplit: true
    property bool dwindleSmartSplit: false
    property bool dwindleSmartResizing: true
    property real dwindleDefaultSplitRatio: 1.0
    property string dwindleForceSplitSide: "follow" // "follow", "left/top", "right/bottom"
    property bool dwindleSplitFromActive: false

    // Master
    property real masterMfact: 0.55
    property string masterNewWindowPos: "after" // "after", "before"
    property bool masterNewOnTop: false
    property string masterOrientation: "left" // "left", "right", "top", "bottom", "center"
    property bool masterSmartResizing: false

    // ────────────────────────────────────────────────────────────
    // TAB 2: LOOK PROPERTIES
    // ────────────────────────────────────────────────────────────
    // Shape
    property int rounding: 0
    property int roundingPower: 2

    // Blur
    property bool blurEnabled: true
    property int blurSize: 4
    property int blurPasses: 1
    property bool blurXray: false
    property real blurVibrancy: 0.17
    property real blurNoise: 0.01
    property real blurContrast: 0.89
    property real blurBrightness: 1.0
    property bool blurSpecial: true
    property bool blurPopups: false
    property bool blurIgnoreOpacity: false
    property bool blurNewOptimizations: true
    property real blurVibrancyDarkness: 0.0

    // Opacity
    property real activeOpacity: 1.0
    property real inactiveOpacity: 0.94
    property bool dimInactive: false
    property real dimStrength: 0.50
    property real fullscreenOpacity: 1.0
    property real dimSpecial: 0.20
    property real dimAround: 0.40
    property bool dimModal: false

    // Shadows
    property bool shadowEnabled: true
    property int shadowRange: 45
    property int shadowSpread: 0
    property int shadowOffsetX: 0
    property int shadowOffsetY: 0
    property int shadowSharpness: 4
    property bool shadowSharp: false
    property real shadowScale: 1.0
    property string shadowColor: "#000000"

    // Glow
    property bool glowEnabled: false
    property int glowRange: 15
    property string glowColor: "#ffffff"

    // ────────────────────────────────────────────────────────────
    // TAB 3: BORDERS PROPERTIES
    // ────────────────────────────────────────────────────────────
    // Thickness
    property int borderSize: 1
    property bool borderPartOfWindow: false

    // Colour
    property bool borderFollowsPalette: true
    property string activeBorderColor: "#e0563b"
    property string inactiveBorderColor: "#313a4d"

    // Animated
    property bool animatedBorder: false
    property int borderAngleSpeed: 3

    // ────────────────────────────────────────────────────────────
    // STATUS / DIRTY / NOTIFICATIONS
    // ────────────────────────────────────────────────────────────
    property bool isDirty: false
    property string statusMessage: "/// SAVED · LIVE ON YOUR DESKTOP"
    property var originalSnapshot: null

    function notifyChange() {
        isDirty = true;
        statusMessage = "/// MODIFIED · UNPERSISTED";
        liveApplyDebounce.restart();
    }

    Timer {
        id: liveApplyDebounce
        interval: 35
        repeat: false
        onTriggered: root.applyLiveToHyprland()
    }

    // ────────────────────────────────────────────────────────────
    // HYPRLAND LUA IPC ENGINE
    // ────────────────────────────────────────────────────────────
    Process {
        id: hyprlandIpcProcess
        command: ["true"]
    }

    function applyLiveToHyprland(detached) {
        // Build concise Lua commands that execute instantly through hyprctl eval
        var lua = "";

        // 1. General layout and gaps
        var generalProps = [];
        generalProps.push("layout = \"" + root.layoutMode + "\"");
        generalProps.push("gaps_in = " + root.gapsIn);
        generalProps.push("gaps_out = " + root.gapsOut);
        generalProps.push("border_size = " + root.borderSize);
        generalProps.push("resize_on_border = " + (root.resizeOnBorder ? "true" : "false"));
        generalProps.push("extend_border_grab_area = " + root.extendBorderGrab);
        generalProps.push("hover_icon_on_border = " + (root.hoverIconOnBorder ? "true" : "false"));
        generalProps.push("no_focus_fallback = " + (root.noFocusFallback ? "true" : "false"));
        generalProps.push("resize_corner = " + root.resizeCorner);

        if (!root.borderFollowsPalette) {
            generalProps.push("[\"col.active_border\"] = { colors = { \"" + root.activeBorderColor + "\" } }");
            generalProps.push("[\"col.inactive_border\"] = { colors = { \"" + root.inactiveBorderColor + "\" } }");
        }

        lua += "hl.config({ general = { " + generalProps.join(", ") + " } }); ";

        // 2. Decoration (rounding, opacity, blur, shadows)
        var decProps = [];
        decProps.push("rounding = " + root.rounding);
        decProps.push("rounding_power = " + root.roundingPower);
        decProps.push("active_opacity = " + root.activeOpacity.toFixed(2));
        decProps.push("inactive_opacity = " + root.inactiveOpacity.toFixed(2));
        decProps.push("fullscreen_opacity = " + root.fullscreenOpacity.toFixed(2));
        decProps.push("dim_inactive = " + (root.dimInactive ? "true" : "false"));
        decProps.push("dim_strength = " + root.dimStrength.toFixed(2));
        decProps.push("dim_special = " + root.dimSpecial.toFixed(2));
        decProps.push("dim_around = " + root.dimAround.toFixed(2));
        decProps.push("dim_modal = " + (root.dimModal ? "true" : "false"));

        // Blur table
        var blurProps = [];
        blurProps.push("enabled = " + (root.blurEnabled ? "true" : "false"));
        blurProps.push("size = " + root.blurSize);
        blurProps.push("passes = " + root.blurPasses);
        blurProps.push("xray = " + (root.blurXray ? "true" : "false"));
        blurProps.push("vibrancy = " + root.blurVibrancy.toFixed(2));
        blurProps.push("noise = " + root.blurNoise.toFixed(2));
        blurProps.push("contrast = " + root.blurContrast.toFixed(2));
        blurProps.push("brightness = " + root.blurBrightness.toFixed(2));
        blurProps.push("special = " + (root.blurSpecial ? "true" : "false"));
        blurProps.push("popups = " + (root.blurPopups ? "true" : "false"));
        blurProps.push("ignore_opacity = " + (root.blurIgnoreOpacity ? "true" : "false"));
        blurProps.push("new_optimizations = " + (root.blurNewOptimizations ? "true" : "false"));
        blurProps.push("vibrancy_darkness = " + root.blurVibrancyDarkness.toFixed(2));
        decProps.push("blur = { " + blurProps.join(", ") + " }");

        // Shadow table
        var shadowProps = [];
        shadowProps.push("enabled = " + (root.shadowEnabled ? "true" : "false"));
        shadowProps.push("range = " + root.shadowRange);
        shadowProps.push("render_power = " + root.shadowSharpness);
        shadowProps.push("sharp = " + (root.shadowSharp ? "true" : "false"));
        shadowProps.push("scale = " + root.shadowScale.toFixed(2));
        shadowProps.push("offset = { " + root.shadowOffsetX + ", " + root.shadowOffsetY + " }");
        decProps.push("shadow = { " + shadowProps.join(", ") + " }");

        lua += "hl.config({ decoration = { " + decProps.join(", ") + " } }); ";

        // 3. Layout Specifics
        if (root.layoutMode === "dwindle") {
            var dwindleProps = [];
            dwindleProps.push("preserve_split = " + (root.dwindlePreserveSplit ? "true" : "false"));
            dwindleProps.push("smart_split = " + (root.dwindleSmartSplit ? "true" : "false"));
            dwindleProps.push("smart_resizing = " + (root.dwindleSmartResizing ? "true" : "false"));
            dwindleProps.push("default_split_ratio = " + root.dwindleDefaultSplitRatio.toFixed(2));
            var forceVal = root.dwindleForceSplitSide === "left/top" ? 1 : (root.dwindleForceSplitSide === "right/bottom" ? 2 : 0);
            dwindleProps.push("force_split = " + forceVal);
            lua += "hl.config({ dwindle = { " + dwindleProps.join(", ") + " } }); ";
        } else if (root.layoutMode === "master") {
            var masterProps = [];
            masterProps.push("mfact = " + root.masterMfact.toFixed(2));
            masterProps.push("new_status = \"" + (root.masterNewWindowPos === "before" ? "slave" : "master") + "\"");
            masterProps.push("new_on_top = " + (root.masterNewOnTop ? "true" : "false"));
            masterProps.push("orientation = \"" + root.masterOrientation + "\"");
            masterProps.push("smart_resizing = " + (root.masterSmartResizing ? "true" : "false"));
            lua += "hl.config({ master = { " + masterProps.join(", ") + " } }); ";
        } else if (root.layoutMode === "scrolling") {
            var scrollProps = [];
            scrollProps.push("column_width = " + root.scrollingColumnWidth.toFixed(2));
            scrollProps.push("follow_focus = " + (root.scrollingFollowFocus ? "true" : "false"));
            lua += "hl.config({ scrolling = { " + scrollProps.join(", ") + " } }); ";
        }

        // 4. Workspace transition direction (Top-to-Down slidevert vs Sideview slide)
        if (root.workspaceSyncSlide) {
            var wsStyle = (root.workspaceSwitcherView === "vertical") ? "slidevert" : "slide";
            lua += "if hl.animation then "
                + "hl.animation({ leaf = \"workspaces\", enabled = true, speed = 2.8, bezier = \"nexa_snappy\", style = \"" + wsStyle + "\" }); "
                + "hl.animation({ leaf = \"workspacesIn\", enabled = true, speed = 2.8, bezier = \"nexa_snappy\", style = \"" + wsStyle + "\" }); "
                + "hl.animation({ leaf = \"workspacesOut\", enabled = true, speed = 2.8, bezier = \"nexa_snappy\", style = \"" + wsStyle + "\" }); "
                + "end; ";
        }

        // Execute via hyprctl eval safely
        if (detached) {
            Quickshell.execDetached(["hyprctl", "eval", lua]);
        } else {
            hyprlandIpcProcess.command = ["hyprctl", "eval", lua];
            hyprlandIpcProcess.running = true;
        }
    }

    Component.onDestruction: {
        liveApplyDebounce.stop();
        if (root.isDirty && root.originalSnapshot) {
            for (var k in root.originalSnapshot) {
                if (root[k] !== undefined) root[k] = root.originalSnapshot[k];
            }
            root.isDirty = false;
            root.applyLiveToHyprland(true);
        }
        if (shellTabView && shellTabView.isDirty && shellTabView.originalSnapshot) {
            shellTabView.restoreSnapshot(shellTabView.originalSnapshot);
        }
    }

    // ────────────────────────────────────────────────────────────
    // CONFIG PERSISTENCE (Load / Save / Snapshot / Reset)
    // ────────────────────────────────────────────────────────────
    function captureSnapshot() {
        return {
            layoutMode: root.layoutMode,
            workspaceSwitcherView: root.workspaceSwitcherView,
            workspaceSwitcherActiveOnly: root.workspaceSwitcherActiveOnly,
            workspaceSyncSlide: root.workspaceSyncSlide,
            settingsWinSize: root.settingsWinSize,
            settingsWinWidth: root.settingsWinWidth,
            settingsWinHeight: root.settingsWinHeight,
            scrollingColumnWidth: root.scrollingColumnWidth,
            scrollingFollowFocus: root.scrollingFollowFocus,
            gapsIn: root.gapsIn,
            gapsOut: root.gapsOut,
            gapsWorkspaces: root.gapsWorkspaces,
            tameMaximizeOnOpen: root.tameMaximizeOnOpen,
            resizeOnBorder: root.resizeOnBorder,
            snapEnabled: root.snapEnabled,
            extendBorderGrab: root.extendBorderGrab,
            hoverIconOnBorder: root.hoverIconOnBorder,
            noFocusFallback: root.noFocusFallback,
            resizeCorner: root.resizeCorner,
            dwindlePreserveSplit: root.dwindlePreserveSplit,
            dwindleSmartSplit: root.dwindleSmartSplit,
            dwindleSmartResizing: root.dwindleSmartResizing,
            dwindleDefaultSplitRatio: root.dwindleDefaultSplitRatio,
            dwindleForceSplitSide: root.dwindleForceSplitSide,
            dwindleSplitFromActive: root.dwindleSplitFromActive,
            masterMfact: root.masterMfact,
            masterNewWindowPos: root.masterNewWindowPos,
            masterNewOnTop: root.masterNewOnTop,
            masterOrientation: root.masterOrientation,
            masterSmartResizing: root.masterSmartResizing,
            rounding: root.rounding,
            roundingPower: root.roundingPower,
            blurEnabled: root.blurEnabled,
            blurSize: root.blurSize,
            blurPasses: root.blurPasses,
            blurXray: root.blurXray,
            blurVibrancy: root.blurVibrancy,
            blurNoise: root.blurNoise,
            blurContrast: root.blurContrast,
            blurBrightness: root.blurBrightness,
            blurSpecial: root.blurSpecial,
            blurPopups: root.blurPopups,
            blurIgnoreOpacity: root.blurIgnoreOpacity,
            blurNewOptimizations: root.blurNewOptimizations,
            blurVibrancyDarkness: root.blurVibrancyDarkness,
            activeOpacity: root.activeOpacity,
            inactiveOpacity: root.inactiveOpacity,
            dimInactive: root.dimInactive,
            dimStrength: root.dimStrength,
            fullscreenOpacity: root.fullscreenOpacity,
            dimSpecial: root.dimSpecial,
            dimAround: root.dimAround,
            dimModal: root.dimModal,
            shadowEnabled: root.shadowEnabled,
            shadowRange: root.shadowRange,
            shadowSpread: root.shadowSpread,
            shadowOffsetX: root.shadowOffsetX,
            shadowOffsetY: root.shadowOffsetY,
            shadowSharpness: root.shadowSharpness,
            shadowSharp: root.shadowSharp,
            shadowScale: root.shadowScale,
            shadowColor: root.shadowColor,
            glowEnabled: root.glowEnabled,
            glowRange: root.glowRange,
            glowColor: root.glowColor,
            borderSize: root.borderSize,
            borderPartOfWindow: root.borderPartOfWindow,
            borderFollowsPalette: root.borderFollowsPalette,
            activeBorderColor: root.activeBorderColor,
            inactiveBorderColor: root.inactiveBorderColor,
            animatedBorder: root.animatedBorder,
            borderAngleSpeed: root.borderAngleSpeed
        };
    }

    function restoreSnapshot(snap, detached) {
        if (!snap) return;
        for (var k in snap) {
            if (root[k] !== undefined) root[k] = snap[k];
        }
        root.isDirty = false;
        root.statusMessage = "/// SAVED · LIVE ON YOUR DESKTOP";
        root.applyLiveToHyprland(!!detached);
    }

    onVisibleChanged: {
        if (!visible && root.isDirty && root.originalSnapshot) {
            root.restoreSnapshot(root.originalSnapshot, true);
        }
    }

    FileView {
        id: wmConfigFileView
        path: root.configPath
        atomicWrites: true
        printErrors: false
    }

    FileView {
        id: wmShapesFileView
        path: root.shapesPath
        atomicWrites: true
        printErrors: false
    }

    function saveConfig() {
        var data = captureSnapshot();
        wmConfigFileView.setText(JSON.stringify(data, null, 2));

        // Sync Hyprland workspace transition leaf into nexad motion.json so reboots keep the chosen direction
        if (root.workspaceSyncSlide) {
            var nexadBin = Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad";
            var wsAnimStyle = (root.workspaceSwitcherView === "vertical") ? "slidevert" : "slide";
            Quickshell.execDetached([nexadBin, "hypr", "animations", "leaf", "workspaces", "true", "2.8", "nexa_snappy", wsAnimStyle]);
            Quickshell.execDetached([nexadBin, "hypr", "animations", "leaf", "workspacesIn", "true", "2.8", "nexa_snappy", wsAnimStyle]);
            Quickshell.execDetached([nexadBin, "hypr", "animations", "leaf", "workspacesOut", "true", "2.8", "nexa_snappy", wsAnimStyle]);
        }

        // Update shapes.json atomically and sync NexaTokens live
        var nexaRoundVal = (typeof shellTabView !== "undefined" && shellTabView) ? shellTabView.shellRadius : NexaUI.NexaTokens.nexaRounding;
        var shapesObj = {};
        try {
            wmShapesFileView.reload();
            shapesObj = JSON.parse(wmShapesFileView.text() || "{}");
        } catch (_) {}
        shapesObj.rounding = root.rounding;
        shapesObj.nexa_rounding = nexaRoundVal;
        shapesObj.gaps_in = root.gapsIn;
        shapesObj.gaps_out = root.gapsOut;
        shapesObj.border_size = root.borderSize;
        shapesObj.shadow_enabled = root.shadowEnabled;
        shapesObj.dim_strength = root.dimInactive ? root.dimStrength : 0.0;
        wmShapesFileView.setText(JSON.stringify(shapesObj, null, 2));

        NexaUI.NexaTokens.windowRounding = root.rounding;
        NexaUI.NexaTokens.windowBorderSize = root.borderSize;
        NexaUI.NexaTokens.windowGlow = root.shadowEnabled;
        NexaUI.NexaTokens.windowDim = root.dimInactive ? root.dimStrength : 0.0;

        root.originalSnapshot = data;
        root.isDirty = false;
        root.statusMessage = "/// SAVED · LIVE ON YOUR DESKTOP";
        root.applyLiveToHyprland();
    }

    Component.onCompleted: {
        wmConfigFileView.reload();
        var raw = wmConfigFileView.text();
        if (!raw || raw.trim() === "") {
            wmShapesFileView.reload();
            raw = wmShapesFileView.text();
        }
        if (raw && raw.trim() !== "") {
            try {
                var obj = JSON.parse(raw);
                if (obj) {
                    for (var k in obj) {
                        if (root[k] !== undefined) root[k] = obj[k];
                    }
                }
            } catch (e) {}
        }
        root.originalSnapshot = root.captureSnapshot();
    }

    // ────────────────────────────────────────────────────────────
    // MAIN PAGE LAYOUT
    // ────────────────────────────────────────────────────────────
    Column {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 14

        // ════════════════════════════════════════════════════════════
        // 1. RYOKU STYLE HEADER (Title, Eyebrow, Blurb & Subtabs)
        // ════════════════════════════════════════════════════════════
        Item {
            width: parent.width
            height: 48

            Column {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    text: "— COMPOSITOR"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.2
                    color: NexaUI.NexaColors.mutedText
                }

                Row {
                    spacing: 8
                    Text {
                        text: "Hyprland"
                        font.family: NexaUI.NexaTypography.familyDisplay
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        color: NexaUI.NexaColors.text
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "How windows look and behave here. Save applies changes now."
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 11
                        color: NexaUI.NexaColors.mutedText
                    }
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: statusBadgeText.implicitWidth + 18
                height: 26
                radius: root.rad(4)
                color: NexaUI.NexaColors.surfaceContainerLowest
                border.width: 1
                border.color: NexaUI.NexaColors.border

                Text {
                    id: statusBadgeText
                    anchors.centerIn: parent
                    text: root.statusMessage
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    color: root.isDirty ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                }
            }
        }

        // Subtabs: [ // LAYOUT ] [ LOOK ] [ BORDERS ]
        Row {
            width: parent.width
            height: 32
            spacing: 8

            Repeater {
                model: [
                    { id: "layout", label: "LAYOUT" },
                    { id: "look", label: "LOOK" },
                    { id: "borders", label: "BORDERS" },
                    { id: "shell", label: "SHELL UI" }
                ]

                Rectangle {
                    required property var modelData
                    readonly property bool active: root.activeTab === (modelData ? modelData.id : "")
                    width: tabTxt.implicitWidth + 24
                    height: 30
                    radius: root.rad(4)
                    color: active ? NexaUI.NexaColors.primary : (tabMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer)
                    border.width: 1
                    border.color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                    Text {
                        id: tabTxt
                        anchors.centerIn: parent
                        text: modelData ? (active ? ("// " + modelData.label) : modelData.label) : ""
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.weight: active ? Font.Bold : Font.Medium
                        font.letterSpacing: 0.8
                        color: active ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (modelData) root.activeTab = modelData.id
                    }
                }
            }
        }

        // ════════════════════════════════════════════════════════════
        // 2. SCROLLABLE CARDS CONTAINER (2 EQUAL COLUMNS)
        // ════════════════════════════════════════════════════════════
        Flickable {
            id: contentFlick
            width: parent.width
            height: parent.height - 48 - 32 - 42 - 28
            contentWidth: width
            contentHeight: viewContainer.implicitHeight + 40
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 1500
            maximumFlickVelocity: 2500
            clip: true

            NexaUI.NexaSmoothScroll {}

            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle {
                    implicitWidth: 3
                    radius: width / 2
                    color: Qt.rgba(NexaUI.NexaColors.text.r, NexaUI.NexaColors.text.g, NexaUI.NexaColors.text.b, 0.25)
                }
                background: null
            }

            Item {
                id: viewContainer
                width: contentFlick.width
                implicitHeight: root.activeTab === "layout"
                    ? layoutTabView.implicitHeight
                    : (root.activeTab === "look"
                        ? lookTabView.implicitHeight
                        : (root.activeTab === "borders" ? bordersTabView.implicitHeight : shellTabView.implicitHeight))
                height: implicitHeight

                readonly property real colW: Math.max(340, Math.floor((width - 16) / 2))

                // ────────────────────────────────────────────────────────────
                // TAB 1: LAYOUT TAB
                // ────────────────────────────────────────────────────────────
                Row {
                    id: layoutTabView
                    visible: root.activeTab === "layout"
                    width: parent.width
                    spacing: 16

                    // Left Column
                    Column {
                        id: layoutLeftCol
                        width: viewContainer.colW
                        spacing: 16

                        // Card: TILING
                        SettingCard {
                            title: "TILING"

                            SettingRow {
                                label: "Tiling layout"
                                desc: "Binary splits, master and stack, or a scrolling strip"
                                controlType: "seg"
                                banded: true
                                current: root.layoutMode
                                options: ["dwindle", "master", "scrolling"]
                                divider: false
                                onChose: k => { root.layoutMode = k; root.notifyChange(); }
                            }

                            // Animated Wireframe Demo Box
                            LayoutDemoBox {
                                layout: root.layoutMode
                            }

                            // Scrolling specifics
                            SettingRow {
                                visible: root.layoutMode === "scrolling"
                                label: "Column width"
                                desc: "Share of the screen each column takes, scrolling layout only"
                                controlType: "slider"
                                sliderValue: root.scrollingColumnWidth
                                from: 0.10; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.scrollingColumnWidth = v; root.notifyChange(); }
                            }

                            SettingRow {
                                visible: root.layoutMode === "scrolling"
                                label: "Scroll to follow focus"
                                desc: "Keep the focused window in view as the strip scrolls"
                                controlType: "switch"
                                switchChecked: root.scrollingFollowFocus
                                divider: true
                                onToggled: v => { root.scrollingFollowFocus = v; root.notifyChange(); }
                            }
                        }

                        // Card: WORKSPACE SWITCHER (SUPER + TAB)
                        SettingCard {
                            title: "WORKSPACE SWITCHER (SUPER + TAB)"

                            SettingRow {
                                label: "SUPER + TAB switcher view"
                                desc: "Sideview horizontal strip or Top-to-Down vertical column"
                                controlType: "seg"
                                banded: true
                                current: root.workspaceSwitcherView
                                options: ["sideview", "vertical"]
                                labels: ({ "sideview": "Sideview", "vertical": "Top to Down" })
                                divider: false
                                onChose: k => { root.workspaceSwitcherView = k; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Cycle active workspaces only"
                                desc: "Only switch across workspaces that currently have windows open (plus focused)"
                                controlType: "switch"
                                switchChecked: root.workspaceSwitcherActiveOnly
                                divider: true
                                onToggled: v => { root.workspaceSwitcherActiveOnly = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Match workspace slide direction"
                                desc: "Slide Hyprland workspaces vertically in Top-to-Down mode and horizontally in Sideview"
                                controlType: "switch"
                                switchChecked: root.workspaceSyncSlide
                                divider: true
                                onToggled: v => { root.workspaceSyncSlide = v; root.notifyChange(); }
                            }
                        }

                        // Card: SETTINGS WINDOW
                        SettingCard {
                            title: "SETTINGS WINDOW"

                            SettingRow {
                                label: "Settings window size"
                                desc: "Fill the work area or use a custom centred size"
                                controlType: "seg"
                                current: root.settingsWinSize
                                options: ["full", "custom"]
                                labels: ({ "full": "Full page", "custom": "Custom" })
                                divider: false
                                onChose: k => { root.settingsWinSize = k; root.notifyChange(); }
                            }

                            SettingRow {
                                visible: root.settingsWinSize === "custom"
                                label: "Settings width"
                                desc: "Share of the monitor work area"
                                controlType: "slider"
                                sliderValue: root.settingsWinWidth
                                from: 0.25; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.settingsWinWidth = v; root.notifyChange(); }
                            }

                            SettingRow {
                                visible: root.settingsWinSize === "custom"
                                label: "Settings height"
                                desc: "Share of the monitor work area"
                                controlType: "slider"
                                sliderValue: root.settingsWinHeight
                                from: 0.25; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.settingsWinHeight = v; root.notifyChange(); }
                            }
                        }

                        // Card: DWINDLE (Shown when Dwindle is active)
                        SettingCard {
                            visible: root.layoutMode === "dwindle"
                            title: "DWINDLE"

                            SettingRow {
                                label: "Preserve split"
                                desc: "Keep the split direction when windows close and reopen"
                                controlType: "switch"
                                switchChecked: root.dwindlePreserveSplit
                                divider: false
                                onToggled: v => { root.dwindlePreserveSplit = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Smart split"
                                desc: "Split toward the corner of the window the cursor is nearest"
                                controlType: "switch"
                                switchChecked: root.dwindleSmartSplit
                                divider: true
                                onToggled: v => { root.dwindleSmartSplit = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Smart resizing"
                                desc: "Resize toward the mouse instead of a fixed edge"
                                controlType: "switch"
                                switchChecked: root.dwindleSmartResizing
                                divider: true
                                onToggled: v => { root.dwindleSmartResizing = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Default split ratio"
                                desc: "Size a new split gives the new window, 1.0 is even"
                                controlType: "slider"
                                sliderValue: root.dwindleDefaultSplitRatio
                                from: 0.1; to: 1.9
                                unit: ""
                                divider: true
                                onModified: v => { root.dwindleDefaultSplitRatio = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Force split side"
                                desc: "Where a new window lands: follow cursor or force a side"
                                controlType: "seg"
                                current: root.dwindleForceSplitSide
                                options: ["follow", "left/top", "right/bottom"]
                                divider: true
                                onChose: k => { root.dwindleForceSplitSide = k; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Split from active"
                                desc: "Split from the active window, not the one under the cursor"
                                controlType: "switch"
                                switchChecked: root.dwindleSplitFromActive
                                divider: true
                                onToggled: v => { root.dwindleSplitFromActive = v; root.notifyChange(); }
                            }
                        }
                    }

                    // Right Column
                    Column {
                        id: layoutRightCol
                        width: viewContainer.colW
                        spacing: 16

                        // Card: GAPS
                        SettingCard {
                            title: "GAPS"

                            SettingRow {
                                label: "Inner (between windows)"
                                desc: "Space between neighbouring tiled windows"
                                controlType: "step"
                                stepValue: root.gapsIn
                                from: 0; to: 40
                                unit: "px"
                                divider: false
                                onModified: v => { root.gapsIn = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Outer (screen edge)"
                                desc: "Space between windows and the screen edge"
                                controlType: "step"
                                stepValue: root.gapsOut
                                from: 0; to: 60
                                unit: "px"
                                divider: true
                                onModified: v => { root.gapsOut = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Workspace gaps"
                                desc: "Extra gap between workspaces while swiping between them"
                                controlType: "step"
                                stepValue: root.gapsWorkspaces
                                from: 0; to: 80
                                unit: "px"
                                divider: true
                                onModified: v => { root.gapsWorkspaces = v; root.notifyChange(); }
                            }
                        }

                        // Card: BEHAVIOUR
                        SettingCard {
                            title: "BEHAVIOUR"

                            SettingRow {
                                label: "Tame apps that open maximised"
                                desc: "Open maximised apps as a windowed tile inside your gaps"
                                controlType: "switch"
                                switchChecked: root.tameMaximizeOnOpen
                                divider: false
                                onToggled: v => { root.tameMaximizeOnOpen = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Drag to resize at window edges"
                                desc: "Grab a window's edge with the mouse to resize it"
                                controlType: "switch"
                                switchChecked: root.resizeOnBorder
                                divider: true
                                onToggled: v => { root.resizeOnBorder = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Snap floating windows"
                                desc: "Floating windows stick to edges and other windows"
                                controlType: "switch"
                                switchChecked: root.snapEnabled
                                divider: true
                                onToggled: v => { root.snapEnabled = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Border grab area"
                                desc: "How many pixels past the border still grab it for resizing"
                                controlType: "step"
                                stepValue: root.extendBorderGrab
                                from: 0; to: 40
                                unit: "px"
                                divider: true
                                onModified: v => { root.extendBorderGrab = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Resize cursor on border"
                                desc: "Show the resize cursor when hovering a window border"
                                controlType: "switch"
                                switchChecked: root.hoverIconOnBorder
                                divider: true
                                onToggled: v => { root.hoverIconOnBorder = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "No focus fallback"
                                desc: "On close, don't refocus the window under the cursor"
                                controlType: "switch"
                                switchChecked: root.noFocusFallback
                                divider: true
                                onToggled: v => { root.noFocusFallback = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Resize corner"
                                desc: "Lock resizing to one corner; 0 off, 1-4 pick it"
                                controlType: "step"
                                stepValue: root.resizeCorner
                                from: 0; to: 4
                                unit: ""
                                divider: true
                                onModified: v => { root.resizeCorner = v; root.notifyChange(); }
                            }
                        }

                        // Card: MASTER (Shown when Master is active)
                        SettingCard {
                            visible: root.layoutMode === "master"
                            title: "MASTER"

                            SettingRow {
                                label: "Master split ratio (mfact)"
                                desc: "Proportion of screen for master window, 0.55 is 55%"
                                controlType: "slider"
                                sliderValue: root.masterMfact
                                from: 0.10; to: 0.90
                                isPercent: true
                                divider: false
                                onModified: v => { root.masterMfact = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "New window position"
                                desc: "Where new windows land in the stack: after or before"
                                controlType: "seg"
                                current: root.masterNewWindowPos
                                options: ["after", "before"]
                                divider: true
                                onChose: k => { root.masterNewWindowPos = k; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "New on top"
                                desc: "Place newly opened windows at the top of the stack"
                                controlType: "switch"
                                switchChecked: root.masterNewOnTop
                                divider: true
                                onToggled: v => { root.masterNewOnTop = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Orientation"
                                desc: "Orientation of master window relative to stack"
                                controlType: "seg"
                                current: root.masterOrientation
                                options: ["left", "right", "top", "bottom", "center"]
                                divider: true
                                onChose: k => { root.masterOrientation = k; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Smart resizing"
                                desc: "Resize toward the mouse instead of a fixed edge"
                                controlType: "switch"
                                switchChecked: root.masterSmartResizing
                                divider: true
                                onToggled: v => { root.masterSmartResizing = v; root.notifyChange(); }
                            }
                        }
                    }
                }

                // ────────────────────────────────────────────────────────────
                // TAB 2: LOOK TAB
                // ────────────────────────────────────────────────────────────
                Row {
                    id: lookTabView
                    visible: root.activeTab === "look"
                    width: parent.width
                    spacing: 16

                    // Left Column
                    Column {
                        id: lookLeftCol
                        width: viewContainer.colW
                        spacing: 16

                        // Card: SHAPE
                        SettingCard {
                            title: "SHAPE"

                            SettingRow {
                                label: "Corner radius"
                                desc: "How rounded window corners are, 0 keeps them square"
                                controlType: "step"
                                stepValue: root.rounding
                                from: 0; to: 30
                                unit: "px"
                                divider: false
                                onModified: v => { root.rounding = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Corner softness"
                                desc: "2 is a circle; higher flattens toward square"
                                controlType: "step"
                                stepValue: root.roundingPower
                                from: 2; to: 8
                                unit: ""
                                divider: true
                                onModified: v => { root.roundingPower = v; root.notifyChange(); }
                            }
                        }

                        // Card: BLUR
                        SettingCard {
                            title: "BLUR"

                            SettingRow {
                                label: "Enabled"
                                desc: "Frosted-glass blur behind translucent windows and the shell"
                                controlType: "switch"
                                switchChecked: root.blurEnabled
                                divider: false
                                onToggled: v => { root.blurEnabled = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Size"
                                desc: "How far each pass spreads; pair with passes"
                                controlType: "step"
                                stepValue: root.blurSize
                                from: 0; to: 20
                                unit: "px"
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurSize = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Passes"
                                desc: "Times the blur repeats, more is stronger but costs GPU time"
                                controlType: "step"
                                stepValue: root.blurPasses
                                from: 1; to: 6
                                unit: ""
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurPasses = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "X-ray (blur shows the wallpaper)"
                                desc: "Ignores windows beneath when blurring, lighter on the GPU"
                                controlType: "switch"
                                switchChecked: root.blurXray
                                divider: true
                                enabled: root.blurEnabled
                                onToggled: v => { root.blurXray = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Vibrancy"
                                desc: "Boosts colour saturation seen through the blur"
                                controlType: "step"
                                stepValue: Math.round(root.blurVibrancy * 100)
                                from: 0; to: 50
                                unit: ""
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurVibrancy = v / 100.0; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Noise"
                                desc: "Grain over blurred areas, hides gradient banding"
                                controlType: "step"
                                stepValue: Math.round(root.blurNoise * 100)
                                from: 0; to: 10
                                unit: ""
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurNoise = v / 100.0; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur contrast"
                                desc: "Contrast of the blurred backdrop"
                                controlType: "slider"
                                sliderValue: root.blurContrast
                                from: 0.0; to: 2.0
                                unit: ""
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurContrast = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur brightness"
                                desc: "Brightness of the blurred backdrop"
                                controlType: "slider"
                                sliderValue: root.blurBrightness
                                from: 0.0; to: 2.0
                                unit: ""
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurBrightness = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur special workspace"
                                desc: "Also blur behind the special (scratchpad) workspace"
                                controlType: "switch"
                                switchChecked: root.blurSpecial
                                divider: true
                                enabled: root.blurEnabled
                                onToggled: v => { root.blurSpecial = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur popups"
                                desc: "Blur behind popups and menus, not just windows"
                                controlType: "switch"
                                switchChecked: root.blurPopups
                                divider: true
                                enabled: root.blurEnabled
                                onToggled: v => { root.blurPopups = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur ignores opacity"
                                desc: "Blur the backdrop even under fully transparent regions"
                                controlType: "switch"
                                switchChecked: root.blurIgnoreOpacity
                                divider: true
                                enabled: root.blurEnabled
                                onToggled: v => { root.blurIgnoreOpacity = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur optimizations"
                                desc: "Cache blur for speed; off only if you see artifacts"
                                controlType: "switch"
                                switchChecked: root.blurNewOptimizations
                                divider: true
                                enabled: root.blurEnabled
                                onToggled: v => { root.blurNewOptimizations = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Blur vibrancy darkness"
                                desc: "How much vibrancy affects the dark parts of the blur"
                                controlType: "slider"
                                sliderValue: root.blurVibrancyDarkness
                                from: 0.0; to: 1.0
                                unit: ""
                                divider: true
                                enabled: root.blurEnabled
                                onModified: v => { root.blurVibrancyDarkness = v; root.notifyChange(); }
                            }
                        }

                        // Card: GLOW
                        SettingCard {
                            title: "GLOW"

                            SettingRow {
                                label: "Glow behind windows"
                                desc: "A coloured halo cast behind every window"
                                controlType: "switch"
                                switchChecked: root.glowEnabled
                                divider: false
                                onToggled: v => { root.glowEnabled = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Range"
                                desc: "How far the halo reaches past the window edge"
                                controlType: "step"
                                stepValue: root.glowRange
                                from: 4; to: 60
                                unit: "px"
                                divider: true
                                enabled: root.glowEnabled
                                onModified: v => { root.glowRange = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Colour"
                                desc: "The halo's tint, picked here, not taken from the theme"
                                controlType: "color"
                                colorHex: root.glowColor
                                divider: true
                                enabled: root.glowEnabled
                                onColorChosen: c => { root.glowColor = c; root.notifyChange(); }
                            }
                        }
                    }

                    // Right Column
                    Column {
                        id: lookRightCol
                        width: viewContainer.colW
                        spacing: 16

                        // Card: OPACITY
                        SettingCard {
                            title: "OPACITY"

                            SettingRow {
                                label: "Active"
                                desc: "Solidity of the focused window; under 100% shows through"
                                controlType: "slider"
                                sliderValue: root.activeOpacity
                                from: 0.40; to: 1.0
                                isPercent: true
                                divider: false
                                onModified: v => { root.activeOpacity = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Inactive"
                                desc: "How solid unfocused windows are drawn"
                                controlType: "slider"
                                sliderValue: root.inactiveOpacity
                                from: 0.40; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.inactiveOpacity = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Dim inactive windows"
                                desc: "Darkens every window except the focused one"
                                controlType: "switch"
                                switchChecked: root.dimInactive
                                divider: true
                                onToggled: v => { root.dimInactive = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Dim strength"
                                desc: "How dark unfocused windows get while dimming is on"
                                controlType: "slider"
                                sliderValue: root.dimStrength
                                from: 0.0; to: 1.0
                                isPercent: true
                                divider: true
                                enabled: root.dimInactive
                                onModified: v => { root.dimStrength = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Fullscreen opacity"
                                desc: "Opacity of a window while it is fullscreen"
                                controlType: "slider"
                                sliderValue: root.fullscreenOpacity
                                from: 0.0; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.fullscreenOpacity = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Dim special workspaces"
                                desc: "How much the scratchpad workspace dims the desktop"
                                controlType: "slider"
                                sliderValue: root.dimSpecial
                                from: 0.0; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.dimSpecial = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Dim around floating"
                                desc: "How strongly a dim-around window darkens the rest"
                                controlType: "slider"
                                sliderValue: root.dimAround
                                from: 0.0; to: 1.0
                                isPercent: true
                                divider: true
                                onModified: v => { root.dimAround = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Dim modal dialogs"
                                desc: "Darken the parent while a modal dialog is open"
                                controlType: "switch"
                                switchChecked: root.dimModal
                                divider: true
                                onToggled: v => { root.dimModal = v; root.notifyChange(); }
                            }
                        }

                        // Card: SHADOWS
                        SettingCard {
                            title: "SHADOWS"

                            SettingRow {
                                label: "Window shadows"
                                desc: "A soft drop shadow under every window"
                                controlType: "switch"
                                switchChecked: root.shadowEnabled
                                divider: false
                                onToggled: v => { root.shadowEnabled = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Shadow range"
                                desc: "How far the shadow spreads from the window"
                                controlType: "step"
                                stepValue: root.shadowRange
                                from: 0; to: 60
                                unit: "px"
                                divider: true
                                enabled: root.shadowEnabled
                                onModified: v => { root.shadowRange = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Spread"
                                desc: "Grows the shadow outward before its soft edge begins"
                                controlType: "step"
                                stepValue: root.shadowSpread
                                from: 0; to: 64
                                unit: "px"
                                divider: true
                                enabled: root.shadowEnabled
                                onModified: v => { root.shadowSpread = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Horizontal offset"
                                desc: "Shifts the shadow sideways, as if lit from one side"
                                controlType: "step"
                                stepValue: root.shadowOffsetX
                                from: -64; to: 64
                                unit: "px"
                                divider: true
                                enabled: root.shadowEnabled
                                onModified: v => { root.shadowOffsetX = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Vertical offset"
                                desc: "Shifts the shadow up or down; positive is below"
                                controlType: "step"
                                stepValue: root.shadowOffsetY
                                from: -64; to: 64
                                unit: "px"
                                divider: true
                                enabled: root.shadowEnabled
                                onModified: v => { root.shadowOffsetY = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Shadow sharpness"
                                desc: "Higher pulls the shadow in tight, lower leaves a wide haze"
                                controlType: "step"
                                stepValue: root.shadowSharpness
                                from: 1; to: 4
                                unit: ""
                                divider: true
                                enabled: root.shadowEnabled
                                onModified: v => { root.shadowSharpness = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Sharp shadow"
                                desc: "Draw the shadow with hard edges instead of a soft falloff"
                                controlType: "switch"
                                switchChecked: root.shadowSharp
                                divider: true
                                enabled: root.shadowEnabled
                                onToggled: v => { root.shadowSharp = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Shadow scale"
                                desc: "Scale of the drop shadow, 1 matches the window"
                                controlType: "slider"
                                sliderValue: root.shadowScale
                                from: 0.0; to: 1.0
                                unit: ""
                                divider: true
                                enabled: root.shadowEnabled
                                onModified: v => { root.shadowScale = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Shadow color"
                                desc: "Drop shadow color tone"
                                controlType: "color"
                                colorHex: root.shadowColor
                                divider: true
                                enabled: root.shadowEnabled
                                onColorChosen: c => { root.shadowColor = c; root.notifyChange(); }
                            }
                        }
                    }
                }

                // ────────────────────────────────────────────────────────────
                // TAB 3: BORDERS TAB
                // ────────────────────────────────────────────────────────────
                Row {
                    id: bordersTabView
                    visible: root.activeTab === "borders"
                    width: parent.width
                    spacing: 16

                    // Left Column
                    Column {
                        id: bordersLeftCol
                        width: viewContainer.colW
                        spacing: 16

                        // Card: THICKNESS
                        SettingCard {
                            title: "THICKNESS"

                            SettingRow {
                                label: "Border thickness"
                                desc: "Width of the frame around every window, 0 removes it"
                                controlType: "step"
                                stepValue: root.borderSize
                                from: 0; to: 12
                                unit: "px"
                                divider: false
                                onModified: v => { root.borderSize = v; root.notifyChange(); }
                            }

                            SettingRow {
                                label: "Border inside window"
                                desc: "Count the border as part of the window size"
                                controlType: "switch"
                                switchChecked: root.borderPartOfWindow
                                divider: true
                                onToggled: v => { root.borderPartOfWindow = v; root.notifyChange(); }
                            }
                        }
                    }

                    // Right Column
                    Column {
                        id: bordersRightCol
                        width: viewContainer.colW
                        spacing: 16

                        // Card: COLOUR
                        SettingCard {
                            title: "COLOUR"

                            SettingRow {
                                label: "Follow the wallpaper"
                                desc: "Colour the border from the wallpaper palette; off keeps the colours below"
                                controlType: "switch"
                                switchChecked: root.borderFollowsPalette
                                divider: false
                                onToggled: v => { root.borderFollowsPalette = v; root.notifyChange(); }
                            }

                            SettingRow {
                                visible: !root.borderFollowsPalette
                                label: "Active border"
                                desc: "Colour of the frame around the window you are using"
                                controlType: "color"
                                colorHex: root.activeBorderColor
                                divider: true
                                onColorChosen: c => { root.activeBorderColor = c; root.notifyChange(); }
                            }

                            SettingRow {
                                visible: !root.borderFollowsPalette
                                label: "Inactive border"
                                desc: "Colour of the frame around windows you are not using"
                                controlType: "color"
                                colorHex: root.inactiveBorderColor
                                divider: true
                                onColorChosen: c => { root.inactiveBorderColor = c; root.notifyChange(); }
                            }

                            Item {
                                visible: !root.borderFollowsPalette
                                width: parent.width
                                implicitHeight: visible ? presetWrap.implicitHeight + 24 : 0

                                Column {
                                    id: presetWrap
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    anchors.topMargin: 12
                                    spacing: 8

                                    Text {
                                        text: "PREDEFINED PRESETS"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        font.letterSpacing: 0.8
                                        color: NexaUI.NexaColors.mutedText
                                    }

                                    Flow {
                                        width: parent.width
                                        spacing: 8

                                        Repeater {
                                            model: [
                                                { name: "Gold", active: "#f5b800", inactive: "#3d341a" },
                                                { name: "Coral", active: "#e0563b", inactive: "#313a4d" },
                                                { name: "Frost", active: "#88c0d0", inactive: "#3b4252" },
                                                { name: "Emerald", active: "#34d399", inactive: "#1f3a30" },
                                                { name: "Violet", active: "#a78bfa", inactive: "#2e2647" },
                                                { name: "Rose", active: "#fb7185", inactive: "#42252d" },
                                                { name: "Cyan", active: "#22d3ee", inactive: "#1a353d" },
                                                { name: "Mono", active: "#e5e7eb", inactive: "#374151" }
                                            ]

                                            delegate: Rectangle {
                                                id: presetSwatch
                                                required property var modelData
                                                readonly property bool isCurrent: root.activeBorderColor.toLowerCase() === modelData.active
                                                width: presetInner.implicitWidth + 14
                                                height: 26
                                                radius: root.rad(6)
                                                color: isCurrent
                                                    ? NexaUI.NexaColors.primaryContainer
                                                    : (presetMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                                border.width: 1
                                                border.color: isCurrent ? modelData.active : NexaUI.NexaColors.border

                                                Row {
                                                    id: presetInner
                                                    anchors.centerIn: parent
                                                    spacing: 6

                                                    Rectangle {
                                                        width: 12
                                                        height: 12
                                                        radius: 6
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        color: presetSwatch.modelData.active
                                                        border.width: 1
                                                        border.color: Qt.rgba(1, 1, 1, 0.25)
                                                    }

                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: presetSwatch.modelData.name
                                                        font.family: NexaUI.NexaTypography.familyMono
                                                        font.pixelSize: 11
                                                        color: presetSwatch.isCurrent ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                                                    }
                                                }

                                                MouseArea {
                                                    id: presetMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        root.activeBorderColor = presetSwatch.modelData.active;
                                                        root.inactiveBorderColor = presetSwatch.modelData.inactive;
                                                        root.notifyChange();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Card: ANIMATED
                        SettingCard {
                            title: "ANIMATED"

                            SettingRow {
                                label: "Rotating gradient border"
                                desc: "Sweeps accent colours around the frame; needs a border"
                                controlType: "switch"
                                switchChecked: root.animatedBorder
                                divider: false
                                onToggled: v => { root.animatedBorder = v; root.notifyChange(); }
                            }

                            SettingRow {
                                visible: root.animatedBorder
                                label: "Rotation speed"
                                desc: "How fast the gradient circles the window"
                                controlType: "step"
                                stepValue: root.borderAngleSpeed
                                from: 1; to: 10
                                unit: ""
                                divider: true
                                onModified: v => { root.borderAngleSpeed = v; root.notifyChange(); }
                            }
                        }
                    }
                }

                // ────────────────────────────────────────────────────────────
                // TAB 4: NEXA SHELL & UI TAB
                // ────────────────────────────────────────────────────────────
                ShellThemeSettings {
                    id: shellTabView
                    visible: root.activeTab === "shell"
                    width: parent.width
                }
            }
        }

        // ════════════════════════════════════════════════════════════
        // 3. FOOTER BAR (Reset, Revert, Save Buttons)
        // ════════════════════════════════════════════════════════════
        Item {
            width: parent.width
            height: 38

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Text {
                    text: root.statusMessage
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                // Reset to Defaults
                Rectangle {
                    width: resetTxt.implicitWidth + 24
                    height: 32
                    radius: root.rad(4)
                    color: rstMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: 1
                    border.color: NexaUI.NexaColors.border

                    Text {
                        id: resetTxt
                        anchors.centerIn: parent
                        text: "RESET TO DEFAULTS"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: NexaUI.NexaColors.text
                    }

                    MouseArea {
                        id: rstMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.layoutMode = "dwindle";
                            root.workspaceSwitcherView = "sideview";
                            root.workspaceSwitcherActiveOnly = true;
                            root.workspaceSyncSlide = true;
                            root.gapsIn = 5;
                            root.gapsOut = 18;
                            root.gapsWorkspaces = 0;
                            root.tameMaximizeOnOpen = true;
                            root.resizeOnBorder = true;
                            root.snapEnabled = true;
                            root.extendBorderGrab = 15;
                            root.hoverIconOnBorder = true;
                            root.noFocusFallback = false;
                            root.resizeCorner = 0;
                            root.rounding = 0;
                            root.roundingPower = 2;
                            root.blurEnabled = true;
                            root.blurSize = 4;
                            root.blurPasses = 1;
                            root.activeOpacity = 1.0;
                            root.inactiveOpacity = 0.94;
                            root.dimInactive = false;
                            root.shadowEnabled = true;
                            root.shadowRange = 45;
                            root.borderSize = 1;
                            root.borderFollowsPalette = true;
                            root.animatedBorder = false;
                            root.notifyChange();
                        }
                    }
                }

                // Revert
                Rectangle {
                    width: revTxt.implicitWidth + 24
                    height: 32
                    radius: root.rad(4)
                    color: revMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : "transparent"
                    border.width: 1
                    border.color: NexaUI.NexaColors.border

                    Text {
                        id: revTxt
                        anchors.centerIn: parent
                        text: "REVERT"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: root.isDirty ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                    }

                    MouseArea {
                        id: revMouse
                        anchors.fill: parent
                        enabled: root.isDirty || (shellTabView && shellTabView.isDirty)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.restoreSnapshot(root.originalSnapshot);
                            if (shellTabView) shellTabView.restoreSnapshot(shellTabView.originalSnapshot);
                        }
                    }
                }

                // Save
                Rectangle {
                    width: saveTxt.implicitWidth + 28
                    height: 32
                    radius: root.rad(4)
                    readonly property bool canSave: root.isDirty || (shellTabView && shellTabView.isDirty)
                    color: canSave ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: canSave ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                    Text {
                        id: saveTxt
                        anchors.centerIn: parent
                        text: "SAVE"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 1.0
                        color: parent.canSave ? NexaUI.NexaColors.surface : NexaUI.NexaColors.mutedText
                    }

                    MouseArea {
                        id: saveMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.saveConfig();
                            if (shellTabView) shellTabView.saveAll(true);
                        }
                    }
                }
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // REUSABLE COMPONENTS: SettingCard, SettingRow, LayoutDemoBox
    // ────────────────────────────────────────────────────────────

    // 1. SettingCard: flat bordered container with header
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

    // 2. SettingRow: Deterministic row preventing ANY label/control collision
    component SettingRow: Item {
        id: sRow

        property string label: ""
        property string desc: ""
        property string controlType: "switch" // "switch", "step", "slider", "seg", "color"
        property bool banded: false
        property bool divider: true

        // Control parameters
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

        property string colorHex: "#ffffff"
        signal colorChosen(string c)

        width: parent ? parent.width : 360
        implicitHeight: sRow.banded
            ? (bandLabelCol.implicitHeight + 14 + 28 + 14)
            : Math.max(50, inlineLabelCol.implicitHeight + 20)
        height: implicitHeight

        opacity: enabled ? 1.0 : 0.4
        Behavior on opacity { NumberAnimation { duration: 120 } }

        // Top hairline divider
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

        // ── INLINE MODE (Label on left, control cluster on right) ──
        Item {
            visible: !sRow.banded
            anchors.fill: parent

            // Left: Label & Description (Bound strictly to control cluster left)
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

            // Right: Value readout + control
            Row {
                id: inlineControlCluster
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                // Compact Value Readout
                Text {
                    visible: sRow.controlType === "step" || sRow.controlType === "slider"
                    text: sRow.controlType === "slider"
                        ? (sRow.isPercent ? (Math.round(sRow.sliderValue * 100) + " %") : sRow.sliderValue.toFixed(2))
                        : (sRow.stepValue + (sRow.unit ? (" " + sRow.unit) : ""))
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                    anchors.verticalCenter: parent.verticalCenter
                }

                // Control Switch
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

                // Control Stepper [- / +]
                Row {
                    visible: sRow.controlType === "step"
                    spacing: 3
                    anchors.verticalCenter: parent.verticalCenter

                    // Minus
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

                    // Plus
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

                // Control Slider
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

                // Control Inline Seg
                Row {
                    visible: sRow.controlType === "seg"
                    spacing: 4
                    anchors.verticalCenter: parent.verticalCenter

                    Repeater {
                        model: sRow.options
                        Rectangle {
                            required property string modelData
                            readonly property bool on: sRow.current === modelData
                            readonly property string shown: sRow.labels && sRow.labels[modelData] !== undefined ? sRow.labels[modelData] : modelData
                            width: Math.max(50, inSegText.implicitWidth + 18)
                            height: 24
                            radius: root.rad(4)
                            color: on ? NexaUI.NexaColors.text : (inSegMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerLowest)
                            border.width: 1
                            border.color: on ? NexaUI.NexaColors.text : NexaUI.NexaColors.border

                            Text {
                                id: inSegText
                                anchors.centerIn: parent
                                text: parent.shown
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.weight: parent.on ? Font.Bold : Font.Medium
                                color: parent.on ? NexaUI.NexaColors.surface : NexaUI.NexaColors.mutedText
                            }

                            MouseArea {
                                id: inSegMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: sRow.chose(parent.modelData)
                            }
                        }
                    }
                }

                // Control Color
                Row {
                    visible: sRow.controlType === "color"
                    spacing: 6
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        width: 20
                        height: 20
                        radius: root.rad(4)
                        anchors.verticalCenter: parent.verticalCenter
                        color: sRow.colorHex
                        border.width: 1
                        border.color: NexaUI.NexaColors.border
                    }

                    Rectangle {
                        width: 74
                        height: 24
                        radius: root.rad(4)
                        anchors.verticalCenter: parent.verticalCenter
                        color: NexaUI.NexaColors.surfaceContainerLowest
                        border.width: 1
                        border.color: NexaUI.NexaColors.border

                        TextInput {
                            anchors.centerIn: parent
                            text: sRow.colorHex
                            color: NexaUI.NexaColors.text
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            maximumLength: 7
                            selectByMouse: true
                            onEditingFinished: {
                                if (text.startsWith("#") && text.length === 7) {
                                    sRow.colorChosen(text);
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── BANDED MODE (Label at top, control band underneath) ──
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

            // Band Container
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
                        width: Math.max(64, bandSegTxt.implicitWidth + 22)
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
                            font.pixelSize: 11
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

    // 3. LayoutDemoBox: Dedicated visual diagram box matching Ryoku
    component LayoutDemoBox: Item {
        id: demoBox
        property string layout: "dwindle"
        width: parent ? parent.width : 360
        height: 168

        Rectangle {
            anchors.fill: parent
            anchors.margins: 14
            radius: root.rad(4)
            color: NexaUI.NexaColors.surfaceContainerLowest
            border.width: 1
            border.color: NexaUI.NexaColors.border
            clip: true

            Row {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 16

                // Wireframe / GIF Display
                Rectangle {
                    width: Math.min(180, parent.width * 0.48)
                    height: parent.height
                    radius: root.rad(4)
                    color: NexaUI.NexaColors.surface
                    border.width: 1
                    border.color: NexaUI.NexaColors.border
                    clip: true

                    AnimatedImage {
                        anchors.fill: parent
                        anchors.margins: 6
                        source: Qt.resolvedUrl("art/tiling-" + demoBox.layout + ".gif")
                        fillMode: Image.PreserveAspectFit
                        playing: true
                        cache: false
                        asynchronous: true
                    }
                }

                // Title & Description
                Column {
                    width: parent.width - Math.min(180, parent.width * 0.48) - 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Text {
                        text: demoBox.layout.toUpperCase()
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                        color: NexaUI.NexaColors.text
                    }

                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: demoBox.layout === "dwindle"
                            ? "Each new window splits the focused frame in two, so the layout spirals into smaller and smaller frames."
                            : (demoBox.layout === "master"
                                ? "One big master frame keeps the focus; every other window stacks down the side beside it."
                                : "Windows line up in one endless horizontal row; the strip pans sideways to keep the focused column in view.")
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 11
                        lineHeight: 1.2
                        color: NexaUI.NexaColors.mutedText
                    }
                }
            }
        }
    }
}
