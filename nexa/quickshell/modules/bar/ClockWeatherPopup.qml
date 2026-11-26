import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../../services/lib/weather.js" as Wx

PanelWindow {
    id: dash

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nexa-clock-dashboard"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    property bool open: false
    property int calendarMonthOffset: 0
    property int selectedDay: new Date().getDate()

    function toggle() {
        open = !open;
        if (open) {
            calendarMonthOffset = 0;
            selectedDay = new Date().getDate();
            Services.Weather.refresh();
            card.forceActiveFocus();
        }
    }

    function close() {
        open = false;
    }

    property real reveal: open ? 1 : 0
    Behavior on reveal {
        NumberAnimation {
            duration: dash.open ? NexaUI.NexaMotion.durationFast : NexaUI.NexaMotion.durationInstant
            easing.type: dash.open ? NexaUI.NexaMotion.decelerateEasing : NexaUI.NexaMotion.accelerationEasing
        }
    }
    visible: reveal > 0.001

    readonly property int barOffset: (Services.BarConfig.height || 44) + Services.BarConfig.gapTop + 8
    readonly property color accent: {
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

    // Live clock
    SystemClock { id: sysClock; precision: SystemClock.Seconds }
    readonly property date now: sysClock.date
    function pad(n) { return n < 10 ? "0" + n : String(n); }
    readonly property string timeMain: pad(now.getHours()) + ":" + pad(now.getMinutes())
    readonly property string timeSecs: pad(now.getSeconds())
    readonly property string weekdayLong: Qt.formatDateTime(now, "dddd")
    readonly property string dateLong: Qt.formatDateTime(now, "MMMM d")

    // Calendar calculation
    readonly property var monthNames: ["JANUARY","FEBRUARY","MARCH","APRIL","MAY","JUNE","JULY","AUGUST","SEPTEMBER","OCTOBER","NOVEMBER","DECEMBER"]
    readonly property date viewMonthDate: new Date(now.getFullYear(), now.getMonth() + calendarMonthOffset, 1)
    readonly property string calendarMonthName: monthNames[viewMonthDate.getMonth()]
    readonly property int calendarYear: viewMonthDate.getFullYear()
    readonly property var calendarCells: {
        const y = viewMonthDate.getFullYear();
        const m = viewMonthDate.getMonth();
        const firstDow = (new Date(y, m, 1).getDay() + 6) % 7; // Monday=0
        const daysInMonth = new Date(y, m + 1, 0).getDate();
        const cells = [];
        for (let i = 0; i < firstDow; ++i) cells.push({ day: 0, today: false });
        const isThisMonth = (y === now.getFullYear() && m === now.getMonth());
        for (let d = 1; d <= daysInMonth; ++d) {
            cells.push({ day: d, today: isThisMonth && d === now.getDate() });
        }
        while (cells.length < 42) cells.push({ day: 0, today: false });
        return cells;
    }

    // Weather bindings
    readonly property var cur: Services.Weather.current
    readonly property bool wxReady: Services.Weather.available && cur !== null
    readonly property var metrics: wxReady ? [
        { icon: "󰖝", label: "WIND",     value: cur.windValue + " km/h" },
        { icon: "󰖎", label: "HUMIDITY", value: cur.humidity + "%" },
        { icon: "󰖗", label: "RAIN",     value: cur.precipProb + "%" },
        { icon: "󰔏", label: "FEELS",    value: cur.feels + "°" }
    ] : []

    readonly property color tileFill: NexaUI.NexaColors.surfaceContainer
    readonly property color tileLine: NexaUI.NexaColors.borderSubtle
    readonly property int tileRadius: NexaUI.NexaTokens.radiusMd

    MouseArea {
        anchors.fill: parent
        onClicked: dash.close()
    }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        borderColor: dash.accent
    }

    Rectangle {
        id: card
        width: Math.min(916, parent.width - 32)
        height: 404
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.surface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: dash.accent

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : Math.round((parent.width - width) / 2))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? Math.round((parent.height - height) / 2)
            : (Services.BarConfig.position === "bottom"
                ? (parent.height - dash.barOffset - height) + 6 * (1 - dash.reveal)
                : dash.barOffset - 6 * (1 - dash.reveal))
        opacity: dash.reveal
        focus: dash.open

        NexaUI.NexaShadow {
            targetItem: card
            elevation: 3
            spread: 0.14
        }

        transform: Scale {
            origin.x: card.width / 2
            origin.y: Services.BarConfig.position === "bottom" ? card.height : 0
            xScale: 0.975 + 0.025 * dash.reveal
            yScale: 0.975 + 0.025 * dash.reveal
        }

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                dash.close();
                event.accepted = true;
            }
        }
        MouseArea { anchors.fill: parent; onClicked: {} }

        Item {
            anchors.fill: parent
            anchors.margins: 18

            readonly property int g: 14
            readonly property int calW: 300

            // ── LEFT: CALENDAR TILE ──
            Rectangle {
                id: calTile
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: parent.calW
                radius: dash.tileRadius
                color: dash.tileFill
                border.width: 1
                border.color: dash.tileLine

                Column {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    Item {
                        width: parent.width
                        height: 22
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: "‹"
                            color: prevMa.containsMouse ? dash.accent : NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 18
                            MouseArea { id: prevMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dash.calendarMonthOffset-- }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: dash.calendarMonthName + "  " + dash.calendarYear
                            color: monthMa.containsMouse && dash.calendarMonthOffset !== 0 ? dash.accent : NexaUI.NexaColors.text
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12; font.letterSpacing: 3; font.weight: Font.Medium
                            MouseArea { id: monthMa; anchors.fill: parent; anchors.margins: -8; hoverEnabled: true; cursorShape: dash.calendarMonthOffset !== 0 ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: dash.calendarMonthOffset = 0 }
                        }
                        Text {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            color: nextMa.containsMouse ? dash.accent : NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 18
                            MouseArea { id: nextMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dash.calendarMonthOffset++ }
                        }
                    }

                    Row {
                        width: parent.width
                        Repeater {
                            model: ["MO","TU","WE","TH","FR","SA","SU"]
                            delegate: Item {
                                required property string modelData
                                required property int index
                                width: parent.width / 7
                                height: 20
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: index >= 5 ? dash.accent : NexaUI.NexaColors.mutedText
                                    opacity: index >= 5 ? 0.9 : 0.7
                                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 9; font.letterSpacing: 1.5
                                }
                            }
                        }
                    }

                    Grid {
                        columns: 7
                        rowSpacing: 3
                        columnSpacing: 0
                        width: parent.width
                        Repeater {
                            model: dash.calendarCells
                            delegate: Item {
                                required property var modelData
                                required property int index
                                width: parent.width / 7
                                height: 38

                                readonly property int dayOfWeek: index % 7
                                readonly property bool isCurrentMonth: modelData.day !== 0
                                readonly property bool isToday: modelData.today
                                readonly property bool isSelected: isCurrentMonth && dash.selectedDay === modelData.day && dash.calendarMonthOffset === 0

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 30; height: 30; radius: 15
                                    color: dash.accent
                                    visible: isToday
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 30; height: 30; radius: 15
                                    border.color: dash.accent; border.width: 1; color: "transparent"
                                    visible: isSelected && !isToday
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.day === 0 ? "" : modelData.day
                                    color: isToday ? NexaUI.NexaColors.onPrimary : (dayOfWeek >= 5 ? dash.accent : NexaUI.NexaColors.text)
                                    opacity: isCurrentMonth ? 1.0 : 0.25
                                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 13
                                    font.weight: isToday ? Font.Bold : Font.Normal
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: isCurrentMonth
                                    enabled: isCurrentMonth
                                    cursorShape: isCurrentMonth ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: dash.selectedDay = modelData.day
                                }
                            }
                        }
                    }
                }
            }

            // ── RIGHT COLUMN ──
            Item {
                id: rightCol
                anchors { left: calTile.right; leftMargin: parent.g; right: parent.right; top: parent.top; bottom: parent.bottom }

                // Clock Tile
                Rectangle {
                    id: clockTile
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 104
                    radius: dash.tileRadius
                    color: dash.tileFill
                    border.width: 1
                    border.color: dash.tileLine

                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 22
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Text {
                            anchors.bottom: parent.bottom
                            text: dash.timeMain
                            color: NexaUI.NexaColors.text
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 60; font.weight: Font.Medium
                        }
                        Text {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 10
                            text: ":" + dash.timeSecs
                            color: dash.accent
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 20; font.weight: Font.Medium
                        }
                    }
                    Column {
                        anchors.right: parent.right; anchors.rightMargin: 22
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text { anchors.right: parent.right; text: dash.weekdayLong; color: NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 18; font.weight: Font.Medium }
                        Text { anchors.right: parent.right; text: dash.dateLong; color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 13 }
                    }
                }

                readonly property int rowY: clockTile.height + 14
                readonly property int rowH: 128
                readonly property int halfW: (width - 14) / 2

                // Weather Hero Tile
                Rectangle {
                    id: heroTile
                    anchors { left: parent.left; top: parent.top; topMargin: rightCol.rowY }
                    width: rightCol.halfW
                    height: rightCol.rowH
                    radius: dash.tileRadius
                    color: dash.tileFill
                    border.width: 1
                    border.color: dash.tileLine

                    Column {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 4
                        Row {
                            spacing: 14
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: dash.wxReady ? Wx.nerdFor(dash.cur.code, dash.cur.isDay) : "󰖐"
                                color: NexaUI.NexaColors.text
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 44
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0
                                Text {
                                    text: dash.wxReady ? (dash.cur.temp + "°") : "—"
                                    color: NexaUI.NexaColors.text
                                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 42; font.weight: Font.Medium
                                }
                                Text {
                                    text: dash.wxReady ? Services.Weather.condition : (Services.Weather.status === "loading" ? "Loading…" : "Offline")
                                    color: dash.accent
                                    font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 13; font.weight: Font.Medium
                                }
                            }
                        }
                        Text {
                            width: parent.width
                            text: Services.Weather.location
                            visible: text !== ""
                            color: NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                // Weather Metrics Tile
                Rectangle {
                    id: metricsTile
                    anchors { right: parent.right; top: parent.top; topMargin: rightCol.rowY }
                    width: rightCol.halfW
                    height: rightCol.rowH
                    radius: dash.tileRadius
                    color: dash.tileFill
                    border.width: 1
                    border.color: dash.tileLine

                    Grid {
                        anchors.centerIn: parent
                        width: parent.width - 28
                        columns: 2
                        rowSpacing: 14
                        columnSpacing: 8
                        visible: dash.wxReady
                        Repeater {
                            model: dash.metrics
                            delegate: Row {
                                required property var modelData
                                width: (parent.width - 8) / 2
                                spacing: 9
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData.icon
                                    color: NexaUI.NexaColors.mutedText
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 18
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 0
                                    Text { text: modelData.value; color: NexaUI.NexaColors.text; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 15; font.weight: Font.Medium }
                                    Text { text: modelData.label; color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 9; font.letterSpacing: 1 }
                                }
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !dash.wxReady
                        text: Services.Weather.status === "loading" ? "Loading…" : "Weather offline"
                        color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12
                    }
                }

                // Hourly Temperature Curve Tile
                Rectangle {
                    id: graphTile
                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: rightCol.rowY + rightCol.rowH + 14; bottom: parent.bottom }
                    radius: dash.tileRadius
                    color: dash.tileFill
                    border.width: 1
                    border.color: dash.tileLine
                    clip: true

                    readonly property int n: Math.min(8, Services.Weather.hourly.length)
                    readonly property int padX: 20
                    readonly property int curveTop: 22
                    readonly property int axisH: 30
                    readonly property int curveBot: height - axisH - 6
                    function tempY(norm) { return curveBot - norm * (curveBot - curveTop); }
                    function px(i) { return padX + (width - 2 * padX) * (n > 1 ? (i + 0.5) / n : 0.5); }

                    Canvas {
                        id: curve
                        anchors.fill: parent
                        visible: dash.wxReady && graphTile.n >= 2
                        Connections { target: dash; function onRevealChanged() { curve.requestPaint(); } }
                        Connections { target: Services.Weather; function onHourlyChanged() { curve.requestPaint(); } }
                        onWidthChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d"); ctx.reset();
                            var n = graphTile.n; if (n < 2) return;
                            var top = graphTile.curveTop, bot = graphTile.curveBot;
                            var lo = 1e9, hi = -1e9, i;
                            for (i = 0; i < n; i++) { var t = Services.Weather.hourly[i].temp; if (t < lo) lo = t; if (t > hi) hi = t; }
                            if (hi - lo < 1) { hi += 1; lo -= 1; }
                            var pts = [];
                            for (i = 0; i < n; i++) {
                                var norm = (Services.Weather.hourly[i].temp - lo) / (hi - lo);
                                pts.push({ x: graphTile.px(i), y: bot - norm * (bot - top) });
                            }
                            var sr = Math.round(dash.accent.r * 255), sg = Math.round(dash.accent.g * 255), sb = Math.round(dash.accent.b * 255);
                            ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
                            for (i = 0; i < n - 1; i++) {
                                var xm = (pts[i].x + pts[i + 1].x) / 2, ym = (pts[i].y + pts[i + 1].y) / 2;
                                ctx.quadraticCurveTo(pts[i].x, pts[i].y, xm, ym);
                            }
                            ctx.lineTo(pts[n - 1].x, pts[n - 1].y);
                            ctx.lineTo(pts[n - 1].x, bot + 4); ctx.lineTo(pts[0].x, bot + 4); ctx.closePath();
                            var grad = ctx.createLinearGradient(0, top, 0, bot);
                            grad.addColorStop(0, "rgba(" + sr + "," + sg + "," + sb + ",0.32)");
                            grad.addColorStop(1, "rgba(" + sr + "," + sg + "," + sb + ",0.02)");
                            ctx.fillStyle = grad; ctx.fill();

                            ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
                            for (i = 0; i < n - 1; i++) {
                                var xm2 = (pts[i].x + pts[i + 1].x) / 2, ym2 = (pts[i].y + pts[i + 1].y) / 2;
                                ctx.quadraticCurveTo(pts[i].x, pts[i].y, xm2, ym2);
                            }
                            ctx.lineTo(pts[n - 1].x, pts[n - 1].y);
                            ctx.lineWidth = 2; ctx.lineCap = "round"; ctx.lineJoin = "round";
                            ctx.strokeStyle = "rgba(" + sr + "," + sg + "," + sb + ",0.95)"; ctx.stroke();

                            ctx.beginPath(); ctx.arc(pts[0].x, pts[0].y, 4, 0, 2 * Math.PI);
                            ctx.fillStyle = "rgba(" + sr + "," + sg + "," + sb + ",1)"; ctx.fill();
                        }
                    }

                    Repeater {
                        model: dash.wxReady ? graphTile.n : 0
                        delegate: Text {
                            required property int index
                            readonly property var h: Services.Weather.hourly[index]
                            readonly property real norm: {
                                var n = graphTile.n, lo = 1e9, hi = -1e9;
                                for (var i = 0; i < n; i++) { var t = Services.Weather.hourly[i].temp; if (t < lo) lo = t; if (t > hi) hi = t; }
                                if (hi - lo < 1) { hi += 1; lo -= 1; }
                                return (h.temp - lo) / (hi - lo);
                            }
                            x: graphTile.px(index) - width / 2
                            y: graphTile.tempY(norm) - 16
                            text: h.temp + "°"
                            color: index === 0 ? dash.accent : NexaUI.NexaColors.mutedText
                            font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 10; font.weight: index === 0 ? Font.Medium : Font.Normal
                        }
                    }

                    Repeater {
                        model: dash.wxReady ? graphTile.n : 0
                        delegate: Column {
                            required property int index
                            readonly property var h: Services.Weather.hourly[index]
                            x: graphTile.px(index) - width / 2
                            width: 34
                            y: graphTile.height - graphTile.axisH
                            spacing: 0
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Wx.nerdFor(h.code, h.isDay)
                                color: index === 0 ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 13
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: h.time
                                color: index === 0 ? dash.accent : NexaUI.NexaColors.mutedText
                                font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 9
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: !(dash.wxReady && graphTile.n >= 2)
                        text: Services.Weather.status === "loading" ? "Loading…" : "Hourly forecast unavailable"
                        color: NexaUI.NexaColors.mutedText; font.family: NexaUI.NexaTypography.familyMono; font.pixelSize: 12
                    }
                }
            }
        }
    }
}
