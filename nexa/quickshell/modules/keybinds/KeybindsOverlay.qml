import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-keybinds"
    WlrLayershell.keyboardFocus: windowAlive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    focusable: true
    color: "transparent"

    property bool windowAlive: false
    property bool panelOpen: false
    visible: windowAlive

    property var allBinds: []
    property string activeCategory: "All"
    property string filterText: ""

    readonly property string nexadPath:
        Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    readonly property var categoryList: {
        const seen = {}
        const out = ["All"]
        for (let i = 0; i < root.allBinds.length; i++) {
            const c = root.allBinds[i].category || "General"
            if (!seen[c]) {
                seen[c] = true
                out.push(c)
            }
        }
        return out
    }

    readonly property var filteredBinds: {
        const q = root.filterText.trim().toLowerCase()
        const cat = root.activeCategory
        return root.allBinds.filter(item => {
            if (cat !== "All" && item.category !== cat) return false
            if (q.length === 0) return true
            return String(item.keys || "").toLowerCase().includes(q)
                || String(item.action || "").toLowerCase().includes(q)
                || String(item.category || "").toLowerCase().includes(q)
        })
    }

    function _loadBinds() {
        if (Services.NexaDaemon.connected) {
            const ok = Services.NexaDaemon.call(
                "hypr.keybinds",
                null,
                res => {
                    if (Array.isArray(res)) root.allBinds = res
                },
                _err => cliProcess.exec([root.nexadPath, "hypr", "keybinds"])
            )
            if (ok) return
        }
        cliProcess.exec([root.nexadPath, "hypr", "keybinds"])
    }

    Process {
        id: cliProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(this.text)
                    if (Array.isArray(parsed)) root.allBinds = parsed
                } catch (_) {}
            }
        }
    }

    function openOverlay() {
        closeTimer.stop()
        windowAlive = true
        panelOpen = true
        activeCategory = "All"
        filterText = ""
        searchInput.text = ""
        _loadBinds()
        Qt.callLater(() => searchInput.forceActiveFocus())
    }

    function closeOverlay() {
        if (!windowAlive) return
        panelOpen = false
        closeTimer.restart()
    }

    function toggleOverlay() {
        if (panelOpen) closeOverlay()
        else openOverlay()
    }

    Timer {
        id: closeTimer
        interval: NexaUI.NexaMotion.durationFast
        repeat: false
        onTriggered: root.windowAlive = false
    }

    Rectangle {
        anchors.fill: parent
        color: NexaUI.NexaOptics.glassMode ? Qt.rgba(0, 0, 0, 0.28) : NexaUI.NexaColors.scrim
        opacity: root.panelOpen ? (NexaUI.NexaOptics.glassMode ? 0.55 : 0.65) : 0.0
        Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeOverlay()
        }
    }

    NexaUI.NexaShadow {
        targetItem: card
        elevation: 3
        spread: 0.14
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(960, parent.width - 64)
        height: Math.min(680, parent.height - 80)
        radius: NexaUI.NexaTokens.nexaRounding > 0 ? NexaUI.NexaTokens.nexaRounding : NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surfaceContainerLow
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.activeBorder
        clip: true
        opacity: root.panelOpen ? 1.0 : 0.0
        scale: root.panelOpen ? 1.0 : 0.95

        Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }
        Behavior on scale { NumberAnimation { duration: NexaUI.NexaMotion.durationNormal; easing.type: NexaUI.NexaMotion.emphasizedEasing } }

        NexaUI.NexaShaderSubstrate {
            anchors.fill: parent
            radius: card.radius
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            // Header + Search Bar
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Text {
                    text: "󰌌"
                    color: NexaUI.NexaColors.primary
                    font.family: NexaUI.NexaTypography.familyIcon
                    font.pixelSize: 22
                }

                ColumnLayout {
                    spacing: 1
                    Text {
                        text: "NEXA Keybindings"
                        color: NexaUI.NexaColors.text
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "Live from ~/.config/hypr/config/binds.lua"
                        color: NexaUI.NexaColors.mutedText
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    Layout.preferredWidth: 320
                    Layout.preferredHeight: 38
                    radius: NexaUI.NexaTokens.radiusMd
                    color: NexaUI.NexaColors.surfaceContainer
                    border.width: searchInput.activeFocus ? NexaUI.NexaTokens.borderMedium : NexaUI.NexaTokens.borderThin
                    border.color: searchInput.activeFocus ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        Text {
                            text: "󰍉"
                            color: NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 15
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            focus: true
                            color: NexaUI.NexaColors.text
                            selectionColor: NexaUI.NexaColors.primary
                            selectedTextColor: NexaUI.NexaColors.onPrimary
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 13
                            clip: true
                            onTextChanged: root.filterText = text
                            Keys.onEscapePressed: event => {
                                event.accepted = true
                                if (searchInput.text.length > 0) searchInput.text = ""
                                else root.closeOverlay()
                            }
                            Keys.onDownPressed: bindsGrid.flick(0, -320)
                            Keys.onUpPressed: bindsGrid.flick(0, 320)

                            Text {
                                anchors.fill: parent
                                visible: searchInput.text.length === 0
                                text: "Filter shortcuts or actions..."
                                color: NexaUI.NexaColors.mutedText
                                verticalAlignment: Text.AlignVCenter
                                font: searchInput.font
                            }
                        }
                    }
                }
            }

            // Category Pills
            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                contentWidth: catRow.implicitWidth
                contentHeight: height
                interactive: contentWidth > width
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Row {
                    id: catRow
                    spacing: 6
                    height: parent.height

                    Repeater {
                        model: root.categoryList
                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool active: root.activeCategory === modelData
                            implicitWidth: catLabel.implicitWidth + 20
                            implicitHeight: 32
                            radius: NexaUI.NexaTokens.nexaRounding === 0 ? 0 : 16
                            color: active
                                ? NexaUI.NexaColors.primary
                                : (catMouse.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainer)
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                            Text {
                                id: catLabel
                                anchors.centerIn: parent
                                text: modelData
                                color: active ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                font.weight: active ? Font.DemiBold : Font.Medium
                            }

                            MouseArea {
                                id: catMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activeCategory = modelData
                            }
                        }
                    }
                }
            }

            // 2-Column Shortcut Cards Grid
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: NexaUI.NexaTokens.radiusMd
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border
                clip: true

                GridView {
                    id: bindsGrid
                    anchors.fill: parent
                    anchors.margins: 10
                    cellWidth: width / 2
                    cellHeight: 56
                    model: root.filteredBinds
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    NexaUI.NexaSmoothScroll {}

                    delegate: Item {
                        required property var modelData
                        width: bindsGrid.cellWidth
                        height: bindsGrid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: NexaUI.NexaTokens.radiusSm
                            color: NexaUI.NexaColors.surfaceContainerLow
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.borderSubtle

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.action || ""
                                        color: NexaUI.NexaColors.text
                                        elide: Text.ElideRight
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.category || ""
                                        color: NexaUI.NexaColors.mutedText
                                        elide: Text.ElideRight
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 10
                                    }
                                }

                                Rectangle {
                                    implicitWidth: keyText.implicitWidth + 16
                                    implicitHeight: 26
                                    radius: 7
                                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.36)

                                    Text {
                                        id: keyText
                                        anchors.centerIn: parent
                                        text: modelData.keys || ""
                                        color: NexaUI.NexaColors.primary
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Footer
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: root.filteredBinds.length + " shortcuts"
                    color: NexaUI.NexaColors.mutedText
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "ESC to close"
                    color: NexaUI.NexaColors.mutedText
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                }
            }
        }
    }
}
