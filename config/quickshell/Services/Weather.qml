pragma ComponentBehavior: Bound
pragma Singleton

// Weather via Open-Meteo (mirrors ags lib/weather.ts). curl the forecast every
// 15 min; expose current conditions and seven days of hourly data. Icons are Nerd Font
// glyphs (Maple Mono NF). Location: Ahmedabad, Gujarat.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property real lat: 23.0225
    readonly property real lon: 72.5714
    readonly property string locationName: "Ahmedabad"

    property string status: "loading" // "loading" | "ready" | "error"
    property var current: null
    property var days: []
    property var upcoming: []
    property bool stale: false
    readonly property bool refreshing: proc.running

    function dayIndex(date) {
        const key = Qt.formatDate(date, "yyyy-MM-dd");
        return Math.max(0, days.findIndex(d => d.key === key));
    }

    readonly property var wmoDay: ({
            "0": {
                icon: "󰖙",
                desc: "Clear sky"
            },
            "1": {
                icon: "󰖙",
                desc: "Mainly clear"
            },
            "2": {
                icon: "󰼰",
                desc: "Partly cloudy"
            },
            "3": {
                icon: "󰖕",
                desc: "Overcast"
            },
            "45": {
                icon: "󰖑",
                desc: "Fog"
            },
            "48": {
                icon: "󰖑",
                desc: "Depositing rime fog"
            },
            "51": {
                icon: "󰼰",
                desc: "Light drizzle"
            },
            "53": {
                icon: "󰼰",
                desc: "Moderate drizzle"
            },
            "55": {
                icon: "󰖗",
                desc: "Dense drizzle"
            },
            "56": {
                icon: "󰖗",
                desc: "Freezing drizzle"
            },
            "57": {
                icon: "󰖗",
                desc: "Dense freezing drizzle"
            },
            "61": {
                icon: "󰖖",
                desc: "Slight rain"
            },
            "63": {
                icon: "󰖖",
                desc: "Moderate rain"
            },
            "65": {
                icon: "󰖖",
                desc: "Heavy rain"
            },
            "66": {
                icon: "󰖖",
                desc: "Freezing rain"
            },
            "67": {
                icon: "󰖖",
                desc: "Heavy freezing rain"
            },
            "71": {
                icon: "󰖘",
                desc: "Slight snow"
            },
            "73": {
                icon: "󰖘",
                desc: "Moderate snow"
            },
            "75": {
                icon: "󰖘",
                desc: "Heavy snow"
            },
            "77": {
                icon: "󰖘",
                desc: "Snow grains"
            },
            "80": {
                icon: "󰖖",
                desc: "Slight rain showers"
            },
            "81": {
                icon: "󰖖",
                desc: "Moderate rain showers"
            },
            "82": {
                icon: "󰖖",
                desc: "Violent rain showers"
            },
            "85": {
                icon: "󰖘",
                desc: "Slight snow showers"
            },
            "86": {
                icon: "󰖘",
                desc: "Heavy snow showers"
            },
            "95": {
                icon: "󰖞",
                desc: "Thunderstorm"
            },
            "96": {
                icon: "󰖞",
                desc: "Thunderstorm with hail"
            },
            "99": {
                icon: "󰖞",
                desc: "Severe thunderstorm"
            }
        })
    readonly property var wmoNight: ({
            "0": {
                icon: "󰖜",
                desc: "Clear sky"
            },
            "1": {
                icon: "󰖜",
                desc: "Mainly clear"
            },
            "2": {
                icon: "󰼱",
                desc: "Partly cloudy"
            },
            "3": {
                icon: "󰖕",
                desc: "Overcast"
            },
            "45": {
                icon: "󰖑",
                desc: "Fog"
            },
            "48": {
                icon: "󰖑",
                desc: "Depositing rime fog"
            },
            "51": {
                icon: "󰼱",
                desc: "Light drizzle"
            },
            "53": {
                icon: "󰼱",
                desc: "Moderate drizzle"
            },
            "55": {
                icon: "󰖗",
                desc: "Dense drizzle"
            },
            "56": {
                icon: "󰖗",
                desc: "Freezing drizzle"
            },
            "57": {
                icon: "󰖗",
                desc: "Dense freezing drizzle"
            },
            "61": {
                icon: "󰖖",
                desc: "Slight rain"
            },
            "63": {
                icon: "󰖖",
                desc: "Moderate rain"
            },
            "65": {
                icon: "󰖖",
                desc: "Heavy rain"
            },
            "66": {
                icon: "󰖖",
                desc: "Freezing rain"
            },
            "67": {
                icon: "󰖖",
                desc: "Heavy freezing rain"
            },
            "71": {
                icon: "󰖘",
                desc: "Slight snow"
            },
            "73": {
                icon: "󰖘",
                desc: "Moderate snow"
            },
            "75": {
                icon: "󰖘",
                desc: "Heavy snow"
            },
            "77": {
                icon: "󰖘",
                desc: "Snow grains"
            },
            "80": {
                icon: "󰖖",
                desc: "Slight rain showers"
            },
            "81": {
                icon: "󰖖",
                desc: "Moderate rain showers"
            },
            "82": {
                icon: "󰖖",
                desc: "Violent rain showers"
            },
            "85": {
                icon: "󰖘",
                desc: "Slight snow showers"
            },
            "86": {
                icon: "󰖘",
                desc: "Heavy snow showers"
            },
            "95": {
                icon: "󰖞",
                desc: "Thunderstorm"
            },
            "96": {
                icon: "󰖞",
                desc: "Thunderstorm with hail"
            },
            "99": {
                icon: "󰖞",
                desc: "Severe thunderstorm"
            }
        })

    function wmoInfo(code, isDay) {
        const k = String(code);
        const day = wmoDay[k];
        if (isDay)
            return day || {
                icon: "󰼳",
                desc: "Unknown"
            };
        return wmoNight[k] || day || {
            icon: "󰼳",
            desc: "Unknown"
        };
    }

    function windDirToCompass(deg) {
        const dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];
        return dirs[Math.round(deg / 45) % 8];
    }

    function fetchNow() {
        proc.running = true;
    }

    Timer {
        interval: 15 * 60 * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.fetchNow()
    }

    Process {
        id: proc
        command: {
            const cur = ["temperature_2m", "apparent_temperature", "relative_humidity_2m", "weathercode", "windspeed_10m", "winddirection_10m", "precipitation", "is_day", "uv_index", "cloud_cover"].join(",");
            const hr = ["temperature_2m", "weathercode", "precipitation_probability", "is_day", "windspeed_10m", "winddirection_10m", "uv_index", "apparent_temperature", "relative_humidity_2m", "precipitation"].join(",");
            const url = "https://api.open-meteo.com/v1/forecast" + "?latitude=" + root.lat + "&longitude=" + root.lon + "&current=" + cur + "&hourly=" + hr + "&daily=temperature_2m_max,temperature_2m_min,sunrise,sunset,weathercode,precipitation_probability_max,precipitation_sum,windspeed_10m_max,uv_index_max&forecast_days=7&timezone=auto";
            return ["curl", "-fsS", "--max-time", "15", url];
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(this.text);
                    const c = j.current, h = j.hourly, d = j.daily;
                    const hours = h.time.map((time, i) => ({
                        time, isDay: h.is_day[i] === 1,
                        temp: Math.round(h.temperature_2m[i]),
                        feelsLike: Math.round(h.apparent_temperature[i]),
                        weatherCode: h.weathercode[i],
                        precipProb: h.precipitation_probability[i] ?? 0,
                        precipitation: h.precipitation[i],
                        humidity: h.relative_humidity_2m[i],
                        windSpeed: Math.round(h.windspeed_10m[i]),
                        windDir: h.winddirection_10m[i],
                        uvIndex: h.uv_index[i] ?? 0
                    }));
                    const days = d.time.map((key, i) => ({
                        key, date: new Date(key + "T12:00:00"),
                        high: Math.round(d.temperature_2m_max[i]),
                        low: Math.round(d.temperature_2m_min[i]),
                        sunrise: d.sunrise[i].slice(11),
                        sunset: d.sunset[i].slice(11),
                        weatherCode: d.weathercode[i],
                        rain: d.precipitation_probability_max[i] ?? 0,
                        total: d.precipitation_sum[i],
                        wind: Math.round(d.windspeed_10m_max[i]),
                        uv: d.uv_index_max[i] ?? 0,
                        hours: hours.filter(hour => hour.time.startsWith(key))
                    }));
                    const start = h.time.findIndex(t => t.startsWith(c.time.slice(0, 13)));
                    if (start < 0 || days.length !== 7 || days.some(day => day.hours.length !== 24))
                        throw new Error("Incomplete Ahmedabad forecast");
                    root.days = days;
                    root.upcoming = hours.slice(start, start + 24);
                    root.current = {
                        temp: Math.round(c.temperature_2m),
                        high: Math.round(j.daily.temperature_2m_max[0]),
                        low: Math.round(j.daily.temperature_2m_min[0]),
                        feelsLike: Math.round(c.apparent_temperature),
                        humidity: c.relative_humidity_2m,
                        windSpeed: Math.round(c.windspeed_10m),
                        windDir: c.winddirection_10m,
                        precipitation: c.precipitation,
                        weatherCode: c.weathercode,
                        isDay: c.is_day === 1,
                        uvIndex: c.uv_index || 0,
                        cloudCover: c.cloud_cover
                    };
                    root.stale = false;
                    root.status = "ready";
                } catch (e) {
                    root.stale = !!root.current;
                    if (!root.current)
                        root.status = "error";
                }
            }
        }
    }
}
