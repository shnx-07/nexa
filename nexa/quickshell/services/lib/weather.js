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
    if (code === 1) return "Mostly Clear";
    if (code === 2) return "Partly Cloudy";
    if (code === 3) return "Cloudy";
    if (code === 45 || code === 48) return "Fog";
    if (code >= 95) return "Thunder";
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "Snow";
    if (code >= 51 && code <= 57) return "Drizzle";
    if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return "Rain";
    return "Cloudy";
}

function _hhmm(iso) {
    var s = String(iso || "");
    return s.length >= 16 ? s.slice(11, 16) : "";
}

function _toMins(hhmm, fallback) {
    var m = /^(\d{2}):(\d{2})$/.exec(String(hhmm || ""));
    if (!m) return fallback;
    return parseInt(m[1], 10) * 60 + parseInt(m[2], 10);
}

var _shortDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
var _fullDays = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"];

function _dayNames(isoDate) {
    var p = String(isoDate || "").split("-");
    if (p.length !== 3) return { shortDay: "—", fullDay: "TODAY" };
    var d = new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
    var idx = isNaN(d.getDay()) ? 0 : d.getDay();
    return { shortDay: _shortDays[idx], fullDay: _fullDays[idx] };
}

function _buildHourEntry(h, i) {
    var tStr = String(h.time[i]).slice(11, 13);
    var hNum = parseInt(tStr, 10);
    var isDayH = (h.is_day && typeof h.is_day[i] === "number")
        ? (h.is_day[i] === 1)
        : (!isNaN(hNum) ? (hNum >= 6 && hNum < 19) : true);
    var tempVal = typeof h.temperature_2m[i] === "number" ? h.temperature_2m[i] : 0;
    var precipVal = (h.precipitation_probability && typeof h.precipitation_probability[i] === "number")
        ? Math.round(h.precipitation_probability[i])
        : 0;
    return {
        time: tStr,
        timeLabel: tStr + ":00",
        hour: tStr,
        temp: Math.round(tempVal),
        tempExact: tempVal.toFixed(1),
        code: h.weather_code[i],
        isDay: isDayH,
        precip: precipVal
    };
}

