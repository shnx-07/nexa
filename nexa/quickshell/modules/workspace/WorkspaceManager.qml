import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../appLauncher" as AppLauncher

PanelWindow {
    id: overviewRoot

    // ============================================================
    // CONFIG & PATHS
    // ============================================================
    readonly property string homeDir: Quickshell.env("HOME") || "/home/shnx"
    readonly property string nexad: homeDir + "/.config/nexa/rust/target/release/nexad"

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

    // ============================================================
    // FULLSCREEN OVERVIEW LAYER (Ryoku Pattern)
    // ============================================================
    visible: managerVisible
    color: "transparent"
    aboveWindows: true
    focusable: true

    WlrLayershell.namespace: "overview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: managerVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    // ============================================================
    // ROOT ITEM CONTAINER (For QQuickItem coordinate mapping)
    // ============================================================
    Item {
        id: rootContainer
        anchors.fill: parent
    }

    readonly property alias rootContainer: rootContainer
    property bool managerVisible: false
    property var workspaceState: null
    property string wallpaperSource: ""

    // Desktop block configuration (10 workspaces per desktop block)
    readonly property int perDesktop: 10
    function deskOf(wsId) {
        return wsId > 0 ? Math.floor((wsId - 1) / perDesktop) : 0
    }

    // Viewed desktop in the overview (0 = Desktop 1 [ws 1-10], 1 = Desktop 2 [ws 11-20], etc.)
    property int viewedDesktop: 0

    // Drag and Drop State
    property bool dragActive: false
    property string dragAddress: ""
    property string dragClass: ""
    property string dragTitle: ""
    property var dragToplevel: null
    property int dragSourceWs: -1
    property string dragSourceSpecial: ""
    property real dragX: 0
    property real dragY: 0
    property int dropTargetWs: -1
    property string dropTargetSpecial: ""
    property int dropTargetDesk: -1

    // Selection index for keyboard navigation
    property int selectedSlotIndex: 0

    // Read active wallpaper from wallpaper.conf
    FileView {
        id: wallpaperConfView
        path: overviewRoot.homeDir + "/.config/nexa/config/wallpaper.conf"
        watchChanges: true
        onFileChanged: wallpaperConfView.reload()
        onLoaded: {
            const m = text().match(/WALLPAPER=(.+)/)
            if (m && m[1]) {
                const p = m[1].replace(/^["']|["']$/g, "").trim()
                overviewRoot.wallpaperSource = p.length > 0 ? ("file://" + encodeURI(p)) : ""
            }
        }
    }

    // Active workspace ID from compositor
    readonly property int activeWorkspaceId: {
        if (workspaceState && workspaceState.activeWorkspace)
            return Number(workspaceState.activeWorkspace)
        if (typeof Hyprland !== "undefined" && Hyprland.focusedWorkspace)
            return Hyprland.focusedWorkspace.id
        return 1
    }

    readonly property int activeDesktop: deskOf(activeWorkspaceId)

    // All regular workspaces
    readonly property var workspaces: {
        if (workspaceState && workspaceState.workspaces && workspaceState.workspaces.length > 0)
            return workspaceState.workspaces
        return []
    }

    // Special / Scratchpad workspaces
    readonly property var specialWorkspaces: {
        if (workspaceState && workspaceState.specialWorkspaces && workspaceState.specialWorkspaces.length > 0)
            return workspaceState.specialWorkspaces
        return [
            { id: -97, name: "special:terminal", displayName: "terminal", icon: "󰆍", windowCount: 0, windows: [] },
            { id: -98, name: "special:files", displayName: "files", icon: "󰉋", windowCount: 0, windows: [] },
            { id: -96, name: "special:music", displayName: "music", icon: "󰝚", windowCount: 0, windows: [] },
            { id: -99, name: "special:magic", displayName: "magic", icon: "󰏤", windowCount: 0, windows: [] }
        ]
    }

    // All occupied workspace IDs
    readonly property var occupiedWsIds: {
        const out = []
        for (let i = 0; i < workspaces.length; ++i) {
            const ws = workspaces[i]
            if (ws && ws.id > 0 && ws.windows && ws.windows.length > 0) {
                out.push(Number(ws.id))
            }
        }
        return out
    }

    // Highest occupied or active desktop index
    readonly property int maxOccDesk: {
        let m = activeDesktop
        for (let i = 0; i < occupiedWsIds.length; ++i) {
            m = Math.max(m, deskOf(occupiedWsIds[i]))
        }
        return m
    }

    // Index of the trailing "NEW +" desktop card
    readonly property int newDesktopIdx: maxOccDesk + 1

    // List of desktops to display in the top strip (e.g. [0, 1, ..., newDesktopIdx])
    readonly property var deskList: {
        const out = []
        const seen = {}
        for (let i = 0; i < occupiedWsIds.length; ++i) {
            seen[deskOf(occupiedWsIds[i])] = true
        }
        seen[activeDesktop] = true
        for (let d = 0; d <= maxOccDesk; ++d) {
            if (seen[d]) out.push(d)
        }
        out.push(newDesktopIdx)
        return out
    }

    // Dots for a desktop in the top strip
    function deskDots(d) {
        const out = []
        const lo = d * perDesktop + 1
        const hi = d * perDesktop + perDesktop
        for (let id = lo; id <= hi; ++id) {
            const hasWin = occupiedWsIds.indexOf(id) !== -1
            if (hasWin || id === activeWorkspaceId) {
                out.push(hasWin)
            }
        }
        return out.length > 0 ? out : [false]
    }

    // First free workspace in the currently viewed desktop block
    readonly property int newWsIdInViewedDesk: {
        const lo = viewedDesktop * perDesktop + 1
        const hi = viewedDesktop * perDesktop + perDesktop
        for (let id = lo; id <= hi; ++id) {
            if (occupiedWsIds.indexOf(id) === -1 && id !== activeWorkspaceId) {
                return id
            }
        }
        return hi + 1
    }

    // Dynamic slot model for the currently viewed desktop (Ryoku Pattern)
    readonly property var slotModel: {
        const slots = []
        const wsMap = {}
        for (let i = 0; i < workspaces.length; ++i) {
            const ws = workspaces[i]
            if (ws && ws.id > 0) wsMap[ws.id] = ws
        }

        const lo = viewedDesktop * perDesktop + 1
        const hi = viewedDesktop * perDesktop + perDesktop

        // Collect all occupied or active workspaces in this desktop block
        for (let id = lo; id <= hi; ++id) {
            const ws = wsMap[id]
            const hasWin = ws && ws.windows && ws.windows.length > 0
            const isActive = (id === activeWorkspaceId)
            if (hasWin || isActive) {
                slots.push({
                    wsId: id,
                    isAdd: false,
                    active: isActive,
                    hasWindows: hasWin,
                    windows: ws ? (ws.windows || []) : []
                })
            }
        }

        // If no workspaces found in this desktop block yet, show the first workspace of the block
        if (slots.length === 0) {
            const ws = wsMap[lo]
            slots.push({
                wsId: lo,
                isAdd: false,
                active: (lo === activeWorkspaceId),
                hasWindows: ws && ws.windows && ws.windows.length > 0,
                windows: ws ? (ws.windows || []) : []
            })
        }

        // Trailing '+' add workspace card
        slots.push({
            wsId: newWsIdInViewedDesk,
            isAdd: true,
            active: false,
            hasWindows: false,
            windows: []
        })

        return slots
    }

    // ============================================================
    // CONTROLS & IPC ACTIONS
    // ============================================================
    function openManager() {
        managerVisible = true
        viewedDesktop = activeDesktop
        selectedSlotIndex = 0
        reload()
    }

    function closeManager() {
        endDrag()
        managerVisible = false
    }

    function toggleManager() {
        if (managerVisible) closeManager()
        else openManager()
    }

    function reload() {
        if (!infoProcess.running) infoProcess.running = true
    }

    function runAction(args) {
        actionProcess.pendingCommand = [overviewRoot.nexad].concat(args)
        if (!actionProcess.running) actionProcess.running = true
    }

    function switchWorkspace(wsId) {
        if (!wsId || wsId <= 0) return
        if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
            Hyprland.dispatch('hl.dsp.focus({ workspace = ' + String(wsId) + ' })')
        } else {
            Quickshell.execDetached([
                overviewRoot.nexad, "workspace", "switch", String(wsId)
            ])
        }
        closeManager()
    }

    function createDesktop() {
        const firstWsOfNewDesk = newDesktopIdx * perDesktop + 1
        switchWorkspace(firstWsOfNewDesk)
    }

    function focusWindow(address) {
        if (!address || address === "") return
        const addr = String(address).startsWith("0x") ? String(address) : ("0x" + String(address))
        if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
            Hyprland.dispatch('hl.dsp.focus({ window = "address:' + addr + '" })')
        } else {
            Quickshell.execDetached([
                overviewRoot.nexad, "workspace", "focus", String(address)
            ])
        }
        closeManager()
    }

    function closeWindow(address) {
        if (!address || address === "") return
        const addr = String(address).startsWith("0x") ? String(address) : ("0x" + String(address))
        if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
            Hyprland.dispatch('hl.dsp.window.close({ window = "address:' + addr + '" })')
        } else {
            Quickshell.execDetached([
                overviewRoot.nexad, "workspace", "close", String(address)
            ])
        }
        reloadTimer.restart()
    }

    function moveToRegular(address, targetWs) {
        if (!address || targetWs <= 0) return
        const addr = String(address).startsWith("0x") ? String(address) : ("0x" + String(address))
        if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
            Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + String(targetWs) + ', follow = false, window = "address:' + addr + '" })')
        } else {
            Quickshell.execDetached([
                overviewRoot.nexad, "workspace", "move", String(address), String(targetWs)
            ])
        }
        reloadTimer.restart()
    }

    function moveToSpecial(address, specialName) {
        if (!address || !specialName) return
        let clean = specialName.replace(/^special:/, "")
        const addr = String(address).startsWith("0x") ? String(address) : ("0x" + String(address))
        if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
            Hyprland.dispatch('hl.dsp.window.move({ workspace = "special:' + String(clean) + '", follow = false, window = "address:' + addr + '" })')
        } else {
            Quickshell.execDetached([
                overviewRoot.nexad, "workspace", "move-special", String(address), String(clean)
            ])
        }
        reloadTimer.restart()
    }

    function toggleSpecial(name) {
        if (!name || name === "") return
        let clean = name.replace(/^special:/, "")
        if (clean === "terminal" || clean === "files" || clean === "music") {
            runAction(["hypr", "scratchpad", String(clean)])
        } else {
            runAction(["workspace", "special", String(clean)])
        }
        closeManager()
    }

    // Robust Wayland Toplevel matching for live Screencopy
    readonly property var toplevelsList: (typeof ToplevelManager !== "undefined" && ToplevelManager.toplevels) ? ToplevelManager.toplevels.values : []

    function toplevelForWindow(win) {
        if (!win) return null
        const tls = overviewRoot.toplevelsList || []
        if (tls.length === 0) return null

        const wCls = String(win.class || win.initialClass || "").toLowerCase().trim()
        const wTitle = String(win.title || win.initialTitle || "").toLowerCase().trim()

        // 1. Exact match on class and title
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i]
            if (!tl) continue
            const tlApp = String(tl.appId || "").toLowerCase().trim()
            const tlTitle = String(tl.title || "").toLowerCase().trim()
            if ((tlApp === wCls || wCls.endsWith("." + tlApp) || tlApp.endsWith("." + wCls)) && tlTitle === wTitle) return tl
        }

        // 2. Class match and title substring
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i]
            if (!tl) continue
            const tlApp = String(tl.appId || "").toLowerCase().trim()
            const tlTitle = String(tl.title || "").toLowerCase().trim()
            if ((tlApp === wCls || wCls.endsWith("." + tlApp) || tlApp.endsWith("." + wCls)) &&
                (tlTitle.includes(wTitle) || wTitle.includes(tlTitle))) return tl
        }

        // 3. Exact class match
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i]
            if (!tl) continue
            const tlApp = String(tl.appId || "").toLowerCase().trim()
            if (tlApp === wCls || wCls.endsWith("." + tlApp) || tlApp.endsWith("." + wCls)) return tl
        }

        // 4. Substring class match
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i]
            if (!tl) continue
            const tlApp = String(tl.appId || "").toLowerCase().trim()
            if (tlApp.length >= 3 && (wCls.includes(tlApp) || tlApp.includes(wCls))) return tl
        }

        // 5. Title match if title length >= 3
        if (wTitle.length >= 3) {
            for (let i = 0; i < tls.length; ++i) {
                const tl = tls[i]
                if (!tl) continue
                const tlTitle = String(tl.title || "").toLowerCase().trim()
                if (tlTitle === wTitle || tlTitle.includes(wTitle) || wTitle.includes(tlTitle)) return tl
            }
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

    // ============================================================
    // DRAG ENGINE (Ryoku Pattern: Precise Hit-Testing)
    // ============================================================
    function startDrag(addr, cls, title, tl, srcWs, srcSp) {
        dragActive = true
        dragAddress = addr
        dragClass = cls
        dragTitle = title
        dragToplevel = tl
        dragSourceWs = srcWs
        dragSourceSpecial = srcSp
    }

    function updateDrag(rx, ry) {
        dragX = rx
        dragY = ry

        let hitWs = -1
        let hitSp = ""
        let hitDesk = -1

        // 1. Check Desktop Strip Cards (Ryoku Pattern: Drag onto a Desktop Block)
        if (typeof deskRepeater !== "undefined" && deskRepeater) {
            for (let d = 0; d < deskRepeater.count; ++d) {
                const dc = deskRepeater.itemAt(d)
                if (dc && dc.cardFace) {
                    const p = dc.cardFace.mapFromItem(rootContainer, rx, ry)
                    if (p.x >= 0 && p.x <= dc.cardFace.width && p.y >= 0 && p.y <= dc.cardFace.height) {
                        hitDesk = dc.deskIdx
                        break
                    }
                }
            }
        }

        // 2. Check Scratchpad Cards in the Top Strip
        if (hitDesk === -1 && typeof spRepeater !== "undefined" && spRepeater) {
            for (let j = 0; j < spRepeater.count; ++j) {
                const sp = spRepeater.itemAt(j)
                if (sp && sp.spFace) {
                    const spp = sp.spFace.mapFromItem(rootContainer, rx, ry)
                    if (spp.x >= 0 && spp.x <= sp.spFace.width && spp.y >= 0 && spp.y <= sp.spFace.height) {
                        hitSp = sp.spName
                        break
                    }
                }
            }
        }

        // 3. Check Workspace Grid Preview Cells (including '+' add cell)
        if (hitDesk === -1 && hitSp === "" && typeof gridRepeater !== "undefined" && gridRepeater) {
            for (let i = 0; i < gridRepeater.count; ++i) {
                const it = gridRepeater.itemAt(i)
                if (it && it.cellCard) {
                    const p = it.cellCard.mapFromItem(rootContainer, rx, ry)
                    if (p.x >= 0 && p.x <= it.cellCard.width && p.y >= 0 && p.y <= it.cellCard.height) {
                        hitWs = it.isAdd ? overviewRoot.newWsIdInViewedDesk : it.wsId
                        break
                    }
                }
            }
        }

        dropTargetDesk = hitDesk
        dropTargetSpecial = hitSp
        dropTargetWs = hitWs
    }

    function landingWsForDesk(d) {
        if (d === newDesktopIdx) {
            return newDesktopIdx * perDesktop + 1
        }
        const lo = d * perDesktop + 1
        const hi = d * perDesktop + perDesktop
        for (let i = 0; i < occupiedWsIds.length; ++i) {
            const id = occupiedWsIds[i]
            if (id >= lo && id <= hi) return id
        }
        return lo
    }

    function commitDrop() {
        if (dropTargetDesk !== -1 && dropTargetDesk !== deskOf(dragSourceWs)) {
            const targetWs = landingWsForDesk(dropTargetDesk)
            moveToRegular(dragAddress, targetWs)
        } else if (dropTargetSpecial !== "" && dropTargetSpecial !== dragSourceSpecial) {
            moveToSpecial(dragAddress, dropTargetSpecial)
        } else if (dropTargetWs > 0 && dropTargetWs !== dragSourceWs) {
            moveToRegular(dragAddress, dropTargetWs)
        }
    }

    function endDrag() {
        dragActive = false
        dragAddress = ""
        dragClass = ""
        dragTitle = ""
        dragToplevel = null
        dragSourceWs = -1
        dragSourceSpecial = ""
        dropTargetWs = -1
        dropTargetSpecial = ""
        dropTargetDesk = -1
    }

    // ============================================================
    // PROCESSES
    // ============================================================
    Timer {
        id: reloadTimer
        interval: 120
        repeat: false
        onTriggered: overviewRoot.reload()
    }

    Process {
        id: streamProcess
        running: overviewRoot.managerVisible && !overviewRoot.dragActive
        command: [overviewRoot.nexad, "workspace", "stream"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                const value = data.trim()
                if (value === "") return
                try {
                    overviewRoot.workspaceState = JSON.parse(value)
                } catch (e) {}
            }
        }
    }

    Process {
        id: infoProcess
        command: [overviewRoot.nexad, "workspace", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                const value = this.text.trim()
                if (value === "") return
                try {
                    overviewRoot.workspaceState = JSON.parse(value)
                } catch (e) {}
            }
        }
    }

    Process {
        id: actionProcess
        property var pendingCommand: []
        command: pendingCommand
    }

    // ============================================================
    // KEYBOARD SHORTCUTS
    // ============================================================
    Shortcut {
        sequence: "Escape"
        enabled: overviewRoot.managerVisible
        onActivated: overviewRoot.closeManager()
    }

    Shortcut {
        sequence: "Return"
        enabled: overviewRoot.managerVisible && !overviewRoot.dragActive
        onActivated: {
            if (overviewRoot.selectedSlotIndex >= 0 && overviewRoot.selectedSlotIndex < overviewRoot.slotModel.length) {
                const sl = overviewRoot.slotModel[overviewRoot.selectedSlotIndex]
                if (sl.isAdd) overviewRoot.switchWorkspace(overviewRoot.newWsIdInViewedDesk)
                else overviewRoot.switchWorkspace(sl.wsId)
            }
        }
    }

    Shortcut {
        sequence: "Tab"
        enabled: overviewRoot.managerVisible && !overviewRoot.dragActive
        onActivated: {
            if (overviewRoot.slotModel.length > 0)
                overviewRoot.selectedSlotIndex = (overviewRoot.selectedSlotIndex + 1) % overviewRoot.slotModel.length
        }
    }

    Shortcut {
        sequence: "Backtab"
        enabled: overviewRoot.managerVisible && !overviewRoot.dragActive
        onActivated: {
            if (overviewRoot.slotModel.length > 0)
                overviewRoot.selectedSlotIndex = (overviewRoot.selectedSlotIndex - 1 + overviewRoot.slotModel.length) % overviewRoot.slotModel.length
        }
    }

    // ============================================================
    // FULLSCREEN SCRIM (Compositor Backdrop)
    // ============================================================
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
        opacity: overviewRoot.managerVisible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }

        MouseArea {
            anchors.fill: parent
            enabled: !overviewRoot.dragActive
            onClicked: overviewRoot.closeManager()
        }
    }

    // ============================================================
    // TOP-LEFT POSTER BRAND MARK
    // ============================================================
    Row {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 48
        anchors.topMargin: 36
        spacing: 12
        visible: overviewRoot.managerVisible

        Column {
            spacing: 2
            Text {
                text: "OVERVIEW"
                color: NexaUI.NexaColors.text
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 12
                font.letterSpacing: 3
                font.weight: Font.DemiBold
            }
            Text {
                text: "DESKTOP " + ("0" + (overviewRoot.viewedDesktop + 1)).slice(-2)
                color: NexaUI.NexaColors.mutedText
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 9
                font.letterSpacing: 2
            }
        }
    }

    // ============================================================
    // TOP-CENTER CONTROL STRIP (Desktop Cards + Smart Scratchpads)
    // ============================================================
    Row {
        id: topStrip
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 32
        spacing: 14
        visible: overviewRoot.managerVisible

        // Desktop Strip (Ryoku Pattern: [ 01 ••• ] [ 02 • ] [ NEW + ])
        Row {
            spacing: 10
            anchors.verticalCenter: parent.verticalCenter

            Repeater {
                id: deskRepeater
                model: overviewRoot.deskList

                delegate: Item {
                    id: dcard
                    required property var modelData
                    required property int index

                    readonly property int deskIdx: Number(modelData)
                    readonly property bool isNew: (deskIdx === overviewRoot.newDesktopIdx)
                    readonly property bool isViewed: (overviewRoot.viewedDesktop === deskIdx)
                    readonly property bool isActiveD: (overviewRoot.activeDesktop === deskIdx)
                    readonly property bool dropHot: overviewRoot.dragActive && (overviewRoot.dropTargetDesk === deskIdx)
                    readonly property var dots: overviewRoot.deskDots(deskIdx)
                    readonly property alias cardFace: dcardFace

                    width: 105
                    height: 52

                    // Brutalist Offset Shadow
                    Rectangle {
                        x: 4; y: 4
                        width: dcardFace.width
                        height: dcardFace.height
                        radius: 6
                        color: Qt.rgba(0, 0, 0, 0.70)
                    }

                    Rectangle {
                        id: dcardFace
                        anchors.fill: parent
                        radius: 6
                        color: (dcard.isViewed || dcard.isActiveD || dcard.dropHot)
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.12)
                            : (dcardMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainerLow)

                        border.width: (dcard.isViewed || dcard.isActiveD || dcard.dropHot) ? 2 : 1
                        border.color: (dcard.dropHot || dcard.isViewed || dcard.isActiveD)
                            ? NexaUI.NexaColors.primary
                            : (dcardMa.containsMouse ? NexaUI.NexaColors.borderStrong : NexaUI.NexaColors.border)

                        Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }
                        Behavior on border.color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }

                        Column {
                            anchors.centerIn: parent
                            spacing: 4

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: dcard.isNew ? "NEW" : ("0" + (dcard.deskIdx + 1)).slice(-2)
                                color: (dcard.isActiveD || dcard.isViewed)
                                    ? NexaUI.NexaColors.primary
                                    : (dcard.isNew ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.text)
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 13
                                font.letterSpacing: 2
                                font.weight: Font.Bold
                            }

                            // Desktop Dots or '+' Mark
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 4
                                visible: !dcard.isNew

                                Repeater {
                                    model: dcard.dots
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: 5; height: 5; radius: 2.5
                                        color: modelData
                                            ? (dcard.isActiveD ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text)
                                            : NexaUI.NexaColors.mutedText
                                    }
                                }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: dcard.isNew
                                text: "+"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: dcardMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                            }
                        }

                        MouseArea {
                            id: dcardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (dcard.isNew) {
                                    overviewRoot.createDesktop()
                                } else {
                                    overviewRoot.viewedDesktop = dcard.deskIdx
                                }
                            }
                        }
                    }
                }
            }
        }

        // Elegant Divider
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 32
            color: NexaUI.NexaColors.border
        }

        // SMART SCRATCHPAD SHELF (In the Top Strip alongside Desktops!)
        Row {
            spacing: 8
            anchors.verticalCenter: parent.verticalCenter

            Repeater {
                id: spRepeater
                model: overviewRoot.specialWorkspaces

                delegate: Item {
                    id: spItem
                    required property var modelData
                    required property int index

                    readonly property string spName: String(modelData.displayName || modelData.name || "").replace(/^special:/, "")
                    readonly property int winCount: Number(modelData.windowCount || (modelData.windows ? modelData.windows.length : 0))
                    readonly property bool isDropTarget: overviewRoot.dragActive && (overviewRoot.dropTargetSpecial === spName)
                    readonly property alias spFace: spCardFace

                    width: 115
                    height: 52

                    // Brutalist Offset Shadow
                    Rectangle {
                        x: 3; y: 3
                        width: spCardFace.width
                        height: spCardFace.height
                        radius: 6
                        color: Qt.rgba(0, 0, 0, 0.70)
                    }

                    Rectangle {
                        id: spCardFace
                        anchors.fill: parent
                        radius: 6
                        color: spItem.isDropTarget
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.18)
                            : (spCardMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : NexaUI.NexaColors.surfaceContainerLow)

                        border.width: spItem.isDropTarget ? 2 : 1
                        border.color: spItem.isDropTarget
                            ? NexaUI.NexaColors.primary
                            : (spItem.winCount > 0 ? NexaUI.NexaColors.borderStrong : NexaUI.NexaColors.border)

                        Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }
                        Behavior on border.color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.icon || "󰏤"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 16
                                color: (spItem.winCount > 0 || spItem.isDropTarget)
                                    ? NexaUI.NexaColors.primary
                                    : NexaUI.NexaColors.mutedText
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Text {
                                    text: spItem.spName.charAt(0).toUpperCase() + spItem.spName.slice(1)
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: NexaUI.NexaColors.text
                                }

                                Text {
                                    text: spItem.winCount > 0 ? (spItem.winCount + " win") : "Empty"
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 9
                                    color: spItem.winCount > 0 ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }
                        }

                        MouseArea {
                            id: spCardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: overviewRoot.toggleSpecial(spItem.spName)
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // MAIN STAGE: THE WORKSPACE GRID (Large 480x270 16:9 Cells)
    // ============================================================
    Item {
        id: stageContainer
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: topStrip.bottom
        anchors.topMargin: 36
        anchors.bottom: footerHint.top
        anchors.bottomMargin: 24
        width: Math.min(parent.width - 96, 1020)
        visible: overviewRoot.managerVisible

        Flow {
            id: flowGrid
            anchors.centerIn: parent
            width: parent.width
            spacing: 24

            Repeater {
                id: gridRepeater
                model: overviewRoot.slotModel

                delegate: Item {
                    id: gridCellItem
                    required property var modelData
                    required property int index

                    readonly property int wsId: modelData.wsId
                    readonly property bool isAdd: modelData.isAdd
                    readonly property bool active: modelData.active
                    readonly property var windowsList: modelData.windows || []
                    readonly property bool isDropTarget: overviewRoot.dragActive && (overviewRoot.dropTargetWs === wsId)
                    readonly property bool isSelected: (overviewRoot.selectedSlotIndex === index)
                    readonly property alias cellCard: cardRect

                    width: 480
                    height: 270

                    // Staggered entry animation
                    property bool appeared: false
                    Timer {
                        interval: 20 + index * 40
                        running: overviewRoot.managerVisible && !appeared
                        repeat: false
                        onTriggered: gridCellItem.appeared = true
                    }

                    opacity: gridCellItem.appeared ? 1 : 0
                    scale: gridCellItem.appeared ? (gridCellItem.isDropTarget ? 1.025 : 1.0) : 0.94

                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    // Hard Brutalist Offset Shadow (Ryoku Signature)
                    Rectangle {
                        x: 8; y: 8
                        width: cardRect.width
                        height: cardRect.height
                        radius: 6
                        color: Qt.rgba(0, 0, 0, 0.85)
                        z: 1
                    }

                    // Workspace Cell Card
                    Rectangle {
                        id: cardRect
                        anchors.fill: parent
                        radius: 6
                        z: 2
                        color: gridCellItem.active
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.08)
                            : NexaUI.NexaColors.surfaceContainerLow
                        clip: true

                        border.width: (gridCellItem.active || gridCellItem.isDropTarget || gridCellItem.isSelected) ? 2 : 1
                        border.color: gridCellItem.isDropTarget
                            ? NexaUI.NexaColors.primary
                            : (gridCellItem.active
                                ? NexaUI.NexaColors.primary
                                : (gridCellItem.isSelected
                                    ? NexaUI.NexaColors.primary
                                    : (cellHoverArea.containsMouse ? NexaUI.NexaColors.borderStrong : NexaUI.NexaColors.border)))

                        Behavior on border.color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }
                        Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }

                        // 1. Wallpaper Backdrop (dimmed desktop replica)
                        Image {
                            anchors.fill: parent
                            visible: !gridCellItem.isAdd && overviewRoot.wallpaperSource !== ""
                            source: overviewRoot.wallpaperSource
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            smooth: true
                            sourceSize.width: Math.round(parent.width * 1.2)
                            opacity: gridCellItem.active ? 0.65 : 0.40

                            Rectangle {
                                anchors.fill: parent
                                color: Qt.rgba(0, 0, 0, 0.32)
                            }
                        }

                        // 2. Monospace "EMPTY" watermark for windowless workspaces
                        Text {
                            anchors.centerIn: parent
                            visible: !gridCellItem.isAdd && gridCellItem.windowsList.length === 0
                            text: "EMPTY"
                            color: NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 13
                            font.letterSpacing: 3
                            opacity: 0.4
                        }

                        // 3. Cell Background Click Area (Declared BEFORE windows so windows sit on top!)
                        MouseArea {
                            id: cellHoverArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton

                            onClicked: (mouse) => {
                                if (gridCellItem.isAdd) {
                                    overviewRoot.switchWorkspace(overviewRoot.newWsIdInViewedDesk)
                                } else {
                                    overviewRoot.switchWorkspace(gridCellItem.wsId)
                                }
                            }
                        }

                        // 4. TOP-LEFT BOXED NUMERAL BADGE
                        Rectangle {
                            id: numBadge
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 10
                            visible: !gridCellItem.isAdd
                            width: Math.max(38, numText.implicitWidth + 16)
                            height: 28
                            radius: 4
                            color: Qt.rgba(0, 0, 0, 0.65)
                            border.width: 1
                            border.color: gridCellItem.active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                            z: 25

                            Text {
                                id: numText
                                anchors.centerIn: parent
                                text: overviewRoot.getWorkspaceLabel(gridCellItem.wsId)
                                color: gridCellItem.active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                        }

                        // App Icon Roster (below the numeral badge)
                        Row {
                            anchors.top: numBadge.bottom
                            anchors.left: numBadge.left
                            anchors.topMargin: 6
                            spacing: 5
                            visible: !gridCellItem.isAdd && gridCellItem.windowsList.length > 0
                            z: 25

                            Repeater {
                                model: overviewRoot.appIconsForWorkspace(gridCellItem.windowsList)
                                delegate: Rectangle {
                                    id: iconChip
                                    required property var modelData
                                    width: 24; height: 24; radius: 4
                                    color: Qt.rgba(0, 0, 0, 0.65)
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.border

                                    Image {
                                        anchors.centerIn: parent
                                        width: 16; height: 16
                                        source: AppLauncher.AppRegistry.resolveAppIcon(iconChip.modelData)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }
                            }
                        }

                        // 5. LIVE WINDOW MINIATURES (z: 20, sits ON TOP of cell background MouseArea!)
                        Item {
                            id: winArea
                            anchors.fill: parent
                            z: 20
                            visible: !gridCellItem.isAdd

                            Repeater {
                                model: gridCellItem.windowsList

                                delegate: WorkspaceWindow {
                                    id: wWin
                                    required property var modelData
                                    overview: overviewRoot
                                    windowData: modelData
                                    workspaceId: gridCellItem.wsId
                                    toplevel: overviewRoot.toplevelForWindow(modelData)
                                }
                            }
                        }

                        // 6. TRAILING '+' ADD WORKSPACE CARD
                        Item {
                            anchors.fill: parent
                            visible: gridCellItem.isAdd

                            Column {
                                anchors.centerIn: parent
                                spacing: 12

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "+"
                                    font.pixelSize: 36
                                    font.weight: Font.Light
                                    color: cellHoverArea.containsMouse
                                        ? NexaUI.NexaColors.primary
                                        : NexaUI.NexaColors.mutedText
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "New Workspace"
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 12
                                    font.letterSpacing: 2
                                    color: cellHoverArea.containsMouse
                                        ? NexaUI.NexaColors.text
                                        : NexaUI.NexaColors.mutedText
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // FOOTER HINT (Ryoku Monospace Key Legend)
    // ============================================================
    Text {
        id: footerHint
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 32
        visible: overviewRoot.managerVisible

        text: "SCROLL / TAB  CYCLE      ALT+TAB  DESKTOP      DRAG  MOVE      ✕  CLOSE      R-CLICK / ENTER  GO      ESC  DISMISS"
        color: NexaUI.NexaColors.mutedText
        font.family: NexaUI.NexaTypography.familyMono
        font.pixelSize: 10
        font.letterSpacing: 2
        opacity: 0.75
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: (e) => {
            if (e.angleDelta.y === 0 || overviewRoot.slotModel.length === 0) return
            const d = e.angleDelta.y < 0 ? 1 : -1
            overviewRoot.selectedSlotIndex = ((overviewRoot.selectedSlotIndex + d) % overviewRoot.slotModel.length + overviewRoot.slotModel.length) % overviewRoot.slotModel.length
        }
    }

    // ============================================================
    // FLOATING DRAG GHOST (Follows Cursor with Hard Brutalist Shadow)
    // ============================================================
    Item {
        anchors.fill: parent
        z: 9999
        visible: overviewRoot.dragActive

        // Brutalist Shadow
        Rectangle {
            x: dragGhost.x + 8
            y: dragGhost.y + 8
            width: dragGhost.width
            height: dragGhost.height
            radius: 6
            color: Qt.rgba(0, 0, 0, 0.85)
        }

        // Ghost Card
        Rectangle {
            id: dragGhost
            width: 160
            height: 90
            x: overviewRoot.dragX - width / 2
            y: overviewRoot.dragY - height / 2
            radius: 6
            color: NexaUI.NexaColors.surfaceContainerHigh
            border.width: 2
            border.color: NexaUI.NexaColors.primary
            scale: overviewRoot.dragActive ? 1.0 : 0.9
            clip: true
            Behavior on scale { NumberAnimation { duration: 120 } }

            Column {
                anchors.centerIn: parent
                spacing: 4
                visible: overviewRoot.dragToplevel === null

                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 32; height: 32
                    source: AppLauncher.AppRegistry.resolveAppIcon(overviewRoot.dragClass)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: overviewRoot.dragClass || overviewRoot.dragTitle
                    color: NexaUI.NexaColors.text
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: NexaUI.NexaTypography.size2Xs
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    width: 140
                }
            }

            ScreencopyView {
                anchors.fill: parent
                captureSource: overviewRoot.dragToplevel
                live: false
                paintCursor: false
                visible: overviewRoot.dragToplevel !== null
            }
        }
    }
}
