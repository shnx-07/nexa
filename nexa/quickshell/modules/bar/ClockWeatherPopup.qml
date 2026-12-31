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
    property int selectedDayIdx: 0
    property int selectedHourIdx: 0
    property string arcModeOverride: "" // "" = auto from clock, "day" / "night" = preview

    function toggle() {
        open = !open;
        if (open) {
            calendarMonthOffset = 0;
            selectedDay = new Date().getDate();
            selectedDayIdx = 0;
            selectedHourIdx = 0;
            arcModeOverride = "";
            Services.Weather.refresh();
            card.forceActiveFocus();
            sunArc.requestPaint();
        }
    }

    function close() {
        open = false;
    }

    visible: dash.open

    // ── Nexa Dimensions, Colors, Typography & Radii ──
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

    readonly property color cSurface: NexaUI.NexaColors.surface
    readonly property color cText: NexaUI.NexaColors.text
    readonly property color cMuted: NexaUI.NexaColors.mutedText
    readonly property color cOnPrimary: NexaUI.NexaColors.onPrimary
    readonly property color hairline: NexaUI.NexaColors.alpha(cText, 0.08)
    readonly property color softPill: NexaUI.NexaColors.surfaceContainer
    readonly property color softHover: NexaUI.NexaColors.surfaceContainerHigh
    readonly property color accentSoft: NexaUI.NexaColors.alpha(accent, 0.16)
    readonly property color accentBorder: NexaUI.NexaColors.alpha(accent, 0.36)

    readonly property bool isSharp: NexaUI.NexaTokens.nexaRounding === 0
    readonly property int rCard: NexaUI.NexaTokens.radiusLg
    readonly property int rChip: isSharp ? 0 : Math.min(12, NexaUI.NexaTokens.radiusMd)
    readonly property int rSmall: isSharp ? 0 : Math.min(8, NexaUI.NexaTokens.radiusSm)
    readonly property int rBadge: isSharp ? 0 : Math.min(16, NexaUI.NexaTokens.radiusLg)
    readonly property int rPill: isSharp ? 0 : 999

    readonly property string fontBody: NexaUI.NexaTypography.familyBody
    readonly property string fontMono: NexaUI.NexaTypography.familyMono
    readonly property string fontIcon: NexaUI.NexaTypography.familyIcon
    readonly property var tnum: NexaUI.NexaTypography.fontFeaturesTnum

    // ── Live Weather Bindings ──
    readonly property var cur: Services.Weather.current
    readonly property bool wxReady: Services.Weather.available && cur !== null
    readonly property var dailyList: (wxReady && Services.Weather.daily.length > 0) ? Services.Weather.daily : []
    readonly property var activeDay: (dailyList.length > 0 && selectedDayIdx < dailyList.length)
        ? dailyList[selectedDayIdx]
        : null
    readonly property var activeHours: (activeDay && activeDay.hours && activeDay.hours.length > 0)
        ? activeDay.hours
        : Services.Weather.hourly

    readonly property string sunriseText: Services.Weather.sunrise || "06:30"
    readonly property string sunsetText: Services.Weather.sunset || "18:00"
    readonly property int sunriseMins: Services.Weather.sunriseMins || (6 * 60 + 30)
    readonly property int sunsetMins: Services.Weather.sunsetMins || (18 * 60)

    readonly property var metrics: activeDay ? [
        { icon: "󰖝", label: "Wind",  value: activeDay.wind },
        { icon: "󰖎", label: "Humid", value: activeDay.humid },
        { icon: "󰖗", label: "Rain",  value: activeDay.rain },
        { icon: "󰔏", label: "Feels", value: activeDay.feels }
    ] : (wxReady ? [
        { icon: "󰖝", label: "Wind",  value: cur.windValue + " km/h" },
        { icon: "󰖎", label: "Humid", value: cur.humidity + "%" },
        { icon: "󰖗", label: "Rain",  value: cur.precipProb + "%" },
        { icon: "󰔏", label: "Feels", value: cur.feels + "°" }
    ] : [])

    // ── Live Clock & Day/Night Sun/Moon Arc ──
    SystemClock { id: sysClock; precision: SystemClock.Seconds }
    readonly property date now: sysClock.date
    function pad(n) { return n < 10 ? "0" + n : String(n); }
    function fmtDuration(mins) {
        const m = Math.max(0, Math.round(mins));
        const h = Math.floor(m / 60);
        const rem = m % 60;
        return h > 0 ? (h + "h " + rem + "m") : (rem + "m");
    }
    readonly property string timeFull: pad(now.getHours()) + ":" + pad(now.getMinutes()) + ":" + pad(now.getSeconds())
    readonly property string dateLine: Qt.formatDateTime(now, "dddd, MMMM d")
    readonly property int nowMins: now.getHours() * 60 + now.getMinutes()
    readonly property bool isNightAuto: nowMins < sunriseMins || nowMins >= sunsetMins
    readonly property bool isNight: arcModeOverride === "" ? isNightAuto : (arcModeOverride === "night")
    readonly property bool isDarkSurface: (0.299 * cSurface.r + 0.587 * cSurface.g + 0.114 * cSurface.b) < 0.5
    readonly property color moonColor: isDarkSurface ? "#b8cdf5" : "#556ea8"
    readonly property color arcColor: isNight ? moonColor : accent
    readonly property string arcLeftIcon: isNight ? "↓" : "↑"
    readonly property string arcLeftText: isNight ? sunsetText : sunriseText
    readonly property string arcRightIcon: isNight ? "↑" : "↓"
    readonly property string arcRightText: isNight ? sunriseText : sunsetText
    readonly property string arcStatusText: {
        if (!isNight) {
            if (arcModeOverride === "day" && isNightAuto) return "DAY · 4h 18m left";
            return "DAY · " + fmtDuration(sunsetMins - nowMins) + " left";
        }
        if (arcModeOverride === "night" && !isNightAuto) return "NIGHT · 7h 20m to rise";
        const left = nowMins >= sunsetMins ? (1440 - nowMins + sunriseMins) : (sunriseMins - nowMins);
        return "NIGHT · " + fmtDuration(left) + " to rise";
    }
    readonly property real sunProgress: {
        if (!isNight) {
            if (arcModeOverride === "day" && isNightAuto) return 0.62;
            return Math.max(0.0, Math.min(1.0, (nowMins - sunriseMins) / Math.max(1, sunsetMins - sunriseMins)));
        }
        if (arcModeOverride === "night" && !isNightAuto) return 0.42;
        const total = (1440 - sunsetMins) + sunriseMins;
        const elapsed = nowMins >= sunsetMins ? (nowMins - sunsetMins) : (1440 - sunsetMins + nowMins);
        return Math.max(0.0, Math.min(1.0, elapsed / Math.max(1, total)));
    }
    onSunProgressChanged: sunArc.requestPaint()
    onIsNightChanged: sunArc.requestPaint()
    onMoonColorChanged: sunArc.requestPaint()
    onAccentChanged: sunArc.requestPaint()
    onOpenChanged: if (open) sunArc.requestPaint()

    // ── Calendar Calculation ──
    readonly property var monthNames: [
        "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE",
        "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"
    ]
    readonly property date viewMonthDate: new Date(now.getFullYear(), now.getMonth() + calendarMonthOffset, 1)
    readonly property string calendarMonthName: monthNames[viewMonthDate.getMonth()]
    readonly property int calendarYear: viewMonthDate.getFullYear()
    readonly property int dayOfYear: {
        const start = new Date(now.getFullYear(), 0, 0);
        return Math.floor((now - start) / 86400000);
    }
    readonly property int isoWeek: {
        const d = new Date(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()));
        const dayNum = d.getUTCDay() || 7;
        d.setUTCDate(d.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
        return Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
    }
    readonly property var calendarCells: {
        const y = viewMonthDate.getFullYear();
        const m = viewMonthDate.getMonth();
        const firstDow = (new Date(y, m, 1).getDay() + 6) % 7;
        const daysInMonth = new Date(y, m + 1, 0).getDate();
        const prevMonthDays = new Date(y, m, 0).getDate();
        const cells = [];
        for (let i = firstDow - 1; i >= 0; --i) {
            cells.push({ day: prevMonthDays - i, today: false, monthDelta: -1 });
        }
        const isThisMonth = (y === now.getFullYear() && m === now.getMonth());
        for (let d = 1; d <= daysInMonth; ++d) {
            cells.push({ day: d, today: isThisMonth && d === now.getDate(), monthDelta: 0 });
        }
        let nextDay = 1;
        while (cells.length < 42) {
            cells.push({ day: nextDay++, today: false, monthDelta: 1 });
        }
        return cells;
    }

    onSelectedDayIdxChanged: {
        selectedHourIdx = 0;
        daySwitchAnim.restart();
    }

    SequentialAnimation {
        id: daySwitchAnim
        ParallelAnimation {
            NumberAnimation {
                target: rightHero; property: "opacity"; from: 0.45; to: 1.0
                duration: NexaUI.NexaMotion.enabled ? NexaUI.NexaMotion.durationFast : 0
                easing.type: NexaUI.NexaMotion.decelerateEasing
            }
            NumberAnimation {
                target: metricsGrid; property: "opacity"; from: 0.55; to: 1.0
                duration: NexaUI.NexaMotion.enabled ? NexaUI.NexaMotion.durationFast : 0
                easing.type: NexaUI.NexaMotion.decelerateEasing
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: dash.close()
    }

    PopupCaret {
        cardItem: card
        edge: Services.BarConfig.position
        borderColor: dash.accent
    }

    // ── Main Nexa Popup Card (916 × 404) ──
    Rectangle {
        id: card
        width: Math.min(916, parent.width - 32)
        height: 404
        radius: dash.rCard
        color: dash.cSurface
        border.width: NexaUI.NexaTokens.borderThin
        border.color: dash.accent
        clip: true

        x: Services.BarConfig.position === "left"
            ? (Services.BarConfig.height + Services.BarConfig.gapLeft + 8)
            : (Services.BarConfig.position === "right"
                ? parent.width - width - Services.BarConfig.height - Services.BarConfig.gapRight - 8
                : Math.round((parent.width - width) / 2))
        y: (Services.BarConfig.position === "left" || Services.BarConfig.position === "right")
            ? Math.round((parent.height - height) / 2)
            : (Services.BarConfig.position === "bottom"
                ? (parent.height - dash.barOffset - height) + (dash.open ? 0 : 8)
                : dash.barOffset - (dash.open ? 0 : 8))
        opacity: dash.open ? 1.0 : 0.0
        focus: dash.open

        Behavior on y {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationFast; easing.type: NexaUI.NexaMotion.decelerateEasing }
        }
        Behavior on opacity {
            enabled: NexaUI.NexaMotion.enabled
            NumberAnimation { duration: NexaUI.NexaMotion.durationInstant }
        }

        NexaUI.NexaShadow {
            targetItem: card
            elevation: 3
            spread: 0.14
        }

        NexaUI.NexaShaderSubstrate {
            anchors.fill: parent
            radius: parent.radius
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

            // ════════════════════════════════════════════════
            // LEFT COLUMN: CALENDAR
            // ════════════════════════════════════════════════
            Item {
                id: calCol
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 4; bottomMargin: 4 }
                width: 214

                Column {
                    anchors.fill: parent
                    spacing: 12

                    // Month header
                    Item {
                        width: parent.width
                        height: 28

                        Rectangle {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 26; height: 26; radius: dash.rSmall
                            color: prevMa.containsMouse ? dash.softHover : dash.softPill
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Text {
                                anchors.centerIn: parent; y: -1
                                text: "‹"
                                color: dash.cText
                                font.family: dash.fontBody; font.pixelSize: 16; font.weight: Font.Medium
                            }
                            MouseArea {
                                id: prevMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: dash.calendarMonthOffset--
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: dash.calendarMonthName + " " + dash.calendarYear
                            color: monthMa.containsMouse && dash.calendarMonthOffset !== 0 ? dash.accent : dash.cText
                            font.family: dash.fontMono
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 0.7
                            MouseArea {
                                id: monthMa; anchors.fill: parent; anchors.margins: -6
                                hoverEnabled: true
                                cursorShape: dash.calendarMonthOffset !== 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    dash.calendarMonthOffset = 0;
                                    dash.selectedDay = dash.now.getDate();
                                }
                            }
                        }

                        Rectangle {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 26; height: 26; radius: dash.rSmall
                            color: nextMa.containsMouse ? dash.softHover : dash.softPill
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Text {
                                anchors.centerIn: parent; y: -1
                                text: "›"
                                color: dash.cText
                                font.family: dash.fontBody; font.pixelSize: 16; font.weight: Font.Medium
                            }
                            MouseArea {
                                id: nextMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: dash.calendarMonthOffset++
                            }
                        }
                    }

                    // Weekday row
                    Row {
                        width: parent.width
                        Repeater {
                            model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                            delegate: Item {
                                required property string modelData
                                required property int index
                                width: parent.width / 7
                                height: 20
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: index >= 5 ? dash.accent : dash.cMuted
                                    opacity: index >= 5 ? 0.85 : 0.72
                                    font.family: dash.fontBody
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }

                    // Days grid (with clickable muted prev/next overflow days)
                    Grid {
                        columns: 7
                        rowSpacing: 6
                        width: parent.width
                        Repeater {
                            model: dash.calendarCells
                            delegate: Item {
                                required property var modelData
                                required property int index
                                width: parent.width / 7
                                height: 36

                                readonly property int dayOfWeek: index % 7
                                readonly property bool isCurrentMonth: modelData.monthDelta === 0
                                readonly property bool isToday: modelData.today
                                readonly property bool isSelected: isCurrentMonth && dash.selectedDay === modelData.day && dash.calendarMonthOffset === 0

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 28; height: 28; radius: dash.rSmall
                                    color: isToday
                                        ? dash.accent
                                        : (isSelected
                                            ? dash.accentSoft
                                            : (dMa.containsMouse ? dash.softHover : "transparent"))
                                    border.width: (isSelected && !isToday) ? 1 : 0
                                    border.color: dash.accentBorder
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.day
                                    color: isToday
                                        ? dash.cOnPrimary
                                        : (isCurrentMonth
                                            ? (dayOfWeek >= 5 ? dash.accent : dash.cText)
                                            : dash.cMuted)
                                    opacity: isCurrentMonth
                                        ? (dayOfWeek >= 5 && !isToday ? 0.88 : 1.0)
                                        : 0.25
                                    font.family: dash.fontMono
                                    font.pixelSize: 11
                                    font.weight: isToday ? Font.Bold : (isCurrentMonth ? Font.DemiBold : Font.Normal)
                                    font.features: dash.tnum
                                }

                                MouseArea {
                                    id: dMa; anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.monthDelta !== 0) {
                                            dash.calendarMonthOffset += modelData.monthDelta;
                                        }
                                        dash.selectedDay = modelData.day;
                                    }
                                }
                            }
                        }
                    }

                    // Quiet footer: ISO week & day-of-year (swaps to Today pill when browsing)
                    Item {
                        width: parent.width
                        height: 24

                        Text {
                            anchors.centerIn: parent
                            visible: dash.calendarMonthOffset === 0
                            text: "W" + dash.isoWeek + " · Day " + dash.dayOfYear
                            color: dash.cMuted
                            opacity: 0.65
                            font.family: dash.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            font.letterSpacing: 0.5
                            font.features: dash.tnum
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: todayLbl.implicitWidth + 18
                            height: 22
                            radius: dash.rPill
                            visible: dash.calendarMonthOffset !== 0
                            color: todayMa.containsMouse ? NexaUI.NexaColors.alpha(dash.accent, 0.24) : dash.accentSoft
                            border.width: 1
                            border.color: dash.accentBorder
                            Text {
                                id: todayLbl
                                anchors.centerIn: parent
                                text: "Today"
                                color: dash.accent
                                font.family: dash.fontBody
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: todayMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    dash.calendarMonthOffset = 0;
                                    dash.selectedDay = dash.now.getDate();
                                }
                            }
                        }
                    }
                }
            }

            // ── Left Hairline Divider ──
            Rectangle {
                id: divLeft
                anchors { left: calCol.right; leftMargin: 16; top: parent.top; bottom: parent.bottom; topMargin: 8; bottomMargin: 8 }
                width: 1
                color: dash.hairline
            }

            // ════════════════════════════════════════════════
            // RIGHT COLUMN: DAY SWITCHER + HERO + 5-DAY + METRICS
            // ════════════════════════════════════════════════
            Item {
                id: rightCol
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: 4; bottomMargin: 4 }
                width: 230

                Column {
                    anchors.fill: parent
                    spacing: 14

                    // Day switcher header
                    Item {
                        width: parent.width
                        height: 28

                        Rectangle {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 26; height: 26; radius: dash.rSmall
                            color: dPrevMa.containsMouse ? dash.softHover : dash.softPill
                            enabled: dash.dailyList.length > 1
                            opacity: enabled ? 1.0 : 0.4
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Text { anchors.centerIn: parent; y: -1; text: "‹"; color: dash.cText; font.family: dash.fontBody; font.pixelSize: 16 }
                            MouseArea {
                                id: dPrevMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                enabled: dash.dailyList.length > 1
                                onClicked: dash.selectedDayIdx = (dash.selectedDayIdx - 1 + dash.dailyList.length) % dash.dailyList.length
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: dash.activeDay ? dash.activeDay.fullDay : Qt.formatDateTime(dash.now, "dddd").toUpperCase()
                            color: dash.cText
                            font.family: dash.fontMono
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 1.0
                        }

                        Rectangle {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: 26; height: 26; radius: dash.rSmall
                            color: dNextMa.containsMouse ? dash.softHover : dash.softPill
                            enabled: dash.dailyList.length > 1
                            opacity: enabled ? 1.0 : 0.4
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Text { anchors.centerIn: parent; y: -1; text: "›"; color: dash.cText; font.family: dash.fontBody; font.pixelSize: 16 }
                            MouseArea {
                                id: dNextMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                enabled: dash.dailyList.length > 1
                                onClicked: dash.selectedDayIdx = (dash.selectedDayIdx + 1) % dash.dailyList.length
                            }
                        }
                    }

                    // Weather hero: icon + H/L left, temp/city/condition right
                    Item {
                        id: rightHero
                        width: parent.width
                        height: 96

                        Column {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            spacing: 6

                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 54; height: 54; radius: dash.rBadge
                                color: dash.accentSoft
                                Text {
                                    anchors.centerIn: parent
                                    text: dash.activeDay
                                        ? Wx.nerdFor(dash.activeDay.code, dash.activeDay.isDay)
                                        : (dash.wxReady ? Wx.nerdFor(dash.cur.code, dash.cur.isDay) : "󰖐")
                                    color: dash.accent
                                    font.family: dash.fontIcon
                                    font.pixelSize: 30
                                }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: dash.activeDay
                                    ? ("H:" + dash.activeDay.hi + "  L:" + dash.activeDay.lo)
                                    : (dash.wxReady ? ("H:" + dash.cur.hi + "°  L:" + dash.cur.lo + "°") : "—")
                                color: dash.cMuted
                                font.family: dash.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Medium
                                font.features: dash.tnum
                            }
                        }

                        Column {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: parent.width - 70
                            spacing: 1

                            Text {
                                anchors.right: parent.right
                                text: dash.activeDay
                                    ? (dash.activeDay.temp + "°C")
                                    : (dash.wxReady ? (dash.cur.tempExact + "°C") : "—")
                                color: dash.cText
                                font.family: dash.fontMono
                                font.pixelSize: 32
                                font.weight: Font.DemiBold
                                font.letterSpacing: -1.0
                                font.features: dash.tnum
                            }

                            Text {
                                anchors.right: parent.right
                                width: parent.width
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                text: Services.Weather.location || "Weather"
                                color: dash.cText
                                font.family: dash.fontBody
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Text {
                                anchors.right: parent.right
                                width: parent.width
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                text: dash.activeDay
                                    ? dash.activeDay.cond
                                    : (dash.wxReady ? Services.Weather.condition : (Services.Weather.status === "loading" ? "Loading…" : "Offline"))
                                color: dash.accent
                                font.family: dash.fontMono
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                    }

                    Item { width: 1; height: 6 }

                    // 5-day mini forecast row
                    Row {
                        width: parent.width
                        height: 70
                        spacing: 4
                        visible: dash.dailyList.length > 0
                        Repeater {
                            model: dash.dailyList
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool active: index === dash.selectedDayIdx
                                width: (parent.width - 16) / 5
                                height: 70
                                radius: dash.rSmall
                                color: active ? dash.accentSoft : (dayChipMa.containsMouse ? dash.softHover : "transparent")
                                border.width: active ? 1 : 0
                                border.color: dash.accentBorder
                                Behavior on color { ColorAnimation { duration: 100 } }

                                Column {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.shortDay
                                        color: active ? dash.accent : dash.cMuted
                                        font.family: dash.fontBody
                                        font.pixelSize: 10
                                        font.weight: active ? Font.Bold : Font.Medium
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: Wx.nerdFor(modelData.code, true)
                                        color: active ? dash.accent : dash.cMuted
                                        font.family: dash.fontIcon
                                        font.pixelSize: 15
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.hi
                                        color: dash.cText
                                        font.family: dash.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.features: dash.tnum
                                    }
                                }

                                MouseArea {
                                    id: dayChipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: dash.selectedDayIdx = index
                                }
                            }
                        }
                    }

                    // Placeholder when weather offline/loading
                    Item {
                        width: parent.width
                        height: 70
                        visible: dash.dailyList.length === 0
                        Text {
                            anchors.centerIn: parent
                            text: Services.Weather.status === "loading" ? "Loading forecast…" : "Forecast unavailable"
                            color: dash.cMuted
                            font.family: dash.fontMono
                            font.pixelSize: 11
                        }
                    }

                    // 2×2 metric pill cards (strict left-aligned)
                    Grid {
                        id: metricsGrid
                        width: parent.width
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 8
                        visible: dash.metrics.length > 0
                        Repeater {
                            model: dash.metrics
                            delegate: Rectangle {
                                required property var modelData
                                width: (parent.width - 8) / 2
                                height: 42
                                radius: dash.rSmall
                                color: dash.softPill

                                Row {
                                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                                    spacing: 8
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 16
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.icon
                                        color: dash.accent
                                        opacity: 0.88
                                        font.family: dash.fontIcon
                                        font.pixelSize: 14
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: -1
                                        Text {
                                            text: modelData.value
                                            color: dash.cText
                                            font.family: dash.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            font.features: dash.tnum
                                        }
                                        Text {
                                            text: modelData.label
                                            color: dash.cMuted
                                            font.family: dash.fontBody
                                            font.pixelSize: 9
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Right Hairline Divider ──
            Rectangle {
                id: divRight
                anchors { right: rightCol.left; rightMargin: 16; top: parent.top; bottom: parent.bottom; topMargin: 8; bottomMargin: 8 }
                width: 1
                color: dash.hairline
            }

            // ════════════════════════════════════════════════
            // CENTER COLUMN: DAY/NIGHT ARC + CURVED HOURLY STRIP
            // ════════════════════════════════════════════════
            Item {
                id: centerCol
                anchors {
                    left: divLeft.right; leftMargin: 14
                    right: divRight.left; rightMargin: 14
                    top: parent.top; bottom: parent.bottom
                }

                // Semicircle Day/Night Arc + Clock
                Item {
                    id: arcBox
                    anchors { top: parent.top; topMargin: 6; horizontalCenter: parent.horizontalCenter }
                    width: Math.min(parent.width, 358)
                    height: 214

                    readonly property real arcRadius: Math.min(width * 0.40, height - 46)

                    Canvas {
                        id: sunArc
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.reset();
                            var cx = width / 2;
                            var cy = height - 28;
                            var r = arcBox.arcRadius;
                            if (width <= 0 || height <= 0 || r <= 2) return;
                            var startA = Math.PI;
                            var endA = 2 * Math.PI;
                            var prog = dash.sunProgress;
                            var progA = startA + prog * Math.PI;
                            var sx = cx + Math.cos(progA) * r;
                            var sy = cy + Math.sin(progA) * r;
                            var night = dash.isNight;

                            var col = dash.arcColor;
                            var ar = Math.round(col.r * 255);
                            var ag = Math.round(col.g * 255);
                            var ab = Math.round(col.b * 255);
                            var sr = Math.round(dash.cSurface.r * 255);
                            var sg = Math.round(dash.cSurface.g * 255);
                            var sb = Math.round(dash.cSurface.b * 255);

                            // 1. Soft atmospheric radial glow clipped to full semicircle
                            ctx.save();
                            ctx.beginPath();
                            ctx.arc(cx, cy, r - 2, startA, endA, false);
                            ctx.closePath();
                            ctx.clip();

                            var radGrad = ctx.createRadialGradient(sx, sy, 2, sx, sy, r * 1.15);
                            radGrad.addColorStop(0.00, "rgba(" + ar + "," + ag + "," + ab + "," + (night ? "0.18" : "0.22") + ")");
                            radGrad.addColorStop(0.45, "rgba(" + ar + "," + ag + "," + ab + "," + (night ? "0.06" : "0.08") + ")");
                            radGrad.addColorStop(1.00, "rgba(" + ar + "," + ag + "," + ab + ",0.00)");
                            ctx.fillStyle = radGrad;
                            ctx.fillRect(cx - r, cy - r, r * 2, r);

                            // Secondary top-to-bottom fade before the horizon
                            var bottomFade = ctx.createLinearGradient(0, cy - r, 0, cy);
                            bottomFade.addColorStop(0.00, "rgba(" + ar + "," + ag + "," + ab + "," + (night ? "0.07" : "0.08") + ")");
                            bottomFade.addColorStop(0.60, "rgba(" + ar + "," + ag + "," + ab + ",0.02)");
                            bottomFade.addColorStop(1.00, "rgba(" + ar + "," + ag + "," + ab + ",0.00)");
                            ctx.fillStyle = bottomFade;
                            ctx.fillRect(cx - r, cy - r, r * 2, r);

                            // Ambient stars on night arch
                            if (night) {
                                var stars = [
                                    [-0.62, -0.34, 1.2, 0.36],
                                    [-0.44, -0.66, 1.0, 0.28],
                                    [-0.22, -0.78, 1.3, 0.34],
                                    [ 0.16, -0.82, 1.0, 0.25],
                                    [ 0.42, -0.62, 1.2, 0.38],
                                    [ 0.64, -0.36, 1.0, 0.28],
                                    [ 0.28, -0.52, 0.9, 0.20]
                                ];
                                for (var st = 0; st < stars.length; ++st) {
                                    ctx.beginPath();
                                    ctx.arc(cx + stars[st][0] * r, cy + stars[st][1] * r, stars[st][2], 0, 2 * Math.PI);
                                    ctx.fillStyle = "rgba(" + ar + "," + ag + "," + ab + "," + stars[st][3] + ")";
                                    ctx.fill();
                                }
                            }

                            // Short plumb trail under orb (stops cleanly above clock digits)
                            var trailStart = sy + 13;
                            var trailEnd = Math.min(cy - 18, sy + 36);
                            if (trailEnd > trailStart + 4) {
                                var dropGrad = ctx.createLinearGradient(sx, trailStart, sx, trailEnd);
                                dropGrad.addColorStop(0.00, "rgba(" + ar + "," + ag + "," + ab + ",0.34)");
                                dropGrad.addColorStop(1.00, "rgba(" + ar + "," + ag + "," + ab + ",0.00)");
                                ctx.beginPath();
                                ctx.setLineDash([2, 3]);
                                ctx.moveTo(sx, trailStart);
                                ctx.lineTo(sx, trailEnd);
                                ctx.lineWidth = 1;
                                ctx.strokeStyle = dropGrad;
                                ctx.stroke();
                                ctx.setLineDash([]);
                            }
                            ctx.restore();

                            // 2. Horizon baseline + position tick
                            var horizGrad = ctx.createLinearGradient(cx - r, cy, cx + r, cy);
                            horizGrad.addColorStop(0.00, "rgba(" + ar + "," + ag + "," + ab + ",0.00)");
                            horizGrad.addColorStop(0.20, "rgba(" + ar + "," + ag + "," + ab + ",0.16)");
                            horizGrad.addColorStop(0.80, "rgba(" + ar + "," + ag + "," + ab + ",0.16)");
                            horizGrad.addColorStop(1.00, "rgba(" + ar + "," + ag + "," + ab + ",0.00)");
                            ctx.beginPath();
                            ctx.moveTo(cx - r + 4, cy);
                            ctx.lineTo(cx + r - 4, cy);
                            ctx.lineWidth = 1;
                            ctx.strokeStyle = horizGrad;
                            ctx.stroke();

                            ctx.beginPath();
                            ctx.moveTo(sx, cy - 3);
                            ctx.lineTo(sx, cy + 3);
                            ctx.lineWidth = 1.5;
                            ctx.lineCap = "round";
                            ctx.strokeStyle = "rgba(" + ar + "," + ag + "," + ab + ",0.55)";
                            ctx.stroke();

                            // 3. Remaining arc track
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, startA, endA, false);
                            ctx.lineWidth = 3.5;
                            ctx.lineCap = "round";
                            ctx.strokeStyle = "rgba(" + ar + "," + ag + "," + ab + ",0.18)";
                            ctx.stroke();

                            // 4. Elapsed arc stroke
                            if (prog > 0.005) {
                                var arcGrad = ctx.createLinearGradient(cx - r, cy, sx, sy);
                                arcGrad.addColorStop(0.00, "rgba(" + ar + "," + ag + "," + ab + ",0.40)");
                                arcGrad.addColorStop(0.65, "rgba(" + ar + "," + ag + "," + ab + ",0.92)");
                                arcGrad.addColorStop(1.00, "rgba(" + ar + "," + ag + "," + ab + ",1.00)");
                                ctx.beginPath();
                                ctx.arc(cx, cy, r, startA, progA, false);
                                ctx.lineWidth = 3.5;
                                ctx.lineCap = "round";
                                ctx.strokeStyle = arcGrad;
                                ctx.stroke();
                            }

                            // 5. Celestial marker: crisp Sun (Day) or Crescent Moon (Night)
                            ctx.beginPath();
                            ctx.arc(sx, sy, night ? 9.5 : 8.5, 0, 2 * Math.PI);
                            ctx.fillStyle = "rgba(" + sr + "," + sg + "," + sb + ",0.92)";
                            ctx.fill();

                            var orbGlow = ctx.createRadialGradient(sx, sy, 2, sx, sy, 18);
                            orbGlow.addColorStop(0.00, "rgba(" + ar + "," + ag + "," + ab + "," + (night ? "0.28" : "0.34") + ")");
                            orbGlow.addColorStop(0.50, "rgba(" + ar + "," + ag + "," + ab + "," + (night ? "0.10" : "0.12") + ")");
                            orbGlow.addColorStop(1.00, "rgba(" + ar + "," + ag + "," + ab + ",0.00)");
                            ctx.beginPath();
                            ctx.arc(sx, sy, 18, 0, 2 * Math.PI);
                            ctx.fillStyle = orbGlow;
                            ctx.fill();

                            if (!night) {
                                // DAY: Sun with 8 short rounded rays
                                ctx.save();
                                ctx.translate(sx, sy);
                                ctx.strokeStyle = "rgba(" + ar + "," + ag + "," + ab + ",0.90)";
                                ctx.lineWidth = 1.5;
                                ctx.lineCap = "round";
                                for (var ray = 0; ray < 8; ++ray) {
                                    var ang = ray * (Math.PI / 4);
                                    ctx.beginPath();
                                    ctx.moveTo(Math.cos(ang) * 7.6, Math.sin(ang) * 7.6);
                                    ctx.lineTo(Math.cos(ang) * 10.6, Math.sin(ang) * 10.6);
                                    ctx.stroke();
                                }
                                ctx.beginPath();
                                ctx.arc(0, 0, 5.2, 0, 2 * Math.PI);
                                ctx.fillStyle = "rgba(" + ar + "," + ag + "," + ab + ",1.00)";
                                ctx.fill();
                                ctx.beginPath();
                                ctx.arc(-1.1, -1.1, 2.2, 0, 2 * Math.PI);
                                ctx.fillStyle = "rgba(255, 250, 238, 0.42)";
                                ctx.fill();
                                ctx.restore();
                            } else {
                                // NIGHT: Vector crescent moon + tiny twinkle dots
                                ctx.save();
                                ctx.translate(sx, sy);
                                ctx.rotate(-0.52);
                                ctx.beginPath();
                                ctx.arc(0, 0, 7.5, 0.992, -0.992, false);
                                ctx.arc(3.6, 0, 6.3, -1.491, 1.491, true);
                                ctx.closePath();
                                ctx.fillStyle = "rgba(" + ar + "," + ag + "," + ab + ",1.00)";
                                ctx.fill();
                                ctx.beginPath();
                                ctx.arc(4.2, -1.5, 1.1, 0, 2 * Math.PI);
                                ctx.fillStyle = "rgba(" + ar + "," + ag + "," + ab + ",0.88)";
                                ctx.fill();
                                ctx.beginPath();
                                ctx.arc(6.6, 1.4, 0.75, 0, 2 * Math.PI);
                                ctx.fillStyle = "rgba(" + ar + "," + ag + "," + ab + ",0.65)";
                                ctx.fill();
                                ctx.restore();
                            }
                        }
                    }

                    // Crisp ↑ / ↓ endpoint times
                    Row {
                        anchors {
                            left: parent.left
                            leftMargin: Math.round(arcBox.width / 2 - arcBox.arcRadius - width / 2)
                            bottom: parent.bottom
                        }
                        spacing: 3
                        Text { anchors.verticalCenter: parent.verticalCenter; text: dash.arcLeftIcon; color: dash.arcColor; opacity: 0.9; font.family: dash.fontBody; font.pixelSize: 11; font.weight: Font.Bold }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: dash.arcLeftText; color: dash.cMuted; font.family: dash.fontMono; font.pixelSize: 10; font.weight: Font.Medium; font.features: dash.tnum }
                    }
                    Row {
                        anchors {
                            left: parent.left
                            leftMargin: Math.round(arcBox.width / 2 + arcBox.arcRadius - width / 2)
                            bottom: parent.bottom
                        }
                        spacing: 3
                        Text { anchors.verticalCenter: parent.verticalCenter; text: dash.arcRightIcon; color: dash.arcColor; opacity: 0.9; font.family: dash.fontBody; font.pixelSize: 11; font.weight: Font.Bold }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: dash.arcRightText; color: dash.cMuted; font.family: dash.fontMono; font.pixelSize: 10; font.weight: Font.Medium; font.features: dash.tnum }
                    }

                    // Remaining time Day / Night pill (click to preview opposite arch)
                    Rectangle {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                        width: modeRow.implicitWidth + 14
                        height: 19
                        radius: dash.rPill
                        color: modeMa.containsMouse ? dash.softHover : NexaUI.NexaColors.alpha(dash.arcColor, 0.12)
                        border.width: 1
                        border.color: NexaUI.NexaColors.alpha(dash.arcColor, modeMa.containsMouse ? 0.45 : 0.24)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Row {
                            id: modeRow
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: dash.isNight ? "󰖔" : "󰖙"
                                color: dash.arcColor
                                font.family: dash.fontIcon
                                font.pixelSize: 10
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: dash.arcStatusText
                                color: dash.arcColor
                                font.family: dash.fontMono
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                font.letterSpacing: 0.3
                                font.features: dash.tnum
                            }
                        }
                        MouseArea {
                            id: modeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                dash.arcModeOverride = dash.arcModeOverride === ""
                                    ? (dash.isNightAuto ? "day" : "night")
                                    : "";
                            }
                        }
                    }

                    // Live clock & date centered inside the arc
                    Column {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 44 }
                        spacing: 4
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: dash.timeFull
                            color: dash.cText
                            font.family: dash.fontMono
                            font.pixelSize: 38
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1
                            font.features: dash.tnum
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: dash.dateLine
                            color: dash.cMuted
                            font.family: dash.fontBody
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }
                }

                // Curved / fanned 8-slot hourly strip
                Item {
                    id: hourStrip
                    anchors { bottom: parent.bottom; bottomMargin: 4; horizontalCenter: parent.horizontalCenter }
                    width: Math.min(parent.width, 372)
                    height: 112
                    visible: dash.activeHours.length > 0

                    Repeater {
                        model: Math.min(8, dash.activeHours.length)
                        delegate: Rectangle {
                            required property int index
                            readonly property var h: dash.activeHours[index]
                            readonly property int n: Math.min(8, dash.activeHours.length)
                            readonly property real rel: n > 1 ? (index / (n - 1)) * 2.0 - 1.0 : 0.0
                            readonly property bool active: index === dash.selectedHourIdx
                            readonly property int rainPct: (h && h.precip !== undefined) ? h.precip : 0

                            width: 44
                            height: active ? 84 : 74
                            radius: dash.rChip
                            color: active
                                ? dash.accent
                                : (hMa.containsMouse ? dash.softHover : dash.softPill)
                            border.width: (!active && hMa.containsMouse) ? 1 : 0
                            border.color: dash.accentBorder

                            x: (hourStrip.width / 2) + rel * ((hourStrip.width - width) / 2) - width / 2
                            y: (hourStrip.height - height) / 2 + (rel * rel) * 14 - (active ? 6 : 0)
                            rotation: rel * 9
                            scale: (!active && hMa.containsMouse) ? 1.05 : 1.0
                            opacity: (active || hMa.containsMouse) ? 1.0 : Math.max(0.70, 1.0 - Math.pow(Math.abs(rel), 2.2) * 0.28)
                            z: active ? 5 : (hMa.containsMouse ? 4 : 1)

                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            Column {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: rainPct >= 30 ? -3 : 0
                                spacing: active ? 7 : 5

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: h ? (h.timeLabel || (h.time + ":00")) : ""
                                    color: active ? dash.cOnPrimary : dash.cMuted
                                    font.family: dash.fontMono
                                    font.pixelSize: 9
                                    font.weight: active ? Font.Bold : Font.Medium
                                    font.features: dash.tnum
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: h ? Wx.nerdFor(h.code, h.isDay) : "󰖐"
                                    color: active ? dash.cOnPrimary : (rainPct >= 30 ? dash.accent : dash.cMuted)
                                    font.family: dash.fontIcon
                                    font.pixelSize: active ? 18 : 15
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: h ? (h.temp + "°") : "—"
                                    color: active ? dash.cOnPrimary : dash.cText
                                    font.family: dash.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.features: dash.tnum
                                }
                            }

                            Rectangle {
                                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 }
                                width: 4; height: 4; radius: 2
                                visible: rainPct >= 30
                                color: active ? dash.cOnPrimary : dash.accent
                                opacity: active ? 0.55 : Math.min(0.95, 0.35 + rainPct / 160)
                            }

                            MouseArea {
                                id: hMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: dash.selectedHourIdx = index
                            }
                        }
                    }
                }

                // Loading/offline state for hourly strip
                Item {
                    anchors { bottom: parent.bottom; bottomMargin: 4; horizontalCenter: parent.horizontalCenter }
                    width: Math.min(parent.width, 372)
                    height: 112
                    visible: dash.activeHours.length === 0
                    Text {
                        anchors.centerIn: parent
                        text: Services.Weather.status === "loading" ? "Loading hourly forecast…" : "Hourly forecast unavailable"
                        color: dash.cMuted
                        font.family: dash.fontMono
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
