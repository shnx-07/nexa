pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "lib/weather.js" as Model

Singleton {
    id: root

    property string status: "loading"
    property string location: ""
    property var current: null
    property var hourly: []
    property var daily: []
    property string sunrise: "06:30"
    property string sunset: "18:00"
    property int sunriseMins: 6 * 60 + 30
    property int sunsetMins: 18 * 60

    readonly property bool available: status === "loaded" && current !== null
    readonly property string condition: current ? Model.labelFor(current.code) : ""
    readonly property string glyph: current ? Model.nerdFor(current.code, current.isDay) : "󰖐"

    function refresh() {
        if (!fetchProc.running) {
            fetchProc.running = true;
        }
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 900000 // 15 minutes
        repeat: true
        running: true
        onTriggered: root.refresh()
    }

    Process {
        id: fetchProc
        command: [
            "bash", "-c",
            "cfg=\"$HOME/.config/nexa/config/weather.json\"; " +
            "if [ -f \"$cfg\" ]; then " +
            "  lat=$(jq -r '.lat // .latitude // empty' \"$cfg\" 2>/dev/null); " +
            "  lon=$(jq -r '.lon // .longitude // empty' \"$cfg\" 2>/dev/null); " +
            "  city=$(jq -r '.city // empty' \"$cfg\" 2>/dev/null); " +
            "fi; " +
            "if [ -z \"$lat\" ] || [ -z \"$lon\" ]; then " +
            "  loc=$(curl -fsSL --max-time 6 'https://ipinfo.io/json' 2>/dev/null); " +
            "  coords=$(printf '%s' \"$loc\" | jq -r '.loc // empty' 2>/dev/null); " +
            "  if [ -n \"$coords\" ]; then " +
            "    lat=${coords%%,*}; lon=${coords##*,}; " +
            "    city=$(printf '%s' \"$loc\" | jq -r '.city // .region // empty' 2>/dev/null); " +
            "  fi; " +
            "fi; " +
            "[ -z \"$lat\" ] && lat='28.6139' && lon='77.2090' && city='Delhi'; " +
            "wx=$(curl -fsSL --max-time 8 \"https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m&hourly=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,precipitation_probability,wind_speed_10m,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max&forecast_days=5&timezone=auto\" 2>/dev/null); " +
            "printf '%s\\n%s' \"$city\" \"$wx\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw) {
                    root.status = "error";
                    return;
                }
                const nl = raw.indexOf("\n");
                const city = nl >= 0 ? raw.substring(0, nl).trim() : "";
                const jsonStr = nl >= 0 ? raw.substring(nl + 1).trim() : raw;
                try {
                    const parsed = JSON.parse(jsonStr);
                    const res = Model.parseForecast(parsed, city);
                    if (res.status === "loaded") {
                        root.location = res.location;
                        root.current = res.current;
                        root.hourly = res.hourly;
                        root.daily = res.daily;
                        root.sunrise = res.sunrise;
                        root.sunset = res.sunset;
                        root.sunriseMins = res.sunriseMins;
                        root.sunsetMins = res.sunsetMins;
                        root.status = "loaded";
                    } else {
                        root.status = "error";
                    }
                } catch (e) {
                    root.status = "error";
                }
            }
        }
    }
}
