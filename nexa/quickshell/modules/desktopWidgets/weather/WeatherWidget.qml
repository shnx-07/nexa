pragma ComponentBehavior: Bound
import QtQuick
import "../Singletons"
import "../../../services" as Services
import "../../../services/lib/weather.js" as Wx
import "../../../NewNexaUI" as NexaUI

// Weather on the bare wallpaper: a condition glyph, the temperature at display
// weight and the city, in `compact`; `full` adds the condition word, a
// humidity/wind/feels chip row and a three-day strip off Weather.daily. It sits
// on no card (the slot's bg is none), so legibility is ink chosen against the
// wallpaper tone under the slot, never a panel. The daemon owns the fetch; this
// only reads the shared Weather singleton, and gates the derived daily slice on
// `active` so a hidden widget costs nothing.
Item {
    id: root

    // pushed by WidgetSlot: the wallpaper L* under this slot, so ink is picked
    // against the picture rather than a surface that is not there.
    property real underL: Scheme.wallLstar
    // WidgetSlot pins a hex here to paint this widget's ink; "" follows the wallpaper.
    property string inkColorA: ""
    property real s: 1
    property bool active: true
    property string design: "compact"   // compact | full

    // Theme is the desktop module's one door to the ink helpers, the way every
    // clock face reaches them.
    readonly property color ink:    Theme.inkOn2(root.underL, root.inkColorA)
    readonly property color inkDim: Theme.inkDimOn2(root.underL, root.inkColorA)
    readonly property color accent: Theme.accentOn2(root.underL, root.inkColorA)

    readonly property bool full: root.design === "full"
    readonly property bool ready: Services.Weather.available

    readonly property string headGlyph: Services.Weather.glyph || "\uf0c2"

    readonly property string windText: {
        const c = Services.Weather.current;
        if (!c || c.windValue === undefined)
            return "--";
        return Math.round(c.windValue) + " km/h";
    }

    readonly property var days3: (root.active && root.full && root.ready && Services.Weather.hourly)
        ? Services.Weather.hourly.slice(0, 3) : []

    readonly property string statusText: {
        if (Services.Weather.status === "loading")
            return "Loading weather…";
        return "Weather unavailable";
    }

    implicitWidth:  root.ready ? main.implicitWidth  : fallback.implicitWidth
    implicitHeight: root.ready ? main.implicitHeight : fallback.implicitHeight

    // one labelled metric for the full chip row.
    component Metric: Column {
        id: metric
        property string label: ""
        property string value: ""
        spacing: 1 * root.s
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: metric.label
            color: root.inkDim
            font.family: Theme.font
            font.pixelSize: 11 * root.s
            font.weight: Font.Medium
            font.letterSpacing: 1 * root.s
            font.capitalization: Font.AllUppercase
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: metric.value
            color: root.ink
            font.family: Theme.font
            font.pixelSize: 18 * root.s
            font.weight: Font.DemiBold
        }
    }

    Column {
        id: main
        visible: root.ready
        spacing: 6 * root.s

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.headGlyph
            color: root.accent
            font.family: NexaUI.NexaTypography.familyIcon
            font.pixelSize: 72 * root.s
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Services.Weather.current ? (Math.round(Services.Weather.current.temp) + "\u00b0") : "--"
            color: root.ink
            font.family: Theme.display
            font.pixelSize: 66 * root.s
            font.weight: Font.DemiBold
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Services.Weather.location || "Unknown"
            color: root.inkDim
            font.family: Theme.font
            font.pixelSize: 20 * root.s
            font.weight: Font.Medium
        }

        Column {
            id: extras
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.full
            spacing: 14 * root.s

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Services.Weather.condition || ""
                color: root.ink
                font.family: Theme.font
                font.pixelSize: 24 * root.s
                font.weight: Font.Medium
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 22 * root.s
                Metric { label: "Humidity"; value: (Services.Weather.current ? Math.round(Services.Weather.current.humidity) : 0) + "%" }
                Metric { label: "Wind"; value: root.windText }
                Metric { label: "Feels"; value: (Services.Weather.current ? Math.round(Services.Weather.current.feels) : "--") + "\u00b0" }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 20 * root.s
                Repeater {
                    model: root.days3
                    delegate: Column {
                        id: day
                        required property var modelData
                        spacing: 4 * root.s
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: (day.modelData.time || "--") + ":00"
                            color: root.inkDim
                            font.family: Theme.font
                            font.pixelSize: 13 * root.s
                            font.weight: Font.Medium
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Wx.nerdFor(day.modelData.code, day.modelData.isDay)
                            color: root.ink
                            font.family: NexaUI.NexaTypography.familyIcon
                            font.pixelSize: 24 * root.s
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: (day.modelData.temp !== undefined ? Math.round(day.modelData.temp) : "--") + "\u00b0"
                            color: root.ink
                            font.family: Theme.font
                            font.pixelSize: 14 * root.s
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    // unavailable: a neutral glyph and the service's own status line, tap to
    // re-kick the daemon's poll. Nothing here implies a reading exists.
    Column {
        id: fallback
        visible: !root.ready
        spacing: 8 * root.s

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "\uf0c2"
            color: root.inkDim
            font.family: NexaUI.NexaTypography.familyIcon
            font.pixelSize: 40 * root.s
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, 220 * root.s)
            text: root.statusText
            color: root.inkDim
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            font.family: Theme.font
            font.pixelSize: 15 * root.s
            font.weight: Font.Medium
        }
        TapHandler { onTapped: Services.Weather.refresh() }
    }
}
