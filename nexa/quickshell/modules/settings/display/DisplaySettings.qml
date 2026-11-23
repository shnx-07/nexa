// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../../../NewNexaUI" as NexaUI
import "lib/arrange.js" as Arrange

Item {
    id: root

    anchors.fill: parent

    signal requestClose()

    // ============================================================
    // STATE & STAGED DRAFT ENGINE (Ryoku-Style Draft Staging)
    // ============================================================
    // The draft holds staged display configurations in memory.
    // REAL hardware is NOT touched while tweaking or dragging tiles.
    // Changes only take effect when the user clicks "Apply Changes".
    property var draft: []
    property int monCount: 0
    property int selected: 0
    property int tick: 0
    property string committed: "[]"
    property string mainName: ""
    property bool dragging: false
    property var frozen: ({ "k": 1, "ox": 0, "oy": 0 })

    // Busy debounce guard
    property bool busy: false

    // Currently selected monitor in the draft
    readonly property var sel: (root.selected >= 0 && root.selected < root.draft.length)
        ? root.draft[root.selected]
        : null

    // Binary executable path
    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    // Toast message status
    property string toastMessage: ""
    property bool toastVisible: false

    // 15-Second Safe Confirmation Modal
    property bool showConfirmationModal: false
    property int revertCountdown: 15
    property string pendingActionDescription: "Display settings changed"
    property string revertBaseline: ""

    // Custom Mode Picker Overlay State
    property bool showCustomModeDialog: false
    property string customWidthText: "1920"
    property string customHeightText: "1080"
    property string customHzText: "60"

    // Whole-document string diff: dirty is true whenever draft differs from committed
    readonly property bool dirty: {
        void root.tick;
        return root.monCount > 0 && JSON.stringify(root.specsAll()) !== root.committed;
    }

    function rad(n) {
        if (!NexaUI || !NexaUI.NexaTokens || NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    function showToast(msg) {
        toastMessage = msg;
        toastVisible = true;
        toastTimer.restart();
    }

    Timer {
        id: toastTimer
        interval: 2600
        repeat: false
        onTriggered: root.toastVisible = false
    }

    // Safety Countdown Timer
    Timer {
        id: revertTimer
        interval: 1000
        repeat: true
        running: root.showConfirmationModal
        onTriggered: {
            if (root.revertCountdown > 1) {
                root.revertCountdown -= 1;
            } else {
                root.revertCountdown = 0;
                root.showConfirmationModal = false;
                root.doRevert();
            }
        }
    }

    function startSafetyCountdown(desc, baseline) {
        root.pendingActionDescription = desc || "Display settings changed";
        root.revertBaseline = baseline || root.committed;
        root.revertCountdown = 15;
        root.showConfirmationModal = true;
    }

    function keepChanges() {
        root.showConfirmationModal = false;
        root.revertBaseline = "";
        showToast("✓ Display settings confirmed");
    }

    function doRevert() {
        root.showConfirmationModal = false;
        if (!root.revertBaseline || root.revertBaseline === "") return;
        showToast("Reverting to prior display settings...");
        Quickshell.execDetached([root.nexadBin, "display", "apply", root.revertBaseline]);
        root.committed = root.revertBaseline;
        root.revertBaseline = "";
        refreshTimer.restart();
    }

    function emergencyReset() {
        root.showConfirmationModal = false;
        showToast("Triggering emergency hardware fallback...");
        Quickshell.execDetached([root.nexadBin, "display", "emergency"]);
        refreshTimer.restart();
    }

    // ============================================================
    // GEOMETRY & VIEWPORT CALCULATIONS (arrange.js integration)
    // ============================================================
    function parseMode(s) {
        if (!s) return null;
        var m = /^(\d+)x(\d+)@([\d.]+)/.exec(s);
        if (!m) return null;
        var w = parseInt(m[1]), h = parseInt(m[2]);
        return {
            "key": w + "x" + h + "@" + m[3],
            "label": w + " \u00d7 " + h + "  \u00b7  " + Math.round(parseFloat(m[3])) + " Hz",
            "w": w,
            "h": h,
            "rate": parseFloat(m[3])
        };
    }

    function footW(m) {
        if (!m) return 1920;
        var s = (m.scale && m.scale > 0) ? m.scale : 1.0;
        var lw = Math.round(m.width / s), lh = Math.round(m.height / s);
        return (m.transform & 1) ? lh : lw;
    }

    function footH(m) {
        if (!m) return 1080;
        var s = (m.scale && m.scale > 0) ? m.scale : 1.0;
        var lw = Math.round(m.width / s), lh = Math.round(m.height / s);
        return (m.transform & 1) ? lw : lh;
    }

    function bbox() {
        var minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9, any = false;
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            if (m.disabled) continue;
            any = true;
            minX = Math.min(minX, m.x);
            minY = Math.min(minY, m.y);
            maxX = Math.max(maxX, m.x + root.footW(m));
            maxY = Math.max(maxY, m.y + root.footH(m));
        }
        if (!any) return { "x": 0, "y": 0, "w": 1920, "h": 1080 };
        return { "x": minX, "y": minY, "w": Math.max(1, maxX - minX), "h": Math.max(1, maxY - minY) };
    }

    function computeView(cw, ch) {
        var b = root.bbox();
        if (cw <= 0 || ch <= 0) return { "k": 0.05, "ox": 0, "oy": 0 };
        var k = Math.min(cw * 0.82 / b.w, ch * 0.82 / b.h);
        if (!isFinite(k) || k <= 0) k = 0.05;
        return {
            "k": k,
            "ox": (cw - b.w * k) / 2 - b.x * k,
            "oy": (ch - b.h * k) / 2 - b.y * k
        };
    }

    function view() {
        void root.tick;
        return root.dragging ? root.frozen : root.computeView(canvasArea.width, canvasArea.height);
    }

    function nearestSnap(val, cands, th) {
        var best = val, bd = th;
        for (var i = 0; i < cands.length; i++) {
            var d = Math.abs(val - cands[i]);
            if (d < bd) { bd = d; best = cands[i]; }
        }
        return best;
    }

    function dragMonitor(i, dxLogical, dyLogical) {
        if (i < 0 || i >= root.draft.length) return;
        if (!root.dragging) {
            root.frozen = root.computeView(canvasArea.width, canvasArea.height);
            root.dragging = true;
        }
        root.draft[i].x += dxLogical;
        root.draft[i].y += dyLogical;
        root.tick++;
    }

    function monsView() {
        var out = [];
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            out.push({
                name: m.name,
                x: m.x,
                y: m.y,
                w: root.footW(m),
                h: root.footH(m),
                disabled: m.disabled
            });
        }
        return out;
    }

    function applyMons(mons) {
        for (var i = 0; i < root.draft.length; i++) {
            for (var j = 0; j < mons.length; j++) {
                if (mons[j].name === root.draft[i].name) {
                    root.draft[i].x = mons[j].x;
                    root.draft[i].y = mons[j].y;
                    break;
                }
            }
        }
    }

    function endDrag(i) {
        if (i < 0 || i >= root.draft.length) {
            root.dragging = false;
            return;
        }
        var m = root.draft[i];
        var k = root.computeView(canvasArea.width, canvasArea.height).k;
        var th = Math.max(8, 22 / Math.max(0.0001, k));
        var xs = [0], ys = [0];
        for (var j = 0; j < root.draft.length; j++) {
            if (j === i || root.draft[j].disabled) continue;
            var o = root.draft[j];
            xs.push(o.x, o.x + root.footW(o), o.x - root.footW(m));
            ys.push(o.y, o.y + root.footH(o), o.y - root.footH(m));
        }
        m.x = Math.round(root.nearestSnap(m.x, xs, th));
        m.y = Math.round(root.nearestSnap(m.y, ys, th));
        var mons = root.monsView();
        if (!Arrange.touchesAny(mons, i)) {
            Arrange.attachFlush(mons, i);
            root.applyMons(mons);
        }
        root.normalize();
        root.dragging = false;
        root.tick++;
    }

    function tidyGaps() {
        var mons = root.monsView();
        var changed = Arrange.tidyGaps(mons);
        if (changed) root.applyMons(mons);
        return changed;
    }

    function deriveMain() {
        return Arrange.deriveMain(root.monsView());
    }

    function setMain(i) {
        if (i < 0 || i >= root.draft.length || root.draft[i].disabled) return;
        root.mainName = root.draft[i].name;
        root.normalize();
        root.tick++;
    }

    function normalize() {
        var mons = root.monsView();
        Arrange.rebaseToMain(mons, root.mainName);
        root.applyMons(mons);
    }

    // ============================================================
    // SPECS & REVERT EXPORT
    // ============================================================
    function specsAll() {
        var out = [];
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            out.push({
                "name": m.name,
                "enabled": !m.disabled,
                "mode": m.mode || (m.width + "x" + m.height + "@" + Math.round(m.refresh)),
                "scale": m.scale,
                "x": m.x,
                "y": m.y,
                "transform": m.transform,
                "vrr": !!m.vrr,
                "mirror": m.mirror || ""
            });
        }
        return out;
    }

    function discardDraft() {
        try {
            var arr = JSON.parse(root.committed);
            if (Array.isArray(arr)) {
                for (var i = 0; i < root.draft.length; i++) {
                    var cur = root.draft[i];
                    for (var j = 0; j < arr.length; j++) {
                        if (arr[j].name === cur.name) {
                            cur.disabled = !arr[j].enabled;
                            cur.mode = arr[j].mode;
                            cur.scale = arr[j].scale;
                            cur.x = arr[j].x;
                            cur.y = arr[j].y;
                            cur.transform = arr[j].transform;
                            cur.vrr = arr[j].vrr;
                            cur.mirror = arr[j].mirror;
                            break;
                        }
                    }
                }
                root.mainName = root.deriveMain();
                root.tick++;
                showToast("Discarded pending changes");
            }
        } catch (_) {}
    }

    // ============================================================
    // ACTION DISPATCHERS (APPLY & QUICK ACTIONS)
    // ============================================================
    function applyChanges() {
        if (root.busy) return;
        var prev = root.committed;
        var next = JSON.stringify(root.specsAll());
        root.busy = true;
        showToast("Applying display arrangement...");

        Quickshell.execDetached([root.nexadBin, "display", "apply", next]);
        root.committed = next;
        root.tick++;

        // If custom non-advertised mode was selected, start safety countdown
        var hasCustom = false;
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            if (!m.disabled && m.isCustomMode) { hasCustom = true; break; }
        }
        if (hasCustom) {
            root.startSafetyCountdown("Applied custom display timings", prev);
        }

        refreshTimer.restart();
    }

    function extendAutoRow() {
        var order = [];
        for (var i = 0; i < root.draft.length; i++) order.push(i);
        order.sort((a, b) => root.draft[a].x - root.draft[b].x);
        var curX = 0;
        for (var k = 0; k < order.length; k++) {
            var m = root.draft[order[k]];
            m.mirror = "";
            if (m.disabled) continue;
            m.x = curX;
            m.y = 0;
            curX += root.footW(m);
        }
        root.mainName = root.deriveMain();
        root.tick++;
        showToast("Arranged in continuous row (Click Apply to confirm)");
    }

    function autoDpiAll() {
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            if (m.disabled) continue;
            var mm = m.physicalWidth || 0, px = m.width || 0, target = 1.0;
            if (mm > 0 && px > 0) {
                var dpi = px * 25.4 / mm;
                if (dpi < 40 || dpi > 700) target = 1.0;
                else if (dpi <= 120) target = 1.0;
                else if (dpi <= 150) target = 1.25;
                else if (dpi <= 230) target = 1.5;
                else if (dpi <= 290) target = 1.75;
                else target = 2.0;
            }
            // Snap to monitor's valid scales
            if (m.valid_scales && m.valid_scales.length > 0) {
                var best = m.valid_scales[0], bd = 999;
                for (var s = 0; s < m.valid_scales.length; s++) {
                    var diff = Math.abs(m.valid_scales[s] - target);
                    if (diff < bd) { bd = diff; best = m.valid_scales[s]; }
                }
                m.scale = best;
            } else {
                m.scale = target;
            }
        }
        if (root.tidyGaps()) root.normalize();
        root.tick++;
        showToast("Auto DPI calculated for all monitors (Click Apply to confirm)");
    }

    function mirrorAllToMain() {
        var src = root.mainName;
        if (!src) {
            for (var i = 0; i < root.draft.length; i++) {
                if (!root.draft[i].disabled) { src = root.draft[i].name; break; }
            }
        }
        if (!src) return;
        for (var j = 0; j < root.draft.length; j++) {
            var m = root.draft[j];
            if (m.disabled) continue;
            m.mirror = (m.name === src) ? "" : src;
        }
        root.tick++;
        showToast("Cloned displays to " + src + " (Click Apply to confirm)");
    }

    function settleModes() {
        if (root.busy) return;
        root.busy = true;
        showToast("Recovering link capabilities...");
        Quickshell.execDetached([root.nexadBin, "display", "settle"]);
        refreshTimer.restart();
    }

    function refreshInfo() {
        infoProcess.running = false;
        infoProcess.running = true;
    }

    Timer {
        id: refreshTimer
        interval: 500
        repeat: false
        onTriggered: {
            root.refreshInfo();
            root.busy = false;
        }
    }

    // ============================================================
    // IPC QUERY & ENUMERATION PROCESS
    // ============================================================
    Process {
        id: infoProcess
        command: [root.nexadBin, "display", "info", "--json"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (!d || !d.displays) return;

                    var rawDisplays = d.displays || [];
                    var newDraft = [];

                    for (var i = 0; i < rawDisplays.length; i++) {
                        var disp = rawDisplays[i];
                        var modes = disp.available_modes || [];
                        var curW = (disp.current_mode && disp.current_mode.width) ? disp.current_mode.width : 1920;
                        var curH = (disp.current_mode && disp.current_mode.height) ? disp.current_mode.height : 1080;
                        var curRate = (disp.current_mode && disp.current_mode.refresh_hz) ? disp.current_mode.refresh_hz : 60;
                        var curModeStr = (disp.current_mode && disp.current_mode.formatted)
                            ? disp.current_mode.formatted
                            : (curW + "x" + curH + "@" + Math.round(curRate) + ".00");

                        newDraft.push({
                            name: disp.name,
                            make: disp.make || "",
                            model: disp.model || "",
                            serial: disp.serial || "",
                            connector_type: disp.connector_type || "external",
                            modes: modes,
                            width: curW,
                            height: curH,
                            refresh: curRate,
                            physicalWidth: disp.physical_width || 0,
                            physicalHeight: disp.physical_height || 0,
                            mode: curModeStr,
                            scale: (disp.scale && disp.scale > 0) ? disp.scale : 1.0,
                            valid_scales: disp.valid_scales || [1.0, 1.25, 1.5, 1.75, 2.0],
                            x: (disp.position && typeof disp.position.x === "number") ? disp.position.x : 0,
                            y: (disp.position && typeof disp.position.y === "number") ? disp.position.y : 0,
                            transform: disp.transform || 0,
                            vrr: disp.vrr || false,
                            mirror: (disp.mirror_of && disp.mirror_of !== "none") ? disp.mirror_of : "",
                            disabled: !disp.enabled,
                            dpi: disp.dpi || 96,
                            isCustomMode: false
                        });
                    }

                    root.draft = newDraft;
                    root.monCount = newDraft.length;
                    root.mainName = root.deriveMain();
                    root.committed = JSON.stringify(root.specsAll());

                    // If disjointed, pull flush without saving yet
                    if (root.tidyGaps()) root.normalize();

                    if (root.selected >= newDraft.length) root.selected = 0;
                    root.tick++;
                } catch (_) {}
            }
        }
    }

    onVisibleChanged: {
        if (visible) refreshInfo();
    }

    // ============================================================
    // MAIN UI LAYOUT
    // ============================================================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 16

        // ── TOP HEADER & QUICK ACTIONS ──────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Column {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: "Display & Monitor Layout"
                    font.family: NexaUI.NexaTypography.familyDisplay
                    font.pixelSize: 18
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                }

                Text {
                    text: root.monCount === 1
                        ? "1 Display detected \u00b7 Drag screens to arrange topology"
                        : root.monCount + " Displays detected \u00b7 Drag screens to arrange topology without coordinate math"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    color: NexaUI.NexaColors.mutedText
                }
            }

            // Quick Actions Bar
            Row {
                spacing: 8
                Layout.alignment: Qt.AlignVCenter

                // Extend Row
                Rectangle {
                    width: extRow.implicitWidth + 14
                    height: 32
                    radius: root.rad(6)
                    color: extHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Row {
                        id: extRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: "󰍺"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Extend Row"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: extHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.extendAutoRow()
                    }
                }

                // Auto DPI All
                Rectangle {
                    width: dpiRow.implicitWidth + 14
                    height: 32
                    radius: root.rad(6)
                    color: dpiHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Row {
                        id: dpiRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: "󰹑"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Auto DPI All"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: dpiHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.autoDpiAll()
                    }
                }

                // Mirror All
                Rectangle {
                    visible: root.monCount > 1
                    width: mirRow.implicitWidth + 14
                    height: 32
                    radius: root.rad(6)
                    color: mirHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Row {
                        id: mirRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: "󰍹"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Mirror All"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: mirHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.mirrorAllToMain()
                    }
                }

                // Settle Link
                Rectangle {
                    width: setRow.implicitWidth + 14
                    height: 32
                    radius: root.rad(6)
                    color: setHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Row {
                        id: setRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: "󰢮"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Settle Link"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: setHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.settleModes()
                    }
                }

                // Refresh
                Rectangle {
                    width: 32
                    height: 32
                    radius: root.rad(6)
                    color: refHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Text {
                        anchors.centerIn: parent
                        text: "󰑐"
                        font.family: NexaUI.NexaTypography.familyIcon
                        font.pixelSize: 13
                        color: NexaUI.NexaColors.text
                    }
                    MouseArea {
                        id: refHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.refreshInfo()
                    }
                }
            }
        }

        // ── SPLIT WORKSPACE: CANVAS (LEFT) & CONTROLS (RIGHT) ──────
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 16

            // ── 1. INTERACTIVE DRAG-ARRANGE CANVAS ──────────────────
            Rectangle {
                id: canvasArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: root.rad(8)
                color: Qt.rgba(0, 0, 0, 0.22)
                border.width: 1
                border.color: NexaUI.NexaColors.borderSubtle
                clip: true

                // Subtle grid guidelines
                Repeater {
                    model: 5
                    Rectangle {
                        x: 0
                        y: index * (canvasArea.height / 5)
                        width: canvasArea.width
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.03)
                    }
                }

                // Canvas instructions hint
                Text {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 14
                    text: "DRAG SCREENS TO ARRANGE \u00b7 EDGES SNAP AUTOMATICALLY"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 10
                    font.letterSpacing: 1.2
                    color: Qt.rgba(NexaUI.NexaColors.text.r, NexaUI.NexaColors.text.g, NexaUI.NexaColors.text.b, 0.40)
                }

                // Drag Tiles Repeater
                Repeater {
                    model: root.monCount

                    delegate: Rectangle {
                        id: tile
                        required property int index
                        readonly property var m: (index >= 0 && index < root.draft.length) ? root.draft[index] : null
                        readonly property var v: root.view()
                        readonly property real k: tile.v.k
                        readonly property bool on: root.selected === index
                        readonly property bool live: tile.m ? !tile.m.disabled : true
                        readonly property bool isMain: tile.m ? (tile.m.name === root.mainName && !tile.m.disabled) : false

                        visible: !!tile.m
                        x: { void root.tick; return tile.m ? (tile.m.x * tile.v.k + tile.v.ox) : 0; }
                        y: { void root.tick; return tile.m ? (tile.m.y * tile.v.k + tile.v.oy) : 0; }
                        width: { void root.tick; return tile.m ? Math.max(54, root.footW(tile.m) * tile.v.k) : 54; }
                        height: { void root.tick; return tile.m ? Math.max(40, root.footH(tile.m) * tile.v.k) : 40; }
                        radius: root.rad(6)
                        color: tile.on
                            ? Qt.rgba(NexaUI.NexaColors.text.r, NexaUI.NexaColors.text.g, NexaUI.NexaColors.text.b, 0.10)
                            : (tileHover.containsMouse ? Qt.rgba(NexaUI.NexaColors.text.r, NexaUI.NexaColors.text.g, NexaUI.NexaColors.text.b, 0.05) : "transparent")
                        border.width: tile.on ? 2 : 1
                        border.color: tile.on ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                        opacity: tile.live ? 1.0 : 0.45

                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on border.color { ColorAnimation { duration: 120 } }

                        // MAIN tag on origin display (Quiet tactile label)
                        Text {
                            visible: tile.isMain
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 6
                            text: "MAIN"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.text
                        }

                        // Monitor details inside tile
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            width: parent.width - 12

                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: tile.m ? tile.m.name : ""
                                font.family: NexaUI.NexaTypography.familyDisplay
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: tile.live ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                            }

                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: tile.live
                                    ? (tile.m ? (tile.m.width + " \u00d7 " + tile.m.height) : "")
                                    : "DISABLED"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }

                            Text {
                                visible: tile.m ? (tile.m.mirror !== "") : false
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: tile.m ? ("MIRROR \u2192 " + tile.m.mirror) : ""
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        // Drag handling with coordinate reporting and snapping
                        DragHandler {
                            id: dh
                            target: null
                            property real lastX: 0
                            property real lastY: 0
                            onActiveChanged: {
                                if (active) {
                                    lastX = 0;
                                    lastY = 0;
                                    root.selected = tile.index;
                                } else {
                                    root.endDrag(tile.index);
                                }
                            }
                            onTranslationChanged: {
                                var dx = translation.x - lastX;
                                var dy = translation.y - lastY;
                                lastX = translation.x;
                                lastY = translation.y;
                                root.dragMonitor(tile.index, dx / tile.k, dy / tile.k);
                            }
                        }

                        MouseArea {
                            id: tileHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selected = tile.index
                        }
                    }
                }
            }

            // ── 2. SELECTED MONITOR INSPECTOR PANEL ─────────────────
            Rectangle {
                Layout.preferredWidth: 380
                Layout.fillHeight: true
                radius: root.rad(12)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 16
                    clip: true
                    contentWidth: width
                    contentHeight: inspectorCol.implicitHeight + 20
                    boundsBehavior: Flickable.StopAtBounds

                    NexaUI.NexaSmoothScroll {}

                    Column {
                        id: inspectorCol
                        width: parent.width
                        spacing: 14

                        // Display Header Title
                        RowLayout {
                            width: parent.width
                            spacing: 8

                            Column {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: root.sel ? ((root.sel.make ? (root.sel.make + " ") : "") + (root.sel.model || root.sel.name)) : "No Display"
                                    font.family: NexaUI.NexaTypography.familyDisplay
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                    elide: Text.ElideRight
                                    width: parent.width
                                }

                                Row {
                                    spacing: 6
                                    Text {
                                        text: root.sel ? root.sel.name : ""
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        color: NexaUI.NexaColors.primary
                                    }
                                    Text {
                                        text: root.sel ? ("\u00b7 " + (root.sel.connector_type || "external").toUpperCase()) : ""
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                }
                            }

                            // DPI Badge
                            Rectangle {
                                visible: !!(root.sel && root.sel.dpi)
                                height: 22
                                radius: root.rad(4)
                                color: NexaUI.NexaColors.surfaceContainerHighest
                                border.width: 1
                                border.color: NexaUI.NexaColors.border
                                implicitWidth: dpiBadgeTxt.implicitWidth + 10

                                Text {
                                    id: dpiBadgeTxt
                                    anchors.centerIn: parent
                                    text: (root.sel ? root.sel.dpi : 96) + " DPI"
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 10
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── ENABLE / DISABLE SWITCH & SET AS MAIN ──
                        RowLayout {
                            width: parent.width

                            Column {
                                spacing: 2
                                Text {
                                    text: "Display Power"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                                Text {
                                    text: (root.sel && !root.sel.disabled) ? "Enabled & Rendering" : "Disabled"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }

                            Item { Layout.fillWidth: true }

                            // Set as Main Button
                            Rectangle {
                                visible: !!(root.sel && !root.sel.disabled && root.sel.name !== root.mainName)
                                height: 28
                                radius: root.rad(6)
                                color: setMainHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.border
                                implicitWidth: setMainTxt.implicitWidth + 14

                                Text {
                                    id: setMainTxt
                                    anchors.centerIn: parent
                                    text: "Set as Main"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.primary
                                }
                                MouseArea {
                                    id: setMainHov
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setMain(root.selected)
                                }
                            }

                            // Power Toggle Switch
                            Rectangle {
                                width: 44
                                height: 24
                                radius: 12
                                color: (root.sel && !root.sel.disabled) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHighest
                                border.width: 1
                                border.color: NexaUI.NexaColors.border

                                Rectangle {
                                    width: 18
                                    height: 18
                                    radius: 9
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: (root.sel && !root.sel.disabled) ? parent.width - width - 3 : 3
                                    color: (root.sel && !root.sel.disabled) ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.mutedText
                                    Behavior on x { NumberAnimation { duration: 120 } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.sel) return;
                                        root.sel.disabled = !root.sel.disabled;
                                        if (root.sel.disabled && root.sel.name === root.mainName) {
                                            root.mainName = root.deriveMain();
                                        }
                                        root.normalize();
                                        root.tick++;
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── RESOLUTION & REFRESH RATE PICKER ──────
                        Column {
                            width: parent.width
                            spacing: 8

                            RowLayout {
                                width: parent.width
                                Text {
                                    text: "Resolution & Rate"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: root.sel ? (root.sel.width + " \u00d7 " + root.sel.height + " @ " + Math.round(root.sel.refresh) + "Hz") : ""
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.primary
                                }
                            }

                            Flow {
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: (root.sel && root.sel.modes && root.sel.modes.length > 0)
                                        ? root.sel.modes.slice(0, 8)
                                        : [ (root.sel ? (root.sel.width + "x" + root.sel.height + "@" + Math.round(root.sel.refresh)) : "1920x1080@60.00") ]

                                    delegate: Rectangle {
                                        id: modeChip
                                        readonly property string mSpec: modelData
                                        readonly property bool isCurrent: root.sel && (root.sel.mode === mSpec || mSpec.startsWith(root.sel.width + "x" + root.sel.height))

                                        height: 26
                                        radius: root.rad(5)
                                        color: isCurrent ? NexaUI.NexaColors.text : (mHover.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCurrent ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: mTxt.implicitWidth + 12

                                        Text {
                                            id: mTxt
                                            anchors.centerIn: parent
                                            text: {
                                                var p = root.parseMode(modeChip.mSpec);
                                                return p ? (p.w + "×" + p.h + " " + Math.round(p.rate) + "Hz") : modeChip.mSpec;
                                            }
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 10
                                            font.weight: isCurrent ? Font.Bold : Font.Normal
                                            color: isCurrent ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }

                                        MouseArea {
                                            id: mHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!root.sel) return;
                                                var p = root.parseMode(modeChip.mSpec);
                                                if (p) {
                                                    root.sel.mode = modeChip.mSpec;
                                                    root.sel.width = p.w;
                                                    root.sel.height = p.h;
                                                    root.sel.refresh = p.rate;
                                                    root.sel.isCustomMode = false;
                                                    root.tick++;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── DISPLAY SCALE (1/120 INTEGER DIVISORS) ─
                        Column {
                            width: parent.width
                            spacing: 8

                            RowLayout {
                                width: parent.width
                                Text {
                                    text: "Display Scale"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: root.sel ? Math.round(root.sel.scale * 100) + "%" : "100%"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.primary
                                }
                            }

                            Flow {
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: (root.sel && root.sel.valid_scales && root.sel.valid_scales.length > 0)
                                        ? root.sel.valid_scales
                                        : [1.0, 1.25, 1.5, 1.75, 2.0]

                                    delegate: Rectangle {
                                        id: scaleChip
                                        readonly property real sVal: modelData
                                        readonly property bool isCurrent: root.sel && Math.abs(root.sel.scale - sVal) < 0.04

                                        height: 28
                                        radius: root.rad(5)
                                        color: isCurrent ? NexaUI.NexaColors.text : (scHover.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCurrent ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: scTxt.implicitWidth + 14

                                        Text {
                                            id: scTxt
                                            anchors.centerIn: parent
                                            text: Math.round(scaleChip.sVal * 100) + "%"
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            font.weight: isCurrent ? Font.Bold : Font.Normal
                                            color: isCurrent ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }

                                        MouseArea {
                                            id: scHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!root.sel) return;
                                                root.sel.scale = scaleChip.sVal;
                                                root.tick++;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── ORIENTATION / ROTATION ────────────────
                        Column {
                            width: parent.width
                            spacing: 8

                            Text {
                                text: "Orientation"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: NexaUI.NexaColors.text
                            }

                            Row {
                                spacing: 8

                                Repeater {
                                    model: [
                                        { rot: 0, label: "Standard (0°)" },
                                        { rot: 1, label: "90°" },
                                        { rot: 2, label: "180°" },
                                        { rot: 3, label: "270°" }
                                    ]

                                    delegate: Rectangle {
                                        id: rotChip
                                        readonly property var rItem: modelData
                                        readonly property bool isCurrent: root.sel && (root.sel.transform || 0) === rItem.rot

                                        height: 28
                                        radius: root.rad(5)
                                        color: isCurrent ? NexaUI.NexaColors.text : (rotHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCurrent ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: rotTxt.implicitWidth + 14

                                        Text {
                                            id: rotTxt
                                            anchors.centerIn: parent
                                            text: rotChip.rItem.label
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            font.weight: isCurrent ? Font.Bold : Font.Normal
                                            color: isCurrent ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }

                                        MouseArea {
                                            id: rotHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!root.sel) return;
                                                root.sel.transform = rotChip.rItem.rot;
                                                root.normalize();
                                                root.tick++;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── VARIABLE REFRESH RATE (VRR / ADAPTIVE SYNC) ─
                        RowLayout {
                            width: parent.width

                            Column {
                                spacing: 2
                                Text {
                                    text: "Adaptive Sync (VRR)"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                                Text {
                                    text: "Variable refresh rate for gaming"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.mutedText
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                width: 44
                                height: 24
                                radius: 12
                                color: (root.sel && root.sel.vrr) ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHighest
                                border.width: 1
                                border.color: NexaUI.NexaColors.border

                                Rectangle {
                                    width: 18
                                    height: 18
                                    radius: 9
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: (root.sel && root.sel.vrr) ? parent.width - width - 3 : 3
                                    color: (root.sel && root.sel.vrr) ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.mutedText
                                    Behavior on x { NumberAnimation { duration: 120 } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.sel) return;
                                        root.sel.vrr = !root.sel.vrr;
                                        root.tick++;
                                    }
                                }
                            }
                        }

                        // ── DISPLAY CLONING / MIRRORING ───────────
                        Column {
                            visible: root.monCount > 1
                            width: parent.width
                            spacing: 8

                            Text {
                                text: "Mirror Another Display"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: NexaUI.NexaColors.text
                            }

                            Flow {
                                width: parent.width
                                spacing: 6

                                // None chip
                                Rectangle {
                                    id: noneChip
                                    readonly property bool isNone: root.sel ? (!root.sel.mirror || root.sel.mirror === "") : true
                                    height: 26
                                    radius: root.rad(5)
                                    color: noneChip.isNone ? NexaUI.NexaColors.text : (noneHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                    border.width: 1
                                    border.color: noneChip.isNone ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                    implicitWidth: noneTxt.implicitWidth + 12

                                    Text {
                                        id: noneTxt
                                        anchors.centerIn: parent
                                        text: "None (Independent)"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        font.weight: noneChip.isNone ? Font.Bold : Font.Normal
                                        color: noneChip.isNone ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                    }
                                    MouseArea {
                                        id: noneHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!root.sel) return;
                                            root.sel.mirror = "";
                                            root.tick++;
                                        }
                                    }
                                }

                                // Active candidate monitors
                                Repeater {
                                    model: {
                                        var list = [];
                                        for (var idx = 0; idx < root.draft.length; idx++) {
                                            if (idx !== root.selected && !root.draft[idx].disabled) {
                                                list.push(root.draft[idx].name);
                                            }
                                        }
                                        return list;
                                    }

                                    delegate: Rectangle {
                                        id: mirChip
                                        readonly property string tgtName: modelData
                                        readonly property bool isCur: root.sel && root.sel.mirror === tgtName

                                        height: 26
                                        radius: root.rad(5)
                                        color: isCur ? NexaUI.NexaColors.text : (mcHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCur ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: mcTxt.implicitWidth + 12

                                        Text {
                                            id: mcTxt
                                            anchors.centerIn: parent
                                            text: "Mirror " + mirChip.tgtName
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            font.weight: isCur ? Font.Bold : Font.Normal
                                            color: isCur ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }
                                        MouseArea {
                                            id: mcHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!root.sel) return;
                                                root.sel.mirror = mirChip.tgtName;
                                                root.tick++;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── 3. FLOATING ACTION BAR FOR STAGED DRAFT (Ryoku Pattern) ──
        Rectangle {
            visible: root.dirty
            Layout.fillWidth: true
            height: 52
            radius: root.rad(8)
            color: NexaUI.NexaColors.surfaceContainerHigh
            border.width: 1
            border.color: NexaUI.NexaColors.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                Text {
                    text: "●"
                    font.pixelSize: 10
                    color: NexaUI.NexaColors.text
                }

                Text {
                    text: "You have unapplied display arrangement or configuration changes."
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: NexaUI.NexaColors.text
                }

                Item { Layout.fillWidth: true }

                // Discard Button
                Rectangle {
                    width: disTxt.implicitWidth + 20
                    height: 32
                    radius: root.rad(6)
                    color: disHov.containsMouse ? NexaUI.NexaColors.hoverStrong : "transparent"
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Text {
                        id: disTxt
                        anchors.centerIn: parent
                        text: "Discard"
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: NexaUI.NexaColors.text
                    }
                    MouseArea {
                        id: disHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.discardDraft()
                    }
                }

                // Apply Button (Inverted Bone Button)
                Rectangle {
                    width: appTxt.implicitWidth + 24
                    height: 32
                    radius: root.rad(6)
                    color: appHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.text
                    border.width: 1
                    border.color: NexaUI.NexaColors.text

                    Text {
                        id: appTxt
                        anchors.centerIn: parent
                        text: "Apply Changes"
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: appHov.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.surface
                    }
                    MouseArea {
                        id: appHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.applyChanges()
                    }
                }
            }
        }
    }

    // ============================================================
    // 15-SECOND REVERT CONFIRMATION MODAL
    // ============================================================
    Rectangle {
        id: confirmationModal
        visible: root.showConfirmationModal
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.65)
        z: 9999

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 440)
            height: confirmCol.implicitHeight + 40
            radius: root.rad(14)
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.border

            Column {
                id: confirmCol
                anchors.centerIn: parent
                width: parent.width - 40
                spacing: 16

                Row {
                    spacing: 10
                    anchors.horizontalCenter: parent.horizontalCenter
                    Text {
                        text: "󰀦"
                        font.family: NexaUI.NexaTypography.familyIcon
                        font.pixelSize: 22
                        color: NexaUI.NexaColors.primary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "Keep Display Changes?"
                        font.family: NexaUI.NexaTypography.familyDisplay
                        font.pixelSize: 17
                        font.weight: Font.Bold
                        color: NexaUI.NexaColors.text
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: root.pendingActionDescription + "\nReverting back automatically in " + root.revertCountdown + " seconds if unconfirmed."
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 13
                    color: NexaUI.NexaColors.mutedText
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 12

                    // Revert button
                    Rectangle {
                        width: 130
                        height: 36
                        radius: root.rad(8)
                        color: revHov.containsMouse ? Qt.rgba(0.9, 0.2, 0.2, 0.2) : Qt.rgba(0.9, 0.2, 0.2, 0.1)
                        border.width: 1
                        border.color: Qt.rgba(0.9, 0.2, 0.2, 0.35)

                        Text {
                            anchors.centerIn: parent
                            text: "Revert Now"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: "#ff5252"
                        }
                        MouseArea {
                            id: revHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.doRevert()
                        }
                    }

                    // Keep button
                    Rectangle {
                        width: 160
                        height: 36
                        radius: root.rad(8)
                        color: keepHov.containsMouse ? Qt.darker(NexaUI.NexaColors.primary, 1.1) : NexaUI.NexaColors.primary

                        Text {
                            anchors.centerIn: parent
                            text: "Keep (" + root.revertCountdown + "s)"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.onPrimary
                        }
                        MouseArea {
                            id: keepHov
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.keepChanges()
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // FLOATING TOAST NOTIFICATION
    // ============================================================
    Rectangle {
        visible: root.toastVisible
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: root.dirty ? 70 : 24
        height: 34
        radius: root.rad(17)
        color: NexaUI.NexaColors.surfaceContainerHighest
        border.width: 1
        border.color: NexaUI.NexaColors.border
        implicitWidth: toastTxt.implicitWidth + 24
        z: 9998

        Text {
            id: toastTxt
            anchors.centerIn: parent
            text: root.toastMessage
            font.family: NexaUI.NexaTypography.familyBody
            font.pixelSize: 12
            color: NexaUI.NexaColors.text
        }
    }
}
