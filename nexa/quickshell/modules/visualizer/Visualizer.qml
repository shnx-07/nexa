//@ pragma DefaultEnv QSG_RENDER_LOOP = threaded
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "Singletons"

// desktop audio visualiser module entry. click-through, palette-tinted cava
// spectrum across the bottom of one monitor. mode drives visibility and layer:
// "off" hides it, "desktop" draws on the wallpaper behind every window
// (WlrLayer.Bottom), "overlay" raises it over windows (WlrLayer.Top). the
// controller instantiates one per screen and binds `screen`/`mode`; cava only
// runs while enabled.
Item {
    id: root

    // monitor this instance draws on, supplied by the controller.
    property var screen

    // off | desktop | overlay. defaults from Config so a standalone instance
    // still honours the persisted enabled flag; the controller overrides it.
    property string mode: Config.enabled ? "desktop" : "off"

    // The desktop hosts this look while the stage is on or the editor frames
    // the monitor. This separate surface steps aside while the shared feeds
    // remain owned by the hosted renderer.
    property bool suppressed: false

    readonly property bool active: root.mode !== "off"
    readonly property bool raised: root.mode === "overlay"
    readonly property bool shouldShow: root.active && !root.suppressed

    property real reveal: root.shouldShow ? 1.0 : 0.0
    Behavior on reveal {
        NumberAnimation {
            duration: root.shouldShow ? NexaUI.NexaMotion.durationSlow : NexaUI.NexaMotion.durationNormal
            easing.type: root.shouldShow ? NexaUI.NexaMotion.decelerateEasing : Easing.InOutCubic
        }
    }

    function setting(data, key, fallback) {
        return data && data[key] !== undefined && data[key] !== null
            ? data[key] : fallback;
    }

    function joinRect(a, b) {
        if (!a)
            return b;
        if (!b)
            return a;
        var x0 = Math.min(a.x, b.x);
        var y0 = Math.min(a.y, b.y);
        var x1 = Math.max(a.x + a.width, b.x + b.width);
        var y1 = Math.max(a.y + a.height, b.y + b.height);
        return Qt.rect(x0, y0, x1 - x0, y1 - y0);
    }

    function auraRect(data, sw, sh) {
        var edges = root.setting(data, "auraEdges", ["left", "right"]);
        if (!edges || edges.length === 0)
            edges = ["left", "right"];
        var depth = Math.max(24, Number(root.setting(data, "auraDepth", 180)));
        var horizontalDepth = Math.min(depth, sh * 0.45) + 8;
        var verticalDepth = Math.min(depth, sw * 0.45) + 8;
        var out = null;
        if (edges.indexOf("top") >= 0)
            out = root.joinRect(out, Qt.rect(0, 0, sw, horizontalDepth));
        if (edges.indexOf("bottom") >= 0)
            out = root.joinRect(out, Qt.rect(0, sh - horizontalDepth, sw, horizontalDepth));
        if (edges.indexOf("left") >= 0)
            out = root.joinRect(out, Qt.rect(0, 0, verticalDepth, sh));
        if (edges.indexOf("right") >= 0)
            out = root.joinRect(out, Qt.rect(sw - verticalDepth, 0, verticalDepth, sh));
        return out || Qt.rect(0, 0, sw, sh);
    }

    function instanceRect(data, sw, sh) {
        var rawStyle = "" + root.setting(data, "style", "bars");
        var style = rawStyle === "circle" ? "orb" : rawStyle;
        if (style === "frame")
            return Qt.rect(0, 0, sw, sh);
        if (style === "aura")
            return root.auraRect(data, sw, sh);

        var nw = Math.max(0.04, Math.min(1, Number(root.setting(data, "w", 1))));
        var nh = Math.max(0.03, Math.min(1, Number(root.setting(data, "h", 0.42))));
        var bw = Math.max(24, nw * sw);
        var bh = Math.max(24, nh * sh);
        var bars = Math.max(16, Math.min(128,
            Math.round(Number(root.setting(data, "bars", 64)))));
        var thickness = Number(root.setting(data, "thickness", 0.58));
        var ui = Math.max(0.75, Math.min(2.5, Math.min(sw, sh) / 900));
        var polar = style === "radial" || style === "orb" || style === "spiral";
        var vertical = root.setting(data, "grow", "up") === "left"
            || root.setting(data, "grow", "up") === "right";
        var shapePx;
        if (polar) {
            var radius = Math.max(6, Math.min(bw, bh) / 2);
            var r0 = radius * (style === "orb" ? 0.62 : 0.38);
            var drawBands = Math.max(10, Math.min(bars,
                Math.floor(2 * Math.PI * r0 / (14 * ui))));
            shapePx = Math.max(3, 2 * Math.PI * r0 / drawBands * thickness);
        } else {
            var along = vertical ? bh : bw;
            shapePx = Math.max(2, along / bars * thickness);
        }
        var glow = Math.max(0, Math.min(1, Number(root.setting(data, "bloom", 0.6))));
        var glowPx = Math.max(1.5, Math.min(shapePx * 0.9, 12 * ui))
            * (0.35 + 0.65 * glow);
        var margin = Math.ceil(glow > 0 ? glowPx * 3.5 + 2 : 2 * ui);
        var passW = bw + margin * 2;
        var passH = bh + margin * 2;
        var angle = Number(root.setting(data, "angle", 0)) * Math.PI / 180;
        var c = Math.abs(Math.cos(angle));
        var s = Math.abs(Math.sin(angle));
        var rw = passW * c + passH * s;
        var rh = passW * s + passH * c;
        var cx = Number(root.setting(data, "x", 0)) * sw + bw / 2;
        var cy = Number(root.setting(data, "y", 0.58)) * sh + bh / 2;
        return Qt.rect(cx - rw / 2, cy - rh / 2, rw, rh);
    }

    function surfaceRect() {
        var sw = Math.max(1, root.screen ? root.screen.width : 1);
        var sh = Math.max(1, root.screen ? root.screen.height : 1);
        var out = null;
        var list = Config.list;
        for (var i = 0; i < list.length; i++)
            out = root.joinRect(out, root.instanceRect(list[i], sw, sh));
        if (!out)
            return Qt.rect(0, 0, sw, sh);
        var x0 = Math.max(0, Math.floor(out.x));
        var y0 = Math.max(0, Math.floor(out.y));
        var x1 = Math.min(sw, Math.ceil(out.x + out.width));
        var y1 = Math.min(sh, Math.ceil(out.y + out.height));
        return Qt.rect(x0, y0, Math.max(1, x1 - x0), Math.max(1, y1 - y0));
    }

    function hasPlacementPreview() {
        for (var key in Config.previews)
            return true;
        return false;
    }

    readonly property rect drawRect: root.surfaceRect()
    readonly property bool compactSurface: !root.raised && !Config.editing
        && Spectrum.placementHolds === 0 && !root.hasPlacementPreview()

    PanelWindow {
        id: win

        screen: root.screen
        visible: root.reveal > 0.005
        color: "transparent"

        property bool _registeredSpectrum: false
        function _syncSpectrum(v) {
            if (v && !_registeredSpectrum) {
                _registeredSpectrum = true;
                Spectrum.visibleViews += 1;
            } else if (!v && _registeredSpectrum) {
                _registeredSpectrum = false;
                Spectrum.visibleViews = Math.max(0, Spectrum.visibleViews - 1);
            }
        }
        onVisibleChanged: _syncSpectrum(visible)
        Component.onCompleted: _syncSpectrum(visible)
        Component.onDestruction: _syncSpectrum(false)

        // The curtain hangs off the bar, so its surface honours the bar's
        // exclusive zone and starts where the bar ends. Every other look owns
        // the whole screen and ignores reservations.
        exclusionMode: Config.styleId === "curtain" ? ExclusionMode.Normal : ExclusionMode.Ignore
        WlrLayershell.layer: Config.editing ? WlrLayer.Overlay : (root.raised ? WlrLayer.Top : WlrLayer.Bottom)
        WlrLayershell.namespace: "nexa-visualizer"
        WlrLayershell.keyboardFocus: Config.editing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // empty input region normally; full input while repositioning on screen.
        mask: Config.editing ? null : emptyRegion
        Region { id: emptyRegion }

        anchors {
            top: true
            left: true
            right: !root.compactSurface
            bottom: !root.compactSurface
        }
        margins.left: root.compactSurface ? root.drawRect.x : 0
        margins.top: root.compactSurface ? root.drawRect.y : 0
        implicitWidth: root.compactSurface ? root.drawRect.width : 1
        implicitHeight: root.compactSurface ? root.drawRect.height : 1

        // One view per instance: the primary plus every extra, each painting its
        // own look on the shared surface.
        Item {
            x: root.compactSurface ? -root.drawRect.x : 0
            y: root.compactSurface ? -root.drawRect.y : 0
            width: Math.max(1, root.screen ? root.screen.width : win.width)
            height: Math.max(1, root.screen ? root.screen.height : win.height)
            opacity: root.reveal
            Repeater {
                id: rep
                model: Config.count
                delegate: VisualizerView {
                    id: vizView
                    anchors.fill: parent
                    instanceId: Config.idAt(vizView.index)
                    cfg: VizItem { data: Config.dataById(vizView.instanceId) }
                }
            }

            // Direct drag / resize / rotate handles when Config.editing is true
            Item {
                id: editLayer
                anchors.fill: parent
                visible: Config.editing
                focus: Config.editing
                Keys.onEscapePressed: Config.editing = false

                Repeater {
                    model: Config.editing ? Config.count : 0
                    delegate: Item {
                        id: handleBox
                        required property int index
                        readonly property string instId: Config.idAt(index)
                        readonly property var instData: Config.dataById(instId)
                        readonly property string st: String(root.setting(instData, "style", "bars"))
                        readonly property bool placeable: st !== "aura" && st !== "frame"
                        readonly property bool isActive: Config.activeId === instId
                        readonly property real sw: Math.max(1, editLayer.width)
                        readonly property real sh: Math.max(1, editLayer.height)
                        readonly property real aspect: sw / sh

                        visible: placeable
                        x: Number(root.setting(instData, "x", 0)) * sw
                        y: Number(root.setting(instData, "y", 0.58)) * sh
                        width: Math.max(36, Number(root.setting(instData, "w", 1)) * sw)
                        height: Math.max(28, Number(root.setting(instData, "h", 0.42)) * sh)
                        rotation: Number(root.setting(instData, "angle", 0))
                        transformOrigin: Item.Center

                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: Qt.rgba(1, 1, 1, dragArea.pressed || handleBox.isActive ? 0.08 : 0.03)
                            border.width: handleBox.isActive ? 2 : 1
                            border.color: handleBox.isActive ? "#e6ffffff" : "#80ffffff"

                            Text {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 6
                                text: "#" + (handleBox.index + 1) + " · " + handleBox.st + " (drag to move)"
                                color: "#e6ffffff"
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        // Move drag
                        MouseArea {
                            id: dragArea
                            anchors.fill: parent
                            cursorShape: Qt.SizeAllCursor
                            property real startMouseX: 0
                            property real startMouseY: 0
                            property real startX: 0
                            property real startY: 0
                            onPressed: mouse => {
                                Config.setActive(handleBox.instId)
                                const p = mapToItem(editLayer, mouse.x, mouse.y)
                                startMouseX = p.x
                                startMouseY = p.y
                                startX = Number(root.setting(handleBox.instData, "x", 0))
                                startY = Number(root.setting(handleBox.instData, "y", 0.58))
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return
                                const p = mapToItem(editLayer, mouse.x, mouse.y)
                                const nx = startX + (p.x - startMouseX) / handleBox.sw
                                const ny = startY + (p.y - startMouseY) / handleBox.sh
                                Config.moveBoxAt(handleBox.instId, nx, ny, handleBox.aspect)
                            }
                        }

                        // Corner resize handle (bottom-right)
                        Rectangle {
                            id: resizeDot
                            width: 14
                            height: 14
                            radius: 7
                            color: "#ffffff"
                            border.width: 2
                            border.color: "#222222"
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: -7

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.SizeFDiagCursor
                                property real startMouseX: 0
                                property real startMouseY: 0
                                property real startW: 0
                                property real startH: 0
                                onPressed: mouse => {
                                    Config.setActive(handleBox.instId)
                                    const p = mapToItem(editLayer, mouse.x, mouse.y)
                                    startMouseX = p.x
                                    startMouseY = p.y
                                    startW = Number(root.setting(handleBox.instData, "w", 1))
                                    startH = Number(root.setting(handleBox.instData, "h", 0.42))
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed) return
                                    const p = mapToItem(editLayer, mouse.x, mouse.y)
                                    const nw = Math.max(0.04, Math.min(1.0, startW + (p.x - startMouseX) / handleBox.sw))
                                    const nh = Math.max(0.03, Math.min(1.0, startH + (p.y - startMouseY) / handleBox.sh))
                                    Config.sizeBox(nw, nh, handleBox.aspect)
                                }
                            }
                        }

                        // Rotate handle (top-center stem + dot)
                        Rectangle {
                            width: 2
                            height: 18
                            color: "#ccffffff"
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.top
                        }
                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            color: "#ffffff"
                            border.width: 2
                            border.color: "#222222"
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.top
                            anchors.bottomMargin: 18

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onPressed: Config.setActive(handleBox.instId)
                                onPositionChanged: mouse => {
                                    if (!pressed) return
                                    const p = mapToItem(editLayer, mouse.x, mouse.y)
                                    const cx = handleBox.x + handleBox.width / 2
                                    const cy = handleBox.y + handleBox.height / 2
                                    const deg = Math.atan2(p.y - cy, p.x - cx) * 180 / Math.PI + 90
                                    let norm = ((deg + 180) % 360 + 360) % 360 - 180
                                    Config.rotate(Math.round(norm))
                                }
                            }
                        }
                    }
                }

                // Floating "Done" pill at top-center
                Rectangle {
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 28
                    width: doneRow.implicitWidth + 28
                    height: 36
                    radius: 18
                    color: "#e616181c"
                    border.width: 1
                    border.color: "#66ffffff"

                    Row {
                        id: doneRow
                        anchors.centerIn: parent
                        spacing: 10
                        Text {
                            text: "Drag to move · Corner to resize · Top dot to rotate"
                            color: "#ccffffff"
                            font.pixelSize: 12
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Rectangle {
                            width: 58
                            height: 24
                            radius: 12
                            color: "#33ffffff"
                            Text {
                                anchors.centerIn: parent
                                text: "Reset"
                                color: "#ffffff"
                                font.pixelSize: 12
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Config.resetBox()
                            }
                        }
                        Rectangle {
                            width: 58
                            height: 24
                            radius: 12
                            color: "#ffffff"
                            Text {
                                anchors.centerIn: parent
                                text: "Done"
                                color: "#111111"
                                font.pixelSize: 12
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Config.editing = false
                            }
                        }
                    }
                }
            }
        }
    }

}
