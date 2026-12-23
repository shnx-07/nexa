import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../workspace" as WorkspaceModule
import "../battery" as BatteryModule
import "../network" as NetworkModule
import "../power" as PowerModule
import "../../decorations/ConstellationRail" as ConstellationRailModule

PanelWindow {
    id: root

    // ============================================================
    // NEXA BAR (Supports Island, Full, Fit, Dock, Notch + 3 Lanes)
    // ============================================================

    property bool isPrimaryBarInstance: true
    readonly property string barPosition: Services.BarConfig.position || "top"
    readonly property bool isVertical: barPosition === "left" || barPosition === "right"
    readonly property bool isAutohide: Services.BarConfig.autohide || false
    readonly property string barForm: Services.BarConfig.form || "island"
    readonly property bool isIslandMode: barForm === "island"
    readonly property real scaleFactor: Services.BarConfig.barScale || 1.0
    readonly property int baseSize: Services.BarConfig.height || NexaUI.NexaTokens.barHeight
    readonly property int effectiveSize: Math.round(baseSize * scaleFactor)

    readonly property color barAccent: {
        if (Services.BarConfig.accentFollowsWallpaper) return NexaUI.NexaColors.primary;
        const slot = Services.BarConfig.accentSlot;
        if (slot === "secondary") return NexaUI.NexaColors.secondary;
        if (slot === "tertiary") return NexaUI.NexaColors.tertiary;
        if (slot === "error") return NexaUI.NexaColors.error;
        if (slot === "info") return NexaUI.NexaColors.info;
        if (slot === "success") return NexaUI.NexaColors.success;
        if (slot === "warning") return NexaUI.NexaColors.warning;
        if (slot === "text") return NexaUI.NexaColors.text;
        return NexaUI.NexaColors.primary;
    }

    property bool isHovered: false
    property bool isRevealed: !isAutohide || isHovered

    SystemClock {
        id: barClock
        precision: SystemClock.Minutes
    }

    Timer {
        id: hideTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (!root.isHovered && root.isAutohide) {
                root.isRevealed = false;
            }
        }
    }

    Loader {
        id: clockPopupLoader
        active: false
        source: "ClockWeatherPopup.qml"
        property bool pendingToggle: false
        onLoaded: {
            if (pendingToggle && item) {
                pendingToggle = false;
                item.toggle();
            }
        }
    }
    QtObject {
        id: clockPopup
        function toggle() {
            if (!clockPopupLoader.active) {
                clockPopupLoader.pendingToggle = true;
                clockPopupLoader.active = true;
            } else if (clockPopupLoader.item) {
                clockPopupLoader.item.toggle();
            }
        }
    }

    NotificationPopup {
        id: notifPopup
    }

    Loader {
        id: musicPopupLoader
        active: false
        source: "MusicPopup.qml"
        property bool pendingToggle: false
        property real pendingX: -1
        property real pendingY: -1
        onLoaded: {
            if (pendingToggle && item) {
                pendingToggle = false;
                item.toggle(pendingX, pendingY);
            }
        }
    }
    QtObject {
        id: musicPopup
        function toggle(ax, ay) {
            if (!musicPopupLoader.active) {
                musicPopupLoader.pendingX = ax !== undefined ? ax : -1;
                musicPopupLoader.pendingY = ay !== undefined ? ay : -1;
                musicPopupLoader.pendingToggle = true;
                musicPopupLoader.active = true;
            } else if (musicPopupLoader.item) {
                musicPopupLoader.item.toggle(ax, ay);
            }
        }
    }

    Loader {
        id: volumePopupLoader
        active: false
        source: "VolumePopup.qml"
        property bool pendingToggle: false
        property real pendingX: -1
        property real pendingY: -1
        onLoaded: {
            if (pendingToggle && item) {
                pendingToggle = false;
                item.toggle(pendingX, pendingY);
            }
        }
    }
    QtObject {
        id: volumePopup
        readonly property bool muted: Services.SystemState.muted || false
        readonly property int volumePct: Services.SystemState.volume !== undefined ? Services.SystemState.volume : 85
        function toggle(ax, ay) {
            if (!volumePopupLoader.active) {
                volumePopupLoader.pendingX = ax !== undefined ? ax : -1;
                volumePopupLoader.pendingY = ay !== undefined ? ay : -1;
                volumePopupLoader.pendingToggle = true;
                volumePopupLoader.active = true;
            } else if (volumePopupLoader.item) {
                volumePopupLoader.item.toggle(ax, ay);
            }
        }
    }

    Loader {
        id: brightnessPopupLoader
        active: false
        source: "BrightnessPopup.qml"
        property bool pendingToggle: false
        property real pendingX: -1
        property real pendingY: -1
        onLoaded: {
            if (pendingToggle && item) {
                pendingToggle = false;
                item.toggle(pendingX, pendingY);
            }
        }
    }
    QtObject {
        id: brightnessPopup
        readonly property int brightnessPct: Services.SystemState.brightness !== undefined ? Services.SystemState.brightness : 100
        function toggle(ax, ay) {
            if (!brightnessPopupLoader.active) {
                brightnessPopupLoader.pendingX = ax !== undefined ? ax : -1;
                brightnessPopupLoader.pendingY = ay !== undefined ? ay : -1;
                brightnessPopupLoader.pendingToggle = true;
                brightnessPopupLoader.active = true;
            } else if (brightnessPopupLoader.item) {
                brightnessPopupLoader.item.toggle(ax, ay);
            }
        }
    }

    Loader {
        id: powerPopupLoader
        active: false
        source: "../power/PowerPopup.qml"
        property bool pendingToggle: false
        property real pendingX: -1
        property real pendingY: -1
        onLoaded: {
            if (pendingToggle && item) {
                pendingToggle = false;
                item.toggle(pendingX, pendingY);
            }
        }
    }
    QtObject {
        id: powerPopup
        function toggle(ax, ay) {
            if (!powerPopupLoader.active) {
                powerPopupLoader.pendingX = ax !== undefined ? ax : -1;
                powerPopupLoader.pendingY = ay !== undefined ? ay : -1;
                powerPopupLoader.pendingToggle = true;
                powerPopupLoader.active = true;
            } else if (powerPopupLoader.item) {
                powerPopupLoader.item.toggle(ax, ay);
            }
        }
    }

    Loader {
        id: performancePopupLoader
        active: false
        source: "PerformancePopup.qml"
        property bool pendingToggle: false
        property real pendingX: -1
        property real pendingY: -1
        onLoaded: {
            if (pendingToggle && item) {
                pendingToggle = false;
                item.toggle(pendingX, pendingY);
            }
        }
    }
    QtObject {
        id: performancePopup
        function toggle(ax, ay) {
            if (!performancePopupLoader.active) {
                performancePopupLoader.pendingX = ax !== undefined ? ax : -1;
                performancePopupLoader.pendingY = ay !== undefined ? ay : -1;
                performancePopupLoader.pendingToggle = true;
                performancePopupLoader.active = true;
            } else if (performancePopupLoader.item) {
                performancePopupLoader.item.toggle(ax, ay);
            }
        }
    }
    IpcHandler {
        enabled: root.isPrimaryBarInstance
        target: "musicPopup"
        function toggle() { musicPopup.toggle(-1, -1); }
        function open() {
            if (!musicPopupLoader.active || (musicPopupLoader.item && !musicPopupLoader.item.open))
                musicPopup.toggle(-1, -1);
        }
        function close() { if (musicPopupLoader.item) musicPopupLoader.item.close(); }
    }

    IpcHandler {
        enabled: root.isPrimaryBarInstance
        target: "performancePopup"
        function toggle() { performancePopup.toggle(-1, -1); }
        function open() { performancePopup.toggle(-1, -1); }
    }

    IpcHandler {
        enabled: root.isPrimaryBarInstance
        target: "powerPopup"
        function toggle() { powerPopup.toggle(-1, -1); }
        function open() { powerPopup.toggle(-1, -1); }
    }
    property var _wifiWidgetRef: null
    property var _bluetoothWidgetRef: null
    IpcHandler {
        enabled: root.isPrimaryBarInstance
        target: "wifi"
        function toggle() { if (root._wifiWidgetRef) root._wifiWidgetRef.togglePopup(); }
        function open() { if (root._wifiWidgetRef) root._wifiWidgetRef.openPopup(); }
        function close() { if (root._wifiWidgetRef) root._wifiWidgetRef.closePopup(); }
    }
    IpcHandler {
        enabled: root.isPrimaryBarInstance
        target: "bluetooth"
        function toggle() { if (root._bluetoothWidgetRef) root._bluetoothWidgetRef.togglePopup(); }
        function open() { if (root._bluetoothWidgetRef) root._bluetoothWidgetRef.openPopup(); }
        function close() { if (root._bluetoothWidgetRef) root._bluetoothWidgetRef.closePopup(); }
    }

    anchors {
        top: barPosition !== "bottom"
        bottom: barPosition !== "top"
        left: barPosition !== "right"
        right: barPosition !== "left"
    }

    readonly property int outerTopGap: isVertical ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapTop, 8) : Services.BarConfig.gapTop) : (barPosition === "top" ? (barForm === "dock" ? Math.max(Services.BarConfig.gapTop, 6) : Services.BarConfig.gapTop) : 0)
    readonly property int outerBottomGap: isVertical ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapBottom, 8) : Services.BarConfig.gapBottom) : (barPosition === "bottom" ? (barForm === "dock" ? Math.max(Services.BarConfig.gapBottom, 6) : Services.BarConfig.gapBottom) : 0)
    readonly property int outerLeftGap: !isVertical ? Services.BarConfig.gapLeft : (barPosition === "left" ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapLeft, 6) : Services.BarConfig.gapLeft) : 0)
    readonly property int outerRightGap: !isVertical ? Services.BarConfig.gapRight : (barPosition === "right" ? ((barForm === "fit" || barForm === "dock") ? Math.max(Services.BarConfig.gapRight, 6) : Services.BarConfig.gapRight) : 0)

    implicitHeight: isVertical ? 1 : Math.max(1, effectiveSize + outerTopGap + outerBottomGap)
    implicitWidth: isVertical ? Math.max(1, effectiveSize + outerLeftGap + outerRightGap) : 1

    color: "transparent"
    exclusionMode: isAutohide ? ExclusionMode.Ignore : ExclusionMode.Auto

    // ============================================================
    // BAR SURFACE CONTAINER
    // ============================================================
    Item {
        id: surfaceContainer
        anchors.fill: parent

        y: {
            if (!root.isAutohide) return 0;
            if (root.barPosition === "top") return root.isRevealed ? 0 : -(root.implicitHeight - 2);
            if (root.barPosition === "bottom") return root.isRevealed ? 0 : (root.implicitHeight - 2);
            return 0;
        }
        x: {
            if (!root.isAutohide) return 0;
            if (root.barPosition === "left") return root.isRevealed ? 0 : -(root.implicitWidth - 2);
            if (root.barPosition === "right") return root.isRevealed ? 0 : (root.implicitWidth - 2);
            return 0;
        }

        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            propagateComposedEvents: true
            onEntered: {
                hideTimer.stop();
                root.isHovered = true;
                root.isRevealed = true;
            }
            onExited: {
                root.isHovered = false;
                if (root.isAutohide) hideTimer.restart();
            }
        }

        // Outer Bar Shell Frame (handles Full / Fit / Dock / Notch / Island)
        Item {
            id: barShell
            readonly property bool isFitForm: !root.isVertical && (root.barForm === "fit" || root.barForm === "dock" || root.barForm === "notch")
            readonly property int notchShoulder: root.barForm === "notch" ? 16 : 0

            anchors {
                fill: parent
                topMargin: root.barForm === "notch" && root.barPosition === "top" ? 0 : root.outerTopGap
                bottomMargin: root.barForm === "notch" && root.barPosition === "bottom" ? 0 : root.outerBottomGap
                leftMargin: isFitForm ? 0 : root.outerLeftGap
                rightMargin: isFitForm ? 0 : root.outerRightGap
            }

            // Visible Bar Background Plate
            Rectangle {
                id: barBg
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: barShell.isFitForm
                    ? Math.min(parent.width - root.outerLeftGap - root.outerRightGap - 16, Math.max(200, (hLoader.item ? hLoader.item.fitWidth : 300) + barShell.notchShoulder * 2))
                    : parent.width

                radius: {
                    if (root.barForm === "full" || root.barForm === "island" || root.barForm === "notch") return 0;
                    if (root.barForm === "dock") return Math.min(12, Services.BarConfig.cornerRadius);
                    return Services.BarConfig.cornerRadius;
                }

                color: {
                    if (root.isIslandMode || root.barForm === "notch") return "transparent";
                    if (Services.BarConfig.frost) return NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.78);
                    return NexaUI.NexaColors.surface;
                }

                border.width: 0
                border.color: "transparent"

                // Flowing-shoulder Notch Shape (Ryoku BarSlot pattern)
                Shape {
                    id: notchShape
                    visible: root.barForm === "notch" && !root.isVertical
                    anchors.fill: parent
                    antialiasing: true
                    preferredRendererType: Shape.CurveRenderer

                    readonly property real sw: barShell.notchShoulder
                    readonly property real br: 9
                    readonly property real k: 0.55228475
                    readonly property real bodyLeft: sw
                    readonly property real bodyRight: width - sw
                    readonly property bool atTop: root.barPosition !== "bottom"

                    ShapePath {
                        strokeColor: Services.BarConfig.barBorder ? root.barAccent : "transparent"
                        strokeWidth: Services.BarConfig.barBorder ? NexaUI.NexaTokens.borderThin : 0
                        fillColor: Services.BarConfig.frost
                            ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.78)
                            : NexaUI.NexaColors.surface

                        startX: 0
                        startY: notchShape.atTop ? 0 : notchShape.height
                        PathLine { x: notchShape.width; y: notchShape.atTop ? 0 : notchShape.height }
                        PathCubic {
                            x: notchShape.bodyRight - notchShape.br
                            y: notchShape.atTop ? notchShape.height : 0
                            control1X: notchShape.bodyRight + (1 - notchShape.k) * notchShape.sw
                            control1Y: notchShape.atTop ? 0 : notchShape.height
                            control2X: notchShape.bodyRight + (1 - notchShape.k) * notchShape.br
                            control2Y: notchShape.atTop ? notchShape.height : 0
                        }
                        PathLine {
                            x: notchShape.bodyLeft + notchShape.br
                            y: notchShape.atTop ? notchShape.height : 0
                        }
                        PathCubic {
                            x: 0
                            y: notchShape.atTop ? 0 : notchShape.height
                            control1X: notchShape.bodyLeft - (1 - notchShape.k) * notchShape.br
                            control1Y: notchShape.atTop ? notchShape.height : 0
                            control2X: notchShape.bodyLeft - (1 - notchShape.k) * notchShape.sw
                            control2Y: notchShape.atTop ? 0 : notchShape.height
                        }
                    }
                }

                NexaUI.NexaShadow {
                    targetItem: barBg
                    elevation: (!root.isIslandMode && Services.BarConfig.depth) ? 2 : 0
                    spread: 0.10
                }

                // Horizontal Layout
                Loader {
                    id: hLoader
                    anchors.fill: parent
                    active: !root.isVertical
                    visible: active
                    sourceComponent: horizontalLayoutComponent
                }

                // Vertical Layout
                Loader {
                    id: vLoader
                    anchors.fill: parent
                    active: root.isVertical
                    visible: active
                    sourceComponent: verticalLayoutComponent
                }
            }
        }
    }

    // ── Reusable Pill Wrapper ──
    component BarPill: Rectangle {
        id: pillBody
        default property alias content: pillRow.data
        property int extraWidth: NexaUI.NexaTokens.spacingMd
        property bool flatInContinuous: !root.isIslandMode
        property bool interactive: false
        readonly property bool hovered: pillMa.containsMouse || pillHover.hovered
        signal clicked()

        HoverHandler {
            id: pillHover
            enabled: pillBody.interactive
        }

        implicitHeight: Math.round(NexaUI.NexaTokens.controlHeightSm * root.scaleFactor)
        implicitWidth: Math.max(implicitHeight, pillRow.implicitWidth + (flatInContinuous ? Math.min(extraWidth, 12) : extraWidth))
        width: implicitWidth
        height: implicitHeight
        radius: flatInContinuous ? Math.min(6, Services.BarConfig.cornerRadius) : (NexaUI.NexaTokens.radiusLg === 0 ? 0 : Math.min(height / 2, NexaUI.NexaTokens.radiusLg))
        color: (interactive && hovered)
            ? NexaUI.NexaColors.surfaceContainerHigh
            : (flatInContinuous ? "transparent" : NexaUI.NexaColors.surfaceContainer)
        border.width: (Services.BarConfig.barBorder && !flatInContinuous) ? NexaUI.NexaTokens.borderThin : 0
        border.color: NexaUI.NexaColors.border

        Behavior on color { ColorAnimation { duration: NexaUI.NexaMotion.durationFast } }

        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: 6
        }

        MouseArea {
            id: pillMa
            anchors.fill: parent
            z: -1
            enabled: pillBody.interactive
            hoverEnabled: pillBody.interactive
            cursorShape: pillBody.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: pillBody.clicked()
        }
    }

    // ── Dynamic Widget Renderer ──
    component LaneWidgetItem: Item {
        id: wItem
        required property string wid
        property bool showSep: false

        readonly property bool isShown: Services.BarConfig.isWidgetShown(wid)
        readonly property bool nonIslandOnly: wid === "notifications" || wid === "music" || wid === "volume" || wid === "brightness"
        visible: isShown && (!nonIslandOnly || !root.isIslandMode)
        implicitWidth: visible && loader.item ? (loader.item.implicitWidth + (showSep ? 8 : 0)) : 0
        implicitHeight: visible && loader.item ? loader.item.implicitHeight : 0
        width: implicitWidth
        height: implicitHeight
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight

        Loader {
            id: loader
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: item ? item.implicitWidth : 0
            active: wItem.isShown && (!wItem.nonIslandOnly || !root.isIslandMode)
            sourceComponent: {
                switch (wItem.wid) {
                    case "launcher":      return launcherComp;
                    case "workspaces":    return workspacesComp;
                    case "notifications": return notificationsComp;
                    case "volume":        return volumeComp;
                    case "brightness":    return brightnessComp;
                    case "clock":         return clockComp;
                    case "music":         return musicComp;
                    case "cpu":           return cpuComp;
                    case "memory":        return memoryComp;
                    case "performance":   return performanceComp;
                    case "battery":       return batteryComp;
                    case "wifi":          return wifiComp;
                    case "bluetooth":     return bluetoothComp;
                    case "settings":      return settingsComp;
                    case "power":         return powerComp;
                    default:              return null;
                }
            }
        }

        Rectangle {
            visible: wItem.visible && wItem.showSep
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: 12
            color: NexaUI.NexaColors.border
            opacity: 0.45
        }
    }

    // ── Widget Components ──
    Component {
        id: launcherComp
        BarPill {
            extraWidth: 18
            interactive: true
            onClicked: Quickshell.execDetached([
                "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                "ipc", "call", "controls", "toggle"
            ])

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: Services.BarConfig.launcherLogoMode === "icon"
                    ? Services.BarConfig.launcherLogoIcon
                    : Services.BarConfig.launcherLogoText
                font.family: Services.BarConfig.launcherLogoMode === "icon"
                    ? NexaUI.NexaTypography.familyIcon
                    : NexaUI.NexaTypography.familyMono
                font.pixelSize: Services.BarConfig.launcherLogoMode === "icon" ? 15 : 11
                font.weight: Font.Bold
                font.letterSpacing: Services.BarConfig.launcherLogoMode === "icon" ? 0 : 1.5
                color: root.barAccent
            }
        }
    }

    Component {
        id: workspacesComp
        WorkspaceModule.Workspace {
            targetScreen: root.screen
        }
    }

    Component {
        id: clockComp
        Item {
            implicitWidth: clockRow.implicitWidth + 10
            implicitHeight: Math.round(NexaUI.NexaTokens.controlHeightSm * root.scaleFactor)
            width: implicitWidth
            height: implicitHeight
            Row {
                id: clockRow
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text: Services.Weather.available ? Services.Weather.glyph : "󰥔"
                    font.family: NexaUI.NexaTypography.familyIcon
                    font.pixelSize: 13
                    color: root.barAccent
                }
                Text {
                    text: Qt.formatDateTime(barClock.date, "hh:mm  ddd d")
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.text
                }
                Text {
                    visible: Services.Weather.available && Services.Weather.current !== null
                    text: Services.Weather.current ? (Services.Weather.current.temp + "°") : ""
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: clockPopup.toggle()
            }
        }
    }

    Component {
        id: notificationsComp
        BarPill {
            id: nPill
            extraWidth: 14
            interactive: true
            onClicked: {
                const pt = nPill.mapToItem(surfaceContainer, nPill.width / 2, nPill.height / 2);
                notifPopup.toggle(pt.x, pt.y);
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                text: "󰂚"
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 13
                color: notifPopup.unreadCount > 0 ? root.barAccent : NexaUI.NexaColors.text
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                visible: notifPopup.unreadCount > 0
                text: String(notifPopup.unreadCount)
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 10
                font.weight: Font.Bold
                color: root.barAccent
            }
        }
    }

    Component {
        id: volumeComp
        BarPill {
            id: vPill
            extraWidth: 14
            interactive: true
            onClicked: {
                const pt = vPill.mapToItem(surfaceContainer, vPill.width / 2, vPill.height / 2);
                volumePopup.toggle(pt.x, pt.y);
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                text: volumePopup.muted ? "󰝟" : "󰕾"
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 13
                color: volumePopup.muted ? NexaUI.NexaColors.mutedText : root.barAccent
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                text: volumePopup.volumePct + "%"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                color: NexaUI.NexaColors.text
            }
        }
    }

    Component {
        id: brightnessComp
        BarPill {
            id: bPill
            extraWidth: 14
            interactive: true
            onClicked: {
                const pt = bPill.mapToItem(surfaceContainer, bPill.width / 2, bPill.height / 2);
                brightnessPopup.toggle(pt.x, pt.y);
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                text: "󰃠"
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 13
                color: root.barAccent
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                text: brightnessPopup.brightnessPct + "%"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                color: NexaUI.NexaColors.text
            }
        }
    }

    Component {
        id: musicComp
        BarPill {
            id: mPill
            extraWidth: 14
            interactive: true
            onClicked: {
                const pt = mPill.mapToItem(surfaceContainer, mPill.width / 2, mPill.height / 2);
                musicPopup.toggle(pt.x, pt.y);
            }

            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 6
                visible: Services.Media.activePlayer !== null

                Text {
                    text: "\uE045"
                    font.family: "Material Symbols Outlined"
                    font.pixelSize: 13
                    color: prevMa.containsMouse ? root.barAccent : NexaUI.NexaColors.mutedText
                    MouseArea {
                        id: prevMa; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => { mouse.accepted = true; Services.Media.previous(); }
                    }
                }
                Text {
                    text: Services.Media.isPlaying ? "\uE034" : "\uE037"
                    font.family: "Material Symbols Outlined"
                    font.pixelSize: 13
                    color: root.barAccent
                    MouseArea {
                        id: playMa; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => { mouse.accepted = true; Services.Media.playPause(); }
                    }
                }
                Text {
                    text: "\uE044"
                    font.family: "Material Symbols Outlined"
                    font.pixelSize: 13
                    color: nextMa.containsMouse ? root.barAccent : NexaUI.NexaColors.mutedText
                    MouseArea {
                        id: nextMa; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => { mouse.accepted = true; Services.Media.next(); }
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                visible: Services.Media.activePlayer === null
                text: "󰎈"
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 13
                color: NexaUI.NexaColors.text
            }
            Text {
                Layout.alignment: Qt.AlignVCenter
                visible: !!(Services.Media.activePlayer && Services.Media.title && Services.Media.title !== "")
                text: (Services.Media.title && Services.Media.title.length > 18)
                    ? Services.Media.title.substring(0, 17) + "…"
                    : (Services.Media.title || "")
                font.family: NexaUI.NexaTypography.familyBody
                font.pixelSize: 11
                color: Services.Media.isPlaying ? root.barAccent : NexaUI.NexaColors.text
            }
        }
    }

    Component {
        id: cpuComp
        BarPill {
            extraWidth: 14
            Text {
                text: "󰍛 " + Math.round(Services.SystemState.cpuUsage || 0) + "%"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                color: NexaUI.NexaColors.text
            }
        }
    }

    Component {
        id: memoryComp
        BarPill {
            extraWidth: 14
            Text {
                text: "󰘚 " + Math.round(Services.SystemState.ramUsage || 0) + "%"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 11
                color: NexaUI.NexaColors.text
            }
        }
    }

    Component {
        id: performanceComp
        BarPill {
            id: perfPill
            interactive: true
            extraWidth: 10
            Text {
                text: "󰓅"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 14
                color: NexaUI.NexaColors.text
            }
            onClicked: {
                const pos = perfPill.mapToItem(surfaceContainer, perfPill.width / 2, perfPill.height / 2);
                performancePopup.toggle(pos.x, pos.y);
            }
        }
    }

    Component {
        id: batteryComp
        BarPill { interactive: true; BatteryModule.Battery {} }
    }

    Component {
        id: wifiComp
        BarPill {
            interactive: true; extraWidth: 6
            NetworkModule.Wifi {
                enableIpc: false
                Component.onCompleted: if (root.isPrimaryBarInstance) root._wifiWidgetRef = this
            }
        }
    }

    Component {
        id: bluetoothComp
        BarPill {
            interactive: true; extraWidth: 6
            NetworkModule.Bluetooth {
                enableIpc: false
                Component.onCompleted: if (root.isPrimaryBarInstance) root._bluetoothWidgetRef = this
            }
        }
    }

    Component {
        id: settingsComp
        BarPill {
            interactive: true
            extraWidth: 10
            Text {
                text: "󰒓"
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 14
                color: NexaUI.NexaColors.text
            }
            onClicked: Quickshell.execDetached([
                "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                "ipc", "call", "settings", "toggle"
            ])
        }
    }

    Component {
        id: powerComp
        BarPill {
            id: pPill
            interactive: true
            extraWidth: 6
            PowerModule.Power {
                handleClickLocally: root.isIslandMode
                onTriggered: {
                    if (!root.isIslandMode) {
                        const pt = pPill.mapToItem(surfaceContainer, pPill.width / 2, pPill.height / 2);
                        powerPopup.toggle(pt.x, pt.y);
                    }
                }
            }
        }
    }

    // ── Horizontal 3-Lane Layout (Ryoku BarSlot pattern) ──
    Component {
        id: horizontalLayoutComponent

        Item {
            id: hContent
            anchors.fill: parent
            readonly property bool compactFit: !root.isIslandMode && (root.barForm === "fit" || root.barForm === "dock" || root.barForm === "notch")
            readonly property int fitPadding: root.barForm === "notch" ? 26 : 10
            readonly property int rowInset: NexaUI.NexaTokens.spacingMd
            readonly property int fitRegionGap: 16
            readonly property int fitWidth: Math.ceil(
                2 * fitPadding
                + leftRowItem.implicitWidth
                + (centerRowItem.visible && centerRowItem.width > 0 ? centerRowItem.width + fitRegionGap : 0)
                + (rightRowItem.implicitWidth > 0 ? rightRowItem.implicitWidth + fitRegionGap : 0)
            )

            readonly property var pillRuns: {
                const runs = [{ s: 0, e: 0, x: leftRowItem.x, width: leftRowItem.implicitWidth }];
                if (root.isIslandMode) {
                    const iw = Math.max(120, NexaUI.NexaTokens.islandTargetWidth || 180) + 16;
                    runs.push({ s: 1, e: 1, x: Math.round((hContent.width - iw) / 2), width: iw });
                } else if (centerRowItem.visible && centerRowItem.width > 0) {
                    runs.push({ s: 1, e: 1, x: centerRowItem.x, width: centerRowItem.width });
                }
                runs.push({ s: 2, e: 2, x: rightRowItem.x, width: rightRowItem.implicitWidth });
                return runs;
            }
            function runLeftEdge(idx) {
                for (let i = 0; i < pillRuns.length; i++) if (pillRuns[i].s === idx) return pillRuns[i].x;
                return 0;
            }
            function runRightEdge(idx) {
                for (let i = 0; i < pillRuns.length; i++) if (pillRuns[i].e === idx) return pillRuns[i].x + pillRuns[i].width;
                return 0;
            }

            // Constellation Rail (loaded only when gap animation is not active and bar is not compactFit)
            Loader {
                id: constellationRailLoader
                anchors.fill: parent
                active: !hContent.compactFit && !(Services.BarConfig.motion !== "off" && (Services.Media.isPlaying || Services.BarConfig.driftWhenSilent))
                visible: active
                sourceComponent: Component {
                    ConstellationRailModule.ConstellationRail {
                        anchors.fill: parent
                        leftMargin: leftRowItem.width + NexaUI.NexaTokens.spacingLg
                        rightMargin: Math.max(150, rightRowItem.width + NexaUI.NexaTokens.spacingLg)
                    }
                }
            }

            // LEFT LANE
            Row {
                id: leftRowItem
                anchors.verticalCenter: parent.verticalCenter
                x: hContent.compactFit ? hContent.fitPadding : hContent.rowInset
                spacing: 10
                Repeater {
                    id: leftRep
                    model: Services.BarConfig.lanes.left || []
                    delegate: LaneWidgetItem {
                        required property string modelData
                        required property int index
                        wid: modelData
                        showSep: !root.isIslandMode && index < leftRep.count - 1 && (modelData === "launcher" || modelData === "workspaces" || modelData === "notifications")
                    }
                }
            }

            // Divider 1 (Fit/Dock only)
            Rectangle {
                visible: hContent.compactFit && leftRowItem.implicitWidth > 0 && centerRowItem.visible && centerRowItem.width > 0
                anchors.verticalCenter: parent.verticalCenter
                x: leftRowItem.x + leftRowItem.implicitWidth + Math.floor(hContent.fitRegionGap / 2)
                width: 1
                height: 14
                color: NexaUI.NexaColors.border
                opacity: 0.45
            }

            // Ryoku Gap Animation (ParticleStream — loaded only when bar is not compactFit and motion != "off")
            Loader {
                id: particleStreamLoader
                anchors.fill: parent
                active: !hContent.compactFit && Services.BarConfig.motion !== "off"
                visible: active && (Services.Media.isPlaying || Services.BarConfig.driftWhenSilent)
                sourceComponent: Component {
                    ParticleStream {
                        anchors.fill: parent
                        active: !hContent.compactFit && Services.BarConfig.motion !== "off" && (Services.Media.isPlaying || Services.BarConfig.driftWhenSilent)
                        visible: active
                        layout: hContent
                        theme: ({
                            seal: root.barAccent,
                            colorsPath: "",
                            themeNamePath: "",
                            lastAppliedName: ""
                        })
                        mode: {
                            const m = Services.BarConfig.motion;
                            if (m === "stream") return 1;
                            if (m === "surge") return 2;
                            if (m === "bolt") return 3;
                            if (m === "bolt2") return 4;
                            if (m === "reactor") return 7;
                            if (m === "quotes") return 8;
                            return 1;
                        }
                    }
                }
            }

            // CENTER LANE (Active when NOT in Island mode)
            Item {
                id: centerRowItem
                visible: !root.isIslandMode
                anchors.verticalCenter: parent.verticalCenter
                width: centerFlow.implicitWidth
                height: centerFlow.implicitHeight
                x: hContent.compactFit
                    ? leftRowItem.x + leftRowItem.implicitWidth + (leftRowItem.implicitWidth > 0 ? hContent.fitRegionGap : 0)
                    : Math.round((hContent.width - width) / 2)

                Row {
                    id: centerFlow
                    spacing: 6
                    Repeater {
                        model: Services.BarConfig.lanes.center || []
                        delegate: LaneWidgetItem {
                            required property string modelData
                            wid: modelData
                        }
                    }
                }
            }

            // Divider 2 (Fit/Dock only)
            Rectangle {
                visible: hContent.compactFit && rightRowItem.implicitWidth > 0 && (centerRowItem.visible && centerRowItem.width > 0 || leftRowItem.implicitWidth > 0)
                anchors.verticalCenter: parent.verticalCenter
                x: (centerRowItem.visible && centerRowItem.width > 0
                    ? centerRowItem.x + centerRowItem.width
                    : leftRowItem.x + leftRowItem.implicitWidth) + Math.floor(hContent.fitRegionGap / 2)
                width: 1
                height: 14
                color: NexaUI.NexaColors.border
                opacity: 0.45
            }

            // RIGHT LANE
            Row {
                id: rightRowItem
                anchors.verticalCenter: parent.verticalCenter
                x: hContent.compactFit
                    ? (centerRowItem.visible && centerRowItem.width > 0
                        ? centerRowItem.x + centerRowItem.width + hContent.fitRegionGap
                        : leftRowItem.x + leftRowItem.implicitWidth + (leftRowItem.implicitWidth > 0 ? hContent.fitRegionGap : 0))
                    : (hContent.width - hContent.rowInset - implicitWidth)
                spacing: 6
                Repeater {
                    id: rightRep
                    model: Services.BarConfig.lanes.right || []
                    delegate: LaneWidgetItem {
                        required property string modelData
                        required property int index
                        wid: modelData
                        showSep: !root.isIslandMode && index < rightRep.count - 1 && (modelData === "music" || modelData === "wifi")
                    }
                }
            }
        }
    }

    // ── Vertical Layout (Left / Right Edge) ──
    Component {
        id: verticalLayoutComponent

        Item {
            id: vContent
            anchors.fill: parent

            // Vertical gap animation (mirrors horizontal ParticleStream rotated 90 deg)
            Loader {
                anchors.fill: parent
                active: Services.BarConfig.motion !== "off"
                visible: active && (Services.Media.isPlaying || Services.BarConfig.driftWhenSilent)
                sourceComponent: Component {
                    Item {
                        anchors.fill: parent
                        clip: true

                        Item {
                            id: vStreamLayout
                            width: parent.height
                            height: parent.width
                            anchors.centerIn: parent
                            rotation: 90

                            readonly property real leftEnd: vTopCol.height + 12
                            readonly property real centerStart: Math.max(leftEnd + 12, (vStreamLayout.width - vClockPill.height) * 0.5 - 6)
                            readonly property real centerEnd: Math.min(vStreamLayout.width - vBottomCol.height - 20, (vStreamLayout.width + vClockPill.height) * 0.5 + 6)
                            readonly property real rightStart: vStreamLayout.width - vBottomCol.height - 12

                            ParticleStream {
                                anchors.fill: parent
                                active: Services.BarConfig.motion !== "off" && (Services.Media.isPlaying || Services.BarConfig.driftWhenSilent)
                                visible: active
                                layout: vStreamLayout
                                theme: ({
                                    seal: root.barAccent,
                                    colorsPath: "",
                                    themeNamePath: "",
                                    lastAppliedName: ""
                                })
                                mode: {
                                    const m = Services.BarConfig.motion;
                                    if (m === "stream") return 1;
                                    if (m === "surge") return 2;
                                    if (m === "bolt") return 3;
                                    if (m === "bolt2") return 4;
                                    if (m === "reactor") return 7;
                                    if (m === "quotes") return 8;
                                    return 0;
                                }
                            }
                        }
                    }
                }
            }

            // Top Section: Launcher + Workspaces
            Column {
                id: vTopCol
                anchors {
                    top: parent.top
                    topMargin: NexaUI.NexaTokens.spacingXs
                    horizontalCenter: parent.horizontalCenter
                }
                spacing: 4

                // Launcher Mark
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 30; height: 28; radius: 6
                    color: vLaunchMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: Services.BarConfig.launcherLogoMode === "icon"
                            ? Services.BarConfig.launcherLogoIcon
                            : Services.BarConfig.launcherLogoText.substring(0, 2)
                        font.family: Services.BarConfig.launcherLogoMode === "icon" ? NexaUI.NexaTypography.familyIcon : NexaUI.NexaTypography.familyMono
                        font.pixelSize: 12; font.weight: Font.Bold; color: root.barAccent
                    }
                    MouseArea {
                        id: vLaunchMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell", "ipc", "call", "controls", "toggle"])
                    }
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 18; height: 1; color: NexaUI.NexaColors.border; opacity: 0.45
                }

                // Vertical Workspaces (shared Workspace module)
                WorkspaceModule.Workspace {
                    anchors.horizontalCenter: parent.horizontalCenter
                    targetScreen: root.screen
                    vertical: true
                }
            }

            // Center Section: Vertical Clock (matches top bar weather + time + date + temp)
            Rectangle {
                id: vClockPill
                anchors.centerIn: parent
                width: 38
                height: vClkCol.implicitHeight + 10
                radius: 6
                color: vClkMa.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent"
                Column {
                    id: vClkCol
                    anchors.centerIn: parent
                    spacing: 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Services.Weather.available ? Services.Weather.glyph : "󰥔"
                        font.family: NexaUI.NexaTypography.familyIcon
                        font.pixelSize: 13
                        color: root.barAccent
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(barClock.date, "hh")
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: NexaUI.NexaColors.text
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(barClock.date, "mm")
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: root.barAccent
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(barClock.date, "ddd")
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        color: NexaUI.NexaColors.mutedText
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(barClock.date, "d")
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        color: NexaUI.NexaColors.text
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: Services.Weather.available && Services.Weather.current !== null
                        text: Services.Weather.current ? (Services.Weather.current.temp + "°") : ""
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 9
                        color: NexaUI.NexaColors.mutedText
                    }
                }
                MouseArea { id: vClkMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: clockPopup.toggle() }
            }

            // Bottom Section: Status & Controls (flat in full mode, boxed in island mode)
            Column {
                id: vBottomCol
                anchors {
                    bottom: parent.bottom
                    bottomMargin: NexaUI.NexaTokens.spacingXs
                    horizontalCenter: parent.horizontalCenter
                }
                spacing: 1

                component VerticalBarPill: Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(26, Math.round(root.effectiveSize * 0.68))
                    height: 22
                    radius: 6
                    color: root.isIslandMode ? NexaUI.NexaColors.surfaceContainer : "transparent"
                    border.width: (root.isIslandMode && Services.BarConfig.barBorder) ? NexaUI.NexaTokens.borderThin : 0
                    border.color: NexaUI.NexaColors.border
                }

                VerticalBarPill {
                    id: vNotifPill
                    visible: !root.isIslandMode
                    Text { anchors.centerIn: parent; text: "󰂚"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: notifPopup.unreadCount > 0 ? root.barAccent : NexaUI.NexaColors.text }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { const pt = vNotifPill.mapToItem(surfaceContainer, vNotifPill.width / 2, vNotifPill.height / 2); notifPopup.toggle(pt.x, pt.y); }
                    }
                }
                VerticalBarPill {
                    id: vVolPill
                    visible: !root.isIslandMode
                    Text { anchors.centerIn: parent; text: volumePopup.muted ? "󰝟" : "󰕾"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: root.barAccent }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { const pt = vVolPill.mapToItem(surfaceContainer, vVolPill.width / 2, vVolPill.height / 2); volumePopup.toggle(pt.x, pt.y); }
                    }
                }
                VerticalBarPill {
                    id: vBrightPill
                    visible: !root.isIslandMode
                    Text { anchors.centerIn: parent; text: "󰃠"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: root.barAccent }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { const pt = vBrightPill.mapToItem(surfaceContainer, vBrightPill.width / 2, vBrightPill.height / 2); brightnessPopup.toggle(pt.x, pt.y); }
                    }
                }
                VerticalBarPill {
                    id: vMusicPill
                    visible: !root.isIslandMode
                    Text { anchors.centerIn: parent; text: "󰎈"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: Services.Media.isPlaying ? root.barAccent : NexaUI.NexaColors.text }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { const pt = vMusicPill.mapToItem(surfaceContainer, vMusicPill.width / 2, vMusicPill.height / 2); musicPopup.toggle(pt.x, pt.y); }
                    }
                }
                VerticalBarPill {
                    id: vPerfPill
                    visible: !root.isIslandMode
                    Text { anchors.centerIn: parent; text: "󰓅"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: root.barAccent }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { const pt = vPerfPill.mapToItem(surfaceContainer, vPerfPill.width / 2, vPerfPill.height / 2); performancePopup.toggle(pt.x, pt.y); }
                    }
                }

                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 18; height: 7
                    Rectangle {
                        anchors.centerIn: parent
                        width: 18; height: 1; color: NexaUI.NexaColors.border; opacity: 0.45
                    }
                }

                VerticalBarPill {
                    visible: Services.BarConfig.showBattery
                    height: 24
                    BatteryModule.Battery { anchors.centerIn: parent; vertical: true }
                }
                VerticalBarPill { visible: Services.BarConfig.showNetwork; NetworkModule.Wifi { anchors.centerIn: parent; enableIpc: false } }
                VerticalBarPill { visible: Services.BarConfig.showNetwork; NetworkModule.Bluetooth { anchors.centerIn: parent; enableIpc: false } }
                VerticalBarPill {
                    visible: Services.BarConfig.showSettings
                    NexaUI.NexaButton {
                        anchors.fill: parent
                        variant: "icon"
                        icon: "󰒓"
                        iconColor: NexaUI.NexaColors.text
                        onClicked: Quickshell.execDetached([
                            "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                            "ipc", "call", "settings", "toggle"
                        ])
                    }
                }
                VerticalBarPill {
                    id: vPowerPill
                    visible: Services.BarConfig.showPower
                    PowerModule.Power {
                        anchors.centerIn: parent
                        handleClickLocally: root.isIslandMode
                        onTriggered: {
                            if (!root.isIslandMode) {
                                const pt = vPowerPill.mapToItem(surfaceContainer, vPowerPill.width / 2, vPowerPill.height / 2);
                                powerPopup.toggle(pt.x, pt.y);
                            }
                        }
                    }
                }
            }
        }
    }
}
