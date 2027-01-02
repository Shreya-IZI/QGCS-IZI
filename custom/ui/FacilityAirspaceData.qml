pragma Singleton
import Company.UI

import QtCore
import QtPositioning
import QtQml

QtObject {
    id: root

    property Settings _airspaceCache: Settings {
        property string lastPayloadJson: ""

        category: "AirspaceCache"
    }
    readonly property string _apiUrl: ApiConfig.airspaceFacilitiesUrl
    property Connections _offlineWatcher: Connections {
        function onOfflineOnlyModeChanged(offlineEnabled) {
            if (!offlineEnabled) {
                root.refresh();
            }
        }

        target: typeof CompanyNetworkSettings !== "undefined" ? CompanyNetworkSettings : null
    }
    property bool enabled: true
    property string errorMessage: ""
    property int facilityCount: 0
    property string facilityId: ""
    property var features: []
    property bool loading: false

    function _appendGeometry(output, facilityName, zoneType, geometry) {
        if (!geometry || !geometry.coordinates) {
            return false;
        }

        if (geometry.type === "Polygon") {
            return geometry.coordinates.length > 0 && _appendRing(output, facilityName, zoneType, geometry.coordinates[0]);
        }

        if (geometry.type === "MultiPolygon") {
            let added = false;
            for (const polygon of geometry.coordinates) {
                if (polygon.length > 0) {
                    added = _appendRing(output, facilityName, zoneType, polygon[0]) || added;
                }
            }
            return added;
        }

        return false;
    }

    function _appendRing(output, facilityName, zoneType, ring) {
        if (!Array.isArray(ring)) {
            return false;
        }

        const path = [];
        let minLatitude = 90;
        let maxLatitude = -90;
        let minLongitude = 180;
        let maxLongitude = -180;

        for (const point of ring) {
            if (!Array.isArray(point) || point.length < 2) {
                return false;
            }

            const longitude = Number(point[0]);
            const latitude = Number(point[1]);
            if (!isFinite(latitude) || !isFinite(longitude) || latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
                return false;
            }

            path.push(QtPositioning.coordinate(latitude, longitude));
            minLatitude = Math.min(minLatitude, latitude);
            maxLatitude = Math.max(maxLatitude, latitude);
            minLongitude = Math.min(minLongitude, longitude);
            maxLongitude = Math.max(maxLongitude, longitude);
        }

        if (path.length < 3) {
            return false;
        }

        output.push({
            facilityName: facilityName,
            zoneType: zoneType,
            path: path,
            minLatitude: minLatitude,
            maxLatitude: maxLatitude,
            minLongitude: minLongitude,
            maxLongitude: maxLongitude
        });
        return true;
    }

    function _loadCachedAirspace() {
        if (!_airspaceCache.lastPayloadJson || _airspaceCache.lastPayloadJson.length === 0) {
            return false;
        }
        try {
            const payload = JSON.parse(_airspaceCache.lastPayloadJson);
            const parsed = root._parseFacilities(payload);
            root.features = parsed.features;
            root.facilityCount = parsed.facilityCount;
            root.errorMessage = "";
            return parsed.features.length > 0;
        } catch (e) {
            return false;
        }
    }

    function _parseFacilities(payload) {
        const facilities = Array.isArray(payload) ? payload : (payload && typeof payload === "object" && payload.zones ? [payload] : null);
        if (!facilities) {
            throw new Error(qsTr("The facilities response must be a JSON array or facility object."));
        }

        const features = [];
        const zoneTypes = ["red", "innerYellow", "outerYellow", "boundary", "approach", "others"];
        let skippedGeometryCount = 0;

        for (const facility of facilities) {
            if (!facility || !facility.zones) {
                continue;
            }

            for (const zoneType of zoneTypes) {
                const zone = facility.zones[zoneType];
                if (!zone || !zone.geojson) {
                    continue;
                }

                if (!_appendGeometry(features, facility.name || "", zoneType, zone.geojson)) {
                    skippedGeometryCount++;
                }
            }
        }

        return {
            features: features,
            facilityCount: facilities.length,
            skippedGeometryCount: skippedGeometryCount
        };
    }

    function _pointInPolygon(latitude, longitude, path) {
        let inside = false;
        for (let i = 0, j = path.length - 1; i < path.length; j = i++) {
            const yi = path[i].latitude;
            const xi = path[i].longitude;
            const yj = path[j].latitude;
            const xj = path[j].longitude;

            const intersects = ((yi > latitude) !== (yj > latitude)) && (longitude < ((xj - xi) * (latitude - yi)) / ((yj - yi) || 1e-12) + xi);
            if (intersects) {
                inside = !inside;
            }
        }
        return inside;
    }

    function refresh() {
        if (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings && CompanyNetworkSettings.offlineOnlyMode) {
            root.loading = false;
            if (root.features.length === 0 && !root._loadCachedAirspace()) {
                root.errorMessage = qsTr("Internet lock is on. Zones are the ones saved last. To update them, allow the internet in Settings > Offline Maps.");
            } else {
                root.errorMessage = "";
            }
            return;
        }
        if (root.loading) {
            return;
        }

        root.loading = true;
        root.errorMessage = "";

        const request = new XMLHttpRequest();
        let completed = false;

        const targetUrl = root.facilityId.trim().length > 0 ? root._apiUrl + "/" + encodeURIComponent(root.facilityId.trim()) : root._apiUrl;

        function fail(message) {
            if (completed) {
                return;
            }
            completed = true;
            root.loading = false;
            root.errorMessage = message;
        }

        request.open("GET", targetUrl);
        request.timeout = 45000;
        request.onreadystatechange = function () {
            if (request.readyState !== 4 || completed) {
                return;
            }

            if (request.status < 200 || request.status >= 300) {
                fail(request.status === 0 ? qsTr("Cannot reach the facilities service at %1.").arg(targetUrl) : qsTr("Facilities service returned HTTP %1.").arg(request.status));
                return;
            }

            let payload;
            try {
                payload = JSON.parse(request.responseText);
            } catch (error) {
                fail(qsTr("Facilities service returned invalid JSON."));
                return;
            }

            let parsed;
            try {
                parsed = root._parseFacilities(payload);
            } catch (error) {
                fail(error.message);
                return;
            }

            completed = true;
            root.features = parsed.features;
            root.facilityCount = parsed.facilityCount;
            root.loading = false;
            root._airspaceCache.lastPayloadJson = request.responseText;
            root.errorMessage = parsed.skippedGeometryCount > 0 ? qsTr("%1 zone geometries could not be displayed.").arg(parsed.skippedGeometryCount) : "";
        };
        request.onerror = function () {
            fail(qsTr("Cannot reach the facilities service at %1.").arg(targetUrl));
        };
        request.ontimeout = function () {
            fail(qsTr("The facilities request timed out."));
        };
        request.send();
    }

    function zoneAtCoordinate(latitude, longitude) {
        if (!isFinite(latitude) || !isFinite(longitude)) {
            return {
                zoneType: "unknown",
                facilityName: ""
            };
        }

        const priority = {
            red: 5,
            innerYellow: 4,
            outerYellow: 3,
            approach: 2,
            boundary: 2,
            others: 1
        };

        let bestMatch = null;
        let bestRank = 0;

        for (let i = 0; i < root.features.length; i++) {
            const f = root.features[i];
            if (latitude < f.minLatitude || latitude > f.maxLatitude || longitude < f.minLongitude || longitude > f.maxLongitude) {
                continue;
            }

            if (_pointInPolygon(latitude, longitude, f.path)) {
                const rank = priority[f.zoneType] || 1;
                if (rank > bestRank) {
                    bestRank = rank;
                    bestMatch = {
                        zoneType: f.zoneType,
                        facilityName: f.facilityName || ""
                    };
                    if (rank === 5) {
                        break;
                    }
                }
            }
        }

        return bestMatch || {
            zoneType: "green",
            facilityName: ""
        };
    }

    Component.onCompleted: {
        _loadCachedAirspace();
        refresh();
    }
}
