import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import Quickshell
import Quickshell.Io

import "../../NewNexaUI" as NexaUI
import "../../services" as Services

Item {
    id: root

    signal requestClose()
    signal requestOpen()

    property bool loading: false
    property bool framed: false
    property int frameRadius: 0

    // "grid" (4-column modern vertical tiles) | "list" (2-column sleek Raycast rows)
    property string viewMode: "grid"
    readonly property int gridColumns: viewMode === "grid" ? 4 : 2

    // ============================================================
    // DATA & DOCK PIN HELPERS
    // ============================================================

    property var categories: []
    property var visibleApps: []
    property int totalAppCount: 0

    property string selectedCategoryId: "all"
    property string selectedCategoryName: "All"
    property int _searchSeq: 0
    property string pinToastText: ""
    property bool pinToastVisible: false

    readonly property string nexadPath:
        Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    readonly property bool shaderOn: !NexaUI.NexaOptics.powerSavingSuppressed
        && NexaUI.NexaOptics.activeShader !== "off"
        && NexaUI.NexaOptics.activeShader !== "none"
        && NexaUI.NexaOptics.activeShaderFile !== ""

    // Dynamic Matugen tokens: translucent in Glass Transparency / Shader mode, opaque otherwise
    readonly property bool glassOn: NexaUI.NexaOptics.glassMode
    readonly property color canvasBg: (shaderOn || glassOn || framed) ? "transparent" : NexaUI.NexaColors.surface
    readonly property color railBg: shaderOn
        ? NexaUI.NexaColors.alpha(NexaUI.MatugenColors.surfaceContainerLow, 0.35)
        : NexaUI.NexaColors.surfaceContainerLow
    readonly property color pedestalBg: NexaUI.NexaColors.surfaceContainer
    readonly property color fgText: NexaUI.MatugenColors.on_surface
    readonly property color fgMuted: NexaUI.MatugenColors.on_surface_variant
    readonly property color hairline: NexaUI.NexaColors.borderSubtle

    function rad(px) {
        if (!NexaUI || !NexaUI.NexaTokens || NexaUI.NexaTokens.nexaRounding === 0) return 0
        return Math.max(0, Math.round(px * (NexaUI.NexaTokens.nexaRounding / 10.0)))
    }

    Timer {
        id: pinToastTimer
        interval: 1500
        repeat: false
        onTriggered: root.pinToastVisible = false
    }

    function showPinToast(msg) {
        root.pinToastText = msg
        root.pinToastVisible = true
        pinToastTimer.restart()
    }

    function matchedDockPinKey(app) {
        if (!app) return ""
        const pinned = Services.DockConfig.pinnedApps || []
        const cleanId = String(app.id || "").replace(/\.desktop$/i, "")
        const lowId = cleanId.toLowerCase()
        const lowWm = String(app.startup_wm_class || "").toLowerCase()
        const lowName = String(app.name || "").toLowerCase()
        const lastSeg = lowId.includes(".") ? lowId.substring(lowId.lastIndexOf(".") + 1) : lowId

        for (let i = 0; i < pinned.length; i++) {
            const p = String(pinned[i])
            const lp = p.toLowerCase()
            if (lp === lowId || lp === lastSeg || (lowWm && lp === lowWm) || lp === lowName) {
                return p
            }
        }
        return ""
    }

    function isAppPinned(app) {
        return root.matchedDockPinKey(app) !== ""
    }

    function toggleDockPin(app) {
        if (!app) return
        const existing = root.matchedDockPinKey(app)
        if (existing !== "") {
            Services.DockConfig.togglePin(existing)
            root.showPinToast("Unpinned " + app.name + " from Dock")
        } else {
            const cleanId = String(app.id || "").replace(/\.desktop$/i, "")
            Services.DockConfig.togglePin(cleanId)
            root.showPinToast("Pinned " + app.name + " to Dock")
        }
    }

    // ============================================================
    // ACTIVATION & ZERO-FLASH SOCKET LOADING
    // ============================================================

    function focusSearch() {
        searchInput.forceActiveFocus()
    }

    Timer {
        id: focusRetryTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (root.visible && !searchInput.activeFocus) {
                searchInput.forceActiveFocus()
            }
        }
    }

    function _applyLauncherPayload(payload) {
        if (!payload || !Array.isArray(payload.categories)) {
            root.loading = false
            return
        }
        root.categories = payload.categories
        root.totalAppCount = payload.total || (payload.categories[0] ? payload.categories[0].count : 0)
        root.loading = false
        if (searchInput.text.trim().length === 0) {
            root.restoreSelectedCategory()
        }
    }

    function _loadCategories() {
        if (root.categories.length === 0) {
            root.loading = true
        }
        if (Services.NexaDaemon.connected) {
            const ok = Services.NexaDaemon.call(
                "appLauncher.list",
                null,
                res => root._applyLauncherPayload(res),
                _err => listProcess.exec([nexadPath, "appLauncher", "list"])
            )
            if (ok) return
        }
        listProcess.exec([nexadPath, "appLauncher", "list"])
    }

    function activate() {
        selectedCategoryId = "all"
        selectedCategoryName = "All"
        searchInput.text = ""
        if (root.categories.length > 0) {
            root.restoreSelectedCategory()
        }
        root._loadCategories()

        Qt.callLater(focusSearch)
        focusRetryTimer.restart()
    }

    Component.onCompleted: {
        root._loadCategories()
    }

    Connections {
        target: Services.NexaDaemon
        function onConnectedChanged() {
            if (Services.NexaDaemon.connected && root.categories.length === 0) {
                root._loadCategories()
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            activate()
        }
    }

    // ============================================================
    // CATEGORY & APP HELPERS
    // ============================================================

    function categoryIcon(id, name) {
        const key = (id || name || "").toLowerCase()
        switch (key) {
        case "all":         return "󰀻"
        case "frequent":    return "󰓎"
        case "development": return "󰅨"
        case "internet":    return "󰖟"
        case "media":       return "󰐊"
        case "graphics":    return "󰏘"
        case "office":      return "󰈙"
        case "games":       return "󰊗"
        case "system":      return "󰒓"
        case "utilities":   return "󰒑"
        case "education":   return "󰑴"
        case "science":     return "󰙨"
        default:            return "󰘔"
        }
    }

    function appDescription(app) {
        if (!app) return ""
        if (app.generic_name && app.generic_name.length > 0) return app.generic_name
        if (app.comment && app.comment.length > 0) return app.comment
        if (app.category_name) return app.category_name
        return ""
    }

    function selectCategory(category, idx) {
        if (!category) return
        searchDebounce.stop()
        if (searchInput.text.length > 0) {
            searchInput.text = ""
        }
        selectedCategoryId = category.id
        selectedCategoryName = category.name
        visibleApps = category.apps || []
        appGrid.currentIndex = 0
        appGrid.positionViewAtBeginning()
        if (idx !== undefined && idx >= 0) {
            categoryList.positionViewAtIndex(idx, ListView.Contain)
        }
        searchInput.forceActiveFocus()
    }

    function cycleCategory(delta) {
        if (!root.categories || root.categories.length === 0) return
        const cur = root.categories.findIndex(c => c.id === root.selectedCategoryId)
        let next = (cur < 0 ? 0 : cur) + delta
        if (next < 0) next = root.categories.length - 1
        if (next >= root.categories.length) next = 0
        selectCategory(root.categories[next], next)
    }

    function restoreSelectedCategory() {
        if (!categories || categories.length === 0) {
            visibleApps = []
            return
        }
        for (let i = 0; i < categories.length; ++i) {
            const category = categories[i]
            if (category.id === selectedCategoryId) {
                selectedCategoryName = category.name
                visibleApps = category.apps || []
                appGrid.currentIndex = 0
                appGrid.positionViewAtBeginning()
                return
            }
        }
        selectedCategoryId = "all"
        selectedCategoryName = "All"
        visibleApps = categories[0].apps || []
        appGrid.currentIndex = 0
        appGrid.positionViewAtBeginning()
    }

    // ============================================================
    // SEARCH & LAUNCH
    // ============================================================

    function requestSearch(query) {
        const trimmed = query.trim()
        const seq = ++root._searchSeq
        if (trimmed.length === 0) {
            restoreSelectedCategory()
            loading = false
            return
        }

        if (Services.NexaDaemon.connected) {
            const ok = Services.NexaDaemon.call(
                "appLauncher.search",
                { query: trimmed },
                payload => {
                    if (seq !== root._searchSeq) return
                    root.loading = false
                    if (searchInput.text.trim().length === 0) {
                        root.restoreSelectedCategory()
                    } else {
                        root.visibleApps = (payload && payload.results) ? payload.results : []
                        appGrid.currentIndex = 0
                        appGrid.positionViewAtBeginning()
                    }
                },
                _err => {
                    if (seq !== root._searchSeq) return
                    searchProcess.exec([nexadPath, "appLauncher", "search", trimmed])
                }
            )
            if (ok) return
        }

        loading = true
        searchProcess.exec([nexadPath, "appLauncher", "search", trimmed])
    }

    function launchApplication(app) {
        if (!app || !app.id) return
        const appId = String(app.id)
        if (!Services.NexaDaemon.connected || !Services.NexaDaemon.call(
            "appLauncher.launch",
            { id: appId },
            () => Qt.callLater(root._loadCategories),
            () => Quickshell.execDetached([nexadPath, "appLauncher", "launch", appId])
        )) {
            Quickshell.execDetached([nexadPath, "appLauncher", "launch", appId])
        }
        root.requestClose()
    }

    // ============================================================
    // FALLBACK CLI PROCESSES
    // ============================================================

    Process {
        id: listProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(this.text)
                    root._applyLauncherPayload(payload)
                } catch (error) {
                    root.categories = []
                    root.visibleApps = []
                    root.loading = false
                }
            }
        }
    }

    Process {
        id: searchProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(this.text)
                    if (searchInput.text.trim().length === 0) {
                        root.restoreSelectedCategory()
                    } else {
                        root.visibleApps = payload.results || []
                        appGrid.currentIndex = 0
                        appGrid.positionViewAtBeginning()
                    }
                } catch (error) {
                    root.visibleApps = []
                }
                root.loading = false
            }
        }
    }

    Timer {
        id: searchDebounce
        interval: Services.NexaDaemon.connected ? 10 : 90
        repeat: false
        onTriggered: root.requestSearch(searchInput.text)
    }

    // ============================================================
    // MODERN BORDERLESS TWO-PANE UI
    // ============================================================

    Rectangle {
        anchors.fill: parent
        radius: root.frameRadius
        color: root.canvasBg

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // =====================================================
            // 1. HERO SPOTLIGHT SEARCH HEADER
            // =====================================================

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 60

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    spacing: 12

                    // Soft tinted search glyph badge
                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        radius: root.rad(10)
                        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.12)

                        Text {
                            anchors.centerIn: parent
                            text: "󰍉"
                            color: NexaUI.NexaColors.primary
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 17
                        }
                    }

                    // Clean borderless Spotlight input
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: searchInput.text.length === 0
                            text: root.totalAppCount > 0
                                ? "Search " + root.totalAppCount + " applications..."
                                : "Search applications..."
                            color: NexaUI.NexaColors.alpha(root.fgMuted, 0.78)
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 15
                            font.weight: Font.Normal
                        }

                        TextInput {
                            id: searchInput
                            anchors.fill: parent
                            focus: true
                            verticalAlignment: Text.AlignVCenter
                            color: root.fgText
                            selectionColor: NexaUI.NexaColors.primary
                            selectedTextColor: NexaUI.NexaColors.onPrimary
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            clip: true

                            onTextChanged: searchDebounce.restart()

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Tab) {
                                    event.accepted = true
                                    root.cycleCategory(1)
                                    return
                                }
                                if (event.key === Qt.Key_Backtab) {
                                    event.accepted = true
                                    root.cycleCategory(-1)
                                    return
                                }
                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_G) {
                                    event.accepted = true
                                    root.viewMode = (root.viewMode === "grid") ? "list" : "grid"
                                    return
                                }
                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) {
                                    event.accepted = true
                                    if (appGrid.currentIndex >= 0 && appGrid.currentIndex < root.visibleApps.length) {
                                        root.toggleDockPin(root.visibleApps[appGrid.currentIndex])
                                    }
                                    return
                                }
                                if (event.key === Qt.Key_Escape) {
                                    event.accepted = true
                                    if (searchInput.text.length > 0) searchInput.text = ""
                                    else root.requestClose()
                                    return
                                }
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    event.accepted = true
                                    if (appGrid.currentIndex >= 0 && appGrid.currentIndex < root.visibleApps.length) {
                                        root.launchApplication(root.visibleApps[appGrid.currentIndex])
                                    }
                                    return
                                }
                                if (event.key === Qt.Key_Right) {
                                    if (searchInput.text.length === 0 || searchInput.cursorPosition === searchInput.text.length) {
                                        if (appGrid.count > 0) {
                                            event.accepted = true
                                            appGrid.currentIndex = Math.min(appGrid.count - 1, appGrid.currentIndex + 1)
                                            appGrid.positionViewAtIndex(appGrid.currentIndex, GridView.Contain)
                                        }
                                    }
                                    return
                                }
                                if (event.key === Qt.Key_Left) {
                                    if (searchInput.text.length === 0) {
                                        if (appGrid.count > 0) {
                                            event.accepted = true
                                            appGrid.currentIndex = Math.max(0, appGrid.currentIndex - 1)
                                            appGrid.positionViewAtIndex(appGrid.currentIndex, GridView.Contain)
                                        }
                                    }
                                    return
                                }
                                if (event.key === Qt.Key_Down) {
                                    event.accepted = true
                                    if (appGrid.count > 0) {
                                        appGrid.currentIndex = Math.min(appGrid.count - 1, appGrid.currentIndex + root.gridColumns)
                                        appGrid.positionViewAtIndex(appGrid.currentIndex, GridView.Contain)
                                    }
                                    return
                                }
                                if (event.key === Qt.Key_Up) {
                                    event.accepted = true
                                    if (appGrid.count > 0) {
                                        appGrid.currentIndex = Math.max(0, appGrid.currentIndex - root.gridColumns)
                                        appGrid.positionViewAtIndex(appGrid.currentIndex, GridView.Contain)
                                    }
                                    return
                                }
                            }
                        }
                    }

                    // Clear query chip
                    Rectangle {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        radius: root.rad(13)
                        visible: searchInput.text.length > 0
                        color: clearMouse.containsMouse
                            ? NexaUI.NexaColors.alpha(root.fgText, 0.10)
                            : NexaUI.NexaColors.alpha(root.fgText, 0.05)

                        Text {
                            anchors.centerIn: parent
                            text: "󰅖"
                            color: root.fgMuted
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 13
                        }

                        MouseArea {
                            id: clearMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                searchInput.text = ""
                                searchInput.forceActiveFocus()
                            }
                        }
                    }

                    // Sleek Grid / List View Switcher Pill
                    Rectangle {
                        Layout.preferredWidth: 64
                        Layout.preferredHeight: 30
                        radius: root.rad(9)
                        color: root.railBg
                        border.width: 1
                        border.color: root.hairline

                        Row {
                            anchors.centerIn: parent
                            spacing: 2

                            Rectangle {
                                width: 28
                                height: 24
                                radius: root.rad(7)
                                color: root.viewMode === "grid"
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.18)
                                    : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰕰"
                                    color: root.viewMode === "grid" ? NexaUI.NexaColors.primary : root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 14
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.viewMode = "grid"
                                        searchInput.forceActiveFocus()
                                    }
                                }
                            }

                            Rectangle {
                                width: 28
                                height: 24
                                radius: root.rad(7)
                                color: root.viewMode === "list"
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.18)
                                    : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰉹"
                                    color: root.viewMode === "list" ? NexaUI.NexaColors.primary : root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 14
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.viewMode = "list"
                                        searchInput.forceActiveFocus()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Hairline divider under search header
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: root.hairline
            }

            // =====================================================
            // 2. STUDIO SPLIT BODY: LEFT CATEGORY RAIL + APP CANVAS
            // =====================================================

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // ── LEFT VERTICAL CATEGORY SIDEBAR (Zero clipping) ──
                Rectangle {
                    Layout.preferredWidth: 186
                    Layout.fillHeight: true
                    color: root.railBg

                    ListView {
                        id: categoryList
                        anchors.fill: parent
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 3
                        clip: true
                        model: root.categories
                        boundsBehavior: Flickable.StopAtBounds

                        NexaUI.NexaSmoothScroll {}

                        delegate: Rectangle {
                            id: catRow
                            required property var modelData
                            required property int index

                            readonly property bool active:
                                searchInput.text.trim().length === 0
                                && root.selectedCategoryId === modelData.id

                            width: categoryList.width
                            height: 36
                            radius: root.rad(9)

                            color: active
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                                : (catMouse.containsMouse
                                    ? NexaUI.NexaColors.alpha(root.fgText, 0.05)
                                    : "transparent")

                            Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }

                            // Crisp left accent indicator pill
                            Rectangle {
                                visible: catRow.active
                                width: 3
                                height: 16
                                radius: 1.5
                                anchors.left: parent.left
                                anchors.leftMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                color: NexaUI.NexaColors.primary
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 13
                                anchors.rightMargin: 10
                                spacing: 9

                                Text {
                                    text: root.categoryIcon(modelData.id, modelData.name)
                                    color: catRow.active ? NexaUI.NexaColors.primary : root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 15
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    color: catRow.active ? NexaUI.NexaColors.primary : root.fgText
                                    elide: Text.ElideRight
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: catRow.active ? Font.DemiBold : Font.Medium
                                }

                                // Subtle count badge
                                Rectangle {
                                    implicitWidth: Math.max(20, countText.implicitWidth + 10)
                                    implicitHeight: 18
                                    radius: root.rad(9)
                                    color: catRow.active
                                        ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.18)
                                        : NexaUI.NexaColors.alpha(root.fgText, 0.06)

                                    Text {
                                        id: countText
                                        anchors.centerIn: parent
                                        text: String(modelData.count || (modelData.apps ? modelData.apps.length : 0))
                                        color: catRow.active ? NexaUI.NexaColors.primary : root.fgMuted
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                    }
                                }
                            }

                            MouseArea {
                                id: catMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectCategory(modelData, index)
                            }
                        }
                    }
                }

                // Vertical hairline between sidebar and canvas
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    color: root.hairline
                }

                // ── RIGHT BORDERLESS APPLICATION CANVAS ──
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    GridView {
                        id: appGrid
                        anchors.fill: parent
                        anchors.topMargin: 12
                        anchors.bottomMargin: 12
                        anchors.leftMargin: 14
                        anchors.rightMargin: 16

                        cellWidth: Math.floor(width / root.gridColumns)
                        cellHeight: root.viewMode === "grid" ? 114 : 62

                        model: root.visibleApps
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        flickDeceleration: 1500
                        maximumFlickVelocity: 2500

                        NexaUI.NexaSmoothScroll {}

                        ScrollBar.vertical: ScrollBar {
                            id: gridScrollBar
                            parent: appGrid.parent
                            anchors.right: parent.right
                            anchors.rightMargin: 5
                            anchors.top: parent.top
                            anchors.topMargin: 14
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 14
                            policy: ScrollBar.AsNeeded

                            contentItem: Rectangle {
                                implicitWidth: 3
                                radius: 1.5
                                color: NexaUI.NexaColors.alpha(root.fgText, gridScrollBar.hovered ? 0.42 : 0.16)
                            }
                            background: Item {}
                        }

                        delegate: Item {
                            id: appItem
                            required property var modelData
                            required property int index

                            width: appGrid.cellWidth
                            height: appGrid.cellHeight

                            readonly property bool isSelected: appGrid.currentIndex === index
                            readonly property bool isPinned: root.isAppPinned(modelData)

                            Rectangle {
                                id: tileSurface
                                anchors.fill: parent
                                anchors.margins: root.viewMode === "grid" ? 4 : 3
                                radius: root.rad(12)

                                // Borderless at rest; soft lift on hover; luminous primary tint when selected
                                color: appItem.isSelected
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.13)
                                    : (tileMouse.containsMouse
                                        ? NexaUI.NexaColors.alpha(root.fgText, 0.045)
                                        : "transparent")

                                border.width: appItem.isSelected ? 1.5 : 0
                                border.color: appItem.isSelected
                                    ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.45)
                                    : "transparent"

                                scale: tileMouse.pressed ? 0.97 : 1.0

                                Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }
                                Behavior on scale { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }

                                // ── MODE A: 4-COLUMN MODERN VERTICAL TILE ──
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.topMargin: 10
                                    anchors.bottomMargin: 8
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 6
                                    visible: root.viewMode === "grid"

                                    // Squircle Icon Pedestal
                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: 52
                                        Layout.preferredHeight: 52
                                        radius: root.rad(14)
                                        color: root.pedestalBg
                                        border.width: 1
                                        border.color: appItem.isSelected
                                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.28)
                                            : root.hairline

                                        scale: (tileMouse.containsMouse || appItem.isSelected) ? 1.05 : 1.0
                                        Behavior on scale { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }

                                        Image {
                                            anchors.centerIn: parent
                                            width: 36
                                            height: 36
                                            source: modelData.icon
                                                ? Quickshell.iconPath(modelData.icon, "application-x-executable")
                                                : Quickshell.iconPath("application-x-executable")
                                            sourceSize.width: 64
                                            sourceSize.height: 64
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            smooth: true
                                        }
                                    }

                                    // Centered Title & Muted Tag
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.name || ""
                                            color: root.fgText
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 13
                                            font.weight: appItem.isSelected ? Font.DemiBold : Font.Medium
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.category_name || root.appDescription(modelData)
                                            color: root.fgMuted
                                            opacity: 0.8
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }
                                    }
                                }

                                // Floating Dock Pin Indicator (Grid Mode)
                                Rectangle {
                                    visible: root.viewMode === "grid" && appItem.isPinned
                                    width: 18
                                    height: 18
                                    radius: root.rad(9)
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.topMargin: 6
                                    anchors.rightMargin: 6
                                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)

                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰐃"
                                        color: NexaUI.NexaColors.primary
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 10
                                    }
                                }

                                // ── MODE B: 2-COLUMN SLEEK RAYCAST LIST ROW ──
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 12
                                    visible: root.viewMode === "list"

                                    Rectangle {
                                        Layout.preferredWidth: 40
                                        Layout.preferredHeight: 40
                                        radius: root.rad(10)
                                        color: root.pedestalBg
                                        border.width: 1
                                        border.color: root.hairline

                                        Image {
                                            anchors.centerIn: parent
                                            width: 28
                                            height: 28
                                            source: modelData.icon
                                                ? Quickshell.iconPath(modelData.icon, "application-x-executable")
                                                : Quickshell.iconPath("application-x-executable")
                                            sourceSize.width: 56
                                            sourceSize.height: 56
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            smooth: true
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.name || ""
                                            color: root.fgText
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 14
                                            font.weight: appItem.isSelected ? Font.DemiBold : Font.Medium
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: root.appDescription(modelData)
                                            visible: text.length > 0
                                            color: root.fgMuted
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }
                                    }

                                    Text {
                                        visible: appItem.isPinned
                                        text: "󰐃"
                                        color: NexaUI.NexaColors.primary
                                        opacity: 0.85
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 13
                                    }

                                    Text {
                                        visible: appItem.isSelected
                                        text: "↵"
                                        color: NexaUI.NexaColors.primary
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                    }
                                }

                                MouseArea {
                                    id: tileMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mouse => {
                                        appGrid.currentIndex = appItem.index
                                        if (mouse.button === Qt.RightButton) {
                                            root.toggleDockPin(modelData)
                                        } else {
                                            root.launchApplication(modelData)
                                        }
                                    }
                                }
                            }
                        }

                        // Empty State
                        Column {
                            anchors.centerIn: parent
                            spacing: 8
                            visible: !root.loading && root.visibleApps.length === 0

                            Rectangle {
                                width: 48
                                height: 48
                                radius: root.rad(14)
                                anchors.horizontalCenter: parent.horizontalCenter
                                color: root.railBg

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰍉"
                                    color: root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 22
                                }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: searchInput.text.length > 0 ? "No matching applications" : "No applications"
                                color: root.fgMuted
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 14
                                font.weight: Font.Medium
                            }
                        }
                    }
                }
            }

            // Hairline divider above footer
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: root.hairline
            }

            // =====================================================
            // 3. MINIMALIST KEYCAP STATUS FOOTER
            // =====================================================

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                bottomLeftRadius: root.frameRadius
                bottomRightRadius: root.frameRadius
                color: root.railBg

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 10

                    // Status / Pin Toast
                    Row {
                        spacing: 7

                        Rectangle {
                            width: 6
                            height: 6
                            radius: 3
                            anchors.verticalCenter: parent.verticalCenter
                            color: NexaUI.NexaColors.primary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.pinToastVisible
                                ? root.pinToastText
                                : (searchInput.text.trim().length > 0
                                    ? root.visibleApps.length + " matching app" + (root.visibleApps.length === 1 ? "" : "s")
                                    : root.visibleApps.length + " apps in " + root.selectedCategoryName)
                            color: root.pinToastVisible ? NexaUI.NexaColors.primary : root.fgMuted
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Modern Mini Keycap Badges
                    Row {
                        spacing: 12

                        Repeater {
                            model: [
                                { k: "Tab",         l: "Category" },
                                { k: "↑↓←→",        l: "Move" },
                                { k: "↵",           l: "Open" },
                                { k: "Right-Click", l: "Pin" },
                                { k: "Esc",         l: "Close" }
                            ]

                            delegate: Row {
                                required property var modelData
                                spacing: 5

                                Rectangle {
                                    implicitWidth: kText.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: root.rad(5)
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: NexaUI.NexaColors.alpha(root.fgText, 0.07)

                                    Text {
                                        id: kText
                                        anchors.centerIn: parent
                                        text: modelData.k
                                        color: root.fgText
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.l
                                    color: root.fgMuted
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
