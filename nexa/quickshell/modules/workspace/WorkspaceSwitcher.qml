import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../appLauncher" as AppLauncher

PanelWindow {
    id: switcherRoot

    readonly property string homeDir: Quickshell.env("HOME") || "/home/shnx"
    readonly property string nexad: homeDir + "/.config/nexa/rust/target/release/nexad"
    readonly property string wmConfigPath: homeDir + "/.config/nexa/config/window-manager.json"

    property bool switcherVisible: false
    property string viewStyle: "sideview" // "sideview" | "vertical" (Top-to-Down)
    property bool activeWorkspacesOnly: true
    property int currentIndex: 0
    property var workspaceState: null
    property string wallpaperSource: ""

    visible: switcherVisible
    color: "transparent"
    aboveWindows: true
    focusable: true
    exclusionMode: ExclusionMode.Ignore

    WlrLayershell.namespace: "nexa-workspace-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: switcherVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)))
    }

    function getWorkspaceLabel(wsId) {
        const style = Services.BarConfig.workspaceStyle || "dots"
        switch (style) {
            case "devanagari":
                const dev = ["०", "१", "२", "३", "४", "५", "६", "७", "८", "९"]
                return String(wsId).split("").map(c => dev[parseInt(c)] || c).join("")
            case "roman":
                const rom = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
                return rom[wsId] || String(wsId)
            case "kanji":
                const cjk = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
                return cjk[wsId] || String(wsId)
            case "numbers":
            case "dots":
            default:
                return (wsId < 10 ? "0" : "") + wsId
        }
    }

    // Watch window-manager.json for live Top-to-Down vs Sideview preference
    FileView {
        id: wmCfgView
        path: switcherRoot.wmConfigPath
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}")
                if (d) {
                    if (d.workspaceSwitcherView) {
                        switcherRoot.viewStyle = (d.workspaceSwitcherView === "vertical" || d.workspaceSwitcherView === "topdown")
                            ? "vertical"
                            : "sideview"
                    }
                    if (d.workspaceSwitcherActiveOnly !== undefined) {
                        switcherRoot.activeWorkspacesOnly = !!d.workspaceSwitcherActiveOnly
                    }
                }
            } catch (_) {}
        }
    }

    function toggleViewStyleAndSave() {
        const nextStyle = (switcherRoot.viewStyle === "vertical") ? "sideview" : "vertical"
        switcherRoot.viewStyle = nextStyle
        let syncSlide = true
        try {
            wmCfgView.reload()
            const obj = JSON.parse(wmCfgView.text() || "{}")
            if (obj) {
                obj.workspaceSwitcherView = nextStyle
                if (obj.workspaceSyncSlide !== undefined) syncSlide = !!obj.workspaceSyncSlide
                wmCfgView.setText(JSON.stringify(obj, null, 2))
            }
        } catch (_) {}
        if (syncSlide) {
            const wsAnimStyle = nextStyle === "vertical" ? "slidevert" : "slide"
            Quickshell.execDetached([switcherRoot.nexad, "hypr", "animations", "leaf", "workspaces", "true", "2.8", "nexa_snappy", wsAnimStyle])
            Quickshell.execDetached([switcherRoot.nexad, "hypr", "animations", "leaf", "workspacesIn", "true", "2.8", "nexa_snappy", wsAnimStyle])
            Quickshell.execDetached([switcherRoot.nexad, "hypr", "animations", "leaf", "workspacesOut", "true", "2.8", "nexa_snappy", wsAnimStyle])
        }
    }

    function toggleActiveOnlyAndSave() {
        const nextVal = !switcherRoot.activeWorkspacesOnly
        switcherRoot.activeWorkspacesOnly = nextVal
        try {
            wmCfgView.reload()
            const obj = JSON.parse(wmCfgView.text() || "{}")
            if (obj) {
                obj.workspaceSwitcherActiveOnly = nextVal
                wmCfgView.setText(JSON.stringify(obj, null, 2))
            }
        } catch (_) {}
        syncActiveSelection()
    }

    // Watch wallpaper.conf for card backdrops
    FileView {
        id: wallView
        path: switcherRoot.homeDir + "/.config/nexa/config/wallpaper.conf"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const m = text().match(/WALLPAPER=(.+)/)
            if (m && m[1]) {
                const p = m[1].replace(/^["']|["']$/g, "").trim()
                switcherRoot.wallpaperSource = p.length > 0 ? ("file://" + encodeURI(p)) : ""
            }
        }
    }

    readonly property int activeWorkspaceId: {
        if (typeof Hyprland !== "undefined" && Hyprland.focusedWorkspace)
            return Hyprland.focusedWorkspace.id
        if (workspaceState && workspaceState.activeWorkspace)
            return Number(workspaceState.activeWorkspace)
        return 1
    }

    readonly property var workspaces: {
        if (workspaceState && workspaceState.workspaces && workspaceState.workspaces.length > 0)
            return workspaceState.workspaces
        return []
    }

    readonly property var slotModel: {
        const wsMap = {}
        let maxId = Math.max(5, activeWorkspaceId)

        // Fallback to live Hyprland toplevels before the first nexad snapshot arrives
        const liveOccupied = {}
        if ((!workspaces || workspaces.length === 0) && typeof Hyprland !== "undefined" && Hyprland.toplevels) {
            const vals = Hyprland.toplevels.values
            for (let i = 0; i < vals.length; ++i) {
                const tl = vals[i]
                if (tl && tl.workspace && tl.workspace.id > 0) {
                    const wid = Number(tl.workspace.id)
                    liveOccupied[wid] = true
                    if (wid > maxId) maxId = wid
                }
            }
        }

        for (let i = 0; i < workspaces.length; ++i) {
            const w = workspaces[i]
            if (w && w.id > 0) {
                wsMap[w.id] = w
                if (w.windows && w.windows.length > 0 && w.id > maxId) {
                    maxId = w.id
                }
            }
        }

        const countMode = Services.BarConfig.workspaceCountMode || "5"
        const minBase = countMode === "10" ? 10 : 5
        const limit = Math.min(20, Math.max(minBase, maxId))

        const out = []
        for (let id = 1; id <= limit; ++id) {
            const ws = wsMap[id]
            const wins = ws && ws.windows ? ws.windows : []
            const hasWins = wins.length > 0 || !!liveOccupied[id]
            const includeSlot = switcherRoot.activeWorkspacesOnly
                ? (hasWins || id === activeWorkspaceId)
                : (id <= minBase || hasWins || id === activeWorkspaceId)

            if (includeSlot) {
                out.push({
                    wsId: id,
                    isAdd: false,
                    active: id === activeWorkspaceId,
                    windows: wins
                })
            }
        }

        // Trailing "+ New Workspace" slot only when showing all workspaces
        if (!switcherRoot.activeWorkspacesOnly) {
            let nextFree = 1
            while ((wsMap[nextFree] && wsMap[nextFree].windows && wsMap[nextFree].windows.length > 0) || liveOccupied[nextFree] || nextFree === activeWorkspaceId) {
                nextFree++
            }
            out.push({
                wsId: Math.max(nextFree, limit + 1),
                isAdd: true,
                active: false,
                windows: []
            })
        }

        return out
    }

    readonly property var toplevelsList: (typeof ToplevelManager !== "undefined" && ToplevelManager.toplevels)
        ? ToplevelManager.toplevels.values
        : []

    function toplevelForWindow(win) {
        if (!win) return null
        const tls = switcherRoot.toplevelsList || []
        if (tls.length === 0) return null
        const wCls = String(win.class || win.initialClass || "").toLowerCase().trim()
        const wTitle = String(win.title || win.initialTitle || "").toLowerCase().trim()

        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i]
            if (!tl) continue
            const tlApp = String(tl.appId || "").toLowerCase().trim()
            const tlTitle = String(tl.title || "").toLowerCase().trim()
            if ((tlApp === wCls || wCls.endsWith("." + tlApp) || tlApp.endsWith("." + wCls)) && tlTitle === wTitle)
                return tl
        }
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i]
            if (!tl) continue
            const tlApp = String(tl.appId || "").toLowerCase().trim()
            if (tlApp === wCls || wCls.endsWith("." + tlApp) || tlApp.endsWith("." + wCls))
                return tl
        }
        return null
    }

    function appIconsForWorkspace(windows) {
        if (!windows || windows.length === 0) return []
        const seen = {}
        const out = []
        for (let i = 0; i < windows.length; ++i) {
            const c = String(windows[i].class || windows[i].initialClass || "").trim()
            if (c.length > 0 && !seen[c]) {
                seen[c] = true
                out.push(c)
                if (out.length >= 6) break
            }
        }
        return out
    }

    function syncActiveSelection() {
        const list = switcherRoot.slotModel
        for (let i = 0; i < list.length; ++i) {
            if (!list[i].isAdd && list[i].wsId === switcherRoot.activeWorkspaceId) {
                switcherRoot.currentIndex = i
                return
            }
        }
        switcherRoot.currentIndex = 0
    }

    function reload() {
        if (!infoProc.running) infoProc.running = true
    }

    function focusLiveWorkspace(wsId) {
        if (!wsId || wsId <= 0) return
        if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
            Hyprland.dispatch("hl.dsp.focus({ workspace = " + String(wsId) + " })")
        } else {
            Quickshell.execDetached([switcherRoot.nexad, "workspace", "switch", String(wsId)])
        }
    }

    function stepSelection(delta, liveSwitch) {
        const list = switcherRoot.slotModel
        const len = list.length
        if (len === 0) return
        const hasTrailingAdd = list[len - 1].isAdd
        const realCount = hasTrailingAdd ? Math.max(1, len - 1) : len
        const pool = liveSwitch ? realCount : len
        let base = switcherRoot.currentIndex
        if (base >= pool) base = 0
        const nextIdx = ((base + delta) % pool + pool) % pool
        switcherRoot.currentIndex = nextIdx
        const item = list[nextIdx]
        if (liveSwitch && item && item.wsId > 0) {
            focusLiveWorkspace(item.wsId)
        }
    }

    function openSwitcher(initialStep) {
        wmCfgView.reload()
        reload()
        if (!switcherVisible) {
            switcherVisible = true
            syncActiveSelection()
        }
        if (initialStep !== undefined && initialStep !== 0) {
            stepSelection(initialStep, true)
            autoDismissTimer.restart()
        } else {
            autoDismissTimer.stop()
        }
    }

    function closeSwitcher() {
        autoDismissTimer.stop()
        switcherVisible = false
    }

    function toggleSwitcher() {
        if (switcherVisible) closeSwitcher()
        else openSwitcher(0)
    }

    function cycleNext() {
        openSwitcher(1)
    }

    function cyclePrev() {
        openSwitcher(-1)
    }

    function commitSelectedAndClose() {
        const list = switcherRoot.slotModel
        if (currentIndex >= 0 && currentIndex < list.length) {
            const target = list[currentIndex]
            if (target && target.wsId > 0) {
                focusLiveWorkspace(target.wsId)
            }
        }
        closeSwitcher()
    }

    Timer {
        id: autoDismissTimer
        interval: 680
        repeat: false
        onTriggered: {
            switcherRoot.closeSwitcher()
        }
    }

    Process {
        id: infoProc
        command: [switcherRoot.nexad, "workspace", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                if (!raw) return
                try {
                    switcherRoot.workspaceState = JSON.parse(raw)
                } catch (_) {}
            }
        }
    }

    Process {
        id: streamProc
        running: switcherRoot.switcherVisible
        command: [switcherRoot.nexad, "workspace", "stream"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                const raw = data.trim()
                if (!raw) return
                try {
                    switcherRoot.workspaceState = JSON.parse(raw)
                } catch (_) {}
            }
        }
    }

    // ============================================================
    // KEYBOARD NAVIGATION
    // ============================================================
    Shortcut {
        sequence: "Escape"
        enabled: switcherRoot.switcherVisible
        onActivated: switcherRoot.closeSwitcher()
    }
    Shortcut {
        sequence: "Return"
        enabled: switcherRoot.switcherVisible
        onActivated: switcherRoot.commitSelectedAndClose()
    }
    Shortcut {
        sequence: "Enter"
        enabled: switcherRoot.switcherVisible
        onActivated: switcherRoot.commitSelectedAndClose()
    }
    Shortcut {
        sequence: "Space"
        enabled: switcherRoot.switcherVisible
        onActivated: switcherRoot.commitSelectedAndClose()
    }
    Shortcut {
        sequence: "Tab"
        enabled: switcherRoot.switcherVisible
        onActivated: {
            switcherRoot.stepSelection(1, true)
            autoDismissTimer.restart()
        }
    }
    Shortcut {
        sequence: "Backtab"
        enabled: switcherRoot.switcherVisible
        onActivated: {
            switcherRoot.stepSelection(-1, true)
            autoDismissTimer.restart()
        }
    }
    Shortcut {
        sequence: "Right"
        enabled: switcherRoot.switcherVisible
        onActivated: {
            autoDismissTimer.stop()
            switcherRoot.stepSelection(1, false)
        }
    }
    Shortcut {
        sequence: "Left"
        enabled: switcherRoot.switcherVisible
        onActivated: {
            autoDismissTimer.stop()
            switcherRoot.stepSelection(-1, false)
        }
    }
    Shortcut {
        sequence: "Down"
        enabled: switcherRoot.switcherVisible
        onActivated: {
            autoDismissTimer.stop()
            switcherRoot.stepSelection(1, false)
        }
    }
    Shortcut {
        sequence: "Up"
        enabled: switcherRoot.switcherVisible
        onActivated: {
            autoDismissTimer.stop()
            switcherRoot.stepSelection(-1, false)
        }
    }

    // Click outside dismisses
    MouseArea {
        anchors.fill: parent
        onClicked: switcherRoot.closeSwitcher()
    }

    readonly property bool isVerticalView: switcherRoot.viewStyle === "vertical"
    readonly property int cardW: isVerticalView ? 384 : 416
    readonly property int cardH: isVerticalView ? 216 : 234

    // ============================================================
    // FLOATING RIBBON PANEL (SIDEVIEW OR TOP-TO-DOWN)
    // ============================================================
    Rectangle {
        id: ribbonShell
        anchors.centerIn: parent

        width: switcherRoot.isVerticalView
            ? (switcherRoot.cardW + 52)
            : Math.min(parent.width - 96, Math.max(460, ribbonList.contentWidth + 56))

        height: switcherRoot.isVerticalView
            ? Math.min(parent.height - 110, Math.max(300, ribbonList.contentHeight + 100))
            : (switcherRoot.cardH + 96)

        radius: switcherRoot.rad(14)
        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.95)
        border.width: 1
        border.color: NexaUI.NexaColors.border
        clip: true

        opacity: switcherRoot.switcherVisible ? 1.0 : 0.0
        scale: switcherRoot.switcherVisible ? 1.0 : 0.97
        Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 125; easing.type: Easing.OutCubic } }

        NexaUI.NexaShaderSubstrate {
            anchors.fill: parent
            radius: parent.radius
        }

        // Absorb background clicks inside the shell
        MouseArea {
            anchors.fill: parent
        }

        // Header Bar
        Item {
            id: headerBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 12
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            height: 26

            Row {
                id: leftBrandRow
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Rectangle {
                    width: 7
                    height: 7
                    radius: 4
                    anchors.verticalCenter: parent.verticalCenter
                    color: NexaUI.NexaColors.primary
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: ribbonShell.width >= 500 ? "WORKSPACE SWITCHER" : "WORKSPACES"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.letterSpacing: 1.5
                    color: NexaUI.NexaColors.text
                }

                Rectangle {
                    height: 20
                    width: modeBadgeTxt.implicitWidth + 12
                    radius: switcherRoot.rad(4)
                    anchors.verticalCenter: parent.verticalCenter
                    color: NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Text {
                        id: modeBadgeTxt
                        anchors.centerIn: parent
                        text: switcherRoot.isVerticalView ? "TOP → DOWN" : "SIDEVIEW"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: NexaUI.NexaColors.primary
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            autoDismissTimer.stop()
                            switcherRoot.toggleViewStyleAndSave()
                        }
                    }
                }

                Rectangle {
                    height: 20
                    width: scopeBadgeTxt.implicitWidth + 12
                    radius: switcherRoot.rad(4)
                    anchors.verticalCenter: parent.verticalCenter
                    color: switcherRoot.activeWorkspacesOnly
                        ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                        : NexaUI.NexaColors.surfaceContainerHigh
                    border.width: 1
                    border.color: switcherRoot.activeWorkspacesOnly
                        ? NexaUI.NexaColors.primary
                        : NexaUI.NexaColors.borderSubtle

                    Text {
                        id: scopeBadgeTxt
                        anchors.centerIn: parent
                        text: switcherRoot.activeWorkspacesOnly ? "ACTIVE ONLY" : "ALL"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: switcherRoot.activeWorkspacesOnly ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            autoDismissTimer.stop()
                            switcherRoot.toggleActiveOnlyAndSave()
                        }
                    }
                }
            }

            Text {
                id: keyHintTxt
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: switcherRoot.isVerticalView
                    ? "↑↓ / TAB  ·  ENTER  ·  ESC"
                    : "←→ / TAB  ·  ENTER  ·  ESC"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 10
                font.letterSpacing: 0.8
                color: NexaUI.NexaColors.mutedText
                visible: (ribbonShell.width - leftBrandRow.implicitWidth - 56) >= implicitWidth
            }
        }

        // Scrollable Filmstrip (Horizontal Sideview OR Vertical Top-to-Down)
        ListView {
            id: ribbonList
            anchors.top: headerBar.bottom
            anchors.topMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 18
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 20
            anchors.rightMargin: 20

            orientation: switcherRoot.isVerticalView ? ListView.Vertical : ListView.Horizontal
            spacing: 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: true
            highlightMoveDuration: 180

            model: switcherRoot.slotModel
            currentIndex: switcherRoot.currentIndex

            ScrollBar.horizontal: ScrollBar {
                policy: !switcherRoot.isVerticalView ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                contentItem: Rectangle {
                    implicitHeight: 3
                    radius: 2
                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.55)
                }
                background: null
            }

            ScrollBar.vertical: ScrollBar {
                policy: switcherRoot.isVerticalView ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                contentItem: Rectangle {
                    implicitWidth: 3
                    radius: 2
                    color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.55)
                }
                background: null
            }

            delegate: Item {
                id: cardSlot
                required property var modelData
                required property int index

                readonly property int wsId: modelData.wsId
                readonly property bool isAdd: modelData.isAdd
                readonly property bool isActive: modelData.active
                readonly property bool isSelected: switcherRoot.currentIndex === index
                readonly property var windowsList: modelData.windows || []

                width: switcherRoot.isVerticalView ? ribbonList.width : switcherRoot.cardW
                height: switcherRoot.cardH

                Rectangle {
                    id: cardFace
                    anchors.centerIn: parent
                    width: switcherRoot.cardW
                    height: switcherRoot.cardH
                    radius: switcherRoot.rad(10)
                    clip: true

                    color: cardSlot.isSelected
                        ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.14)
                        : NexaUI.NexaColors.surfaceContainerLow

                    border.width: (cardSlot.isSelected || cardSlot.isActive) ? 2 : 1
                    border.color: cardSlot.isSelected
                        ? NexaUI.NexaColors.primary
                        : (cardSlot.isActive
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.65)
                            : (cardHover.containsMouse ? NexaUI.NexaColors.borderStrong : NexaUI.NexaColors.border))

                    scale: cardSlot.isSelected ? 1.0 : 0.97
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }

                    // Wallpaper backdrop
                    Image {
                        anchors.fill: parent
                        visible: !cardSlot.isAdd && switcherRoot.wallpaperSource !== ""
                        source: switcherRoot.wallpaperSource
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        smooth: true
                        sourceSize.width: Math.round(parent.width * 1.1)
                        opacity: cardSlot.isSelected ? 0.68 : 0.38

                        Rectangle {
                            anchors.fill: parent
                            color: Qt.rgba(0, 0, 0, 0.30)
                        }
                    }

                    // Empty label
                    Text {
                        anchors.centerIn: parent
                        visible: !cardSlot.isAdd && cardSlot.windowsList.length === 0
                        text: "EMPTY"
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 12
                        font.letterSpacing: 3
                        color: NexaUI.NexaColors.mutedText
                        opacity: 0.45
                    }

                    // Click workspace background to switch immediately
                    MouseArea {
                        id: cardHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                            autoDismissTimer.stop()
                            switcherRoot.currentIndex = cardSlot.index
                        }
                        onClicked: {
                            switcherRoot.focusLiveWorkspace(cardSlot.wsId)
                            switcherRoot.closeSwitcher()
                        }
                    }

                    // Workspace Number & Active Pill
                    Row {
                        id: badgeRow
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: 10
                        spacing: 6
                        visible: !cardSlot.isAdd
                        z: 25

                        Rectangle {
                            width: Math.max(34, wsLabelText.implicitWidth + 14)
                            height: 24
                            radius: switcherRoot.rad(5)
                            color: Qt.rgba(0, 0, 0, 0.70)
                            border.width: 1
                            border.color: (cardSlot.isSelected || cardSlot.isActive) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                            Text {
                                id: wsLabelText
                                anchors.centerIn: parent
                                text: switcherRoot.getWorkspaceLabel(cardSlot.wsId)
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: (cardSlot.isSelected || cardSlot.isActive) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                            }
                        }

                        Rectangle {
                            visible: cardSlot.isActive
                            height: 24
                            width: curTag.implicitWidth + 12
                            radius: switcherRoot.rad(5)
                            color: NexaUI.NexaColors.primary

                            Text {
                                id: curTag
                                anchors.centerIn: parent
                                text: "ACTIVE"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8
                                color: NexaUI.NexaColors.surface
                            }
                        }
                    }

                    // Running App Icon Chips
                    Row {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.margins: 10
                        spacing: 5
                        visible: !cardSlot.isAdd && cardSlot.windowsList.length > 0
                        z: 25

                        Repeater {
                            model: switcherRoot.appIconsForWorkspace(cardSlot.windowsList)
                            delegate: Rectangle {
                                required property var modelData
                                width: 24
                                height: 24
                                radius: switcherRoot.rad(5)
                                color: Qt.rgba(0, 0, 0, 0.72)
                                border.width: 1
                                border.color: NexaUI.NexaColors.border

                                Image {
                                    anchors.centerIn: parent
                                    width: 16
                                    height: 16
                                    source: AppLauncher.AppRegistry.resolveAppIcon(parent.modelData)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                }
                            }
                        }
                    }

                    // Live Miniature Windows
                    Item {
                        anchors.fill: parent
                        visible: !cardSlot.isAdd
                        z: 20

                        Repeater {
                            model: cardSlot.windowsList
                            delegate: Item {
                                id: miniWin
                                required property var modelData
                                readonly property var tl: switcherRoot.toplevelForWindow(modelData)
                                readonly property string cls: String(modelData.class || modelData.initialClass || "")
                                readonly property string wTitle: String(modelData.title || "")
                                readonly property string addr: String(modelData.address || "")

                                x: Math.round((Number(modelData.relX) || 0) * parent.width)
                                y: Math.round((Number(modelData.relY) || 0) * parent.height)
                                width: Math.min(parent.width - x, Math.max(28, Math.round((Number(modelData.relWidth) || 0.5) * parent.width)))
                                height: Math.min(parent.height - y, Math.max(22, Math.round((Number(modelData.relHeight) || 0.5) * parent.height)))

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    radius: switcherRoot.rad(4)
                                    color: NexaUI.NexaColors.surfaceContainer
                                    border.width: miniMa.containsMouse ? 2 : 1
                                    border.color: miniMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                                    clip: true

                                    ScreencopyView {
                                        anchors.fill: parent
                                        captureSource: (switcherRoot.switcherVisible && miniWin.tl) ? miniWin.tl : null
                                        live: false
                                        paintCursor: false
                                        visible: miniWin.tl !== null
                                    }

                                    Image {
                                        anchors.centerIn: parent
                                        visible: miniWin.tl === null
                                        width: Math.max(18, Math.min(36, Math.min(parent.width, parent.height) * 0.42))
                                        height: width
                                        source: AppLauncher.AppRegistry.resolveAppIcon(miniWin.cls)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }

                                    MouseArea {
                                        id: miniMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: {
                                            autoDismissTimer.stop()
                                            switcherRoot.currentIndex = cardSlot.index
                                        }
                                        onClicked: {
                                            if (miniWin.addr !== "") {
                                                const cleanAddr = miniWin.addr.startsWith("0x") ? miniWin.addr : ("0x" + miniWin.addr)
                                                if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
                                                    Hyprland.dispatch('hl.dsp.focus({ window = "address:' + cleanAddr + '" })')
                                                } else {
                                                    switcherRoot.focusLiveWorkspace(cardSlot.wsId)
                                                }
                                            } else {
                                                switcherRoot.focusLiveWorkspace(cardSlot.wsId)
                                            }
                                            switcherRoot.closeSwitcher()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Trailing "+ New Workspace" card content
                    Column {
                        anchors.centerIn: parent
                        spacing: 8
                        visible: cardSlot.isAdd

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "+"
                            font.pixelSize: 32
                            font.weight: Font.Light
                            color: (cardSlot.isSelected || cardHover.containsMouse) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "NEW WORKSPACE"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            font.letterSpacing: 1.8
                            color: (cardSlot.isSelected || cardHover.containsMouse) ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                        }
                    }
                }
            }
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: e => {
                const delta = Math.abs(e.angleDelta.y) >= Math.abs(e.angleDelta.x) ? e.angleDelta.y : e.angleDelta.x
                if (delta === 0) return
                autoDismissTimer.stop()
                switcherRoot.stepSelection(delta < 0 ? 1 : -1, false)
            }
        }
    }
}
