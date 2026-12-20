import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC
import "../../NewNexaUI" as NexaUI
import "wallpaperDepth" as DepthMod

Item {
    id: root
    anchors.fill: parent
    visible: false
    z: 90

    property var wallpaperView: null

    // "general" | "presets" | "transitions" | "media" | "slideshow" | "theme"
    property string activePage: "general"
    property string toastText: ""
    property bool toastShown: false

    // Wi-Fi Popup / Ryoku Theme Tokens
    readonly property color bg: NexaUI.NexaColors.surfaceContainerLow
    readonly property color cardBorder: NexaUI.NexaColors.border
    readonly property color ink: NexaUI.NexaColors.text
    readonly property color sumi: NexaUI.NexaColors.mutedText
    readonly property color sep: NexaUI.NexaColors.borderSubtle
    readonly property color fillIdle: NexaUI.NexaColors.surfaceContainerHigh
    readonly property color fillHover: NexaUI.NexaColors.surfaceContainerHighest
    readonly property color fillActive: NexaUI.NexaColors.primaryContainer
    readonly property color seal: NexaUI.NexaColors.primary
    readonly property string mono: NexaUI.NexaTypography.familyMono
    readonly property string bodyFont: NexaUI.NexaTypography.familyBody
    readonly property string displayFont: NexaUI.NexaTypography.familyDisplay || NexaUI.NexaTypography.familyBody
    readonly property string iconFont: NexaUI.NexaTypography.familyIcon

    readonly property var eng: root.wallpaperView ? root.wallpaperView.engineSettings : ({})

    function showToast(msg) {
        root.toastText = msg
        root.toastShown = true
        toastHideTimer.restart()
    }

    Timer {
        id: toastHideTimer
        interval: 2000
        repeat: false
        onTriggered: root.toastShown = false
    }

    function open(page) {
        if (page) root.activePage = page
        if (root.wallpaperView && typeof root.wallpaperView.loadEngineSettings === "function") {
            root.wallpaperView.loadEngineSettings()
        }
        root.visible = true
    }

    function close() {
        root.visible = false
    }

    function basenameOf(p) {
        if (!p || p.length === 0) return "None"
        const parts = String(p).split("/")
        return parts[parts.length - 1] || p
    }

    // Reusable Wi-Fi-Popup-Themed Option Chip
    component OptionChip: Rectangle {
        id: oc
        property string label: ""
        property string iconGlyph: ""
        property bool active: false
        property bool enabledChip: true
        signal clicked()

        implicitWidth: chipRow.implicitWidth + 20
        height: 30
        radius: 6
        opacity: enabledChip ? 1.0 : 0.45
        color: active ? root.fillActive : (chipMouse.containsMouse && enabledChip ? root.fillHover : root.fillIdle)
        border.width: 1
        border.color: active ? root.seal : root.sep

        Behavior on color { ColorAnimation { duration: 120 } }

        RowLayout {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6

            Text {
                visible: oc.iconGlyph !== ""
                text: oc.iconGlyph
                font.family: root.iconFont
                font.pixelSize: 13
                color: oc.active ? root.seal : root.sumi
            }

            Text {
                text: oc.label
                font.family: root.mono
                font.pixelSize: 11
                font.weight: oc.active ? Font.Bold : Font.Normal
                color: oc.active ? root.seal : root.ink
            }
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: oc.enabledChip ? Qt.PointingHandCursor : Qt.ForbiddenCursor
            onClicked: if (oc.enabledChip) oc.clicked()
        }
    }

    // Reusable Settings Section Box
    component SettingsBox: Rectangle {
        id: sb
        property string titleText: ""
        property string descText: ""
        default property alias contentItems: boxCol.data

        Layout.fillWidth: true
        implicitHeight: boxOuter.implicitHeight + 26
        radius: 10
        color: root.activePage === "presets"
            ? NexaUI.NexaColors.alpha(root.bg, 0.82)
            : root.bg
        border.width: 1
        border.color: root.cardBorder

        ColumnLayout {
            id: boxOuter
            anchors.fill: parent
            anchors.margins: 13
            spacing: 10

            ColumnLayout {
                visible: sb.titleText !== ""
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: sb.titleText
                    font.family: root.bodyFont
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: root.ink
                }

                Text {
                    visible: sb.descText !== ""
                    text: sb.descText
                    font.family: root.bodyFont
                    font.pixelSize: 11
                    color: root.sumi
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }

            ColumnLayout {
                id: boxCol
                Layout.fillWidth: true
                spacing: 10
            }
        }
    }

    component ToggleLine: RowLayout {
        id: tl
        property string label: ""
        property string sublabel: ""
        property bool checked: false
        signal toggled(bool next)

        Layout.fillWidth: true
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: tl.label
                font.family: root.bodyFont
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: root.ink
            }

            Text {
                visible: tl.sublabel !== ""
                text: tl.sublabel
                font.family: root.bodyFont
                font.pixelSize: 11
                color: root.sumi
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        NexaUI.NexaToggle {
            checked: tl.checked
            onToggled: tl.toggled(!tl.checked)
        }
    }

    // Click-outside catcher (transparent so the live wallpaper scene stays visible!)
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    // Main Settings Window
    Rectangle {
        id: panel
        width: Math.min(parent.width - 72, 1020)
        height: Math.min(parent.height - 72, 680)
        anchors.centerIn: parent
        radius: 14
        color: "transparent"
        border.width: 1
        border.color: root.cardBorder
        clip: true

        MouseArea { anchors.fill: parent }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Settings Index Sidebar
            Rectangle {
                Layout.preferredWidth: 236
                Layout.fillHeight: true
                color: NexaUI.NexaColors.alpha(root.bg, 0.96)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            width: 28; height: 28; radius: 6
                            color: root.fillActive
                            border.width: 1
                            border.color: root.seal

                            Text {
                                anchors.centerIn: parent
                                text: "󰸉"
                                font.family: root.iconFont
                                font.pixelSize: 14
                                color: root.seal
                            }
                        }

                        Text {
                            text: "Wallpaper Settings"
                            font.family: root.displayFont
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: root.ink
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Native Rust indexing, GPU shader transitions, scaling & slideshow."
                        font.family: root.bodyFont
                        font.pixelSize: 11
                        color: root.sumi
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root.sep; Layout.topMargin: 2; Layout.bottomMargin: 2 }

                    Repeater {
                        model: [
                            { id: "general",     icon: "󰒓", label: "General & Library" },
                            { id: "presets",     icon: "󰕰", label: "Layout & Presets" },
                            { id: "transitions", icon: "auto", glyph: "󰄄", label: "Transitions & Scaling" },
                            { id: "depth3d",     icon: "󰆧", glyph: "󰆧", label: "Depth & 3D View" },
                            { id: "media",       icon: "󰕧", glyph: "󰕧", label: "Video & Live Media" },
                            { id: "slideshow",   icon: "󰋩", glyph: "󰋩", label: "Slideshow" },
                            { id: "theme",       icon: "󰔎", glyph: "󰔎", label: "Theme & Cache" }
                        ]
                        delegate: Rectangle {
                            id: navItem
                            required property var modelData
                            readonly property bool active: root.activePage === modelData.id
                            Layout.fillWidth: true
                            height: 36
                            radius: 7
                            color: active
                                ? root.fillActive
                                : (navMouse.containsMouse ? root.fillHover : "transparent")
                            border.width: active ? 1 : 0
                            border.color: root.seal

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 11
                                anchors.rightMargin: 10
                                spacing: 9

                                Text {
                                    text: navItem.modelData.glyph || navItem.modelData.icon
                                    font.family: root.iconFont
                                    font.pixelSize: 14
                                    color: navItem.active ? root.seal : root.sumi
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: navItem.modelData.label
                                    font.family: root.mono
                                    font.pixelSize: 11
                                    font.weight: navItem.active ? Font.Bold : Font.Medium
                                    color: navItem.active ? root.seal : root.ink
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.activePage = navItem.modelData.id
                                    paneFlick.contentY = 0
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Active Wallpaper Quick Footer in Sidebar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: sideFootCol.implicitHeight + 16
                        radius: 8
                        color: root.fillIdle
                        border.width: 1
                        border.color: root.sep

                        ColumnLayout {
                            id: sideFootCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 4

                            Text {
                                text: "IN-USE WALLPAPER"
                                font.family: root.mono
                                font.pixelSize: 9
                                font.bold: true
                                color: root.seal
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.basenameOf(root.wallpaperView.currentWallpaperPath)
                                font.family: root.mono
                                font.pixelSize: 10
                                color: root.ink
                                elide: Text.ElideMiddle
                            }

                            OptionChip {
                                Layout.fillWidth: true
                                label: "Locate Active"
                                iconGlyph: "🎯"
                                onClicked: {
                                    root.wallpaperView.focusActiveWallpaper()
                                    root.showToast("Centered on active wallpaper")
                                }
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; color: root.sep }

            // Right Content Pane (semi-transparent on Layout & Presets so live preset changes show behind it)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: root.activePage === "presets"
                    ? Qt.rgba(0.05, 0.05, 0.07, 0.30)
                    : NexaUI.NexaColors.surface

                // Header Bar
                RowLayout {
                    id: paneHeader
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: 20 }
                    height: 34

                    Text {
                        Layout.fillWidth: true
                        text: {
                            switch (root.activePage) {
                            case "presets": return "Layout & Presets"
                            case "transitions": return "Transitions & Display Scaling"
                            case "depth3d": return "Depth Sensing & 3D Parallax"
                            case "media": return "Video & Live Media Controls"
                            case "slideshow": return "Wallpaper Slideshow"
                            case "theme": return "Theme Extraction & Cache"
                            default: return "General & Library"
                            }
                        }
                        font.family: root.displayFont
                        font.pixelSize: 20
                        font.weight: Font.Bold
                        color: root.ink
                    }

                    OptionChip {
                        label: "Close"
                        iconGlyph: "󰅖"
                        onClicked: root.close()
                    }
                }

                Rectangle {
                    id: headerRule
                    anchors { top: paneHeader.bottom; left: parent.left; right: parent.right; topMargin: 10; leftMargin: 20; rightMargin: 20 }
                    height: 1
                    color: root.sep
                }

                Flickable {
                    id: paneFlick
                    anchors { top: headerRule.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20; topMargin: 14 }
                    clip: true
                    contentWidth: width
                    contentHeight: pageCol.implicitHeight + 28
                    boundsBehavior: Flickable.StopAtBounds
                    QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

                    NexaUI.NexaSmoothScroll {}

                    ColumnLayout {
                        id: pageCol
                        width: parent.width
                        spacing: 14

                        // =====================================================
                        // PAGE 1: GENERAL & LIBRARY
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "general"

                            SettingsBox {
                                titleText: "Currently Applied Wallpapers"
                                descText: "Active Desktop & Lock Screen wallpapers tracked by nexad"

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3

                                        Text {
                                            text: "Desktop: " + root.basenameOf(root.wallpaperView.currentWallpaperPath)
                                            font.family: root.mono
                                            font.pixelSize: 11
                                            color: root.ink
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: "Lock Screen: " + root.basenameOf(root.wallpaperView.currentLockWallpaperPath || root.wallpaperView.currentWallpaperPath)
                                            font.family: root.mono
                                            font.pixelSize: 11
                                            color: root.sumi
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }
                                    }

                                    OptionChip {
                                        label: "Jump to Active"
                                        iconGlyph: "󰋩"
                                        active: true
                                        onClicked: {
                                            root.wallpaperView.focusActiveWallpaper()
                                            root.close()
                                        }
                                    }
                                }
                            }

                            SettingsBox {
                                titleText: "View Mode & Default Target"
                                descText: "Configure picker layout mode, apply destination, and default sort order"

                                Text { text: "PICKER VIEW MODE"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    OptionChip {
                                        label: "Carousel Strip"
                                        iconGlyph: "󰕰"
                                        active: root.wallpaperView.viewMode === "carousel"
                                        onClicked: root.wallpaperView.setViewMode("carousel")
                                    }
                                    OptionChip {
                                        label: "Gallery Grid"
                                        iconGlyph: "grid"
                                        active: root.wallpaperView.viewMode === "grid"
                                        onClicked: root.wallpaperView.setViewMode("grid")
                                    }
                                }

                                Text { text: "DEFAULT APPLY TARGET"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["Background", "Lock Screen", "Both"]
                                        delegate: OptionChip {
                                            required property string modelData
                                            label: modelData
                                            active: root.wallpaperView.applyTarget === modelData
                                            onClicked: {
                                                root.wallpaperView.applyTarget = modelData
                                                root.wallpaperView.focusActiveWallpaper()
                                            }
                                        }
                                    }
                                }

                                Text { text: "DEFAULT SORT ORDER"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["Newest", "Oldest", "Name", "Size"]
                                        delegate: OptionChip {
                                            required property string modelData
                                            label: modelData
                                            active: (root.eng.default_sort || root.wallpaperView.sortMode) === modelData
                                            onClicked: {
                                                root.wallpaperView.updateEngineSettings({ default_sort: modelData })
                                                root.showToast("Default sort: " + modelData)
                                            }
                                        }
                                    }
                                }
                            }

                            SettingsBox {
                                titleText: "Picker & Folder Scanning Behavior"
                                descText: "Control automatic centering, window behavior, and subfolder discovery"

                                ToggleLine {
                                    label: "Focus Active Wallpaper When Opening Picker"
                                    sublabel: "Automatically centers the current view on your in-use wallpaper every time you open Wallpapers"
                                    checked: root.eng.jump_to_active_on_open !== false
                                    onToggled: next => {
                                        root.wallpaperView.updateEngineSettings({ jump_to_active_on_open: next })
                                        root.showToast(next ? "Auto-focus on open enabled" : "Auto-focus on open disabled")
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                ToggleLine {
                                    label: "Close Picker Automatically After Applying"
                                    sublabel: "Turn off to stay inside the picker and test multiple wallpapers back-to-back"
                                    checked: root.eng.close_on_apply !== false
                                    onToggled: next => {
                                        root.wallpaperView.updateEngineSettings({ close_on_apply: next })
                                        root.showToast(next ? "Picker will close on apply" : "Picker stays open on apply")
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                ToggleLine {
                                    label: "Scan Subfolders Recursively"
                                    sublabel: "Index organized subdirectories inside ~/Pictures/Wallpapers automatically"
                                    checked: root.eng.recursive_scan !== false
                                    onToggled: next => {
                                        root.wallpaperView.updateEngineSettings({ recursive_scan: next })
                                        root.showToast(next ? "Recursive subfolder scan enabled" : "Top-level folder scan only")
                                    }
                                }
                            }

                            SettingsBox {
                                titleText: "Active Library Folder"
                                descText: "Switch between your entire wallpaper library or a specific subfolder"

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: root.wallpaperView.availableFolders
                                        delegate: OptionChip {
                                            required property var modelData
                                            readonly property bool isRoot: modelData.label === "All Wallpapers"
                                            label: modelData.label
                                            iconGlyph: "󰉋"
                                            active: isRoot
                                                ? root.wallpaperView.currentFolder.length === 0
                                                : root.wallpaperView.currentFolder === modelData.path
                                            onClicked: {
                                                root.wallpaperView.userSelectedFolder = true
                                                root.wallpaperView.currentFolder = isRoot ? "" : modelData.path
                                                root.wallpaperView.reload()
                                                root.showToast("Folder: " + modelData.label)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 2: LAYOUT & PRESETS (Live Transparent Preview)
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "presets"

                            SettingsBox {
                                titleText: "Wallpaper View Presets"
                                descText: "All 9 presets use virtualized ring-buffer pools to scroll thousands of wallpapers smoothly."

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { id: "nexa",       label: "Nexa Default", desc: "Signature 3D slanted coverflow carousel (-0.35 skew)" },
                                            { id: "slices",     label: "Slices",       desc: "Wide focused center hero with skewed side slices" },
                                            { id: "depth",      label: "Depth",        desc: "3D perspective depth stack with receding side cards" },
                                            { id: "hex",        label: "Geometric",    desc: "Honeycomb hexagonal matrix with curved arc pull" },
                                            { id: "wall",       label: "Wall",         desc: "5-column high-density gallery grid wall" },
                                            { id: "sandy",      label: "Sandy",        desc: "16:9 spotlight stage above a curved pill filmstrip" },
                                            { id: "hand",       label: "Card Hand",    desc: "Fanned playing-card arc with per-card spring tilt" },
                                            { id: "collection", label: "Collection",   desc: "Vertical receding deck stack" },
                                            { id: "duel",       label: "Duel",         desc: "Two-up wide parallelogram comparison strip" }
                                        ]
                                        delegate: OptionChip {
                                            required property var modelData
                                            label: modelData.label
                                            active: root.wallpaperView.layoutPreset === modelData.id
                                            onClicked: root.wallpaperView.setLayoutPreset(modelData.id)
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: {
                                        switch (root.wallpaperView.layoutPreset) {
                                        case "slices": return "Slices: Wide focused center with skewed side slices."
                                        case "depth": return "Depth: Straight 3D depth stack with receding side cards."
                                        case "hex": return "Geometric: Honeycomb hexagonal tiles with viewport column virtualization."
                                        case "wall": return "Wall: Multi-column gallery grid wall."
                                        case "sandy": return "Sandy: Spotlight hero stage with a curved bottom filmstrip."
                                        case "hand": return "Card Hand: Fanned playing-card arc with spring-physics tilt."
                                        case "collection": return "Collection: Layered vertical card deck."
                                        case "duel": return "Duel: Two-up wide comparison layout."
                                        default: return "Nexa Default: Signature 3D slanted coverflow carousel."
                                        }
                                    }
                                    font.family: root.mono
                                    font.pixelSize: 11
                                    color: root.seal
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 3: TRANSITIONS & DISPLAY SCALING
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "transitions"

                            SettingsBox {
                                titleText: "Monitor Output & Scaling Fit"
                                descText: "Choose which display receives wallpapers and how aspect ratios are fitted via skwd-paper-v2"

                                Text { text: "TARGET DISPLAY OUTPUT"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6

                                    OptionChip {
                                        label: "All Monitors (*)"
                                        iconGlyph: "󰍹"
                                        active: (root.eng.monitor_target || "*") === "*"
                                        onClicked: {
                                            root.wallpaperView.updateEngineSettings({ monitor_target: "*" })
                                            root.showToast("Target monitor: All Monitors")
                                        }
                                    }

                                    Repeater {
                                        model: root.wallpaperView.availableMonitors
                                        delegate: OptionChip {
                                            required property string modelData
                                            label: modelData
                                            iconGlyph: "󰍹"
                                            active: root.eng.monitor_target === modelData
                                            onClicked: {
                                                root.wallpaperView.updateEngineSettings({ monitor_target: modelData })
                                                root.showToast("Target monitor: " + modelData)
                                            }
                                        }
                                    }
                                }

                                Text { text: "SCALING / FIT MODE"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: [
                                            { id: "fill",    label: "Fill (Crop)" },
                                            { id: "fit",     label: "Fit (Contain)" },
                                            { id: "stretch", label: "Stretch" },
                                            { id: "center",  label: "Center" },
                                            { id: "tile",    label: "Tile" },
                                            { id: "span",    label: "Span Displays" }
                                        ]
                                        delegate: OptionChip {
                                            required property var modelData
                                            label: modelData.label
                                            active: (root.eng.fill_mode || "fill") === modelData.id
                                            onClicked: {
                                                root.wallpaperView.updateEngineSettings({ fill_mode: modelData.id })
                                                root.showToast("Scaling mode: " + modelData.label)
                                            }
                                        }
                                    }
                                }
                            }

                            SettingsBox {
                                titleText: "GPU Transition Effect & Duration"
                                descText: "Powered by skwd-paper Vulkan transition shaders"

                                Text { text: "TRANSITION SPEED"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: [
                                            { ms: 0,    label: "Instant (0ms)" },
                                            { ms: 400,  label: "Fast (400ms)" },
                                            { ms: 950,  label: "Smooth (950ms)" },
                                            { ms: 1600, label: "Cinematic (1.6s)" },
                                            { ms: 2400, label: "Slow (2.4s)" }
                                        ]
                                        delegate: OptionChip {
                                            required property var modelData
                                            label: modelData.label
                                            active: (root.eng.transition_duration_ms !== undefined ? root.eng.transition_duration_ms : 950) === modelData.ms
                                            onClicked: {
                                                root.wallpaperView.updateEngineSettings({ transition_duration_ms: modelData.ms })
                                                root.showToast("Transition duration: " + modelData.label)
                                            }
                                        }
                                    }
                                }

                                Text { text: "GPU TRANSITION SHADER"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: [
                                            { id: "random",           label: "Random (40 Shaders)" },
                                            { id: "none",             label: "None" },
                                            { id: "fade",             label: "Fade" },
                                            { id: "crossfade",        label: "Crossfade" },
                                            { id: "iris",             label: "Iris Circle" },
                                            { id: "pixelate",         label: "Pixelate" },
                                            { id: "glitch",           label: "Glitch" },
                                            { id: "voronoi-shatter",  label: "Voronoi Shatter" },
                                            { id: "heat-melt",        label: "Heat Melt" },
                                            { id: "plasma-flow",      label: "Plasma Flow" },
                                            { id: "ink-splash",       label: "Ink Splash" },
                                            { id: "chromatic-bloom",  label: "Chromatic Bloom" },
                                            { id: "zoom-blur-pull",   label: "Zoom Blur" },
                                            { id: "directional-wipe", label: "Directional Wipe" },
                                            { id: "morph",            label: "Morph" },
                                            { id: "sand-galaxy",      label: "Sand Galaxy" },
                                            { id: "sand-tornado",     label: "Sand Tornado" }
                                        ]
                                        delegate: OptionChip {
                                            required property var modelData
                                            label: modelData.label
                                            active: (root.eng.transition_effect || "random") === modelData.id
                                            onClicked: {
                                                root.wallpaperView.updateEngineSettings({ transition_effect: modelData.id })
                                                root.showToast("Shader: " + modelData.label)
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Preview your chosen transition shader on the desktop right now"
                                        font.family: root.bodyFont
                                        font.pixelSize: 11
                                        color: root.sumi
                                    }
                                    OptionChip {
                                        label: "Test Transition"
                                        iconGlyph: "󰐊"
                                        active: true
                                        onClicked: {
                                            root.wallpaperView.runEngineAction("test-transition")
                                            root.showToast("Triggered transition preview")
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 4: VIDEO & LIVE MEDIA
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "media"

                            SettingsBox {
                                titleText: "Video Wallpaper Audio"
                                descText: "Control mute & audio volume for MP4/WebM/MKV video wallpapers in real time"

                                ToggleLine {
                                    label: "Mute Video Wallpaper Audio"
                                    sublabel: "Silence audio tracks embedded in animated video wallpapers"
                                    checked: root.eng.video_mute !== false
                                    onToggled: next => {
                                        root.wallpaperView.updateEngineSettings({ video_mute: next })
                                        root.showToast(next ? "Video wallpaper muted" : "Video wallpaper audio enabled")
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    opacity: root.eng.video_mute === false ? 1.0 : 0.45

                                    Text { text: "AUDIO VOLUME"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 6
                                        Repeater {
                                            model: [10, 25, 50, 75, 100]
                                            delegate: OptionChip {
                                                required property int modelData
                                                label: modelData + "%"
                                                enabledChip: root.eng.video_mute === false
                                                active: (root.eng.video_volume !== undefined ? root.eng.video_volume : 50) === modelData
                                                onClicked: {
                                                    root.wallpaperView.updateEngineSettings({ video_volume: modelData })
                                                    root.showToast("Video volume: " + modelData + "%")
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            SettingsBox {
                                titleText: "Battery & GPU Playback Optimization"
                                descText: "Automatically freeze animated video/GIF wallpapers when idle or control playback manually"

                                Text { text: "AUTO-PAUSE PLAYBACK WHEN IDLE"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: [
                                            { sec: 0,   label: "Never" },
                                            { sec: 30,  label: "30 sec" },
                                            { sec: 60,  label: "1 min" },
                                            { sec: 120, label: "2 min" },
                                            { sec: 300, label: "5 min" }
                                        ]
                                        delegate: OptionChip {
                                            required property var modelData
                                            label: modelData.label
                                            active: (root.eng.idle_pause_seconds || 0) === modelData.sec
                                            onClicked: {
                                                root.wallpaperView.updateEngineSettings({ idle_pause_seconds: modelData.sec })
                                                root.showToast("Idle video pause: " + modelData.label)
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Manual live wallpaper playback override"
                                        font.family: root.bodyFont
                                        font.pixelSize: 11
                                        color: root.sumi
                                    }
                                    OptionChip {
                                        label: "Pause Live"
                                        iconGlyph: "󰏤"
                                        onClicked: {
                                            root.wallpaperView.runEngineAction("playback", "pause")
                                            root.showToast("Paused live wallpaper playback")
                                        }
                                    }
                                    OptionChip {
                                        label: "Resume Live"
                                        iconGlyph: "󰐊"
                                        active: true
                                        onClicked: {
                                            root.wallpaperView.runEngineAction("playback", "resume")
                                            root.showToast("Resumed live wallpaper playback")
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 5: SLIDESHOW
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "slideshow"

                            SettingsBox {
                                titleText: "Automatic Wallpaper Slideshow"
                                descText: "Cycles wallpapers automatically in the background (pauses automatically while locked)"

                                ToggleLine {
                                    label: "Enable Wallpaper Slideshow"
                                    sublabel: "Activates automatic timed rotation"
                                    checked: root.wallpaperView.slideshowEnabled
                                    onToggled: next => root.wallpaperView.setSlideshowEnabled(next)
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                Text { text: "SLIDESHOW SOURCE"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    OptionChip {
                                        label: "Slideshow Folder"
                                        iconGlyph: "󰉋"
                                        active: (root.wallpaperView.slideshowSource || "slideshow") === "slideshow"
                                        onClicked: {
                                            root.wallpaperView.slideshowSource = "slideshow"
                                            root.wallpaperView.updateSlideshow("source", "slideshow")
                                            root.showToast("Slideshow source: ~/Pictures/Wallpapers/Slideshow")
                                        }
                                    }
                                    OptionChip {
                                        label: "Entire Library"
                                        iconGlyph: "󰸉"
                                        active: root.wallpaperView.slideshowSource === "library"
                                        onClicked: {
                                            root.wallpaperView.slideshowSource = "library"
                                            root.wallpaperView.updateSlideshow("source", "library")
                                            root.showToast("Slideshow source: Entire Library")
                                        }
                                    }
                                }

                                Text { text: "ROTATION ORDER"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    OptionChip {
                                        label: "Shuffle (Random)"
                                        iconGlyph: "󰒟"
                                        active: (root.wallpaperView.slideshowOrder || "shuffle") === "shuffle"
                                        onClicked: {
                                            root.wallpaperView.slideshowOrder = "shuffle"
                                            root.wallpaperView.updateSlideshow("order", "shuffle")
                                        }
                                    }
                                    OptionChip {
                                        label: "Sequential (A–Z)"
                                        iconGlyph: "󰒺"
                                        active: root.wallpaperView.slideshowOrder === "sequential"
                                        onClicked: {
                                            root.wallpaperView.slideshowOrder = "sequential"
                                            root.wallpaperView.updateSlideshow("order", "sequential")
                                        }
                                    }
                                }

                                Text { text: "MEDIA TYPE FILTER"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["All", "Image", "GIF", "Video"]
                                        delegate: OptionChip {
                                            required property string modelData
                                            label: modelData
                                            active: root.wallpaperView.slideshowType.toLowerCase() === modelData.toLowerCase()
                                            onClicked: {
                                                root.wallpaperView.slideshowType = modelData
                                                root.wallpaperView.updateSlideshow("type", modelData)
                                            }
                                        }
                                    }
                                }

                                Text { text: "ROTATION INTERVAL"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["1m", "5m", "10m", "15m", "30m", "1h", "2h"]
                                        delegate: OptionChip {
                                            required property string modelData
                                            label: modelData
                                            active: root.wallpaperView.slideshowInterval === modelData
                                            onClicked: {
                                                root.wallpaperView.slideshowInterval = modelData
                                                root.wallpaperView.updateSlideshow("interval", modelData)
                                            }
                                        }
                                    }
                                }

                                Text { text: "APPLY DESTINATION"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["Background", "Lock Screen", "Both"]
                                        delegate: OptionChip {
                                            required property string modelData
                                            label: modelData
                                            active: root.wallpaperView.slideshowTarget === modelData
                                            onClicked: {
                                                root.wallpaperView.slideshowTarget = modelData
                                                root.wallpaperView.updateSlideshow("target", modelData)
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    OptionChip {
                                        label: root.wallpaperView.slideshowPaused ? "Resume Timer" : "Pause Timer"
                                        iconGlyph: root.wallpaperView.slideshowPaused ? "󰐊" : "󰏤"
                                        onClicked: {
                                            const nextPaused = !root.wallpaperView.slideshowPaused
                                            root.wallpaperView.slideshowPaused = nextPaused
                                            root.wallpaperView.updateSlideshow("paused", nextPaused)
                                        }
                                    }

                                    OptionChip {
                                        label: "Next Wallpaper Now"
                                        iconGlyph: "󰒭"
                                        active: true
                                        onClicked: {
                                            root.wallpaperView.nextSlideshow()
                                            root.showToast("Switched to next slideshow wallpaper")
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 6: THEME EXTRACTION & CACHE
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "theme"

                            SettingsBox {
                                titleText: "Material You Theme Integration"
                                descText: "Control how applying a wallpaper updates your desktop color palette"

                                ToggleLine {
                                    label: "Auto-Extract Theme Colors on Wallpaper Change"
                                    sublabel: "Disable if you want to keep a fixed UI color palette when switching wallpapers"
                                    checked: root.eng.auto_theme !== false
                                    onToggled: next => {
                                        root.wallpaperView.updateEngineSettings({ auto_theme: next })
                                        root.showToast(next ? "Auto-theme extraction enabled" : "Auto-theme extraction paused")
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                Text { text: "COLOR SCHEME MODE"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    OptionChip {
                                        label: "Dark Mode"
                                        iconGlyph: "󰖔"
                                        active: root.wallpaperView.themeMode === "dark"
                                        onClicked: root.wallpaperView.setThemeStyleAndMode(root.wallpaperView.themeStyle, "dark")
                                    }
                                    OptionChip {
                                        label: "Light Mode"
                                        iconGlyph: "󰖨"
                                        active: root.wallpaperView.themeMode === "light"
                                        onClicked: root.wallpaperView.setThemeStyleAndMode(root.wallpaperView.themeStyle, "light")
                                    }
                                }

                                Text { text: "PALETTE EXTRACTION STYLE"; font.family: root.mono; font.pixelSize: 10; font.bold: true; color: root.sumi }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    OptionChip {
                                        label: "Full Wallpaper Spectrum"
                                        iconGlyph: "󰸉"
                                        active: root.wallpaperView.themeStyle !== "wallpaperAccents"
                                        onClicked: root.wallpaperView.setThemeStyleAndMode("wallpaperFull", root.wallpaperView.themeMode)
                                    }
                                    OptionChip {
                                        label: "Wallpaper Accents Only"
                                        iconGlyph: "󰔎"
                                        active: root.wallpaperView.themeStyle === "wallpaperAccents"
                                        onClicked: root.wallpaperView.setThemeStyleAndMode("wallpaperAccents", root.wallpaperView.themeMode)
                                    }
                                }
                            }

                            SettingsBox {
                                titleText: "Rust Index, Thumbnail & Proxy Cache"
                                descText: "Persistent index_v2.json + background 640p JPEG/VAAPI cache for instant 10,000+ file loading"

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 18

                                    ColumnLayout {
                                        spacing: 2
                                        Text { text: "INDEXED IN VIEW"; font.family: root.mono; font.pixelSize: 9; color: root.sumi }
                                        Text { text: String(root.wallpaperView.rawWallpapers.length) + " files"; font.family: root.mono; font.pixelSize: 13; font.bold: true; color: root.seal }
                                    }

                                    ColumnLayout {
                                        spacing: 2
                                        Text { text: "CACHED ASSETS"; font.family: root.mono; font.pixelSize: 9; color: root.sumi }
                                        Text { text: String(root.wallpaperView.cacheStats.cached_files || 0) + " files"; font.family: root.mono; font.pixelSize: 13; font.bold: true; color: root.ink }
                                    }

                                    ColumnLayout {
                                        spacing: 2
                                        Text { text: "CACHE DISK SIZE"; font.family: root.mono; font.pixelSize: 9; color: root.sumi }
                                        Text { text: root.wallpaperView.cacheStats.cache_formatted || "0 B"; font.family: root.mono; font.pixelSize: 13; font.bold: true; color: root.ink }
                                    }

                                    Item { Layout.fillWidth: true }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    OptionChip {
                                        label: "Build All Thumbnails"
                                        iconGlyph: "󰋩"
                                        active: true
                                        onClicked: {
                                            root.wallpaperView.runEngineAction("build-thumbs")
                                            root.showToast("Background thumbnail builder started")
                                        }
                                    }

                                    OptionChip {
                                        label: "Rescan Library"
                                        iconGlyph: "󰑐"
                                        onClicked: {
                                            root.wallpaperView.refreshWallpapers()
                                            root.showToast("Library index refreshed")
                                        }
                                    }

                                    OptionChip {
                                        label: "Clear Cache & Rebuild"
                                        iconGlyph: "󰩺"
                                        onClicked: {
                                            root.wallpaperView.runEngineAction("clear-cache")
                                            root.showToast("Cleared cache & triggered fresh index")
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 7: DEPTH SENSING & 3D CURSOR PARALLAX
                        // =====================================================
                        DepthMod.DepthSettingsPage {
                            visible: root.activePage === "depth3d"
                            onToastRequested: msg => root.showToast(msg)
                        }
                    }
                }

                // Floating Toast inside Settings Modal
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 16
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: toastRow.implicitWidth + 28
                    height: 32
                    radius: 6
                    color: root.fillHover
                    border.width: 1
                    border.color: root.seal
                    opacity: root.toastShown ? 1.0 : 0.0
                    visible: opacity > 0.01

                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    RowLayout {
                        id: toastRow
                        anchors.centerIn: parent
                        spacing: 7

                        Text {
                            text: "󰄬"
                            font.family: root.iconFont
                            font.pixelSize: 13
                            color: root.seal
                        }

                        Text {
                            text: root.toastText
                            font.family: root.mono
                            font.pixelSize: 11
                            color: root.ink
                        }
                    }
                }
            }
        }
    }
}
