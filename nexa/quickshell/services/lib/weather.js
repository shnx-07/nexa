// Pure weather model: parses Open-Meteo responses, maps WMO weather codes
// to Nerd Font glyphs and condition labels.

function nerdFor(code, isDay) {
    var day = isDay === undefined ? true : !!isDay;
    if (code === 0) return day ? "󰖙" : "󰖔";
    if (code === 1 || code === 2) return day ? "󰖕" : "󰼱";
    if (code === 3) return "󰖐";
    if (code === 45 || code === 48) return "󰖑";
    if (code >= 95 && code <= 99) return "󰖓";
    if (code === 85 || code === 86) return "󰖘";
    if (code >= 71 && code <= 77) return "󰖘";
    if (code >= 80 && code <= 82) return "󰖖";
    if (code === 66 || code === 67) return "󰙿";
    if (code >= 61 && code <= 65) return "󰖗";
    if (code >= 51 && code <= 57) return "󰖖";
    return "󰖐";
}

function labelFor(code) {
    if (code === 0) return "Clear";
    if (code <= 3) return "Cloudy";
    if (code === 45 || code === 48) return "Fog";
    if (code >= 95) return "Thunder";
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "Snow";
    if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "Rain";
    return "Cloudy";
}

function parseForecast(json, locationName) {
    var out = {
        status: "error",
        location: locationName || "",
        current: null,
        hourly: []
    };
    var cur = json && json.current;
    if (!cur || typeof cur.temperature_2m !== "number" || typeof cur.weather_code !== "number")
        return out;

    var curHour = new Date().getHours();
    var h = json.hourly;
    if (h && h.time && h.temperature_2m && h.weather_code) {
        var n = Math.min(h.time.length, h.temperature_2m.length, h.weather_code.length);
        var startIdx = 0;
        for (var k = 0; k < n; k++) {
            var hr = parseInt(String(h.time[k]).slice(11, 13), 10);
            if (!isNaN(hr) && hr >= curHour) {
                startIdx = k;
                break;
            }
        }
        var endIdx = Math.min(n, startIdx + 8);
        for (var i = startIdx; i < endIdx; i++) {
            var tStr = String(h.time[i]).slice(11, 13);
            var hNum = parseInt(tStr, 10);
            var isDayH = !isNaN(hNum) ? (hNum >= 6 && hNum < 19) : true;
            out.hourly.push({
                time: tStr,
                temp: Math.round(h.temperature_2m[i]),
                code: h.weather_code[i],
                isDay: isDayH,
                precip: (h.precipitation_probability && typeof h.precipitation_probability[i] === "number") ? h.precipitation_probability[i] : 0
            });
        }
    }

    var windVal = typeof cur.wind_speed_10m === "number" ? Math.round(cur.wind_speed_10m) : 0;
    var precipVal = out.hourly.length > 0 ? out.hourly[0].precip : 0;

    out.current = {
        temp: Math.round(cur.temperature_2m),
        temperature: Math.round(cur.temperature_2m) + "°C",
        code: cur.weather_code,
        humidity: typeof cur.relative_humidity_2m === "number" ? Math.round(cur.relative_humidity_2m) : 0,
        windValue: windVal,
        windDir: "N",
        precipProb: precipVal,
        feels: typeof cur.apparent_temperature === "number" ? Math.round(cur.apparent_temperature) : Math.round(cur.temperature_2m),
        isDay: cur.is_day === 1
    };
    out.status = "loaded";
    return out;
}
