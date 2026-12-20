import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../NewNexaUI" as NexaUI
import "../../services" as Services
import "../wallpaper/wallpaperDepth" as WallpaperDepthMod
import "music" as MusicMod
import "aio" as AioMod
import "stats" as StatsMod
import "weather" as WeatherMod
import "notes" as NotesMod
import "dayprogress" as DayMod

PanelWindow {
    id: root

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "nexa-desktop-widgets"
    WlrLayershell.keyboardFocus: (notesLoader.item && notesLoader.item.editing) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    Region {
        id: widgetInputMask
        Region { item: clockWidget.visible ? clockWidget : null }
        Region { item: calWidget.visible ? calWidget : null }
        Region { item: musicLoader.active ? musicLoader : null }
        Region { item: aioLoader.active ? aioLoader : null }
        Region { item: statsLoader.active ? statsLoader : null }
        Region { item: weatherLoader.active ? weatherLoader : null }
        Region { item: notesLoader.active ? notesLoader : null }
        Region { item: dayProgressLoader.active ? dayProgressLoader : null }
    }

    // While actively dragging a widget, keep full-surface pointer capture so fast mouse drags never slip outside the Wayland input region
    mask: WallpaperDepthMod.DepthService.activeWidgetDragCount > 0 ? null : widgetInputMask

    anchors { top: true; bottom: true; left: true; right: true }
    visible: WallpaperDepthMod.DepthService.spatialLayerActive
        || Services.WidgetsConfig.clockEnabled
        || Services.WidgetsConfig.calendarEnabled
        || Services.WidgetsConfig.musicEnabled
        || Services.WidgetsConfig.aioEnabled
        || Services.WidgetsConfig.statsEnabled
        || Services.WidgetsConfig.weatherEnabled
        || Services.WidgetsConfig.notesEnabled
        || Services.WidgetsConfig.dayProgressEnabled

    SystemClock { id: sysClock; precision: SystemClock.Minutes }
    readonly property date now: sysClock.date
    function pad(n) { return n < 10 ? "0" + n : String(n); }

    WallpaperDepthMod.SpatialWallpaperLayer {}
    WallpaperDepthMod.DepthHeatmapOverlay {}
    WallpaperDepthMod.ForegroundSubjectOverlay {}

    property int monthOffset: 0
    readonly property var monthNames: ["January","February","March","April","May","June","July","August","September","October","November","December"]
    readonly property date viewDate: new Date(now.getFullYear(), now.getMonth() + monthOffset, 1)
    readonly property var calCells: {
        const y = viewDate.getFullYear();
        const m = viewDate.getMonth();
        const firstDow = new Date(y, m, 1).getDay(); // Sun=0
        const daysInMonth = new Date(y, m + 1, 0).getDate();
        const prevDays = new Date(y, m, 0).getDate();
        const cells = [];
        for (let i = firstDow - 1; i >= 0; i--) {
            cells.push({ day: prevDays - i, cur: false, today: false });
        }
        const isThisMonth = (y === now.getFullYear() && m === now.getMonth());
        for (let d = 1; d <= daysInMonth; d++) {
            cells.push({ day: d, cur: true, today: isThisMonth && d === now.getDate() });
        }
        let nextD = 1;
        while (cells.length < 42) {
            cells.push({ day: nextD++, cur: false, today: false });
        }
        return cells;
    }

    // 1. CLOCK WIDGET (Draggable anywhere)
    Item {
        id: clockWidget
        visible: Services.WidgetsConfig.clockEnabled
        x: Services.WidgetsConfig.clockX
        y: Services.WidgetsConfig.clockY
        scale: Services.WidgetsConfig.clockScale
        transformOrigin: Item.TopLeft
        width: clockCol.implicitWidth + 24
        height: clockCol.implicitHeight + 16
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(clockWidget.x, clockWidget.y, clockWidget.width * clockWidget.scale, clockWidget.height * clockWidget.scale, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(clockWidget.x, clockWidget.y, clockWidget.width * clockWidget.scale, clockWidget.height * clockWidget.scale, root.width, root.height)
        }

        Column {
            id: clockCol
            anchors.centerIn: parent
            spacing: 4

            Row {
                spacing: 4
                Text {
                    text: root.pad(root.now.getHours())
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 64
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                }
                Text {
                    text: ":"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 64
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.primary
                }
                Text {
                    text: root.pad(root.now.getMinutes())
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 64
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                }
            }

            Row {
                spacing: 6
                Text {
                    text: Qt.formatDateTime(root.now, "dddd")
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    color: NexaUI.NexaColors.primary
                }
                Text {
                    text: "• " + Qt.formatDateTime(root.now, "MMMM d")
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 16
                    color: NexaUI.NexaColors.text
                    opacity: 0.85
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: !Services.WidgetsConfig.locked
            preventStealing: true
            cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor
            drag.target: clockWidget
            drag.minimumX: 0
            drag.minimumY: 0
            drag.maximumX: root.width - clockWidget.width
            drag.maximumY: root.height - clockWidget.height
            onPressed: {
                WallpaperDepthMod.DepthService.beginWidgetDrag("Clock")
                WallpaperDepthMod.DepthService.updateWidgetDragMetrics(clockWidget.x, clockWidget.y, clockWidget.width * clockWidget.scale, clockWidget.height * clockWidget.scale, root.width, root.height)
            }
            onPositionChanged: {
                if (pressed) WallpaperDepthMod.DepthService.updateWidgetDragMetrics(clockWidget.x, clockWidget.y, clockWidget.width * clockWidget.scale, clockWidget.height * clockWidget.scale, root.width, root.height)
            }
            onReleased: {
                WallpaperDepthMod.DepthService.endWidgetDrag()
                Services.WidgetsConfig.setClockPos(clockWidget.x, clockWidget.y)
            }
            onCanceled: WallpaperDepthMod.DepthService.endWidgetDrag()
        }
    }

    // 2. CALENDAR WIDGET (Draggable anywhere)
    Rectangle {
        id: calWidget
        visible: Services.WidgetsConfig.calendarEnabled
        x: Services.WidgetsConfig.calendarX
        y: Services.WidgetsConfig.calendarY
        scale: Services.WidgetsConfig.calendarScale
        transformOrigin: Item.TopLeft
        width: 280
        height: 290
        radius: NexaUI.NexaTokens.radiusLg
        color: NexaUI.NexaColors.alpha(NexaUI.NexaColors.surface, 0.88)
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.border
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(calWidget.x, calWidget.y, calWidget.width * calWidget.scale, calWidget.height * calWidget.scale, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(calWidget.x, calWidget.y, calWidget.width * calWidget.scale, calWidget.height * calWidget.scale, root.width, root.height)
        }

        MouseArea {
            anchors.fill: parent
            enabled: !Services.WidgetsConfig.locked
            preventStealing: true
            cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor
            drag.target: calWidget
            drag.minimumX: 0
            drag.minimumY: 0
            drag.maximumX: root.width - calWidget.width
            drag.maximumY: root.height - calWidget.height
            onPressed: {
                WallpaperDepthMod.DepthService.beginWidgetDrag("Calendar")
                WallpaperDepthMod.DepthService.updateWidgetDragMetrics(calWidget.x, calWidget.y, calWidget.width * calWidget.scale, calWidget.height * calWidget.scale, root.width, root.height)
            }
            onPositionChanged: {
                if (pressed) WallpaperDepthMod.DepthService.updateWidgetDragMetrics(calWidget.x, calWidget.y, calWidget.width * calWidget.scale, calWidget.height * calWidget.scale, root.width, root.height)
            }
            onReleased: {
                WallpaperDepthMod.DepthService.endWidgetDrag()
                Services.WidgetsConfig.setCalendarPos(calWidget.x, calWidget.y)
            }
            onCanceled: WallpaperDepthMod.DepthService.endWidgetDrag()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: root.monthNames[root.viewDate.getMonth()] + " " + root.viewDate.getFullYear()
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: NexaUI.NexaColors.text
                    Layout.fillWidth: true
                }
                Text {
                    text: "<"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 13
                    color: NexaUI.NexaColors.mutedText
                    MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.monthOffset-- }
                }
                Text {
                    text: "Today"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 11
                    color: NexaUI.NexaColors.text
                    leftPadding: 6; rightPadding: 6
                    MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.monthOffset = 0 }
                }
                Text {
                    text: ">"
                    font.family: NexaUI.NexaTypography.familyMono
                    font.pixelSize: 13
                    color: NexaUI.NexaColors.mutedText
                    MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.monthOffset++ }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 7
                rowSpacing: 4
                columnSpacing: 4

                Repeater {
                    model: ["S","M","T","W","T","F","S"]
                    delegate: Text {
                        required property string modelData
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        font.family: NexaUI.NexaTypography.familyMono
                        font.pixelSize: 10
                        color: NexaUI.NexaColors.mutedText
                    }
                }

                Repeater {
                    model: root.calCells
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        height: 28
                        radius: 14
                        color: modelData.today ? NexaUI.NexaColors.primaryContainer : "transparent"
                        border.width: modelData.today ? 1 : 0
                        border.color: NexaUI.NexaColors.primary

                        Text {
                            anchors.centerIn: parent
                            text: String(modelData.day)
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 11
                            font.weight: modelData.today ? Font.Bold : Font.Normal
                            color: modelData.today ? NexaUI.NexaColors.text : (modelData.cur ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText)
                            opacity: modelData.cur ? 1.0 : 0.4
                        }
                    }
                }
            }

            Text {
                text: Qt.formatDateTime(root.now, "dddd, MMMM d, yyyy")
                font.family: NexaUI.NexaTypography.familyMono
                font.pixelSize: 10
                color: NexaUI.NexaColors.mutedText
            }
        }
    }

    component DragArea: MouseArea {
        property Item dragTarget: parent
        property string widgetLabel: "Widget"
        property var onCommit: null
        z: -1
        anchors.fill: parent
        enabled: !Services.WidgetsConfig.locked
        preventStealing: true
        cursorShape: enabled ? Qt.OpenHandCursor : Qt.ArrowCursor
        drag.target: dragTarget
        drag.minimumX: 0
        drag.minimumY: 0
        drag.maximumX: Math.max(0, root.width - (dragTarget ? dragTarget.width : parent.width))
        drag.maximumY: Math.max(0, root.height - (dragTarget ? dragTarget.height : parent.height))
        onPressed: {
            WallpaperDepthMod.DepthService.beginWidgetDrag(widgetLabel)
            if (dragTarget) WallpaperDepthMod.DepthService.updateWidgetDragMetrics(dragTarget.x, dragTarget.y, dragTarget.width, dragTarget.height, root.width, root.height)
        }
        onPositionChanged: {
            if (pressed && dragTarget) WallpaperDepthMod.DepthService.updateWidgetDragMetrics(dragTarget.x, dragTarget.y, dragTarget.width, dragTarget.height, root.width, root.height)
        }
        onReleased: {
            WallpaperDepthMod.DepthService.endWidgetDrag()
            if (onCommit && dragTarget) onCommit(dragTarget.x, dragTarget.y)
        }
        onCanceled: WallpaperDepthMod.DepthService.endWidgetDrag()
    }

    // 3. MUSIC WIDGET (Demand-loaded only when enabled)
    Loader {
        id: musicLoader
        active: Services.WidgetsConfig.musicEnabled
        visible: active
        x: Services.WidgetsConfig.musicX
        y: Services.WidgetsConfig.musicY
        width: item ? item.width : 0
        height: item ? item.height : 0
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(musicLoader.x, musicLoader.y, musicLoader.width, musicLoader.height, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(musicLoader.x, musicLoader.y, musicLoader.width, musicLoader.height, root.width, root.height)
        }
        sourceComponent: MusicMod.MusicWidget {
            active: true
            s: Services.WidgetsConfig.musicScale
            DragArea { widgetLabel: "Music"; dragTarget: musicLoader; onCommit: (wx, wy) => Services.WidgetsConfig.setMusicPos(wx, wy) }
        }
    }

    // 4. ALL-IN-ONE WIDGET (Demand-loaded only when enabled)
    Loader {
        id: aioLoader
        active: Services.WidgetsConfig.aioEnabled
        visible: active
        x: Services.WidgetsConfig.aioX
        y: Services.WidgetsConfig.aioY
        width: item ? item.width : 0
        height: item ? item.height : 0
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(aioLoader.x, aioLoader.y, aioLoader.width, aioLoader.height, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(aioLoader.x, aioLoader.y, aioLoader.width, aioLoader.height, root.width, root.height)
        }
        sourceComponent: AioMod.AioWidget {
            active: true
            s: Services.WidgetsConfig.aioScale
            DragArea { widgetLabel: "AIO Hub"; dragTarget: aioLoader; onCommit: (wx, wy) => Services.WidgetsConfig.setAioPos(wx, wy) }
        }
    }

    // 5. SYSTEM STATS WIDGET (Demand-loaded only when enabled)
    Loader {
        id: statsLoader
        active: Services.WidgetsConfig.statsEnabled
        visible: active
        x: Services.WidgetsConfig.statsX
        y: Services.WidgetsConfig.statsY
        width: item ? item.width : 0
        height: item ? item.height : 0
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(statsLoader.x, statsLoader.y, statsLoader.width, statsLoader.height, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(statsLoader.x, statsLoader.y, statsLoader.width, statsLoader.height, root.width, root.height)
        }
        sourceComponent: StatsMod.StatsWidget {
            active: true
            s: Services.WidgetsConfig.statsScale
            DragArea { widgetLabel: "System Stats"; dragTarget: statsLoader; onCommit: (wx, wy) => Services.WidgetsConfig.setStatsPos(wx, wy) }
        }
    }

    // 6. WEATHER WIDGET (Demand-loaded only when enabled)
    Loader {
        id: weatherLoader
        active: Services.WidgetsConfig.weatherEnabled
        visible: active
        x: Services.WidgetsConfig.weatherX
        y: Services.WidgetsConfig.weatherY
        width: item ? item.width : 0
        height: item ? item.height : 0
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(weatherLoader.x, weatherLoader.y, weatherLoader.width, weatherLoader.height, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(weatherLoader.x, weatherLoader.y, weatherLoader.width, weatherLoader.height, root.width, root.height)
        }
        sourceComponent: WeatherMod.WeatherWidget {
            active: true
            s: Services.WidgetsConfig.weatherScale
            DragArea { widgetLabel: "Weather"; dragTarget: weatherLoader; onCommit: (wx, wy) => Services.WidgetsConfig.setWeatherPos(wx, wy) }
        }
    }

    // 7. NOTES WIDGET (Demand-loaded only when enabled)
    Loader {
        id: notesLoader
        active: Services.WidgetsConfig.notesEnabled
        visible: active
        x: Services.WidgetsConfig.notesX
        y: Services.WidgetsConfig.notesY
        width: item ? item.width : 0
        height: item ? item.height : 0
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(notesLoader.x, notesLoader.y, notesLoader.width, notesLoader.height, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(notesLoader.x, notesLoader.y, notesLoader.width, notesLoader.height, root.width, root.height)
        }
        sourceComponent: NotesMod.NotesWidget {
            s: Services.WidgetsConfig.notesScale
            DragArea { widgetLabel: "Notes"; dragTarget: notesLoader; onCommit: (wx, wy) => Services.WidgetsConfig.setNotesPos(wx, wy) }
        }
    }

    // 8. DAY PROGRESS WIDGET (Demand-loaded only when enabled)
    Loader {
        id: dayProgressLoader
        active: Services.WidgetsConfig.dayProgressEnabled
        visible: active
        x: Services.WidgetsConfig.dayProgressX
        y: Services.WidgetsConfig.dayProgressY
        width: item ? item.width : 0
        height: item ? item.height : 0
        transform: Translate {
            x: WallpaperDepthMod.DepthService.widgetOffsetX(dayProgressLoader.x, dayProgressLoader.y, dayProgressLoader.width, dayProgressLoader.height, root.width, root.height)
            y: WallpaperDepthMod.DepthService.widgetOffsetY(dayProgressLoader.x, dayProgressLoader.y, dayProgressLoader.width, dayProgressLoader.height, root.width, root.height)
        }
        sourceComponent: DayMod.DayProgressWidget {
            s: Services.WidgetsConfig.dayProgressScale
            DragArea { widgetLabel: "Day Progress"; dragTarget: dayProgressLoader; onCommit: (wx, wy) => Services.WidgetsConfig.setDayProgressPos(wx, wy) }
        }
    }
}
