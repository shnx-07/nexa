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

    // Binary executable path & Quickshell root
    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"
    readonly property string qsRoot: Quickshell.env("HOME") + "/.config/nexa/quickshell"

    // Global gaming & theme policies synced with Rust
    property bool xwaylandZeroScaling: true
    property string matugenPolicy: "primary"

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

    function _cloneObj(src) {
        var copy = {};
        if (!src) return copy;
        for (var k in src) {
            if (Object.prototype.hasOwnProperty.call(src, k)) copy[k] = src[k];
        }
        return copy;
    }

    // Rebuilds draft array with fresh object identities so QML always emits selChanged()
    // and every button, toggle, highlight, chip, and readout updates instantly.
    function commitDraft() {
        var next = [];
        for (var i = 0; i < root.draft.length; i++) {
            next.push(root._cloneObj(root.draft[i]));
        }
        root.draft = next;
        root.tick++;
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
        Quickshell.execDetached([root.nexadBin, "display", "confirm"]);
        showToast("✓ Display settings confirmed & saved");
    }

    function doRevert() {
        root.showConfirmationModal = false;
        showToast("Reverting to prior display settings...");
        Quickshell.execDetached([root.nexadBin, "display", "revert-pending"]);
        if (root.revertBaseline && root.revertBaseline !== "") {
            root.committed = root.revertBaseline;
            root.revertBaseline = "";
        }
        refreshTimer.restart();
    }

    function identifyDisplays() {
        Quickshell.execDetached(["qs", "-p", root.qsRoot, "ipc", "call", "displayIdentify", "toggle"]);
    }

    function openProjectionOsd() {
        Quickshell.execDetached(["qs", "-p", root.qsRoot, "ipc", "call", "displayProjection", "open"]);
    }

    function openWallpaperForMonitor(monName) {
        if (!monName) return;
        Quickshell.execDetached(["qs", "-p", root.qsRoot, "ipc", "call", "wallpaper", "openForMonitor", monName]);
    }

    function setMatugenPolicy(pol) {
        root.matugenPolicy = pol;
        Quickshell.execDetached([root.nexadBin, "wallpaper", "settings", "set-matugen-policy", pol]);
        showToast("Matugen theme source: " + (pol === "primary" ? "Primary Display" : (pol === "last_changed" ? "Last Changed" : "Disabled")));
    }

    function uniqueResolutions(m) {
        if (!m) return [];
        var seen = {};
        var list = [];
        var modes = (m.modes && m.modes.length > 0) ? m.modes : [m.width + "x" + m.height + "@" + Math.round(m.refresh)];
        for (var i = 0; i < modes.length; i++) {
            var p = root.parseMode(modes[i]);
            if (!p) continue;
            var key = p.w + "x" + p.h;
            if (!seen[key]) {
                seen[key] = true;
                list.push({ key: key, w: p.w, h: p.h, pixels: p.w * p.h });
            }
        }
        var curKey = m.width + "x" + m.height;
        if (!seen[curKey] && m.width > 0 && m.height > 0) {
            list.push({ key: curKey, w: m.width, h: m.height, pixels: m.width * m.height });
        }
        list.sort(function(a, b) { return b.pixels - a.pixels; });
        return list;
    }

    function ratesForResolution(m, w, h) {
        if (!m) return [];
        var list = [];
        var seen = {};
        var modes = (m.modes && m.modes.length > 0) ? m.modes : [];
        for (var i = 0; i < modes.length; i++) {
            var p = root.parseMode(modes[i]);
            if (!p || p.w !== w || p.h !== h) continue;
            var rKey = p.rate.toFixed(2);
            if (!seen[rKey]) {
                seen[rKey] = true;
                list.push({ spec: modes[i], rate: p.rate });
            }
        }
        list.sort(function(a, b) { return b.rate - a.rate; });
        if (list.length === 0) {
            var fbRate = m.refresh || 60;
            list.push({ spec: w + "x" + h + "@" + fbRate.toFixed(2), rate: fbRate });
        }
        return list;
    }

    function selectResolution(w, h) {
        if (!root.sel) return;
        var rates = root.ratesForResolution(root.sel, w, h);
        // Prefer keeping closest refresh rate, or highest if switching to native
        var chosen = rates[0];
        for (var i = 0; i < rates.length; i++) {
            if (Math.abs(rates[i].rate - root.sel.refresh) < 0.6) {
                chosen = rates[i];
                break;
            }
        }
        root.sel.width = w;
        root.sel.height = h;
        root.sel.refresh = chosen.rate;
        root.sel.mode = chosen.spec;
        root.sel.isCustomMode = false;
        if (root.tidyGaps()) root.normalize();
        root.commitDraft();
    }

    function applyMaxHz() {
        if (!root.sel) return;
        if (root.sel.maxRefreshMode) {
            var pm = root.parseMode(root.sel.maxRefreshMode);
            if (pm) {
                root.sel.mode = root.sel.maxRefreshMode;
                root.sel.width = pm.w;
                root.sel.height = pm.h;
                root.sel.refresh = pm.rate;
                root.sel.isCustomMode = false;
                root.commitDraft();
                showToast("Selected maximum refresh rate: " + pm.w + "×" + pm.h + " @ " + Math.round(pm.rate) + "Hz");
                return;
            }
        }
        var rates = root.ratesForResolution(root.sel, root.sel.width, root.sel.height);
        if (rates.length > 0) {
            root.sel.mode = rates[0].spec;
            root.sel.refresh = rates[0].rate;
            root.sel.isCustomMode = false;
            root.commitDraft();
        }
    }

    function applyCustomModeToDraft() {
        if (!root.sel) return;
        var cw = parseInt(root.customWidthText);
        var ch = parseInt(root.customHeightText);
        var chz = parseFloat(root.customHzText);
        if (!isFinite(cw) || !isFinite(ch) || !isFinite(chz) || cw < 320 || ch < 240 || cw > 15360 || ch > 8640 || chz < 24 || chz > 540) {
            showToast("Invalid custom mode (bounds: 320×240..15360×8640, 24..540Hz)");
            return;
        }
        root.sel.width = cw;
        root.sel.height = ch;
        root.sel.refresh = chz;
        root.sel.mode = cw + "x" + ch + "@" + chz.toFixed(2);
        root.sel.isCustomMode = true;
        root.showCustomModeDialog = false;
        if (root.tidyGaps()) root.normalize();
        root.commitDraft();
        showToast("Staged custom mode " + cw + "×" + ch + "@" + Math.round(chz) + "Hz (15s safety guard active)");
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

    function displayPos(idx) {
        if (idx < 0 || idx >= root.draft.length) return { "x": 0, "y": 0 };
        var m = root.draft[idx];
        if (!m.disabled) return { "x": m.x, "y": m.y };
        // Place disabled monitors neatly to the right of active monitors so they never stack on (0,0)
        var rightEdge = 0;
        var anyEnabled = false;
        for (var i = 0; i < root.draft.length; i++) {
            var o = root.draft[i];
            if (o.disabled) continue;
            anyEnabled = true;
            rightEdge = Math.max(rightEdge, o.x + root.footW(o));
        }
        var gap = anyEnabled ? 180 : 0;
        var offX = rightEdge + gap;
        var offY = 0;
        for (var j = 0; j < idx; j++) {
            if (root.draft[j].disabled) {
                offX += root.footW(root.draft[j]) + 140;
            }
        }
        return { "x": offX, "y": offY };
    }

    function rectsOverlap(ax, ay, aw, ah, bx, by, bw, bh) {
        return ax < bx + bw && ax + aw > bx && ay < by + bh && ay + ah > by;
    }

    function ensureNoOverlap(targetIdx) {
        if (targetIdx < 0 || targetIdx >= root.draft.length) return;
        var m = root.draft[targetIdx];
        if (m.disabled || (m.mirror && m.mirror !== "")) return;
        var mw = root.footW(m), mh = root.footH(m);
        var collides = false;
        var rightEdge = 0;
        for (var i = 0; i < root.draft.length; i++) {
            if (i === targetIdx) continue;
            var o = root.draft[i];
            if (o.disabled || (o.mirror && o.mirror !== "")) continue;
            var ow = root.footW(o), oh = root.footH(o);
            rightEdge = Math.max(rightEdge, o.x + ow);
            if (root.rectsOverlap(m.x, m.y, mw, mh, o.x, o.y, ow, oh)) {
                collides = true;
            }
        }
        if (collides) {
            m.x = rightEdge;
            m.y = 0;
        }
    }

    function resolveAllOverlaps() {
        var placed = [];
        var anyMoved = false;
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            if (m.disabled || (m.mirror && m.mirror !== "")) continue;
            var mw = root.footW(m), mh = root.footH(m);
            var collides = false;
            var rightEdge = 0;
            for (var p = 0; p < placed.length; p++) {
                var o = placed[p];
                rightEdge = Math.max(rightEdge, o.x + o.w);
                if (root.rectsOverlap(m.x, m.y, mw, mh, o.x, o.y, o.w, o.h)) {
                    collides = true;
                }
            }
            if (collides) {
                m.x = rightEdge;
                m.y = 0;
                anyMoved = true;
            }
            placed.push({ x: m.x, y: m.y, w: mw, h: mh });
        }
        return anyMoved;
    }

    function bbox() {
        var minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9, any = false;
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            var dp = root.displayPos(i);
            any = true;
            minX = Math.min(minX, dp.x);
            minY = Math.min(minY, dp.y);
            maxX = Math.max(maxX, dp.x + root.footW(m));
            maxY = Math.max(maxY, dp.y + root.footH(m));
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
        root.commitDraft();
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
        root.commitDraft();
    }

    function normalize() {
        var mons = root.monsView();
        var minX = Infinity, minY = Infinity;
        for (var i = 0; i < mons.length; i++) {
            if (mons[i].disabled) continue;
            minX = Math.min(minX, mons[i].x);
            minY = Math.min(minY, mons[i].y);
        }
        if (isFinite(minX) && isFinite(minY)) {
            for (var j = 0; j < mons.length; j++) {
                if (mons[j].disabled) {
                    mons[j].x = 0;
                    mons[j].y = 0;
                } else {
                    mons[j].x = Math.round(mons[j].x - minX);
                    mons[j].y = Math.round(mons[j].y - minY);
                }
            }
        }
        root.applyMons(mons);
    }

    // ============================================================
    // SPECS & REVERT EXPORT
    // ============================================================
    function specsAll() {
        var out = [];
        for (var i = 0; i < root.draft.length; i++) {
            var m = root.draft[i];
            var vrrVal = (typeof m.vrrMode === "number") ? m.vrrMode : (m.vrr ? 1 : 0);
            out.push({
                "name": m.name,
                "enabled": !m.disabled,
                "mode": m.mode || (m.width + "x" + m.height + "@" + Math.round(m.refresh)),
                "scale": m.scale,
                "x": m.x,
                "y": m.y,
                "transform": m.transform,
                "vrr": vrrVal,
                "bitdepth": m.bitdepth || 8,
                "mirror": m.mirror || "",
                "primary": (!m.disabled && m.name === root.mainName),
                "xwayland_zero_scaling": root.xwaylandZeroScaling
            });
        }
        return out;
    }

    function discardDraft() {
        try {
            var arr = JSON.parse(root.committed);
            if (Array.isArray(arr)) {
                var restoredMain = "";
                for (var i = 0; i < root.draft.length; i++) {
                    var cur = root.draft[i];
                    for (var j = 0; j < arr.length; j++) {
                        if (arr[j].name === cur.name) {
                            cur.disabled = !arr[j].enabled;
                            cur.mode = arr[j].mode;
                            var pm = root.parseMode(arr[j].mode);
                            if (pm) {
                                cur.width = pm.w;
                                cur.height = pm.h;
                                cur.refresh = pm.rate;
                            }
                            cur.scale = arr[j].scale;
                            cur.x = arr[j].x;
                            cur.y = arr[j].y;
                            cur.transform = arr[j].transform;
                            cur.vrrMode = (typeof arr[j].vrr === "number") ? arr[j].vrr : (arr[j].vrr ? 1 : 0);
                            cur.vrr = cur.vrrMode > 0;
                            cur.bitdepth = arr[j].bitdepth || 8;
                            cur.mirror = arr[j].mirror;
                            if (arr[j].primary) restoredMain = cur.name;
                            if (arr[j].xwayland_zero_scaling !== undefined) {
                                root.xwaylandZeroScaling = !!arr[j].xwayland_zero_scaling;
                            }
                            break;
                        }
                    }
                }
                root.mainName = restoredMain || root.deriveMain();
                root.commitDraft();
                showToast("Discarded pending changes");
            }
        } catch (_) {}
    }

    // ============================================================
    // ACTION DISPATCHERS (APPLY & QUICK ACTIONS)
    // ============================================================
    function applyChanges() {
        if (root.busy) return;
        // Guarantee non-mirrored active monitors never overlap at (0,0)
        if (root.resolveAllOverlaps()) root.normalize();
        var prev = root.committed;
        var nextSpecs = root.specsAll();
        var next = JSON.stringify(nextSpecs);
        root.busy = true;

        // Determine if mode, power, orientation, scale, or mirror changed -> arm 15s backend + UI safety confirmation!
        var needsConfirm = false;
        try {
            var prevArr = JSON.parse(prev);
            for (var i = 0; i < nextSpecs.length; i++) {
                var ns = nextSpecs[i];
                if (root.draft[i] && root.draft[i].isCustomMode) { needsConfirm = true; break; }
                for (var j = 0; j < prevArr.length; j++) {
                    if (prevArr[j].name === ns.name) {
                        if (prevArr[j].mode !== ns.mode
                            || prevArr[j].enabled !== ns.enabled
                            || prevArr[j].transform !== ns.transform
                            || prevArr[j].mirror !== ns.mirror
                            || prevArr[j].bitdepth !== ns.bitdepth
                            || Math.abs((prevArr[j].scale || 1) - (ns.scale || 1)) > 0.01) {
                            needsConfirm = true;
                        }
                        break;
                    }
                }
            }
        } catch (_) {
            needsConfirm = true;
        }

        showToast("Applying display arrangement...");
        if (needsConfirm) {
            Quickshell.execDetached([root.nexadBin, "display", "apply", next, "--require-confirm"]);
            root.startSafetyCountdown("Applied display mode / geometry changes", prev);
        } else {
            Quickshell.execDetached([root.nexadBin, "display", "apply", next]);
        }

        root.committed = next;
        root.commitDraft();
        refreshTimer.interval = 1200;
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
        root.commitDraft();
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
        root.commitDraft();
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
        root.commitDraft();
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

                    if (d.xwayland_force_zero_scaling !== undefined) {
                        root.xwaylandZeroScaling = !!d.xwayland_force_zero_scaling;
                    }
                    if (d.matugen_policy) {
                        root.matugenPolicy = String(d.matugen_policy);
                    }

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
                        var vrrModeVal = (typeof disp.vrr_mode === "number") ? disp.vrr_mode : (disp.vrr ? 1 : 0);

                        newDraft.push({
                            name: disp.name,
                            make: disp.make || "",
                            model: disp.model || "",
                            serial: disp.serial || "",
                            edid_hash: disp.edid_hash || "",
                            connector_type: disp.connector_type || "external",
                            modes: modes,
                            maxRefreshMode: disp.max_refresh_mode || "",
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
                            vrr: vrrModeVal > 0,
                            vrrMode: vrrModeVal,
                            bitdepth: disp.bitdepth || 8,
                            mirror: (disp.mirror_of && disp.mirror_of !== "none") ? disp.mirror_of : "",
                            disabled: !disp.enabled,
                            dpi: disp.dpi || 96,
                            wallpaper: disp.wallpaper || "",
                            isCustomMode: false
                        });
                    }

                    root.draft = newDraft;
                    root.monCount = newDraft.length;
                    root.mainName = (d.primary && d.primary !== "") ? d.primary : root.deriveMain();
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

        // ── TOP HEADER (clean, no colliding buttons) ────────────────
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
                    elide: Text.ElideRight
                    width: parent.width
                }

                Text {
                    text: root.monCount === 1
                        ? "1 display detected \u00b7 Drag screen to configure"
                        : root.monCount + " displays detected \u00b7 Pick a screen below or drag to extend"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    color: NexaUI.NexaColors.mutedText
                    elide: Text.ElideRight
                    width: parent.width
                }
            }

            // Primary header actions (compact, never overlaps title)
            Row {
                spacing: 8
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    width: idRow.implicitWidth + 14
                    height: 32
                    radius: root.rad(6)
                    color: idHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Row {
                        id: idRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: "󰎤"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: NexaUI.NexaColors.primary; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Identify"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: idHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.identifyDisplays()
                    }
                }

                Rectangle {
                    visible: root.monCount > 1
                    width: projRow.implicitWidth + 14
                    height: 32
                    radius: root.rad(6)
                    color: projHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                    border.width: 1
                    border.color: NexaUI.NexaColors.borderSubtle

                    Row {
                        id: projRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: "󰶐"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 13; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Project"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: projHov
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openProjectionOsd()
                    }
                }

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

        // ── SPLIT WORKSPACE: SELECTOR + CANVAS (LEFT) & INSPECTOR (RIGHT) ──
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 16

            // Left column: monitor selector pills + layout toolbar + canvas
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                // Monitor selector chips (easy click selection even when disabled/stacked)
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: root.monCount
                        delegate: Rectangle {
                            required property int index
                            readonly property var m: (index >= 0 && index < root.draft.length) ? root.draft[index] : null
                            readonly property bool active: root.selected === index
                            readonly property bool live: m ? !m.disabled : false
                            readonly property bool isMain: m ? (m.name === root.mainName && !m.disabled) : false

                            height: 34
                            width: chipRow.implicitWidth + 20
                            radius: root.rad(8)
                            color: active
                                ? NexaUI.NexaColors.alpha(NexaUI.NexaColors.primary, 0.16)
                                : (chipMa.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.surfaceContainer)
                            border.width: active ? 1.5 : 1
                            border.color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.borderSubtle

                            Row {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 7

                                Rectangle {
                                    width: 18; height: 18; radius: root.rad(4)
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: active ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHighest
                                    Text {
                                        anchors.centerIn: parent
                                        text: String(index + 1)
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: active ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.text
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: m ? m.name : ""
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: live ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: live
                                        ? (isMain ? "MAIN" : (Math.round(m.refresh) + "Hz"))
                                        : "OFF"
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                    color: isMain ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                }
                            }

                            MouseArea {
                                id: chipMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selected = index
                            }
                        }
                    }
                }

                // Compact quick-layout toolbar
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        width: extRow.implicitWidth + 14
                        height: 28
                        radius: root.rad(6)
                        color: extHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle
                        Row {
                            id: extRow; anchors.centerIn: parent; spacing: 5
                            Text { text: "󰍺"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 12; color: NexaUI.NexaColors.primary; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "Extend Row"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: extHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.extendAutoRow() }
                    }

                    Rectangle {
                        width: dpiRow.implicitWidth + 14
                        height: 28
                        radius: root.rad(6)
                        color: dpiHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle
                        Row {
                            id: dpiRow; anchors.centerIn: parent; spacing: 5
                            Text { text: "󰹑"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 12; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "Auto DPI"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: dpiHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.autoDpiAll() }
                    }

                    Rectangle {
                        visible: root.monCount > 1
                        width: mirRow.implicitWidth + 14
                        height: 28
                        radius: root.rad(6)
                        color: mirHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle
                        Row {
                            id: mirRow; anchors.centerIn: parent; spacing: 5
                            Text { text: "󰍹"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 12; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "Mirror All"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: mirHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.mirrorAllToMain() }
                    }

                    Rectangle {
                        width: setRow.implicitWidth + 14
                        height: 28
                        radius: root.rad(6)
                        color: setHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle
                        Row {
                            id: setRow; anchors.centerIn: parent; spacing: 5
                            Text { text: "󰢮"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 12; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "Settle Link"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 11; font.weight: Font.Medium; color: NexaUI.NexaColors.text; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: setHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settleModes() }
                    }
                }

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
                        text: "DRAG ACTIVE SCREENS TO ARRANGE \u00b7 EDGES SNAP AUTOMATICALLY"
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
                            readonly property var dp: { void root.tick; return root.displayPos(tile.index); }

                            visible: !!tile.m
                            z: tile.on ? 10 : (tile.live ? 5 : 1)
                            x: { void root.tick; return tile.m ? (tile.dp.x * tile.v.k + tile.v.ox) : 0; }
                            y: { void root.tick; return tile.m ? (tile.dp.y * tile.v.k + tile.v.oy) : 0; }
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
                            color: NexaUI.NexaColors.primary
                        }

                        // Monitor Index Number Badge (matches Identify Overlay)
                        Text {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 6
                            text: String(tile.index + 1)
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: tile.on ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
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
                                    ? (tile.m
                                        ? (tile.m.width + " \u00d7 " + tile.m.height + " \u00b7 " + Math.round(tile.m.refresh) + "Hz"
                                           + ((tile.m.transform === 1) ? " \u00b7 90°" : ((tile.m.transform === 2) ? " \u00b7 180°" : ((tile.m.transform === 3) ? " \u00b7 270°" : ""))))
                                        : "")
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
                                } else if (tile.live) {
                                    root.endDrag(tile.index);
                                }
                            }
                            onTranslationChanged: {
                                if (!tile.live) return;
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
                                        if (!root.sel.disabled) {
                                            // Auto-extend beside active monitor(s) instead of overlapping at (0,0)
                                            root.ensureNoOverlap(root.selected);
                                        } else if (root.sel.name === root.mainName) {
                                            root.mainName = root.deriveMain();
                                        }
                                        root.normalize();
                                        root.commitDraft();
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── RESOLUTION & REFRESH RATE PICKERS (SEPARATED + MAX HZ + CUSTOM) ──
                        Column {
                            width: parent.width
                            spacing: 10

                            RowLayout {
                                width: parent.width
                                Text {
                                    text: "Resolution"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                                Item { Layout.fillWidth: true }

                                // Custom Mode Button
                                Rectangle {
                                    height: 22
                                    radius: root.rad(4)
                                    color: custHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.borderSubtle
                                    implicitWidth: custBtnTxt.implicitWidth + 10

                                    Text {
                                        id: custBtnTxt
                                        anchors.centerIn: parent
                                        text: "Custom…"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 10
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                    MouseArea {
                                        id: custHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.sel) {
                                                root.customWidthText = String(root.sel.width);
                                                root.customHeightText = String(root.sel.height);
                                                root.customHzText = String(Math.round(root.sel.refresh));
                                            }
                                            root.showCustomModeDialog = true;
                                        }
                                    }
                                }

                                Text {
                                    text: root.sel ? (root.sel.width + " \u00d7 " + root.sel.height) : ""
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
                                    model: {
                                        void root.tick;
                                        return root.uniqueResolutions(root.sel);
                                    }

                                    delegate: Rectangle {
                                        id: resChip
                                        required property var modelData
                                        readonly property bool isCurrent: root.sel && root.sel.width === modelData.w && root.sel.height === modelData.h

                                        height: 26
                                        radius: root.rad(5)
                                        color: isCurrent ? NexaUI.NexaColors.text : (resHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCurrent ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: resTxt.implicitWidth + 12

                                        Text {
                                            id: resTxt
                                            anchors.centerIn: parent
                                            text: resChip.modelData.w + " \u00d7 " + resChip.modelData.h
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 10
                                            font.weight: isCurrent ? Font.Bold : Font.Normal
                                            color: isCurrent ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }

                                        MouseArea {
                                            id: resHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.selectResolution(resChip.modelData.w, resChip.modelData.h)
                                        }
                                    }
                                }
                            }

                            // Refresh Rate Sub-Picker for Selected Resolution
                            RowLayout {
                                width: parent.width
                                Text {
                                    text: "Refresh Rate"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.text
                                }
                                Item { Layout.fillWidth: true }

                                // One-Click Max Hz Button
                                Rectangle {
                                    height: 22
                                    radius: root.rad(4)
                                    color: maxHzHov.containsMouse ? Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.24) : Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.12)
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.primary
                                    implicitWidth: maxHzTxt.implicitWidth + 10

                                    Text {
                                        id: maxHzTxt
                                        anchors.centerIn: parent
                                        text: "⚡ Max Hz"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: NexaUI.NexaColors.primary
                                    }
                                    MouseArea {
                                        id: maxHzHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.applyMaxHz()
                                    }
                                }

                                Text {
                                    text: root.sel ? (Number(root.sel.refresh).toFixed(2).replace(/\.00$/, "") + " Hz") : ""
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
                                    model: {
                                        void root.tick;
                                        return root.sel ? root.ratesForResolution(root.sel, root.sel.width, root.sel.height) : [];
                                    }

                                    delegate: Rectangle {
                                        id: rateChip
                                        required property var modelData
                                        readonly property bool isCurrent: root.sel && Math.abs(root.sel.refresh - modelData.rate) < 0.25

                                        height: 26
                                        radius: root.rad(5)
                                        color: isCurrent ? NexaUI.NexaColors.text : (rtHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCurrent ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: rtTxt.implicitWidth + 14

                                        Text {
                                            id: rtTxt
                                            anchors.centerIn: parent
                                            text: Number(rateChip.modelData.rate).toFixed(2).replace(/\.00$/, "") + " Hz"
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 10
                                            font.weight: isCurrent ? Font.Bold : Font.Normal
                                            color: isCurrent ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }

                                        MouseArea {
                                            id: rtHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!root.sel) return;
                                                root.sel.mode = rateChip.modelData.spec;
                                                root.sel.refresh = rateChip.modelData.rate;
                                                root.sel.isCustomMode = false;
                                                root.commitDraft();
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
                                                root.commitDraft();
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
                                                root.commitDraft();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── GAMING ACCURACY, VRR & COLOR DEPTH ────
                        Column {
                            width: parent.width
                            spacing: 10

                            Text {
                                text: "Adaptive Sync (VRR)"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: NexaUI.NexaColors.text
                            }

                            Row {
                                spacing: 6
                                Repeater {
                                    model: [
                                        { val: 0, label: "Off" },
                                        { val: 1, label: "Always On" },
                                        { val: 2, label: "Fullscreen Games" }
                                    ]
                                    delegate: Rectangle {
                                        id: vrrChip
                                        required property var modelData
                                        readonly property bool isCur: {
                                            void root.tick;
                                            return root.sel ? ((root.sel.vrrMode || 0) === modelData.val) : (modelData.val === 0);
                                        }
                                        height: 28
                                        radius: root.rad(5)
                                        color: isCur ? NexaUI.NexaColors.text : (vrrHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCur ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: vrrChipTxt.implicitWidth + 12

                                        Text {
                                            id: vrrChipTxt
                                            anchors.centerIn: parent
                                            text: vrrChip.modelData.label
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 11
                                            font.weight: isCur ? Font.Bold : Font.Normal
                                            color: isCur ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }
                                        MouseArea {
                                            id: vrrHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!root.sel) return;
                                                root.sel.vrrMode = vrrChip.modelData.val;
                                                root.sel.vrr = vrrChip.modelData.val > 0;
                                                root.commitDraft();
                                            }
                                        }
                                    }
                                }
                            }

                            // Color Bit Depth (8-bit / 10-bit)
                            RowLayout {
                                width: parent.width
                                Text {
                                    text: "Color Depth"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 12
                                    color: NexaUI.NexaColors.mutedText
                                }
                                Item { Layout.fillWidth: true }
                                Row {
                                    spacing: 6
                                    Repeater {
                                        model: [8, 10]
                                        delegate: Rectangle {
                                            id: bdChip
                                            required property int modelData
                                            readonly property bool isCur: {
                                                void root.tick;
                                                return root.sel ? ((root.sel.bitdepth || 8) === modelData) : (modelData === 8);
                                            }
                                            height: 24
                                            radius: root.rad(5)
                                            color: isCur ? NexaUI.NexaColors.text : (bdHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                            border.width: 1
                                            border.color: isCur ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                            implicitWidth: bdTxt.implicitWidth + 12

                                            Text {
                                                id: bdTxt
                                                anchors.centerIn: parent
                                                text: bdChip.modelData + "-bit"
                                                font.family: NexaUI.NexaTypography.familyMono
                                                font.pixelSize: 10
                                                font.weight: isCur ? Font.Bold : Font.Normal
                                                color: isCur ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                            }
                                            MouseArea {
                                                id: bdHov
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!root.sel) return;
                                                    root.sel.bitdepth = bdChip.modelData;
                                                    root.commitDraft();
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Native XWayland Gaming Resolution Toggle
                            RowLayout {
                                width: parent.width
                                Column {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        text: "Gaming Native XWayland"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        color: NexaUI.NexaColors.text
                                    }
                                    Text {
                                        text: "True 1:1 native pixels for Steam/Proton games"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                }

                                Rectangle {
                                    width: 44
                                    height: 24
                                    radius: 12
                                    color: root.xwaylandZeroScaling ? NexaUI.NexaColors.primary : NexaUI.NexaColors.surfaceContainerHighest
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.border

                                    Rectangle {
                                        width: 18
                                        height: 18
                                        radius: 9
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: root.xwaylandZeroScaling ? parent.width - width - 3 : 3
                                        color: root.xwaylandZeroScaling ? NexaUI.NexaColors.onPrimary : NexaUI.NexaColors.mutedText
                                        Behavior on x { NumberAnimation { duration: 120 } }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.xwaylandZeroScaling = !root.xwaylandZeroScaling;
                                            root.commitDraft();
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: NexaUI.NexaColors.border }

                        // ── PER-MONITOR WALLPAPER & MATUGEN POLICY ─
                        Column {
                            width: parent.width
                            spacing: 8

                            RowLayout {
                                width: parent.width
                                Column {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        text: "Monitor Wallpaper"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        color: NexaUI.NexaColors.text
                                    }
                                    Text {
                                        width: parent.width
                                        elide: Text.ElideMiddle
                                        text: {
                                            void root.tick;
                                            if (!root.sel || !root.sel.wallpaper) return "Using default desktop wallpaper";
                                            var parts = String(root.sel.wallpaper).split("/");
                                            return parts[parts.length - 1] || root.sel.wallpaper;
                                        }
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 10
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                }

                                Rectangle {
                                    height: 28
                                    radius: root.rad(6)
                                    color: wpBtnHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.border
                                    implicitWidth: wpBtnTxt.implicitWidth + 14

                                    Text {
                                        id: wpBtnTxt
                                        anchors.centerIn: parent
                                        text: "Choose Wallpaper"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: NexaUI.NexaColors.primary
                                    }
                                    MouseArea {
                                        id: wpBtnHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.sel) root.openWallpaperForMonitor(root.sel.name);
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "Matugen Theme Source"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                            }

                            Row {
                                spacing: 6
                                Repeater {
                                    model: [
                                        { id: "primary", label: "Main Display" },
                                        { id: "last_changed", label: "Last Changed" },
                                        { id: "off", label: "Off" }
                                    ]
                                    delegate: Rectangle {
                                        id: matChip
                                        required property var modelData
                                        readonly property bool isCur: root.matugenPolicy === modelData.id

                                        height: 25
                                        radius: root.rad(5)
                                        color: isCur ? NexaUI.NexaColors.text : (matHov.containsMouse ? NexaUI.NexaColors.hoverStrong : NexaUI.NexaColors.hover)
                                        border.width: 1
                                        border.color: isCur ? NexaUI.NexaColors.text : NexaUI.NexaColors.borderSubtle
                                        implicitWidth: matTxt.implicitWidth + 12

                                        Text {
                                            id: matTxt
                                            anchors.centerIn: parent
                                            text: matChip.modelData.label
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 10
                                            font.weight: isCur ? Font.Bold : Font.Normal
                                            color: isCur ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }
                                        MouseArea {
                                            id: matHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.setMatugenPolicy(matChip.modelData.id)
                                        }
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
                                            root.commitDraft();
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
                                                root.commitDraft();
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
    // CUSTOM RESOLUTION & REFRESH RATE MODAL
    // ============================================================
    Rectangle {
        visible: root.showCustomModeDialog
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.65)
        z: 9998

        MouseArea {
            anchors.fill: parent
            onClicked: root.showCustomModeDialog = false
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 380)
            height: customCol.implicitHeight + 36
            radius: root.rad(14)
            color: NexaUI.NexaColors.surfaceContainer
            border.width: 1
            border.color: NexaUI.NexaColors.border

            MouseArea {
                anchors.fill: parent
                onClicked: (m) => { m.accepted = true; }
            }

            Column {
                id: customCol
                anchors.centerIn: parent
                width: parent.width - 36
                spacing: 14

                Text {
                    text: "Custom Mode (" + (root.sel ? root.sel.name : "") + ")"
                    font.family: NexaUI.NexaTypography.familyDisplay
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                }

                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Protected by Nexa's 15-second Rust hardware rollback watchdog if out of range."
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.mutedText
                }

                RowLayout {
                    width: parent.width
                    spacing: 8

                    TextField {
                        Layout.fillWidth: true
                        text: root.customWidthText
                        placeholderText: "Width"
                        onTextChanged: root.customWidthText = text
                    }
                    Text { text: "×"; color: NexaUI.NexaColors.mutedText }
                    TextField {
                        Layout.fillWidth: true
                        text: root.customHeightText
                        placeholderText: "Height"
                        onTextChanged: root.customHeightText = text
                    }
                    Text { text: "@"; color: NexaUI.NexaColors.mutedText }
                    TextField {
                        Layout.preferredWidth: 74
                        text: root.customHzText
                        placeholderText: "Hz"
                        onTextChanged: root.customHzText = text
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: 10

                    Rectangle {
                        width: 84
                        height: 32
                        radius: root.rad(6)
                        color: "transparent"
                        border.width: 1
                        border.color: NexaUI.NexaColors.borderSubtle
                        Text { anchors.centerIn: parent; text: "Cancel"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; color: NexaUI.NexaColors.text }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.showCustomModeDialog = false }
                    }

                    Rectangle {
                        width: 110
                        height: 32
                        radius: root.rad(6)
                        color: NexaUI.NexaColors.primary
                        Text { anchors.centerIn: parent; text: "Stage Mode"; font.family: NexaUI.NexaTypography.familyBody; font.pixelSize: 12; font.weight: Font.Bold; color: NexaUI.NexaColors.onPrimary }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.applyCustomModeToDraft() }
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
