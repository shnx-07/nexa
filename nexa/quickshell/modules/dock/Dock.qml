import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

PanelWindow {
    id: root

    readonly property string pos: Services.DockConfig.effectivePosition || "bottom"
    readonly property string design: Services.DockConfig.design || "shima"
    readonly property bool isVert: pos === "left" || pos === "right"
    readonly property int iconSz: Services.DockConfig.iconSize || 44
    readonly property int gap: Services.DockConfig.edgeGap || 0
    readonly property bool autoHide: Services.DockConfig.autoHide
    readonly property bool magnify: Services.DockConfig.magnify && NexaUI.NexaMotion.enabled
    readonly property real maxScale: (Services.DockConfig.magnification || 150) / 100.0
    readonly property bool melt: Services.DockConfig.meltEdge && gap === 0 && design === "shima"
    property bool hovered: false
    property real cursorAlong: -1000

    readonly property bool activeWsHasWindows: {
        if (typeof Hyprland === "undefined" || !Hyprland.focusedWorkspace || !Hyprland.toplevels) return false;
        const wsId = Hyprland.focusedWorkspace.id;
        const vals = Hyprland.toplevels.values;
        for (let i = 0; i < vals.length; i++) {
            if (vals[i].workspace && vals[i].workspace.id === wsId) return true;
        }
        return false;
    }

    readonly property bool shouldHide: autoHide || (!Services.DockConfig.stayVisibleEmpty && activeWsHasWindows)
    readonly property bool shown: !shouldHide || hovered
    readonly property int reservedThickness: (Services.DockConfig.enabled && Services.DockConfig.reserveSpace && !shouldHide)
        ? ((isVert ? dockCard.width : dockCard.height) + (melt ? 0 : gap + 6) + 4)
        : 0

    visible: Services.DockConfig.enabled
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "nexa-dock"
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: reservedThickness
    color: "transparent"

    anchors {
        bottom: pos === "bottom"
        top: pos === "top"
        left: pos === "left"
        right: pos === "right"
    }

    readonly property int maxExpandPad: magnify ? Math.round(iconSz * (maxScale - 1.0) + 12) : 12
    implicitWidth: isVert ? (shown ? (dockLayout.implicitWidth + 28 + gap + maxExpandPad) : 6) : Math.max(160, dockLayout.implicitWidth + 70)
    implicitHeight: isVert ? Math.max(160, dockLayout.implicitHeight + 70) : (shown ? (dockLayout.implicitHeight + 28 + gap + maxExpandPad) : 6)

    readonly property string activeClass: {
        if (typeof Hyprland !== "undefined" && Hyprland.activeToplevel && Hyprland.activeToplevel.lastIpcObject) {
            return String(Hyprland.activeToplevel.lastIpcObject.class || "").toLowerCase();
        }
        return "";
    }

    readonly property var dockItems: {
        const pinned = Services.DockConfig.pinnedApps || [];
        const items = [];
        const seen = {};
        for (let i = 0; i < pinned.length; i++) {
            const id = String(pinned[i]);
            seen[id.toLowerCase()] = true;
            items.push({ appId: id, pinned: true, dividerBefore: false });
        }
        if (typeof Hyprland !== "undefined" && Hyprland.toplevels) {
            const vals = Hyprland.toplevels.values;
            let addedDivider = false;
            for (let i = 0; i < vals.length; i++) {
                const obj = vals[i].lastIpcObject;
                const cls = obj && obj.class ? String(obj.class) : "";
                const low = cls.toLowerCase();
                if (!low || seen[low]) continue;
                let matchesPinned = false;
                for (let k in seen) {
                    if (low.indexOf(k) >= 0 || k.indexOf(low) >= 0) { matchesPinned = true; break; }
                }
                if (matchesPinned) continue;
                seen[low] = true;
                items.push({ appId: cls, pinned: false, dividerBefore: !addedDivider && pinned.length > 0 });
                addedDivider = true;
            }
        }
        return items;
    }

    function windowsFor(appId) {
        const res = [];
        if (typeof Hyprland === "undefined" || !Hyprland.toplevels) return res;
        const vals = Hyprland.toplevels.values;
        const low = String(appId || "").toLowerCase();
        for (let i = 0; i < vals.length; i++) {
            const obj = vals[i].lastIpcObject;
            const c = (obj && obj.class) ? String(obj.class).toLowerCase() : "";
            if (c !== "" && (c === low || c.indexOf(low) >= 0 || low.indexOf(c) >= 0)) {
                res.push(obj);
            }
        }
        return res;
    }

    property var _entryCache: ({})
    property var _iconCache: ({})
    property var _titleCache: ({})

    Connections {
        target: typeof DesktopEntries !== "undefined" ? DesktopEntries.applications : null
        ignoreUnknownSignals: true
        function onValuesChanged() {
            root._entryCache = ({});
            root._iconCache = ({});
            root._titleCache = ({});
        }
    }

    function activateOrLaunch(appId) {
        const wins = windowsFor(appId);
        if (wins.length > 0) {
            let target = wins[0];
            for (let i = 0; i < wins.length; i++) {
                if (wins[i].address && activeClass === String(wins[i].class || "").toLowerCase() && wins.length > 1) {
                    target = wins[(i + 1) % wins.length];
                    break;
                }
            }
            if (typeof Hyprland !== "undefined" && Hyprland.dispatch) {
                Hyprland.dispatch('hl.dsp.focus({ window = "address:' + target.address + '" })');
            } else {
                Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' + target.address + '" })']);
            }
        } else {
            launchApp(appId);
        }
    }

    function findEntry(appId) {
        if (!appId) return null;
        if (Object.prototype.hasOwnProperty.call(root._entryCache, appId)) {
            return root._entryCache[appId];
        }
        let entry = DesktopEntries.heuristicLookup(appId);
        if (entry && entry.icon) {
            root._entryCache[appId] = entry;
            return entry;
        }
        const low = String(appId || "").toLowerCase();
        if (!low || typeof DesktopEntries === "undefined" || !DesktopEntries.applications) {
            root._entryCache[appId] = entry || null;
            return entry;
        }
        const apps = DesktopEntries.applications.values;
        for (let i = 0; i < apps.length; i++) {
            const a = apps[i];
            if (!a) continue;
            const id = String(a.id || "").toLowerCase();
            const nm = String(a.name || "").toLowerCase();
            const sc = String(a.startupClass || "").toLowerCase();
            if (id === low || sc === low || nm === low || id.indexOf(low) >= 0 || sc.indexOf(low) >= 0) {
                root._entryCache[appId] = a;
                return a;
            }
        }
        root._entryCache[appId] = entry || null;
        return entry;
    }

    function launchApp(appId) {
        const entry = findEntry(appId);
        if (entry && entry.command && entry.command.length > 0) {
            Quickshell.execDetached(entry.command);
        } else {
            Quickshell.execDetached([appId]);
        }
    }

    function iconPathFor(appId) {
        if (!appId) return "";
        if (root._iconCache[appId] !== undefined) return root._iconCache[appId];
        const entry = findEntry(appId);
        const p = (entry && entry.icon)
            ? Quickshell.iconPath(entry.icon, "application-x-executable")
            : Quickshell.iconPath(appId.toLowerCase(), "application-x-executable");
        root._iconCache[appId] = p;
        return p;
    }

    function appTitleFor(appId) {
        if (!appId) return "";
        if (root._titleCache[appId] !== undefined) return root._titleCache[appId];
        const entry = findEntry(appId);
        const t = (entry && entry.name) ? entry.name : appId;
        root._titleCache[appId] = t;
        return t;
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onEntered: root.hovered = true
        onExited: { root.hovered = false; root.cursorAlong = -1000; }
        onPositionChanged: mouse => {
            root.cursorAlong = root.isVert ? (mouse.y - dockCard.y) : (mouse.x - dockCard.x);
        }
    }

    Rectangle {
        id: dockCard
        anchors.horizontalCenter: root.isVert ? undefined : parent.horizontalCenter
        anchors.verticalCenter: root.isVert ? parent.verticalCenter : undefined
        anchors.bottom: root.pos === "bottom" ? parent.bottom : undefined
        anchors.top: root.pos === "top" ? parent.top : undefined
        anchors.left: root.pos === "left" ? parent.left : undefined
        anchors.right: root.pos === "right" ? parent.right : undefined
        anchors.bottomMargin: root.pos === "bottom" ? (root.melt ? 0 : root.gap + 6) : 0
        anchors.topMargin: root.pos === "top" ? (root.melt ? 0 : root.gap + 6) : 0
        anchors.leftMargin: root.pos === "left" ? (root.melt ? 0 : root.gap + 6) : 0
        anchors.rightMargin: root.pos === "right" ? (root.melt ? 0 : root.gap + 6) : 0

        width: dockLayout.implicitWidth + 22
        height: dockLayout.implicitHeight + 18

        readonly property int baseR: root.design === "ryoku" ? 0 : (NexaUI.NexaTokens.radiusLg > 0 ? Math.max(14, NexaUI.NexaTokens.radiusLg) : 0)
        radius: root.melt ? 0 : baseR
        topLeftRadius: root.melt ? ((root.pos === "bottom" || root.pos === "right") ? baseR : 0) : radius
        topRightRadius: root.melt ? ((root.pos === "bottom" || root.pos === "left") ? baseR : 0) : radius
        bottomLeftRadius: root.melt ? ((root.pos === "top" || root.pos === "right") ? baseR : 0) : radius
        bottomRightRadius: root.melt ? ((root.pos === "top" || root.pos === "left") ? baseR : 0) : radius

        color: root.design === "ryoku"
            ? "transparent"
            : (root.design === "python"
                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.surfaceContainer, 0.72)
                : NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.92))
        border.width: root.design === "ryoku" ? 0 : NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.border
        clip: root.design !== "ryoku"

        visible: root.shown
        opacity: root.shown ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: NexaUI.NexaMotion.durationFast } }

        Item {
            anchors.fill: parent
            z: 0
            visible: root.design !== "ryoku"
            NexaUI.NexaShaderSubstrate {
                anchors.fill: parent
                radius: dockCard.radius
            }
        }

        Grid {
            id: dockLayout
            anchors.centerIn: parent
            columns: root.isVert ? 1 : 99
            spacing: root.design === "ryoku" ? 10 : 8

            // Optional Applications Launcher Button
            Rectangle {
                visible: Services.DockConfig.appsButton
                width: root.iconSz
                height: root.iconSz
                Layout.preferredWidth: width
                Layout.preferredHeight: height
                radius: NexaUI.NexaTokens.radiusMd
                color: appsMa.containsMouse ? NexaUI.NexaColors.primaryContainer : NexaUI.NexaColors.surfaceContainerHigh
                border.width: 1
                border.color: appsMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle
                scale: appsMa.pressed ? 0.90 : (appsMa.containsMouse ? 1.08 : 1.0)
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }

                Text {
                    anchors.centerIn: parent
                    text: "󰀻"
                    font.family: NexaUI.NexaTypography.familyIcon
                    font.pixelSize: Math.round(root.iconSz * 0.48)
                    color: appsMa.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                }

                MouseArea {
                    id: appsMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached([
                        "qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell",
                        "ipc", "call", "appLauncher", "toggle"
                    ])
                }
            }

            Repeater {
                model: root.dockItems
                delegate: Item {
                    id: slotItem
                    required property var modelData
                    readonly property var wins: root.windowsFor(modelData.appId)
                    readonly property int winCount: wins.length
                    readonly property bool isActive: winCount > 0 && (
                        root.activeClass === modelData.appId.toLowerCase() ||
                        root.activeClass.indexOf(modelData.appId.toLowerCase()) >= 0
                    )
                    readonly property real centerAlong: root.isVert ? (y + height / 2) : (x + width / 2)
                    readonly property real mag: {
                        if (!root.magnify || !root.hovered || root.cursorAlong < 0) return 1.0;
                        const dist = Math.abs(centerAlong - root.cursorAlong);
                        const t = Math.max(0, 1 - dist / (root.iconSz * 2.4));
                        return 1.0 + (root.maxScale - 1.0) * t * t;
                    }

                    width: root.iconSz + (modelData.dividerBefore && !root.isVert ? 12 : 0)
                    height: root.iconSz + (modelData.dividerBefore && root.isVert ? 12 : 0)
                    Layout.preferredWidth: width
                    Layout.preferredHeight: height

                    Rectangle {
                        visible: slotItem.modelData.dividerBefore
                        x: root.isVert ? 6 : 2
                        y: root.isVert ? 2 : 8
                        width: root.isVert ? (parent.width - 12) : 1
                        height: root.isVert ? 1 : (parent.height - 16)
                        color: NexaUI.NexaColors.border
                        opacity: 0.55
                    }

                    Rectangle {
                        id: tile
                        width: root.iconSz
                        height: root.iconSz
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        radius: NexaUI.NexaTokens.radiusMd
                        color: slotItem.isActive
                            ? NexaUI.NexaColors.primaryContainer
                            : (tileMa.containsMouse
                                ? NexaUI.NexaColors.surfaceContainerHighest
                                : (root.design === "ryoku" ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.92) : NexaUI.NexaColors.surfaceContainerHigh))
                        border.width: root.design === "ryoku" ? NexaUI.NexaTokens.borderThin : 1
                        border.color: slotItem.isActive ? NexaUI.NexaColors.primary : (root.design === "ryoku" ? NexaUI.NexaColors.border : NexaUI.NexaColors.borderSubtle)

                        scale: tileMa.pressed ? 0.90 : slotItem.mag
                        transformOrigin: root.pos === "bottom" ? Item.Bottom : (root.pos === "top" ? Item.Top : (root.pos === "left" ? Item.Left : Item.Right))
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }

                        IconImage {
                            anchors.centerIn: parent
                            width: Math.round(root.iconSz * 0.66)
                            height: Math.round(root.iconSz * 0.66)
                            source: root.iconPathFor(slotItem.modelData.appId)
                        }

                        Row {
                            visible: slotItem.winCount > 0
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 2
                            Repeater {
                                model: Math.min(3, slotItem.winCount)
                                Rectangle {
                                    width: slotItem.isActive ? 8 : 4
                                    height: 3
                                    radius: 1.5
                                    color: slotItem.isActive ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                }
                            }
                        }

                        Rectangle {
                            visible: tileMa.containsMouse
                            anchors.bottom: root.pos === "bottom" ? parent.top : undefined
                            anchors.top: root.pos === "top" ? parent.bottom : undefined
                            anchors.bottomMargin: 10
                            anchors.topMargin: 10
                            anchors.horizontalCenter: root.isVert ? undefined : parent.horizontalCenter
                            anchors.left: root.pos === "left" ? parent.right : undefined
                            anchors.leftMargin: 10
                            anchors.right: root.pos === "right" ? parent.left : undefined
                            anchors.rightMargin: 10
                            anchors.verticalCenter: root.isVert ? parent.verticalCenter : undefined
                            width: tipTxt.implicitWidth + 14
                            height: 22
                            radius: NexaUI.NexaTokens.radiusSm
                            color: NexaUI.NexaColors.surface
                            border.width: 1
                            border.color: NexaUI.NexaColors.border
                            Text {
                                id: tipTxt
                                anchors.centerIn: parent
                                text: root.appTitleFor(slotItem.modelData.appId) + (slotItem.modelData.pinned ? "" : " (running)")
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.text
                            }
                        }
                    }

                    MouseArea {
                        id: tileMa
                        anchors.fill: tile
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.MiddleButton) {
                                root.launchApp(slotItem.modelData.appId);
                            } else if (mouse.button === Qt.RightButton) {
                                Services.DockConfig.togglePin(slotItem.modelData.appId);
                            } else {
                                root.activateOrLaunch(slotItem.modelData.appId);
                            }
                        }
                    }
                }
            }
        }
    }
}
