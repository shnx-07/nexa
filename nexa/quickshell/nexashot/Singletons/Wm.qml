pragma Singleton
import QtQuick
import Quickshell.Hyprland

QtObject {
    readonly property var caps: ({ windowGeometry: true })

    readonly property var outputs: {
        const res = [];
        if (typeof Hyprland !== "undefined" && Hyprland.focusedWorkspace) {
            res.push({ activeWorkspace: Hyprland.focusedWorkspace.id });
        } else {
            res.push({ activeWorkspace: 1 });
        }
        return res;
    }

    readonly property var windows: {
        const res = [];
        if (typeof Hyprland === "undefined" || !Hyprland.toplevels) return res;
        const vals = Hyprland.toplevels.values;
        if (!vals) return res;
        for (let i = 0; i < vals.length; i++) {
            const o = vals[i].lastIpcObject;
            if (!o || !o.at || !o.size) continue;
            res.push({
                address: o.address || "",
                title: o.title || "",
                className: o.class || "",
                workspace: o.workspace ? o.workspace.id : 1,
                x: o.at[0], y: o.at[1],
                width: o.size[0], height: o.size[1],
                focusOrder: o.focusHistoryID || i
            });
        }
        return res;
    }
}
