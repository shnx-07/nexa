pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool enabled: true
    property string design: "shima" // "ryoku", "shima", "python"
    property string position: "bottom" // "bottom", "top", "left", "right"
    property int iconSize: 44
    property int edgeGap: 0
    property bool autoHide: false
    property bool magnify: true
    property int magnification: 150
    property bool meltEdge: true
    property bool appsButton: true
    property bool reserveSpace: true
    property bool stayVisibleEmpty: true
    property var pinnedApps: ["kitty", "firefox", "code", "thunar"]

    readonly property string effectivePosition: {
        const barPos = BarConfig.position || "top";
        const desired = root.position || "bottom";
        if (desired === barPos) {
            if (barPos === "bottom") return "top";
            if (barPos === "top") return "bottom";
            if (barPos === "left") return "right";
            if (barPos === "right") return "left";
        }
        return desired;
    }

    readonly property string configPath: Quickshell.env("HOME") + "/.config/nexa/config/dock.json"

    FileView {
        id: dockFile
        path: root.configPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                if (d.enabled !== undefined) root.enabled = !!d.enabled;
                if (d.design) root.design = d.design;
                if (d.position) root.position = d.position;
                if (d.iconSize !== undefined) root.iconSize = Math.max(28, Math.min(72, Number(d.iconSize) || 44));
                if (d.edgeGap !== undefined) root.edgeGap = Math.max(0, Math.min(32, Number(d.edgeGap) || 0));
                if (d.autoHide !== undefined) root.autoHide = !!d.autoHide;
                if (d.magnify !== undefined) root.magnify = !!d.magnify;
                if (d.magnification !== undefined) root.magnification = Math.max(110, Math.min(200, Number(d.magnification) || 150));
                if (d.meltEdge !== undefined) root.meltEdge = !!d.meltEdge;
                if (d.appsButton !== undefined) root.appsButton = !!d.appsButton;
                if (d.reserveSpace !== undefined) root.reserveSpace = !!d.reserveSpace;
                if (d.stayVisibleEmpty !== undefined) root.stayVisibleEmpty = !!d.stayVisibleEmpty;
                if (Array.isArray(d.pinnedApps)) root.pinnedApps = d.pinnedApps;
            } catch (_) {}
        }
    }

    Timer {
        id: saveTimer
        interval: 150
        onTriggered: {
            dockFile.setText(JSON.stringify({
                enabled: root.enabled,
                design: root.design,
                position: root.position,
                iconSize: root.iconSize,
                edgeGap: root.edgeGap,
                autoHide: root.autoHide,
                magnify: root.magnify,
                magnification: root.magnification,
                meltEdge: root.meltEdge,
                appsButton: root.appsButton,
                reserveSpace: root.reserveSpace,
                stayVisibleEmpty: root.stayVisibleEmpty,
                pinnedApps: root.pinnedApps
            }, null, 2));
        }
    }

    function setEnabled(v) { enabled = v; saveTimer.restart(); }
    function setDesign(d) { design = d; saveTimer.restart(); }
    function setPosition(p) { position = p; saveTimer.restart(); }
    function setIconSize(s) { iconSize = Math.max(28, Math.min(72, s)); saveTimer.restart(); }
    function setEdgeGap(g) { edgeGap = Math.max(0, Math.min(32, g)); saveTimer.restart(); }
    function setAutoHide(v) { autoHide = v; saveTimer.restart(); }
    function setMagnify(v) { magnify = v; saveTimer.restart(); }
    function setMagnification(m) { magnification = Math.max(110, Math.min(200, m)); saveTimer.restart(); }
    function setMeltEdge(v) { meltEdge = v; saveTimer.restart(); }
    function setAppsButton(v) { appsButton = v; saveTimer.restart(); }
    function setReserveSpace(v) { reserveSpace = v; saveTimer.restart(); }
    function setStayVisibleEmpty(v) { stayVisibleEmpty = v; saveTimer.restart(); }
    function setPinnedApps(list) { pinnedApps = list; saveTimer.restart(); }
    function togglePin(appId) {
        const low = String(appId || "").toLowerCase();
        if (!low) return;
        const cur = (pinnedApps || []).slice();
        const idx = cur.findIndex(a => a.toLowerCase() === low);
        if (idx >= 0) cur.splice(idx, 1);
        else cur.push(appId);
        pinnedApps = cur;
        saveTimer.restart();
    }
}
