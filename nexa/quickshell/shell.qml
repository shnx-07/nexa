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
    WallpaperModule.WallpaperSlideshowScheduler {
        isLocked: lockScreen.locked
    }
    WaveformModule.DesktopWaveform {}
    Variants {
        model: Quickshell.screens
        delegate: VisualizerModule.Visualizer {
            required property var modelData
            screen: modelData
        }
    }
    DockModule.Dock {}
    DesktopWidgetsModule.DesktopWidgets {}
    RecorderModule.RecordPill {}
    SearchModule.SearchCenter {}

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
    

    TopBar {}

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

    Loader {
        id: wallpaperLoader
        active: false
        source: "modules/wallpaper/WallpaperView.qml"
        onLoaded: {
            if (item) {
                item.visible = true
            }
        }
    }

    GlobalShortcut {
        appid: "nexa"
        name: "wallpaper"
        description: "Toggle NEXA wallpaper picker"

        onPressed: {
            if (!wallpaperLoader.active) {
                wallpaperLoader.active = true
            } else if (wallpaperLoader.item) {
                wallpaperLoader.item.visible = !wallpaperLoader.item.visible
                if (!wallpaperLoader.item.visible) {
                    wallpaperLoader.active = false
                }
            } else {
                wallpaperLoader.active = false
            }
        }
    }

    IpcHandler {
        target: "wallpaper"
        function toggle() {
            if (!wallpaperLoader.active) {
                wallpaperLoader.active = true
            } else if (wallpaperLoader.item) {
                wallpaperLoader.item.visible = !wallpaperLoader.item.visible
                if (!wallpaperLoader.item.visible) {
                    wallpaperLoader.active = false
                }
            } else {
                wallpaperLoader.active = false
            }
        }
        function open() {
            if (!wallpaperLoader.active) {
                wallpaperLoader.active = true
            } else if (wallpaperLoader.item) {
                wallpaperLoader.item.visible = true
                wallpaperLoader.item.forceActiveFocus()
            }
        }
        function close() {
            if (wallpaperLoader.item) {
                wallpaperLoader.item.visible = false
            }
            wallpaperLoader.active = false
        }
    }

    Item {
        id: wallpaperView
        visible: false
        onVisibleChanged: {
            if (visible) {
                wallpaperLoader.active = true
            }
        }
        function forceActiveFocus() {
            if (wallpaperLoader.item) {
                wallpaperLoader.item.forceActiveFocus()
            }
        }
    }

    Connections {
        target: wallpaperLoader.item
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (wallpaperLoader.item && !wallpaperLoader.item.visible) {
                wallpaperLoader.active = false
                wallpaperView.visible = false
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

    Connections {
        target: clipboardLoader.item
        ignoreUnknownSignals: true
        function onWindowAliveChanged() {
            if (clipboardLoader.item && !clipboardLoader.item.windowAlive) {
                clipboardLoader.active = false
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

    // Settings is loaded on-demand when requested via IPC or shortcut
    Timer {
        id: settingsPreloadTimer
        interval: 1500
        running: false
        repeat: false
        onTriggered: {
            if (!settingsLoader.active) {
                settingsLoader.active = true
            }
        }
    }

    Loader {
        id: settingsLoader
        active: false
        source: "modules/settings/SettingsWindow.qml"
        property var pendingAction: null

        onLoaded: {
            if (item && pendingAction) {
                pendingAction()
                pendingAction = null
            }
        }
    }

    Connections {
        target: settingsLoader.item
        ignoreUnknownSignals: true
        function onWindowAliveChanged() {
            if (settingsLoader.item && !settingsLoader.item.windowAlive) {
                settingsLoader.active = false
                if (typeof gc === "function") gc()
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
                settingsLoader.pendingAction = function() {
                    if (settingsLoader.item) settingsLoader.item.openWindow()
                }
                settingsLoader.active = true
            }
        }
    }

    IpcHandler {
        target: "lockSettings"

        function open(tabName: string) {
            settingsPreloadTimer.stop()
            if (settingsLoader.item) {
                settingsLoader.item.openWindow(tabName || "lock")
            } else {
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
        source: "modules/controls/ControlsWindow.qml"
        property var pendingAction: null

        onLoaded: {
            if (item && pendingAction) {
                pendingAction()
                pendingAction = null
            }
        }
    }

    Connections {
        target: controlsLoader.item
        ignoreUnknownSignals: true
        function onWindowAliveChanged() {
            if (controlsLoader.item && !controlsLoader.item.windowAlive) {
                controlsLoader.active = false
                if (typeof gc === "function") gc()
            }
        }
    }

    IpcHandler {
        target: "controls"

        function open() {
            if (controlsLoader.item) {
                controlsLoader.item.open()
            } else {
                controlsLoader.active = false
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
                controlsLoader.active = false
                controlsLoader.pendingAction = function() {
                    if (controlsLoader.item) controlsLoader.item.open()
                }
                controlsLoader.active = true
            }
        }
    }
}




