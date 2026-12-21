pragma Singleton

import QtPositioning
import QtQml
import QGroundControl
import Company.UI

QtObject {
    id: root

    readonly property string _tokenUrl: ApiConfig.openSkyTokenUrl
    readonly property string _statesUrl: ApiConfig.openSkyStatesUrl
    readonly property string _clientId: ApiConfig.openSkyClientId
    readonly property string _clientSecret: ApiConfig.openSkyClientSecret

    property bool enabled: true
    property bool loading: false
    property bool hasData: false
    property string errorMessage: ""
    property var aircraftList: []
    property int aircraftCount: 0
    property int nearbyWarningCount: 0
    property int nearby10KmCount: 0
    property real nearestAirborneDistanceKm: -1
    property string nearestAirborneCallsign: ""
    property int nearestAirborneAltitudeM: -1
    property string nearestSummary: ""

    readonly property string trafficStatus: {
        if (!enabled || !hasData) return "unknown"
        if (nearbyWarningCount > 0) return "critical"
        if (nearby10KmCount > 0) return "warn"
        return "pass"
    }

    function formatDistance(distKm) {
        if (!isFinite(distKm) || distKm < 0) return "--"
        if (distKm < 1.0) return Math.round(distKm * 1000) + " m"
        return distKm.toFixed(1) + " km"
    }

    property real _mapLat: 12.9716
    property real _mapLon: 77.5946
    property string _accessToken: ""
    property double _tokenExpiresAtMs: 0
    property double _lastCenterFetchMs: 0

    function setMapCenter(latitude, longitude) {
        if (!isFinite(latitude) || !isFinite(longitude)) {
            return
        }
        const moved = Math.abs(latitude - _mapLat) > 0.15 || Math.abs(longitude - _mapLon) > 0.15
        _mapLat = latitude
        _mapLon = longitude
        const now = Date.now()
        if (enabled && moved && (now - _lastCenterFetchMs > 3000)) {
            _lastCenterFetchMs = now
            refresh()
        }
    }

    function _haversineKm(lat1, lon1, lat2, lon2) {
        const toRad = Math.PI / 180
        const dLat = (lat2 - lat1) * toRad
        const dLon = (lon2 - lon1) * toRad
        const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
                  Math.cos(lat1 * toRad) * Math.cos(lat2 * toRad) *
                  Math.sin(dLon / 2) * Math.sin(dLon / 2)
        return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a))
    }

    function _activeCenter() {
        const vehicle = QGroundControl.multiVehicleManager.activeVehicle
        if (vehicle && vehicle.coordinate && vehicle.coordinate.isValid) {
            return { lat: vehicle.coordinate.latitude, lon: vehicle.coordinate.longitude }
        }
        return { lat: root._mapLat, lon: root._mapLon }
    }

    function _requestToken(callback) {
        if (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings && CompanyNetworkSettings.offlineOnlyMode) {
            callback(false, qsTr("Offline mode (no internet)"))
            return
        }
        const req = new XMLHttpRequest()
        req.open("POST", root._tokenUrl)
        req.setRequestHeader("Content-Type", "application/x-www-form-urlencoded")
        req.timeout = 12000
        req.onreadystatechange = function() {
            if (req.readyState !== XMLHttpRequest.DONE) {
                return
            }
            if (req.status < 200 || req.status >= 300) {
                callback(false, qsTr("OpenSky auth failed (HTTP %1).").arg(req.status))
                return
            }
            try {
                const payload = JSON.parse(req.responseText)
                if (!payload.access_token) {
                    callback(false, qsTr("OpenSky token missing in response."))
                    return
                }
                const expiresSec = Number(payload.expires_in || 300)
                root._accessToken = payload.access_token
                root._tokenExpiresAtMs = Date.now() + Math.max(30, expiresSec - 30) * 1000
                callback(true, "")
            } catch (e) {
                callback(false, qsTr("Invalid OpenSky auth response."))
            }
        }
        req.onerror = function() {
            callback(false, qsTr("Cannot reach OpenSky auth service."))
        }
        req.ontimeout = function() {
            callback(false, qsTr("OpenSky auth request timed out."))
        }
        const body = "grant_type=client_credentials" +
                     "&client_id=" + encodeURIComponent(root._clientId) +
                     "&client_secret=" + encodeURIComponent(root._clientSecret)
        req.send(body)
    }

    function _fetchStates(allowRetryAuth) {
        const center = root._activeCenter()
        const delta = 0.6
        const lamin = Math.max(-90, center.lat - delta).toFixed(4)
        const lamax = Math.min(90, center.lat + delta).toFixed(4)
        const lomin = Math.max(-180, center.lon - delta).toFixed(4)
        const lomax = Math.min(180, center.lon + delta).toFixed(4)

        const url = root._statesUrl +
                    "?lamin=" + lamin +
                    "&lomin=" + lomin +
                    "&lamax=" + lamax +
                    "&lomax=" + lomax

        const req = new XMLHttpRequest()
        req.open("GET", url)
        req.setRequestHeader("Authorization", "Bearer " + root._accessToken)
        req.timeout = 15000
        req.onreadystatechange = function() {
            if (req.readyState !== XMLHttpRequest.DONE) {
                return
            }
            if (req.status === 401 && allowRetryAuth) {
                root._accessToken = ""
                root._tokenExpiresAtMs = 0
                root._requestToken(function(ok, err) {
                    if (ok) {
                        root._fetchStates(false)
                    } else {
                        root.loading = false
                        root.errorMessage = err
                    }
                })
                return
            }

            root.loading = false
            if (req.status < 200 || req.status >= 300) {
                root.errorMessage = req.status === 0
                    ? qsTr("Cannot reach OpenSky network.")
                    : qsTr("OpenSky returned HTTP %1.").arg(req.status)
                return
            }

            try {
                const payload = JSON.parse(req.responseText)
                const states = Array.isArray(payload.states) ? payload.states : []
                const parsed = []
                let warnings = 0
                let within10Km = 0

                for (let i = 0; i < states.length; i++) {
                    const s = states[i]
                    if (!Array.isArray(s) || s.length < 11) {
                        continue
                    }
                    const lon = Number(s[5])
                    const lat = Number(s[6])
                    if (!isFinite(lat) || !isFinite(lon)) {
                        continue
                    }
                    const onGround = Boolean(s[8])
                    const altRaw = s[13] !== null && s[13] !== undefined ? s[13] : s[7]
                    const altM = altRaw !== null && altRaw !== undefined && isFinite(Number(altRaw)) ? Math.round(Number(altRaw)) : -1
                    const velMs = s[9] !== null && s[9] !== undefined && isFinite(Number(s[9])) ? Number(s[9]) : 0
                    const heading = s[10] !== null && s[10] !== undefined && isFinite(Number(s[10])) ? Number(s[10]) : 0
                    const vRate = s[11] !== null && s[11] !== undefined && isFinite(Number(s[11])) ? Number(s[11]) : 0
                    const callsign = String(s[1] || "").trim() || String(s[0] || "").toUpperCase()
                    const distKm = root._haversineKm(center.lat, center.lon, lat, lon)

                    if (!onGround && distKm <= 5.0) {
                        warnings++
                    }
                    if (!onGround && distKm <= 10.0) {
                        within10Km++
                    }

                    parsed.push({
                        icao24: String(s[0] || "").toUpperCase(),
                        callsign: callsign,
                        country: String(s[2] || ""),
                        latitude: lat,
                        longitude: lon,
                        altitudeM: altM,
                        velocityKmh: Math.round(velMs * 3.6),
                        headingDeg: heading,
                        verticalRate: vRate,
                        onGround: onGround,
                        distanceKm: distKm
                    })
                }

                parsed.sort(function(a, b) {
                    if (a.onGround !== b.onGround) return a.onGround ? 1 : -1
                    return a.distanceKm - b.distanceKm
                })

                root.errorMessage = ""
                root.hasData = true
                root.aircraftList = parsed
                root.aircraftCount = parsed.length
                root.nearbyWarningCount = warnings
                root.nearby10KmCount = within10Km

                const nearestAirborne = parsed.find(function(item) { return !item.onGround })
                if (nearestAirborne) {
                    root.nearestAirborneDistanceKm = nearestAirborne.distanceKm
                    root.nearestAirborneCallsign = nearestAirborne.callsign
                    root.nearestAirborneAltitudeM = nearestAirborne.altitudeM
                } else {
                    root.nearestAirborneDistanceKm = -1
                    root.nearestAirborneCallsign = ""
                    root.nearestAirborneAltitudeM = -1
                }

                if (parsed.length > 0) {
                    const n = parsed[0]
                    root.nearestSummary = n.callsign + " • " + root.formatDistance(n.distanceKm) + (n.altitudeM >= 0 ? " • " + n.altitudeM + " m" : "")
                } else {
                    root.nearestSummary = ""
                }
            } catch (e) {
                root.errorMessage = qsTr("Invalid OpenSky data.")
            }
        }
        req.onerror = function() {
            root.loading = false
            root.errorMessage = qsTr("Cannot reach OpenSky network.")
        }
        req.ontimeout = function() {
            root.loading = false
            root.errorMessage = qsTr("OpenSky request timed out.")
        }
        req.send()
    }

    function refresh() {
        if (!root.enabled || root.loading) {
            return
        }
        root.loading = true
        root.errorMessage = ""

        if (root._accessToken.length > 0 && Date.now() < root._tokenExpiresAtMs) {
            root._fetchStates(true)
            return
        }

        root._requestToken(function(ok, err) {
            if (ok) {
                root._fetchStates(false)
            } else {
                root.loading = false
                root.errorMessage = err
            }
        })
    }

    onEnabledChanged: {
        if (enabled) {
            refresh()
        } else {
            aircraftList = []
            aircraftCount = 0
            nearbyWarningCount = 0
            nearestSummary = ""
            errorMessage = ""
        }
    }

    property Timer _pollTimer: Timer {
        interval: 10000
        repeat: true
        running: root.enabled
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