function parseForecast(json, locationName) {
    var out = {
        status: "error",
        location: locationName || "",
        current: null,
        hourly: [],
        daily: [],
        sunrise: "06:30",
        sunset: "18:00",
        sunriseMins: 6 * 60 + 30,
        sunsetMins: 18 * 60
    };
    var cur = json && json.current;
    if (!cur || typeof cur.temperature_2m !== "number" || typeof cur.weather_code !== "number")
        return out;

    var now = new Date();
    var curHour = now.getHours();
    var h = json.hourly;
    var hCount = (h && h.time && h.temperature_2m && h.weather_code)
        ? Math.min(h.time.length, h.temperature_2m.length, h.weather_code.length)
        : 0;

    // Next 8 consecutive hours for today starting at current hour
    var todayHours = [];
    if (hCount > 0) {
        var todayDateStr = String(h.time[0]).slice(0, 10);
        var startIdx = 0;
        for (var k = 0; k < hCount; k++) {
            var dStr = String(h.time[k]).slice(0, 10);
            var hr = parseInt(String(h.time[k]).slice(11, 13), 10);
            if (dStr === todayDateStr && !isNaN(hr) && hr >= curHour) {
                startIdx = k;
                break;
            }
        }
        var endIdx = Math.min(hCount, startIdx + 8);
        for (var i = startIdx; i < endIdx; i++) {
            todayHours.push(_buildHourEntry(h, i));
        }
    }

    var d = json.daily;
    var sunrise0 = (d && d.sunrise && d.sunrise[0]) ? _hhmm(d.sunrise[0]) : "";
    var sunset0 = (d && d.sunset && d.sunset[0]) ? _hhmm(d.sunset[0]) : "";
    if (sunrise0) {
        out.sunrise = sunrise0;
        out.sunriseMins = _toMins(sunrise0, out.sunriseMins);
    }
    if (sunset0) {
        out.sunset = sunset0;
        out.sunsetMins = _toMins(sunset0, out.sunsetMins);
    }

    var windVal = typeof cur.wind_speed_10m === "number" ? Math.round(cur.wind_speed_10m) : 0;
    var humVal = typeof cur.relative_humidity_2m === "number" ? Math.round(cur.relative_humidity_2m) : 0;
    var feelsVal = typeof cur.apparent_temperature === "number" ? cur.apparent_temperature : cur.temperature_2m;
    var precipNow = todayHours.length > 0 ? todayHours[0].precip : 0;
    var hiToday = (d && d.temperature_2m_max && typeof d.temperature_2m_max[0] === "number")
        ? Math.round(d.temperature_2m_max[0]) : Math.round(cur.temperature_2m);
    var loToday = (d && d.temperature_2m_min && typeof d.temperature_2m_min[0] === "number")
        ? Math.round(d.temperature_2m_min[0]) : Math.round(cur.temperature_2m);

    out.current = {
        temp: Math.round(cur.temperature_2m),
        tempExact: cur.temperature_2m.toFixed(1),
        temperature: Math.round(cur.temperature_2m) + "°C",
        code: cur.weather_code,
        humidity: humVal,
        windValue: windVal,
        windDir: "N",
        precipProb: precipNow,
        feels: Math.round(feelsVal),
        feelsExact: feelsVal.toFixed(1),
        hi: hiToday,
        lo: loToday,
        isDay: cur.is_day === 1
    };

    // Build 5-day forecast array
    if (d && d.time && d.weather_code) {
        var dCount = Math.min(5, d.time.length, d.weather_code.length);
        for (var di = 0; di < dCount; di++) {
            var iso = String(d.time[di]);
            var names = _dayNames(iso);
            var hi = (d.temperature_2m_max && typeof d.temperature_2m_max[di] === "number")
                ? Math.round(d.temperature_2m_max[di]) : out.current.temp;
            var lo = (d.temperature_2m_min && typeof d.temperature_2m_min[di] === "number")
                ? Math.round(d.temperature_2m_min[di]) : out.current.temp;
            var rainMax = (d.precipitation_probability_max && typeof d.precipitation_probability_max[di] === "number")
                ? Math.round(d.precipitation_probability_max[di]) : 0;

            var sr = (d.sunrise && d.sunrise[di]) ? _hhmm(d.sunrise[di]) : out.sunrise;
            var ss = (d.sunset && d.sunset[di]) ? _hhmm(d.sunset[di]) : out.sunset;

            if (di === 0) {
                out.daily.push({
                    date: iso,
                    shortDay: names.shortDay,
                    fullDay: names.fullDay,
                    temp: out.current.tempExact,
                    hi: hi + "°",
                    lo: lo + "°",
                    code: cur.weather_code,
                    isDay: cur.is_day === 1,
                    cond: labelFor(cur.weather_code),
                    wind: windVal + " km/h",
                    humid: humVal + "%",
                    rain: Math.max(precipNow, rainMax) + "%",
                    feels: feelsVal.toFixed(1) + "°",
                    sunrise: sr,
                    sunset: ss,
                    hours: todayHours
                });
            } else {
                // Gather midday reference & 3-hour slots for future day
                var daySlots = [];
                var midIdx = -1;
                for (var hiIdx = 0; hiIdx < hCount; hiIdx++) {
                    if (String(h.time[hiIdx]).slice(0, 10) !== iso) continue;
                    var hh = parseInt(String(h.time[hiIdx]).slice(11, 13), 10);
                    if (hh === 12 || midIdx < 0) midIdx = hiIdx;
                    if (!isNaN(hh) && hh % 3 === 0) daySlots.push(_buildHourEntry(h, hiIdx));
                }
                var dWind = (midIdx >= 0 && h.wind_speed_10m && typeof h.wind_speed_10m[midIdx] === "number")
                    ? Math.round(h.wind_speed_10m[midIdx]) : windVal;
                var dHum = (midIdx >= 0 && h.relative_humidity_2m && typeof h.relative_humidity_2m[midIdx] === "number")
                    ? Math.round(h.relative_humidity_2m[midIdx]) : humVal;
                var dFeels = (midIdx >= 0 && h.apparent_temperature && typeof h.apparent_temperature[midIdx] === "number")
                    ? h.apparent_temperature[midIdx].toFixed(1) : hi.toFixed(1);
                var dCode = d.weather_code[di];
                out.daily.push({
                    date: iso,
                    shortDay: names.shortDay,
                    fullDay: names.fullDay,
                    temp: hi.toFixed(1),
                    hi: hi + "°",
                    lo: lo + "°",
                    code: dCode,
                    isDay: true,
                    cond: labelFor(dCode),
                    wind: dWind + " km/h",
                    humid: dHum + "%",
                    rain: rainMax + "%",
                    feels: dFeels + "°",
                    sunrise: sr,
                    sunset: ss,
                    hours: daySlots.slice(0, 8)
                });
            }
        }
    }

    out.hourly = todayHours;
    out.status = "loaded";
    return out;
}
