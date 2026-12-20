//@ pragma IconTheme breeze-dark
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "modules/bar"
import "island"
import "modules/lockscreen" as LockScreenModule
import "modules/nightlight" as NightLightModule
import "modules/wallpaper" as WallpaperModule
import "modules/waveform" as WaveformModule
import "modules/visualizer" as VisualizerModule
import "modules/dock" as DockModule
import "modules/desktopWidgets" as DesktopWidgetsModule
import "modules/recorder" as RecorderModule
import "modules/search" as SearchModule
import "modules/display" as DisplayModule
import "services" as Services
import "NewNexaUI" as NexaUI

ShellRoot {
    Component.onCompleted: {
        Services.DesktopTheme.manage = true
        // Ensure Battery service is initialized at startup
        const _ = Services.Battery.percentage
        const __ = Services.NexaDaemon.connected
    }

    Connections {
        target: Quickshell
        function onReloadCompleted() {
            Quickshell.inhibitReloadPopup()
        }
    }

    NightLightModule.NightLightScheduler {}
    IpcHandler {
        target: "wallpaperSlideshow"
        function next() {
            if (!lockScreen.locked) {
                Quickshell.execDetached([
                    Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad",
                    "wallpaper", "slideshow", "next"
                ])
            }
        }
        function reload() {}
    }
    WaveformModule.DesktopWaveform {}
    Variants {
        model: Quickshell.screens
        delegate: VisualizerModule.Visualizer {
            required property var modelData
            screen: modelData
        }
    }
    Loader {
        active: Services.DockConfig.enabled
        sourceComponent: DockModule.Dock {}
    }

    GlobalShortcut {
        appid: "shnx-shell"
        name: "utility-dock"
        description: "Toggle NEXA desktop dock"
        onPressed: Services.DockConfig.setEnabled(!Services.DockConfig.enabled)
    }

    GlobalShortcut {
        appid: "nexa"
        name: "dock"
        description: "Toggle NEXA desktop dock"
        onPressed: Services.DockConfig.setEnabled(!Services.DockConfig.enabled)
    }

    IpcHandler {
        target: "dock"
        function toggle() { Services.DockConfig.setEnabled(!Services.DockConfig.enabled) }
        function open() { Services.DockConfig.setEnabled(true) }
        function close() { Services.DockConfig.setEnabled(false) }
    }
    DesktopWidgetsModule.DesktopWidgets {}
    RecorderModule.RecordPill {}
    SearchModule.SearchCenter {}
    DisplayModule.MonitorIdentifyOverlay {}
    DisplayModule.DisplayProjectionOsd {}

    Process {
        id: notificationDaemonStartup

        command: [
            "sh",
            "-c",
            "busctl --user status org.freedesktop.Notifications >/dev/null 2>&1 "
            + "|| exec \"$HOME/.config/nexa/rust/target/release/nexad\" notifications daemon"
        ]

        running: true
    }

    // Power & Network background watchers are managed by the unified nexad autostart subsystem
    // to avoid duplicate D-Bus threads and redundant wakeups.

    Process {
        id: slideshowDaemonStartup

        command: [
            Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad",
            "wallpaper",
            "slideshow",
            "daemon"
        ]

        running: true
        onExited: (exitCode) => {
            if (exitCode !== 0) daemonRestartTimer.restart()
        }
    }

    Timer {
        id: daemonRestartTimer
        interval: 2000
        repeat: false
        onTriggered: slideshowDaemonStartup.running = true
    }

    Process {
        id: settingsStateRestore

        command: [
            Quickshell.env("HOME")
            + "/.config/nexa/rust/target/release/nexad",
            "state",
            "restore"
        ]

        running: true
    }

    Process {
        id: desktopAppsIndexer

        command: [
            Quickshell.env("HOME")
            + "/.config/nexa/rust/target/release/nexad",
            "appLauncher",
            "index"
        ]

        running: true
    }
   
    Loader {
        id: workspaceLoader
        active: false
        source: "modules/workspace/WorkspaceManager.qml"
        onLoaded: {
            if (item) {
                item.openManager()
            }
        }
    }

    IpcHandler {
        target: "workspaceManager"
        function open() {
            if (!workspaceLoader.active) {
                workspaceLoader.active = true
            } else if (workspaceLoader.item) {
                workspaceLoader.item.openManager()
            }
        }
        function close() {
            if (workspaceLoader.item) {
                workspaceLoader.item.closeManager()
            }
        }
        function toggle() {
            if (!workspaceLoader.active) {
                workspaceLoader.active = true
            } else if (workspaceLoader.item) {
                workspaceLoader.item.toggleManager()
            }
        }
    }

    Loader {
        id: workspaceSwitcherLoader
        active: false
        source: "modules/workspace/WorkspaceSwitcher.qml"
        property string pendingMode: "toggle"
        onLoaded: {
            if (!item) return
            if (pendingMode === "next") item.cycleNext()
            else if (pendingMode === "prev") item.cyclePrev()
            else if (pendingMode === "open") item.openSwitcher(0)
            else item.toggleSwitcher()
        }
    }

    IpcHandler {
        target: "workspaceSwitcher"
        function open() {
            if (!workspaceSwitcherLoader.active) {
                workspaceSwitcherLoader.pendingMode = "open"
                workspaceSwitcherLoader.active = true
            } else if (workspaceSwitcherLoader.item) {
                workspaceSwitcherLoader.item.openSwitcher(0)
            }
        }
        function close() {
            if (workspaceSwitcherLoader.item) {
                workspaceSwitcherLoader.item.closeSwitcher()
            }
        }
        function toggle() {
            if (!workspaceSwitcherLoader.active) {
                workspaceSwitcherLoader.pendingMode = "toggle"
                workspaceSwitcherLoader.active = true
            } else if (workspaceSwitcherLoader.item) {
                workspaceSwitcherLoader.item.toggleSwitcher()
            }
        }
        function next() {
            if (!workspaceSwitcherLoader.active) {
                workspaceSwitcherLoader.pendingMode = "next"
                workspaceSwitcherLoader.active = true
            } else if (workspaceSwitcherLoader.item) {
                workspaceSwitcherLoader.item.cycleNext()
            }
        }
        function prev() {
            if (!workspaceSwitcherLoader.active) {
                workspaceSwitcherLoader.pendingMode = "prev"
                workspaceSwitcherLoader.active = true
            } else if (workspaceSwitcherLoader.item) {
                workspaceSwitcherLoader.item.cyclePrev()
            }
        }
    }
    

    Variants {
        model: Quickshell.screens
        delegate: TopBar {
            required property var modelData
            readonly property int screenIndex: Math.max(0, Quickshell.screens.indexOf(modelData))
            screen: modelData
            isPrimaryBarInstance: screenIndex === 0
            visible: Services.BarConfig.multiMonitorMode !== "primary" || screenIndex === 0
        }
    }

    Island {
        id: dynamicIsland
        visible: Services.BarConfig.isIslandMode
        onRequestCenterLauncher: function(action) {
            if (!centerLauncherLoader.item) return
            if (action === "open") centerLauncherLoader.item.openLauncher()
            else if (action === "close") centerLauncherLoader.item.closeLauncher()
            else centerLauncherLoader.item.toggleLauncher()
        }
    }

    Loader {
        id: osdOverlayLoader
        active: !Services.BarConfig.isIslandMode
        sourceComponent: OsdOverlay {
            island: dynamicIsland
        }
    }

    Loader {
        id: notificationToastLoader
        active: !Services.BarConfig.isIslandMode
        source: "modules/notifications/NotificationToastOverlay.qml"
    }

    Loader {
        id: centerLauncherLoader
        active: !Services.BarConfig.isIslandMode
        source: "modules/appLauncher/AppLauncherCenter.qml"
    }

    // WallpaperView loads on first open (saves ~350MB RAM until used) and stays warm once opened
    Timer {
        id: wallpaperPreloadTimer
        interval: 3200
        running: false
        repeat: false
        onTriggered: {
            if (!wallpaperLoader.active) {
                wallpaperLoader.asynchronous = true
                wallpaperLoader.active = true
            }
        }
    }

    Loader {
        id: wallpaperLoader
        active: false
        asynchronous: false
        property string pendingMonitor: ""
        property bool pendingOpenOnLoad: false
        source: "modules/wallpaper/WallpaperView.qml"
        onLoaded: {
            if (item) {
                if (wallpaperLoader.pendingMonitor !== "") {
                    item.overrideMonitorTarget = wallpaperLoader.pendingMonitor
                    wallpaperLoader.pendingMonitor = ""
                }
                if (wallpaperLoader.pendingOpenOnLoad) {
                    wallpaperLoader.pendingOpenOnLoad = false
                    item.visible = true
                }
            }
        }
    }

    GlobalShortcut {
        appid: "nexa"
        name: "wallpaper"
        description: "Toggle NEXA wallpaper picker"

        onPressed: {
            wallpaperPreloadTimer.stop()
            if (!wallpaperLoader.item) {
                wallpaperLoader.asynchronous = false
                wallpaperLoader.pendingOpenOnLoad = true
                wallpaperLoader.active = true
            } else {
                wallpaperLoader.item.visible = !wallpaperLoader.item.visible
            }
        }
    }

    IpcHandler {
        target: "wallpaper"
        function toggle() {
            wallpaperPreloadTimer.stop()
            if (!wallpaperLoader.item) {
                wallpaperLoader.asynchronous = false
                wallpaperLoader.pendingOpenOnLoad = true
                wallpaperLoader.active = true
            } else {
                wallpaperLoader.item.visible = !wallpaperLoader.item.visible
            }
        }
        function open() {
            wallpaperPreloadTimer.stop()
            if (!wallpaperLoader.item) {
                wallpaperLoader.asynchronous = false
                wallpaperLoader.pendingOpenOnLoad = true
                wallpaperLoader.active = true
            } else {
                wallpaperLoader.item.visible = true
            }
        }
        function openForMonitor(monName: string) {
            wallpaperPreloadTimer.stop()
            if (!wallpaperLoader.item) {
                wallpaperLoader.asynchronous = false
                wallpaperLoader.pendingMonitor = monName
                wallpaperLoader.pendingOpenOnLoad = true
                wallpaperLoader.active = true
            } else {
                wallpaperLoader.item.overrideMonitorTarget = monName
                wallpaperLoader.item.visible = true
            }
        }
        function close() {
            if (wallpaperLoader.item) {
                wallpaperLoader.item.visible = false
            }
        }
    }

    Item {
        id: wallpaperView
        visible: false
        onVisibleChanged: {
            if (visible) {
                wallpaperPreloadTimer.stop()
                if (!wallpaperLoader.item) {
                    wallpaperLoader.asynchronous = false
                    wallpaperLoader.pendingOpenOnLoad = true
                    wallpaperLoader.active = true
                } else {
                    wallpaperLoader.item.visible = true
                }
            }
        }
        function forceActiveFocus() {
            if (wallpaperLoader.item) {
                wallpaperLoader.item.visible = true
            }
        }
    }

    Connections {
        target: wallpaperLoader.item
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (wallpaperLoader.item && !wallpaperLoader.item.visible) {
                wallpaperView.visible = false
                wallpaperUnloadTimer.restart()
            } else {
                wallpaperUnloadTimer.stop()
            }
        }
    }

    Timer {
        id: wallpaperUnloadTimer
        interval: 90000
        repeat: false
        onTriggered: {
            if (wallpaperLoader.item && !wallpaperLoader.item.visible) {
                wallpaperLoader.active = false
            }
        }
    }

    Loader {
        id: clipboardLoader
        active: false
        source: "modules/clipboard/Clipboard.qml"
        onLoaded: {
            if (item) {
                item.openClipboard()
            }
        }
    }

    IpcHandler {
        target: "clipboard"

        function open() {
            if (!clipboardLoader.active) {
                clipboardLoader.active = true
            } else if (clipboardLoader.item) {
                clipboardLoader.item.openClipboard()
            }
        }

        function close() {
            if (clipboardLoader.item) {
                clipboardLoader.item.closeClipboard()
            }
        }

        function toggle() {
            if (!clipboardLoader.active) {
                clipboardLoader.active = true
            } else if (clipboardLoader.item) {
                clipboardLoader.item.toggleClipboard()
            }
        }
    }

    // Demand-load Settings & Controls on first open and reclaim RAM after 90s idle closed
    Timer {
        id: settingsPreloadTimer
        interval: 2200
        running: false
        repeat: false
    }

    Timer {
        id: settingsUnloadTimer
        interval: 90000
        repeat: false
        onTriggered: {
            if (settingsLoader.item && !settingsLoader.item.visible) {
                settingsLoader.active = false
            }
        }
    }

    Connections {
        target: settingsLoader.item
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (settingsLoader.item && !settingsLoader.item.visible) {
                settingsUnloadTimer.restart()
            } else {
                settingsUnloadTimer.stop()
            }
        }
    }

    Timer {
        id: controlsUnloadTimer
        interval: 90000
        repeat: false
        onTriggered: {
            if (controlsLoader.item && !controlsLoader.item.visible) {
                controlsLoader.active = false
            }
        }
    }

    Connections {
        target: controlsLoader.item
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (controlsLoader.item && !controlsLoader.item.visible) {
                controlsUnloadTimer.restart()
            } else {
                controlsUnloadTimer.stop()
            }
        }
    }

    Loader {
        id: settingsLoader
        active: false
        asynchronous: false
        source: "modules/settings/SettingsWindow.qml"
        property var pendingAction: null

        onLoaded: {
            if (item && pendingAction) {
                pendingAction()
                pendingAction = null
            }
        }
    }

    IpcHandler {
        target: "settings"

        function open(tabName: string) {
            settingsPreloadTimer.stop()
            if (settingsLoader.item) {
                settingsLoader.item.openWindow(tabName || "")
            } else {
                settingsLoader.asynchronous = false
                settingsLoader.pendingAction = function() {
                    if (settingsLoader.item) settingsLoader.item.openWindow(tabName || "")
                }
                settingsLoader.active = true
            }
        }

        function openTab(tabName: string) {
            open(tabName)
        }

        function openSubTab(subTab: string) {
            Services.DesktopTheme.currentThemeSubTab = subTab
            open("system")
        }

        function openLockSubTab(subTab: string) {
            Services.LockScreen.currentLockSubTab = subTab
            open("lock")
        }

        function close() {
            if (settingsLoader.item) {
                settingsLoader.item.closeWindow()
            }
        }

        function toggle() {
            settingsPreloadTimer.stop()
            if (settingsLoader.item) {
                settingsLoader.item.toggleWindow()
            } else {
                settingsLoader.asynchronous = false
                settingsLoader.pendingAction = function() {
                    if (settingsLoader.item) settingsLoader.item.openWindow()
                }
                settingsLoader.active = true
            }
        }

        function toggleWindow() {
            toggle()
        }
    }

    IpcHandler {
        target: "lockSettings"

        function open(tabName: string) {
            settingsPreloadTimer.stop()
            if (settingsLoader.item) {
                settingsLoader.item.openWindow(tabName || "lock")
            } else {
                settingsLoader.asynchronous = false
                settingsLoader.pendingAction = function() {
                    if (settingsLoader.item) settingsLoader.item.openWindow(tabName || "lock")
                }
                settingsLoader.active = true
            }
        }

        function openTab(tabName: string) {
            open(tabName)
        }

        function openSubTab(subTab: string) {
            Services.DesktopTheme.currentThemeSubTab = subTab
            open("system")
        }

        function openLockSubTab(subTab: string) {
            Services.LockScreen.currentLockSubTab = subTab
            open("lock")
        }

        function close() {
            if (settingsLoader.item) {
                settingsLoader.item.closeWindow()
            }
        }

        function toggle() {
            settingsPreloadTimer.stop()
            if (settingsLoader.item) {
                settingsLoader.item.toggleWindow()
            } else {
                settingsLoader.asynchronous = false
                settingsLoader.pendingAction = function() {
                    if (settingsLoader.item) settingsLoader.item.openWindow("lock")
                }
                settingsLoader.active = true
            }
        }
    }

    IpcHandler {
        target: "shader"

        function set(shaderId: string) {
            NexaUI.NexaOptics.setShader(shaderId || "off")
        }

        function toggle() {
            NexaUI.NexaOptics.toggleShader()
        }

        function get(): string {
            return NexaUI.NexaOptics.activeShader
        }

        function getTime(): real {
            return NexaUI.NexaOptics.globalShaderTime
        }
    }

    LockScreenModule.LockScreen {
        id: lockScreen
    }

    Loader {
        id: controlsLoader
        active: false
        asynchronous: false
        source: "modules/controls/ControlsWindow.qml"
        property var pendingAction: null

        onLoaded: {
            if (item) {
                if (item.openSettingsRequested) {
                    item.openSettingsRequested.connect(function(tab) {
                        settingsPreloadTimer.stop()
                        const targetTab = tab || "profile"
                        if (settingsLoader.item) {
                            settingsLoader.item.openWindow(targetTab)
                        } else {
                            settingsLoader.asynchronous = false
                            settingsLoader.pendingAction = function() {
                                if (settingsLoader.item) settingsLoader.item.openWindow(targetTab)
                            }
                            settingsLoader.active = true
                        }
                    })
                }
                if (pendingAction) {
                    pendingAction()
                    pendingAction = null
                }
            }
        }
    }

    IpcHandler {
        target: "controls"

        function open() {
            if (controlsLoader.item) {
                controlsLoader.item.open()
            } else {
                controlsLoader.asynchronous = false
                controlsLoader.pendingAction = function() {
                    if (controlsLoader.item) controlsLoader.item.open()
                }
                controlsLoader.active = true
            }
        }

        function close() {
            if (controlsLoader.item) {
                controlsLoader.item.close()
            }
        }

        function toggle() {
            if (controlsLoader.item) {
                controlsLoader.item.toggle()
            } else {
                controlsLoader.asynchronous = false
                controlsLoader.pendingAction = function() {
                    if (controlsLoader.item) controlsLoader.item.open()
                }
                controlsLoader.active = true
            }
        }
    }

    // Demand-load Live Keybindings Cheat-Sheet (Super + /) and reclaim RAM after 90s closed
    Loader {
        id: keybindsLoader
        active: false
        source: "modules/keybinds/KeybindsOverlay.qml"
        onLoaded: {
            if (item) item.openOverlay()
        }
    }

    Connections {
        target: keybindsLoader.item
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (keybindsLoader.item && !keybindsLoader.item.visible) {
                keybindsUnloadTimer.restart()
            } else {
                keybindsUnloadTimer.stop()
            }
        }
    }

    Timer {
        id: keybindsUnloadTimer
        interval: 90000
        repeat: false
        onTriggered: {
            if (keybindsLoader.item && !keybindsLoader.item.visible) {
                keybindsLoader.active = false
            }
        }
    }

    IpcHandler {
        target: "keybinds"
        function open() {
            if (!keybindsLoader.active) keybindsLoader.active = true
            else if (keybindsLoader.item) keybindsLoader.item.openOverlay()
        }
        function close() {
            if (keybindsLoader.item) keybindsLoader.item.closeOverlay()
        }
        function toggle() {
            if (!keybindsLoader.active) keybindsLoader.active = true
            else if (keybindsLoader.item) keybindsLoader.item.toggleOverlay()
        }
    }
}




