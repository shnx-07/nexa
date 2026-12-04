import QtQuick
import Quickshell
import Quickshell.Wayland
import "../visualizer/Singletons" as VizCfg

PanelWindow {
    id: root

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell"
    WlrLayershell.keyboardFocus: windowAlive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    focusable: true
    color: "transparent"

    visible: windowAlive
    property bool windowAlive: false
    property bool reopenAfterVizEdit: false

    function openWindow(initialTab) {
        reopenAfterVizEdit = false
        windowAlive = true
        if (initialTab && initialTab !== "") {
            panel.tab = initialTab
            panel.openTab(initialTab)
        } else {
            panel.open()
        }
        panel.visible = true
        panel.forceActiveFocus()
    }

    function closeWindow() {
        windowAlive = false
        panel.close()
    }

    function toggleWindow() {
        if (!windowAlive || !panel.visible) {
            openWindow()
        } else {
            closeWindow()
        }
    }

    SettingsPanel {
        id: panel
        width: root.width
        height: root.height

        onVizEditRequested: {
            root.reopenAfterVizEdit = true
            root.closeWindow()
        }

        Connections {
            target: panel
            function onVisibleChanged() {
                if (!panel.visible) {
                    root.windowAlive = false
                }
            }
        }
    }

    Connections {
        target: VizCfg.Config
        function onEditingChanged() {
            if (!VizCfg.Config.editing && root.reopenAfterVizEdit) {
                root.reopenAfterVizEdit = false
                root.windowAlive = true
                panel.tab = "widgets"
                panel.open()
                panel.visible = true
                panel.forceActiveFocus()
            }
        }
    }
}
