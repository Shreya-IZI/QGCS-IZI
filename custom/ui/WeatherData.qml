pragma Singleton

import QtQml
import QtPositioning
import QGroundControl
import Company.UI

QtObject {
    id: root

    readonly property string _apiKey: ApiConfig.openWeatherApiKey

    property bool loading: false
    property bool hasData: false
    property var gcsCoordinate: QtPositioning.coordinate()
    property bool hasGcsCoordinate: false
    property bool _gcsLocating: false
    property string errorMessage: ""
    property string location: ""
    property string condition: ""
    property string temperature: "--"
    property string feelsLike: "--"
    property string wind: "--"
    property string humidity: "--"
    property string cloudCover: "--"

    property real windSpeedKmh: 0
    property int weatherId: 0
    property int visibilityMeters: -1

    property string forecastAlert: ""
    property string forecastSeverity: "none" // "none", "warn", "critical"

    readonly property string advisorySeverity: {
        if (flightStatus === "critical" || forecastSeverity === "critical") return "critical"
        if (flightStatus === "warn" || forecastSeverity === "warn") return "warn"
        return "none"
    }

    readonly property string advisoryMessage: {
        if (flightStatus === "critical") {
            return qsTr("Weather is NOT safe for drone flying: %1 (%2)").arg(condition || qsTr("Severe conditions")).arg(wind)
        }
        if (forecastSeverity === "critical" && forecastAlert.length > 0) {
            return forecastAlert
        }
        if (flightStatus === "warn") {
            return qsTr("Caution — marginal flying weather: %1 (%2)").arg(condition || qsTr("Advisory")).arg(wind)
        }
        if (forecastSeverity === "warn" && forecastAlert.length > 0) {
            return forecastAlert
        }
        return ""
    }

    readonly property string flightStatus: {
        if (!hasData) return "unknown"
        if ((weatherId >= 200 && weatherId < 300) ||
                (weatherId >= 502 && weatherId < 700) ||
                windSpeedKmh >= 40 ||
                (visibilityMeters >= 0 && visibilityMeters < 1000)) {
            return "critical"
        }
        if ((weatherId >= 300 && weatherId < 502) ||
                (weatherId >= 700 && weatherId < 800) ||
                windSpeedKmh >= 25 ||
                (visibilityMeters >= 0 && visibilityMeters < 3000)) {
            return "warn"
        }
        return "pass"
    }

    readonly property string flightSummary: {
        if (loading && !hasData) return qsTr("Checking local weather…")
        if (!hasData && errorMessage.length > 0) return errorMessage
        if (!hasData) return qsTr("Weather data unavailable")

        const parts = []
        if (condition.length > 0) parts.push(condition)
        if (temperature !== "--") parts.push(temperature)
        if (wind !== "--") parts.push(qsTr("Wind ") + wind)
        if (forecastAlert.length > 0) parts.push(forecastAlert)
        return parts.join(" • ")
    }

    function _formatDescription(desc) {
        if (!desc || desc.length === 0) return qsTr("Unknown")
        return desc.replace(/\b\w/g, function(ch) { return ch.toUpperCase() })
    }

    function _windCompass(deg) {
        const dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return dirs[Math.round(((deg % 360) + 360) % 360 / 45) % 8]
    }

    function _fetchForecast(lat, lon) {
        const url = ApiConfig.openMeteoForecastUrl + "?latitude=" + encodeURIComponent(lat) +
                    "&longitude=" + encodeURIComponent(lon) +
                    "&minutely_15=precipitation,weather_code,wind_speed_10m,wind_gusts_10m&forecast_minutely_15=8&timezone=auto"
        const req = new XMLHttpRequest()
        req.open("GET", url)
        req.timeout = 12000
        req.onreadystatechange = function() {
            if (req.readyState !== XMLHttpRequest.DONE || req.status < 200 || req.status >= 300) {
                return
            }
            try {
                const data = JSON.parse(req.responseText)
                const m15 = data.minutely_15 || {}
                const times = m15.time || []
                const precips = m15.precipitation || []
                const codes = m15.weather_code || []
                const winds = m15.wind_speed_10m || []
                const gusts = m15.wind_gusts_10m || []

                const nowMs = Date.now()
                let foundAlert = ""
                let foundSeverity = "none"

                for (let i = 0; i < times.length; i++) {
                    const slotMs = new Date(times[i]).getTime()
                    if (!isFinite(slotMs) || slotMs <= nowMs) {
                        continue
                    }

                    const rawMins = Math.round((slotMs - nowMs) / 60000)
                    const minsAhead = Math.max(15, Math.round(rawMins / 5) * 5)
                    const precip = Number(precips[i] || 0)
                    const wmo = Number(codes[i] || 0)
                    const windSpd = Number(winds[i] || 0)
                    const gustSpd = Number(gusts[i] || 0)
                    const peakWind = Math.round(Math.max(windSpd, gustSpd))

                    if (wmo >= 95) {
                        foundSeverity = "critical"
                        foundAlert = qsTr("Thunderstorm expected in ~%1 mins — prepare to land").arg(minsAhead)
                        break
                    }
                    if (precip >= 2.0 || (wmo >= 63 && wmo <= 67) || wmo === 82) {
                        foundSeverity = "critical"
                        foundAlert = qsTr("Heavy rain expected in ~%1 mins — land before rain").arg(minsAhead)
                        break
                    }
                    if (precip >= 0.2 || (wmo >= 51 && wmo <= 62) || (wmo >= 80 && wmo <= 81)) {
                        foundSeverity = "warn"
                        foundAlert = qsTr("Rain expected in ~%1 mins — plan landing soon").arg(minsAhead)
                        break
                    }
                    if (gustSpd >= 40 || windSpd >= 35) {
                        foundSeverity = "critical"
                        foundAlert = qsTr("High wind gusts (%1 km/h) expected in ~%2 mins").arg(peakWind).arg(minsAhead)
                        break
                    }
                    if (gustSpd >= 28 || windSpd >= 25) {
                        foundSeverity = "warn"
                        foundAlert = qsTr("Rising winds (%1 km/h) expected in ~%2 mins").arg(peakWind).arg(minsAhead)
                        break
                    }
                }

                root.forecastSeverity = foundSeverity
                root.forecastAlert = foundAlert
            } catch (e) {}
        }
        req.send()
    }

    function _fetchForCoords(lat, lon, label) {
        _fetchForecast(lat, lon)
        const url = ApiConfig.openWeatherCurrentUrl + "?lat=" + encodeURIComponent(lat) +
                    "&lon=" + encodeURIComponent(lon) +
                    "&appid=" + encodeURIComponent(root._apiKey) +
                    "&units=metric"
        const req = new XMLHttpRequest()
        req.open("GET", url)
        req.timeout = 15000
        req.onreadystatechange = function() {
            if (req.readyState !== XMLHttpRequest.DONE) {
                return
            }
            root.loading = false
            if (req.status < 200 || req.status >= 300) {
                root.errorMessage = qsTr("Unable to load weather data.")
                return
            }
            try {
                const data = JSON.parse(req.responseText)
                const main = data.main || {}
                const windObj = data.wind || {}
                const clouds = data.clouds || {}
                const wx = (data.weather && data.weather.length > 0) ? data.weather[0] : {}
                const stationName = data.name
                    ? (data.sys && data.sys.country ? data.name + ", " + data.sys.country : data.name)
                    : ""

                root.errorMessage = ""
                root.hasData = true
                root.location = stationName || label
                root.weatherId = wx.id !== undefined ? Number(wx.id) : 0
                root.condition = root._formatDescription(wx.description || wx.main || "")
                root.temperature = main.temp !== undefined ? Number(main.temp).toFixed(1) + " °C" : "--"
                root.feelsLike = main.feels_like !== undefined ? Number(main.feels_like).toFixed(1) + " °C" : "--"
                root.windSpeedKmh = windObj.speed !== undefined ? Number(windObj.speed) * 3.6 : 0
                const spd = windObj.speed !== undefined ? root.windSpeedKmh.toFixed(1) + " km/h" : "--"
                const dir = windObj.deg !== undefined ? " " + root._windCompass(Number(windObj.deg)) : ""
                root.wind = spd + dir
                root.humidity = main.humidity !== undefined ? Math.round(Number(main.humidity)) + "%" : "--"
                root.cloudCover = clouds.all !== undefined ? Math.round(Number(clouds.all)) + "%" : "--"
                root.visibilityMeters = data.visibility !== undefined ? Number(data.visibility) : -1
            } catch (e) {
                root.errorMessage = qsTr("Invalid weather response.")
            }
        }
        req.onerror = function() {
            root.loading = false
            root.errorMessage = qsTr("Cannot reach weather service.")
        }
        req.ontimeout = function() {
            root.loading = false
            root.errorMessage = qsTr("Weather request timed out.")
        }
        req.send()
    }

    function refresh() {
        if (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings && CompanyNetworkSettings.offlineOnlyMode) {
            root.loading = false
            root.errorMessage = qsTr("Offline mode (no internet)")
            return
        }
        if (root.loading) {
            return
        }
        root.loading = true
        root.errorMessage = ""

        const vehicle = QGroundControl.multiVehicleManager.activeVehicle
        if (vehicle && vehicle.coordinate && vehicle.coordinate.isValid) {
            _fetchForCoords(vehicle.coordinate.latitude, vehicle.coordinate.longitude, qsTr("Vehicle GPS"))
            return
        }

        const geoReq = new XMLHttpRequest()
        geoReq.open("GET", ApiConfig.ipGeolocationUrl)
        geoReq.timeout = 8000
        geoReq.onreadystatechange = function() {
            if (geoReq.readyState !== XMLHttpRequest.DONE) {
                return
            }
            if (geoReq.status >= 200 && geoReq.status < 300) {
                try {
                    const geo = JSON.parse(geoReq.responseText)
                    if (geo.success && geo.latitude !== undefined && geo.longitude !== undefined) {
                        root.gcsCoordinate = QtPositioning.coordinate(Number(geo.latitude), Number(geo.longitude))
                        root.hasGcsCoordinate = root.gcsCoordinate.isValid
                        const label = [geo.city, geo.region].filter(function(s) { return s && s.length > 0 }).join(", ")
                        root._fetchForCoords(geo.latitude, geo.longitude, label || qsTr("Current Location"))
                        return
                    }
                } catch (e) {}
            }
            root._fetchForCoords(12.9716, 77.5946, qsTr("Bengaluru, India"))
        }
        geoReq.onerror = function() {
            root._fetchForCoords(12.9716, 77.5946, qsTr("Bengaluru, India"))
        }
        geoReq.ontimeout = function() {
            root._fetchForCoords(12.9716, 77.5946, qsTr("Bengaluru, India"))
        }
        geoReq.send()
    }

    function ensureGcsCoordinate() {
        if (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings && CompanyNetworkSettings.offlineOnlyMode) {
            return
        }
        if (root.hasGcsCoordinate || root._gcsLocating) {
            return
        }
        root._gcsLocating = true
        const geoReq = new XMLHttpRequest()
        geoReq.open("GET", ApiConfig.ipGeolocationUrl)
        geoReq.timeout = 8000
        geoReq.onreadystatechange = function() {
            if (geoReq.readyState !== XMLHttpRequest.DONE) {
                return
            }
            root._gcsLocating = false
            if (geoReq.status >= 200 && geoReq.status < 300) {
                try {
                    const geo = JSON.parse(geoReq.responseText)
                    if (geo.success && geo.latitude !== undefined && geo.longitude !== undefined) {
                        root.gcsCoordinate = QtPositioning.coordinate(Number(geo.latitude), Number(geo.longitude))
                        root.hasGcsCoordinate = root.gcsCoordinate.isValid
                    }
                } catch (e) {}
            }
        }
        geoReq.onerror = function() {
            root._gcsLocating = false
        }
        geoReq.ontimeout = function() {
            root._gcsLocating = false
        }
        geoReq.send()
    }

    property Timer _refreshTimer: Timer {
        interval: 600000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
