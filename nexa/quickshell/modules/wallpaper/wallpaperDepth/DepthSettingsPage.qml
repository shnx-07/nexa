import QtQuick
import QtQuick.Layouts
import "../../../NewNexaUI" as NexaUI
import "." as DepthMod

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 14

    signal toastRequested(string msg)

    property bool showRawDepthPreview: false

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
    readonly property string iconFont: NexaUI.NexaTypography.familyIcon

    function notify(msg) {
        root.toastRequested(msg)
    }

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

    component SettingsBox: Rectangle {
        id: sb
        property string titleText: ""
        property string descText: ""
        default property alias contentItems: boxCol.data

        Layout.fillWidth: true
        implicitHeight: boxOuter.implicitHeight + 26
        radius: 10
        color: root.bg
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

    // ── 0. MASTER MODE & INDEPENDENT DEPTH vs 3D SWITCHES ──
    SettingsBox {
        titleText: "Depth & 3D Master Controls"
        descText: "Independently toggle Image Focus Depth (character / mountain / tree layering) and 3D Cursor-Hover View"

        Text {
            text: "QUICK MODE PRESET"
            font.family: root.mono
            font.pixelSize: 10
            font.bold: true
            color: root.sumi
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            OptionChip {
                label: "Off (Standard 2D)"
                iconGlyph: "󰅖"
                active: !DepthMod.DepthService.depthEnabled && !DepthMod.DepthService.parallaxEnabled
                onClicked: {
                    DepthMod.DepthService.updateConfig({ depthEnabled: false, parallaxEnabled: false })
                    root.notify("Depth & 3D disabled")
                }
            }

            OptionChip {
                label: "Depth Only (No 3D Motion)"
                iconGlyph: "󰆧"
                active: DepthMod.DepthService.depthEnabled && !DepthMod.DepthService.parallaxEnabled
                onClicked: {
                    DepthMod.DepthService.updateConfig({ depthEnabled: true, parallaxEnabled: false })
                    root.notify("Image Depth ON · 3D Motion OFF")
                }
            }

            OptionChip {
                label: "3D Hover Only"
                iconGlyph: "󰗘"
                active: !DepthMod.DepthService.depthEnabled && DepthMod.DepthService.parallaxEnabled
                onClicked: {
                    DepthMod.DepthService.updateConfig({ depthEnabled: false, parallaxEnabled: true })
                    root.notify("3D Hover ON · Widget Depth OFF")
                }
            }

            OptionChip {
                label: "Keep Both (Depth + 3D)"
                iconGlyph: "󰄬"
                active: DepthMod.DepthService.depthEnabled && DepthMod.DepthService.parallaxEnabled
                onClicked: {
                    DepthMod.DepthService.updateConfig({ depthEnabled: true, parallaxEnabled: true })
                    root.notify("Image Depth + 3D Hover enabled")
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Image Depth (ON / OFF)"
            sublabel: "Isolates the main focus of the wallpaper (character, mountain, tree) so widgets sense and layer behind it"
            checked: DepthMod.DepthService.depthEnabled
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ depthEnabled: next })
                root.notify(next ? "Image Depth enabled" : "Image Depth disabled")
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Keep 3D Cursor-Hover View (ON / OFF)"
            sublabel: "Moves only the main character / focal subject in 3D when hovering on the wallpaper (background stays anchored)"
            checked: DepthMod.DepthService.parallaxEnabled
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ parallaxEnabled: next })
                root.notify(next ? "3D Cursor-Hover enabled" : "3D Cursor-Hover disabled (Static Depth kept)")
            }
        }
    }

    // ── 1. LIVE FOCAL SUBJECT & SILHOUETTE INSPECTOR ──
    SettingsBox {
        titleText: "Focal Subject Silhouette & Widget Pockets"
        descText: DepthMod.DepthService.isStaticImage
            ? "CIE L*a*b* focal segmentation isolates the main character / mountain / tree while keeping background at 0%"
            : "Animated GIF/Video active — static depth stands by automatically so live video runs undisturbed"

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Rectangle {
                id: previewFrame
                Layout.preferredWidth: 256
                Layout.preferredHeight: 144
                radius: 8
                color: NexaUI.NexaColors.surfaceContainerLowest
                border.width: 1
                border.color: root.cardBorder
                clip: true

                Image {
                    anchors.fill: parent
                    visible: DepthMod.DepthService.isStaticImage && !root.showRawDepthPreview
                    source: DepthMod.DepthService.wallpaperUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: 512
                }

                Image {
                    anchors.fill: parent
                    visible: DepthMod.DepthService.depthReady && root.showRawDepthPreview
                    source: DepthMod.DepthService.depthPngUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                }

                // Focal Subject Pivot Reticle
                Rectangle {
                    visible: DepthMod.DepthService.depthReady && DepthMod.DepthService.hasDistinctSubject
                    width: 10
                    height: 10
                    radius: 5
                    x: Math.round(DepthMod.DepthService.focusCenterX * previewFrame.width) - 5
                    y: Math.round(DepthMod.DepthService.focusCenterY * previewFrame.height) - 5
                    color: "transparent"
                    border.width: 2
                    border.color: "#ffb84d"
                }

                Repeater {
                    model: DepthMod.DepthService.depthReady ? Math.min(4, DepthMod.DepthService.recommendedZones.length) : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property var zData: DepthMod.DepthService.recommendedZones[index]
                        readonly property bool isHero: zData && zData.role === "hero_occlude"
                        x: zData ? Math.round(zData.xNorm * previewFrame.width) : 0
                        y: zData ? Math.round(zData.yNorm * previewFrame.height) : 0
                        width: zData ? Math.max(24, Math.round(zData.wNorm * previewFrame.width)) : 32
                        height: zData ? Math.max(16, Math.round(zData.hNorm * previewFrame.height)) : 20
                        radius: 4
                        color: isHero ? Qt.rgba(1.0, 0.72, 0.25, 0.22) : NexaUI.NexaColors.alpha(root.seal, 0.20)
                        border.width: 1
                        border.color: isHero ? "#ffb84d" : root.seal
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.margins: 6
                    width: previewTag.implicitWidth + 12
                    height: 20
                    radius: 4
                    color: Qt.rgba(0, 0, 0, 0.75)
                    border.width: 1
                    border.color: root.sep

                    Text {
                        id: previewTag
                        anchors.centerIn: parent
                        text: !DepthMod.DepthService.isStaticImage
                            ? "VIDEO/GIF BYPASS"
                            : (root.showRawDepthPreview ? "FOCAL MASK (CLICK FOR RGB)" : "RGB + ZONES (CLICK FOR MASK)")
                        font.family: root.mono
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: root.ink
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: DepthMod.DepthService.depthReady
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.showRawDepthPreview = !root.showRawDepthPreview
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: !DepthMod.DepthService.isStaticImage
                        ? "Status: Standby (Animated Media Active)"
                        : (DepthMod.DepthService.analyzing
                            ? "Status: Isolating Main Subject in Rust..."
                            : (DepthMod.DepthService.depthReady
                                ? ("Status: Focal Subject Isolated (" + DepthMod.DepthService.lastElapsedMs + " ms)")
                                : "Status: Waiting for static wallpaper"))
                    font.family: root.mono
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: DepthMod.DepthService.depthReady ? root.seal : root.sumi
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                }

                Text {
                    visible: DepthMod.DepthService.depthReady
                    text: "Main Focus Area: " + Math.round(DepthMod.DepthService.subjectCoverage * 100) + "% of frame"
                        + "  ·  " + (DepthMod.DepthService.hasDistinctSubject ? "Distinct Subject Detected" : "Minimal / Abstract")
                    font.family: root.mono
                    font.pixelSize: 10
                    color: root.sumi
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    OptionChip {
                        label: root.showRawDepthPreview ? "Show Wallpaper + Zones" : "Inspect Focal Mask"
                        iconGlyph: "󰆧"
                        active: root.showRawDepthPreview
                        enabledChip: DepthMod.DepthService.depthReady
                        onClicked: root.showRawDepthPreview = !root.showRawDepthPreview
                    }

                    OptionChip {
                        label: "Auto-Place Widgets Around Focus"
                        iconGlyph: "󰕰"
                        active: true
                        enabledChip: DepthMod.DepthService.depthReady
                        onClicked: {
                            const n = DepthMod.DepthService.autoPlaceEnabledWidgets()
                            root.notify(n > 0
                                ? ("Placed " + n + " desktop widget(s) around main focal subject")
                                : "Enable at least one Desktop Widget first in Settings -> Widgets")
                        }
                    }
                }
            }
        }
    }

    // ── 2. 3D FOCAL SUBJECT HOVER SETTINGS ──
    SettingsBox {
        visible: DepthMod.DepthService.parallaxEnabled
        titleText: "3D Character & Focus Hover Tuning"
        descText: "Reacts strictly on exposed wallpaper (never while working inside an application window)"

        Text {
            text: "WHEN 3D REACTS TO CURSOR"
            font.family: root.mono
            font.pixelSize: 10
            font.bold: true
            color: root.sumi
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            OptionChip {
                label: "Hover on Wallpaper (Pause Over Apps)"
                iconGlyph: "󰍽"
                active: DepthMod.DepthService.hoverTriggerMode === "wallpaper-hover"
                onClicked: {
                    DepthMod.DepthService.updateConfig({ hoverTriggerMode: "wallpaper-hover" })
                    root.notify("3D reacts only when cursor hovers exposed wallpaper")
                }
            }

            OptionChip {
                label: "Empty Workspace Only (No Apps Open)"
                iconGlyph: "󰖲"
                active: DepthMod.DepthService.hoverTriggerMode === "empty-only"
                onClicked: {
                    DepthMod.DepthService.updateConfig({ hoverTriggerMode: "empty-only" })
                    root.notify("3D reacts only when zero apps are open on workspace")
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        Text {
            text: "SUBJECT 3D POP-OUT STRENGTH"
            font.family: root.mono
            font.pixelSize: 10
            font.bold: true
            color: root.sumi
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { id: "subtle",   label: "Subtle" },
                    { id: "balanced", label: "Balanced" },
                    { id: "deep",     label: "Deep 3D" },
                    { id: "cinema",   label: "Cinema" }
                ]
                delegate: OptionChip {
                    required property var modelData
                    label: modelData.label
                    active: DepthMod.DepthService.intensityPreset === modelData.id
                    onClicked: {
                        DepthMod.DepthService.updateConfig({ intensityPreset: modelData.id })
                        root.notify("Subject 3D strength: " + modelData.label)
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Subject 3D Swivel Around Focus Center"
            sublabel: "Gently pivots the isolated character / mountain around its focal center without moving the background"
            checked: DepthMod.DepthService.tiltEnabled
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ tiltEnabled: next })
                root.notify(next ? "Subject 3D swivel enabled" : "Subject 3D swivel disabled")
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Subject Rim & Volume Lighting"
            sublabel: "Adds subtle cursor-following 3D normal highlight strictly on the focal subject"
            checked: DepthMod.DepthService.depthSheenEnabled
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ depthSheenEnabled: next })
                root.notify(next ? "Subject volume lighting enabled" : "Subject volume lighting disabled")
            }
        }
    }

    // ── 3. WIDGET DEPTH LAYERING SETTINGS ──
    SettingsBox {
        visible: DepthMod.DepthService.depthEnabled
        titleText: "Widget Focal Depth & Occlusion"
        descText: "Controls how widgets layer behind the main focal subject and sense clean placement areas"

        ToggleLine {
            label: "Tuck Widgets Behind Main Subject"
            sublabel: "Allows the detected character, mountain peak, or tree silhouette to overlap widget edges naturally"
            checked: DepthMod.DepthService.subjectOcclusionEnabled
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ subjectOcclusionEnabled: next })
                root.notify(next ? "Subject occlusion enabled" : "Subject occlusion disabled")
            }
        }

        Text {
            visible: DepthMod.DepthService.subjectOcclusionEnabled
            text: "SUBJECT SILHOUETTE SENSITIVITY"
            font.family: root.mono
            font.pixelSize: 10
            font.bold: true
            color: root.sumi
        }

        Flow {
            visible: DepthMod.DepthService.subjectOcclusionEnabled
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { off: 0.12,  label: "Tight (Core Subject Only)" },
                    { off: 0.0,   label: "Balanced" },
                    { off: -0.10, label: "Expanded Silhouette" }
                ]
                delegate: OptionChip {
                    required property var modelData
                    label: modelData.label
                    active: Math.abs(DepthMod.DepthService.subjectThresholdOffset - modelData.off) < 0.025
                    onClicked: {
                        DepthMod.DepthService.updateConfig({ subjectThresholdOffset: modelData.off })
                        root.notify("Silhouette sensitivity: " + modelData.label)
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Show Focal Guide While Dragging Unlocked Widgets"
            sublabel: "Displays lightweight subject mask & recommended pockets while moving widgets (zero drag lag)"
            checked: DepthMod.DepthService.showDragDepthGuide
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ showDragDepthGuide: next })
                root.notify(next ? "Drag focal guide enabled" : "Drag focal guide disabled")
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Subtle Locked-Widget Parallax Drift"
            sublabel: "Active only when widgets are locked (never interferes while unlocking or moving widgets)"
            checked: DepthMod.DepthService.widgetMultiPlaneParallax
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ widgetMultiPlaneParallax: next })
                root.notify(next ? "Locked-widget parallax enabled" : "Locked-widget parallax disabled")
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.sep }

        ToggleLine {
            label: "Auto-Place Widgets on Wallpaper Change"
            sublabel: "Automatically re-docks enabled widgets around the new wallpaper's main focal subject"
            checked: DepthMod.DepthService.autoAdaptWidgetsOnChange
            onToggled: next => {
                DepthMod.DepthService.updateConfig({ autoAdaptWidgetsOnChange: next })
                root.notify(next ? "Auto-place on wallpaper change enabled" : "Manual widget positions preserved")
            }
        }
    }

    // ── 4. RUST DEPTH CACHE ──
    SettingsBox {
        titleText: "Rust Focal Depth Cache"
        descText: "Cached focal masks in ~/.cache/nexa/wallpaper_depth ("
            + DepthMod.DepthService.cachedEntries + " map(s) · " + DepthMod.DepthService.cachedSizeFormatted + ")"

        Flow {
            Layout.fillWidth: true
            spacing: 8

            OptionChip {
                label: "Re-Analyze Active Wallpaper"
                iconGlyph: "󰑐"
                active: true
                enabledChip: DepthMod.DepthService.isStaticImage && !DepthMod.DepthService.analyzing
                onClicked: {
                    DepthMod.DepthService.triggerAnalyze(true, false)
                    root.notify("Rebuilding focal subject mask in Rust")
                }
            }

            OptionChip {
                label: "Clear Depth Cache"
                iconGlyph: "󰩺"
                onClicked: {
                    DepthMod.DepthService.clearDepthCache()
                    root.notify("Cleared cached focal masks")
                }
            }
        }
    }
}
