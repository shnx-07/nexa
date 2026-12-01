import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC
import "../../NewNexaUI" as NexaUI

Item {
    id: root
    anchors.fill: parent
    visible: false
    z: 90

    required property var wallpaperView

    property string activePage: "general" // "general" | "presets" | "slideshow" | "theme"

    function open(page) {
        if (page) root.activePage = page
        root.visible = true
    }
    function close() {
        root.visible = false
    }

    // Click-outside catcher (transparent so the live wallpaper scene stays visible!)
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    // Main Settings Window
    Rectangle {
        id: panel
        width: Math.min(parent.width - 80, 960)
        height: Math.min(parent.height - 80, 640)
        anchors.centerIn: parent
        radius: 14
        color: "transparent"
        border.width: 1
        border.color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.borderSubtle, 0.5)
        clip: true

        // Absorb clicks inside panel
        MouseArea { anchors.fill: parent }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Settings Index Sidebar (solid/frosted)
            Rectangle {
                Layout.preferredWidth: 230
                Layout.fillHeight: true
                color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainerLow, 0.94)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    Text {
                        text: "Wallpaper settings"
                        font.family: NexaUI.NexaTypography.familyDisplay || NexaUI.NexaTypography.familyBody
                        font.pixelSize: 16
                        font.weight: Font.Bold
                        color: NexaUI.NexaColors.text
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Configure view type, display presets, slideshow source, and theme."
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 11
                        color: NexaUI.NexaColors.mutedText
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                    Repeater {
                        model: [
                            { id: "general",   label: "General" },
                            { id: "presets",   label: "Layout & presets" },
                            { id: "slideshow", label: "Slideshow" },
                            { id: "theme",     label: "Theme & apply" }
                        ]
                        delegate: Rectangle {
                            id: navItem
                            required property var modelData
                            readonly property bool active: root.activePage === modelData.id
                            Layout.fillWidth: true
                            height: 36
                            radius: 8
                            color: active
                                ? NexaUI.NexaColors.primary
                                : (navMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent")

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                text: navItem.modelData.label
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.weight: navItem.active ? Font.Bold : Font.Medium
                                color: navItem.active ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activePage = navItem.modelData.id
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; color: NexaUI.NexaColors.borderSubtle }

            // Right Content Pane (transparent ONLY on Layout & presets so live preset changes show behind it)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: root.activePage === "presets" ? Qt.rgba(0.05, 0.05, 0.07, 0.28) : NexaUI.NexaColors.surface

                // Header Bar
                RowLayout {
                    id: paneHeader
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: 24 }
                    height: 36

                    Text {
                        Layout.fillWidth: true
                        text: root.activePage === "general" ? "General"
                            : root.activePage === "presets" ? "Layout & presets"
                            : root.activePage === "slideshow" ? "Slideshow"
                            : "Theme & apply"
                        font.family: NexaUI.NexaTypography.familyDisplay || NexaUI.NexaTypography.familyBody
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: NexaUI.NexaColors.text
                    }

                    NexaUI.NexaButton {
                        text: "×"
                        customHeight: 30
                        implicitWidth: 32
                        variant: "outline"
                        onClicked: root.close()
                    }
                }

                Rectangle {
                    id: headerRule
                    anchors { top: paneHeader.bottom; left: parent.left; right: parent.right; topMargin: 12; leftMargin: 24; rightMargin: 24 }
                    height: 1
                    color: NexaUI.NexaColors.borderSubtle
                }

                Flickable {
                    anchors { top: headerRule.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: 24; topMargin: 16 }
                    clip: true
                    contentWidth: width
                    contentHeight: pageCol.implicitHeight + 24
                    boundsBehavior: Flickable.StopAtBounds
                    QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: pageCol
                        width: parent.width
                        spacing: 18

                        // =====================================================
                        // PAGE 1: GENERAL
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 16
                            visible: root.activePage === "general"

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: "View type"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                                Text { text: "Applies to both normal Wallpapers and Slideshow mode."; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                RowLayout {
                                    spacing: 8
                                    NexaUI.NexaButton {
                                        text: "Carousel"
                                        customHeight: 32
                                        variant: root.wallpaperView.viewMode === "carousel" ? "filled" : "outline"
                                        onClicked: root.wallpaperView.setViewMode("carousel")
                                    }
                                    NexaUI.NexaButton {
                                        text: "Grid"
                                        customHeight: 32
                                        variant: root.wallpaperView.viewMode === "grid" ? "filled" : "outline"
                                        onClicked: root.wallpaperView.setViewMode("grid")
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: "Apply target"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                                Text { text: "Where selected wallpapers are applied."; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                RowLayout {
                                    spacing: 8
                                    Repeater {
                                        model: ["Background", "LockScreen", "Both"]
                                        delegate: NexaUI.NexaButton {
                                            required property string modelData
                                            text: modelData
                                            customHeight: 32
                                            variant: root.wallpaperView.applyTarget === modelData ? "filled" : "outline"
                                            onClicked: root.wallpaperView.applyTarget = modelData
                                        }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                            RowLayout {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: "Refresh wallpaper library"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                                    Text { text: "Rescan wallpaper and slideshow folders"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                }
                                NexaUI.NexaButton {
                                    text: "Refresh"
                                    customHeight: 32
                                    variant: "outline"
                                    onClicked: root.wallpaperView.refreshWallpapers()
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 2: LAYOUT & PRESETS (8 Ryoku-inspired presets)
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "presets"

                            Text { text: "Display mode"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                            Text { text: "Choose how wallpaper cards are arranged in the picker (computed by nexad)."; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "nexa",       label: "Nexa Default", desc: "Nexa's signature 3D slanted coverflow carousel" },
                                        { id: "slices",     label: "Slices",       desc: "Wide focused center with skewed side slices" },
                                        { id: "depth",      label: "Depth",        desc: "Straight 3D depth stack with receding side cards" },
                                        { id: "hex",        label: "Geometric",    desc: "Sharp chamfered cards with steeper skew" },
                                        { id: "wall",       label: "Wall",         desc: "Multi-column gallery grid wall" },
                                        { id: "sandy",      label: "Sandy",        desc: "Softly curved wave arc across the strip" },
                                        { id: "hand",       label: "Card hand",    desc: "Fanned playing-card arc with per-card tilt" },
                                        { id: "collection", label: "Collection",   desc: "Large hero spotlight with compact side strip" },
                                        { id: "duel",       label: "Duel",         desc: "Two-up wide comparison layout" }
                                    ]
                                    delegate: NexaUI.NexaButton {
                                        required property var modelData
                                        text: modelData.label
                                        customHeight: 34
                                        variant: root.wallpaperView.layoutPreset === modelData.id ? "filled" : "outline"
                                        onClicked: root.wallpaperView.setLayoutPreset(modelData.id)
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: presetDescText.implicitHeight + 20
                                radius: 8
                                color: NexaUI.NexaColors.surfaceContainerLow
                                border.width: 1
                                border.color: NexaUI.NexaColors.borderSubtle

                                Text {
                                    id: presetDescText
                                    anchors { fill: parent; margins: 10 }
                                    wrapMode: Text.WordWrap
                                    text: {
                                        switch (root.wallpaperView.layoutPreset) {
                                        case "slices": return "Slices: Wide focused center with skewed side slices."
                                        case "depth": return "Depth: Straight 3D depth stack with receding side cards."
                                        case "hex": return "Geometric: Sharp chamfered cards with steeper skew."
                                        case "wall": return "Wall: Multi-column gallery grid wall."
                                        case "sandy": return "Sandy: Softly curved wave arc across the strip."
                                        case "hand": return "Card hand: Fanned playing-card arc with per-card tilt."
                                        case "collection": return "Collection: Large hero spotlight with compact side strip."
                                        case "duel": return "Duel: Two-up wide comparison layout."
                                        default: return "Nexa Default: Signature 3D slanted coverflow carousel."
                                        }
                                    }
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 12
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 3: SLIDESHOW
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "slideshow"

                            RowLayout {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: "Slideshow mode"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                                    Text { text: "When enabled, only wallpapers from ~/Pictures/Wallpapers/Slideshow are shown."; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                }
                                NexaUI.NexaToggle {
                                    checked: root.wallpaperView.slideshowEnabled
                                    onToggled: v => root.wallpaperView.setSlideshowEnabled(v)
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: NexaUI.NexaColors.borderSubtle }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: "Interval"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["5m", "15m", "30m", "1h", "2h"]
                                        delegate: NexaUI.NexaButton {
                                            required property string modelData
                                            text: modelData
                                            customHeight: 30
                                            variant: root.wallpaperView.slideshowInterval === modelData ? "filled" : "outline"
                                            onClicked: root.wallpaperView.updateSlideshow("interval", modelData)
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: "Slideshow target"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                                RowLayout {
                                    spacing: 6
                                    Repeater {
                                        model: ["Background", "LockScreen", "Both"]
                                        delegate: NexaUI.NexaButton {
                                            required property string modelData
                                            text: modelData
                                            customHeight: 30
                                            variant: root.wallpaperView.slideshowTarget === modelData ? "filled" : "outline"
                                            onClicked: root.wallpaperView.updateSlideshow("target", modelData)
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                NexaUI.NexaButton {
                                    text: root.wallpaperView.slideshowPaused ? "Resume Slideshow" : "Pause Slideshow"
                                    customHeight: 32
                                    variant: "outline"
                                    onClicked: root.wallpaperView.updateSlideshow("paused", !root.wallpaperView.slideshowPaused)
                                }
                                NexaUI.NexaButton {
                                    text: "Next Wallpaper Now"
                                    customHeight: 32
                                    variant: "filled"
                                    onClicked: root.wallpaperView.nextSlideshow()
                                }
                            }
                        }

                        // =====================================================
                        // PAGE 4: THEME & APPLY
                        // =====================================================
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            visible: root.activePage === "theme"

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: "Color scheme mode"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 13; font.weight: Font.DemiBold; color: NexaUI.NexaColors.text }
                                RowLayout {
                                    spacing: 8
                                    NexaUI.NexaButton {
                                        text: "Dark"
                                        customHeight: 32
                                        variant: root.wallpaperView.themeMode === "dark" ? "filled" : "outline"
                                        onClicked: root.wallpaperView.setThemeMode("dark")
                                    }
                                    NexaUI.NexaButton {
                                        text: "Light"
                                        customHeight: 32
                                        variant: root.wallpaperView.themeMode === "light" ? "filled" : "outline"
                                        onClicked: root.wallpaperView.setThemeMode("light")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
