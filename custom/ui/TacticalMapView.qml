pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Layouts
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import Company.UI

Item {
    id: root

    // ------------------------------------------------------------------------
    // Vehicle & Telemetry Bindings (Strictly Real Vehicle Data - No Simulated Values)
    // ------------------------------------------------------------------------
    readonly property var  _activeVehicle:   CompanyTelemetry.activeVehicle
    readonly property bool _hasVehicle:      CompanyTelemetry.hasVehicle
    readonly property var  _vehicleCoord:    CompanyTelemetry.coordinate
    readonly property bool _hasValidCoord:   CompanyTelemetry.hasValidCoord
    readonly property var  _homeCoord:       CompanyTelemetry.homeCoordinate
    readonly property bool _hasHomeCoord:    CompanyTelemetry.hasHomeCoord
    readonly property real _heading:         CompanyTelemetry.heading
    readonly property bool _isArmed:         CompanyTelemetry.armed
    readonly property string _flightMode:    CompanyTelemetry.flightMode
    property bool showMissionReferenceGrid:  false

    function clearMissionOverlay() {
        showMissionReferenceGrid = false
        trajectoryPolyline.path = []
    }

    function enableMissionOverlay() {
        showMissionReferenceGrid = true
    }

    PlanMasterController {
        id: flyPlanController
        flyView: true
        Component.onCompleted: start()
    }

    // ------------------------------------------------------------------------
    // Dynamic Return-to-Home Battery Range Calculations
    // ------------------------------------------------------------------------
    readonly property real _cruiseSpeedMps: {
        if (_activeVehicle && !isNaN(_activeVehicle.defaultCruiseSpeed) && _activeVehicle.defaultCruiseSpeed > 0) {
            return _activeVehicle.defaultCruiseSpeed
        }
        return 10.0 // Standard multirotor cruise speed (m/s)
    }

    readonly property real _rthMaxRadiusMeters: {
        if (!CompanyTelemetry.hasBatteryTimeRemaining || CompanyTelemetry.batteryTimeRemainingSec <= 0) {
            return 0
        }
        // Usable endurance reserving 25% safety & landing reserve
        var usableEnduranceSec = CompanyTelemetry.batteryTimeRemainingSec * 0.75
        // Safe one-way radius allowing return journey to Home
        var safeRadius = (usableEnduranceSec / 2.0) * _cruiseSpeedMps
        return Math.max(100.0, safeRadius)
    }

    readonly property real _distToHomeMeters: {
        if (root._hasHomeCoord && root._hasValidCoord) {
            return root._vehicleCoord.distanceTo(root._homeCoord)
        }
        return 0
    }

    readonly property bool _isBeyondRthRadius: {
        return root._hasVehicle && root._isArmed && root._hasHomeCoord && root._hasValidCoord && root._rthMaxRadiusMeters > 0 && (_distToHomeMeters > root._rthMaxRadiusMeters)
    }

    property bool followVehicle:             true

    clip: true

    // ------------------------------------------------------------------------
    // Base Map: Native QGroundControl FlightMap
    // ------------------------------------------------------------------------
    FlightMap {
        id: flightMap
        anchors.fill: parent
        mapName: "CompanyTacticalMap"
        allowGCSLocationCenter: true
        allowVehicleLocationCenter: root.followVehicle

        FacilityAirspaceLayer {
            mapObject: flightMap
        }

        OpenSkyAircraftLayer {
        }

        onCenterChanged: {
            if (flightMap.center && flightMap.center.isValid) {
                OpenSkyData.setMapCenter(flightMap.center.latitude, flightMap.center.longitude)
            }
        }

        // Suspend follow mode when operator manually pans the map
        onMapPanStart: {
            root.followVehicle = false
        }

        // --------------------------------------------------------------------
        // Continuous Vehicle Follow
        // --------------------------------------------------------------------
        Connections {
            target: root._activeVehicle
            function onCoordinateChanged() {
                if (root.followVehicle && root._hasValidCoord) {
                    flightMap.center = root._activeVehicle.coordinate
                }
            }
        }

        // --------------------------------------------------------------------
        // Uploaded Mission Reference Grid / Path (White, Read-Only Reference)
        // --------------------------------------------------------------------
        MapItemView {
            id: missionReferenceGridView
            model: (root.showMissionReferenceGrid && flyPlanController && flyPlanController.missionController)
                ? flyPlanController.missionController.simpleFlightPathSegments
                : null
            delegate: MapPolyline {
                id: refSegment
                required property var object
                line.width: 2.0
                line.color: "#FFFFFF"
                opacity: 0.85
                z: QGroundControl.zOrderWaypointLines
                path: (refSegment.object && refSegment.object.coordinate1 && refSegment.object.coordinate1.isValid
                       && refSegment.object.coordinate2 && refSegment.object.coordinate2.isValid)
                    ? [refSegment.object.coordinate1, refSegment.object.coordinate2]
                    : []
            }
        }

        // --------------------------------------------------------------------
        // Flight Trajectory Polyline
        // --------------------------------------------------------------------
        MapPolyline {
            id: trajectoryPolyline
            line.width: 2.5
            line.color: CompanyTheme.primary
            z: QGroundControl.zOrderTrajectoryLines

            Connections {
                target: QGroundControl.multiVehicleManager
                function onActiveVehicleChanged(activeVehicle) {
                    trajectoryPolyline.path = (root._hasVehicle && root._activeVehicle.trajectoryPoints) ? root._activeVehicle.trajectoryPoints.list() : []
                }
            }

            Connections {
                target: (root._hasVehicle && root._activeVehicle.trajectoryPoints) ? root._activeVehicle.trajectoryPoints : null
                function onPointAdded(coordinate) {
                    trajectoryPolyline.addCoordinate(coordinate)
                }
                function onUpdateLastPoint(coordinate) {
                    if (trajectoryPolyline.pathLength() > 0) {
                        trajectoryPolyline.replaceCoordinate(trajectoryPolyline.pathLength() - 1, coordinate)
                    } else {
                        trajectoryPolyline.addCoordinate(coordinate)
                    }
                }
                function onPointsCleared() {
                    trajectoryPolyline.path = []
                }
            }

            Component.onCompleted: {
                if (root._hasVehicle && root._activeVehicle.trajectoryPoints) {
                    trajectoryPolyline.path = root._activeVehicle.trajectoryPoints.list()
                }
            }
        }

        // --------------------------------------------------------------------
        // Vehicle Map Items (Multi-Vehicle Supported)
        // --------------------------------------------------------------------
        MapItemView {
            model: QGroundControl.multiVehicleManager.vehicles
            delegate: VehicleMapItem {
                id: vehicleMarker
                required property var object

                vehicle: vehicleMarker.object
                coordinate: vehicleMarker.object.coordinate
                map: flightMap
                size: ScreenTools.defaultFontPixelHeight * 2.8
                z: QGroundControl.zOrderVehicles
            }
        }

        // --------------------------------------------------------------------
        // Home Position Marker
        // --------------------------------------------------------------------
        MapQuickItem {
            id: homeMarker
            coordinate: root._hasHomeCoord ? root._homeCoord : QtPositioning.coordinate()
            visible: root._hasHomeCoord
            z: QGroundControl.zOrderMapItems
            anchorPoint.x: homeIconContainer.width / 2
            anchorPoint.y: homeIconContainer.height / 2

            sourceItem: Item {
                id: homeIconContainer
                width: 32
                height: 32

                Rectangle {
                    anchors.centerIn: parent
                    width: 26
                    height: 26
                    radius: 13
                    color: Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.25)
                    border.color: CompanyTheme.warning
                    border.width: 1.5
                }

                Image {
                    anchors.centerIn: parent
                    source: "/qmlimages/MapHome.svg"
                    width: 16
                    height: 16
                    sourceSize.width: 16
                    sourceSize.height: 16
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                }
            }
        }

        // --------------------------------------------------------------------
        // Camera Ground FOV Footprint Polygon (True 4-Corner 3D Ray Projection)
        // --------------------------------------------------------------------
        readonly property real _camAltM: Math.max(5.0, (root._hasVehicle && !isNaN(CompanyTelemetry.altitudeRelative) && CompanyTelemetry.altitudeRelative > 1.0) ? CompanyTelemetry.altitudeRelative : 25.0)
        readonly property real _camPitchDeg: {
            var p = Number(CompanyTelemetry.gimbalPitch)
            if (!isFinite(p)) return -35.0
            // Clamp to [-90, -5] so near-horizontal pitch still projects a bounded ground frustum
            return Math.max(-90.0, Math.min(-5.0, p < -1.0 ? p : -25.0))
        }
        readonly property real _camRollDeg: isFinite(Number(CompanyTelemetry.gimbalRoll)) ? Number(CompanyTelemetry.gimbalRoll) : 0.0
        readonly property real _camPitchRad: Math.abs(_camPitchDeg) * Math.PI / 180.0
        readonly property real _camYawDeg: ((CompanyTelemetry.heading || 0) + (CompanyTelemetry.gimbalBodyYaw || 0) + 360.0) % 360.0
        readonly property real _camHfovDeg: {
            if (CompanyTelemetry.hasRgbHfov && CompanyTelemetry.rgbHfov > 1.0) return CompanyTelemetry.rgbHfov
            var z = (typeof companyPayload !== "undefined" && companyPayload && companyPayload.zoom > 0.1) ? companyPayload.zoom : 1.0
            var isIr = (typeof companyPayload !== "undefined" && companyPayload && companyPayload.activeSensor && companyPayload.activeSensor.toUpperCase().indexOf("IR") !== -1)
            return Math.max(2.0, Math.min(140.0, (isIr ? 24.0 : 67.4) / z))
        }
        readonly property real _camVfovDeg: {
            var isIr = (typeof companyPayload !== "undefined" && companyPayload && companyPayload.activeSensor && companyPayload.activeSensor.toUpperCase().indexOf("IR") !== -1)
            var aspect = isIr ? (4.0 / 3.0) : (16.0 / 9.0)
            var tanH = Math.tan((_camHfovDeg * 0.5) * Math.PI / 180.0)
            return 2.0 * Math.atan(tanH / aspect) * (180.0 / Math.PI)
        }
        readonly property real _camGroundDistM: Math.min(1500.0, _camAltM / Math.tan(_camPitchRad))
        readonly property var _mtiCoord: {
            if (CompanyTelemetry.targetGeoValid) return CompanyTelemetry.targetGeoCoord
            if (!root._hasVehicle || !root._hasValidCoord) return QtPositioning.coordinate()
            var rangeM = CompanyTelemetry.hasLrfDistance
                ? (CompanyTelemetry.lrfDistance * Math.cos(flightMap._camPitchRad))
                : flightMap._camGroundDistM
            return root._vehicleCoord.atDistanceAndAzimuth(Math.min(2000.0, Math.max(5.0, rangeM)), flightMap._camYawDeg)
        }

        // Project 4 frustum corner rays (TL, TR, BR, BL) through Rz(yaw)*Ry(pitch)*Rx(roll) onto ground plane z = H
        readonly property var _camFootprintCorners: {
            if (!root._hasVehicle || !root._hasValidCoord) return []
            var d2r = Math.PI / 180.0
            var H = flightMap._camAltM
            var roll = flightMap._camRollDeg * d2r
            var pitch = flightMap._camPitchDeg * d2r   // negative = camera pitched down
            var yaw = flightMap._camYawDeg * d2r

            var cr = Math.cos(roll),  sr = Math.sin(roll)
            var cp = Math.cos(pitch), sp = Math.sin(pitch)
            var cy = Math.cos(yaw),   sy = Math.sin(yaw)

            var tanH = Math.tan(flightMap._camHfovDeg * 0.5 * d2r)
            var tanV = Math.tan(flightMap._camVfovDeg * 0.5 * d2r)
            var maxRangeM = 1800.0

            // Camera-frame corners: x=forward(1), y=right(±tanH), z=down(±tanV)
            var cornerRays = [
                [1.0, -tanH, -tanV], // Top-Left (far left)
                [1.0,  tanH, -tanV], // Top-Right (far right)
                [1.0,  tanH,  tanV], // Bottom-Right (near right)
                [1.0, -tanH,  tanV]  // Bottom-Left (near left)
            ]

            var coords = []
            for (var i = 0; i < cornerRays.length; ++i) {
                var cx = cornerRays[i][0]
                var cy0 = cornerRays[i][1]
                var cz0 = cornerRays[i][2]

                // Rx(roll)
                var x1 = cx
                var y1 = cr * cy0 - sr * cz0
                var z1 = sr * cy0 + cr * cz0

                // Ry(pitch)
                var x2 = cp * x1 + sp * z1
                var y2 = y1
                var z2 = -sp * x1 + cp * z1

                // Rz(yaw) -> World NED (N, E, D)
                var rN = cy * x2 - sy * y2
                var rE = sy * x2 + cy * y2
                var rD = z2

                var dN = 0.0
                var dE = 0.0
                if (rD > 0.02) {
                    var t = H / rD
                    dN = t * rN
                    dE = t * rE
                    var dist = Math.hypot(dN, dE)
                    if (dist > maxRangeM) {
                        var s = maxRangeM / dist
                        dN *= s
                        dE *= s
                    }
                } else {
                    // Ray above horizon: project to horizon clamp along ray azimuth
                    var horiz = Math.hypot(rN, rE)
                    if (horiz > 1e-6) {
                        dN = (rN / horiz) * maxRangeM
                        dE = (rE / horiz) * maxRangeM
                    }
                }

                var groundDist = Math.hypot(dN, dE)
                var bearingDeg = ((Math.atan2(dE, dN) * 180.0 / Math.PI) + 360.0) % 360.0
                coords.push(root._vehicleCoord.atDistanceAndAzimuth(groundDist, bearingDeg))
            }
            return coords
        }

        // Ground FOV Footprint Quadrilateral
        MapPolygon {
            id: cameraFovPolygon
            visible: root._hasVehicle && root._hasValidCoord && flightMap._camFootprintCorners.length === 4
            z: QGroundControl.zOrderMapItems
            color: Qt.rgba(0.0, 0.85, 1.0, 0.16)
            border.color: CompanyTheme.primary
            border.width: 2.0
            path: flightMap._camFootprintCorners
        }

        // Frustum sightlines from drone to far-left and far-right ground corners
        MapPolyline {
            id: cameraFovSightlines
            visible: cameraFovPolygon.visible
            z: QGroundControl.zOrderMapItems
            line.color: Qt.rgba(0.0, 0.85, 1.0, 0.45)
            line.width: 1.2
            path: flightMap._camFootprintCorners.length === 4
                  ? [flightMap._camFootprintCorners[0], root._vehicleCoord, flightMap._camFootprintCorners[1]]
                  : []
        }

        // Auto-detected Sea Splash Geo-Location Pins
        MapItemView {
            model: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.splashEvents : []
            delegate: MapQuickItem {
                id: splashMapPin
                required property var modelData
                coordinate: QtPositioning.coordinate(modelData.latitude || 0, modelData.longitude || 0)
                visible: Boolean(modelData.hasGeo)
                z: QGroundControl.zOrderMapItems + 3
                anchorPoint.x: splashPinCol.width / 2
                anchorPoint.y: splashPinCol.height

                sourceItem: Column {
                    id: splashPinCol
                    spacing: 2

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: 22
                        width: splashPinTxt.implicitWidth + 12
                        radius: 4
                        color: Qt.rgba(0.05, 0.45, 0.58, 0.94)
                        border.color: "#38BDF8"
                        border.width: 1

                        Text {
                            id: splashPinTxt
                            anchors.centerIn: parent
                            text: (splashMapPin.modelData.simulated ? qsTr("TEST ") : "") + qsTr("SPLASH #%1 • %2, %3")
                                .arg(splashMapPin.modelData.id || 1)
                                .arg((splashMapPin.modelData.approximate ? "~" : "") + Number(splashMapPin.modelData.latitude || 0).toFixed(5))
                                .arg(Number(splashMapPin.modelData.longitude || 0).toFixed(5))
                            color: "#FFFFFF"
                            font.pointSize: 7
                            font.bold: true
                            font.family: CompanyTheme.fontMono
                        }
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 14
                        height: 14
                        radius: 7
                        color: "#0EA5E9"
                        border.color: "#FFFFFF"
                        border.width: 2
                    }
                }
            }
        }

        // Pinned VIO Target Geo-Location Marker
        MapQuickItem {
            id: pinnedTargetMarker
            coordinate: CompanyTelemetry.pinnedTargetCoord
            visible: CompanyTelemetry.pinnedTargetCoord && CompanyTelemetry.pinnedTargetCoord.isValid
            z: QGroundControl.zOrderMapItems + 2
            anchorPoint.x: pinnedTargetBadge.width / 2
            anchorPoint.y: pinnedTargetBadge.height

            sourceItem: Column {
                id: pinnedTargetBadge
                spacing: 2

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 22
                    width: pinLabelTxt.implicitWidth + 14
                    radius: 4
                    color: Qt.rgba(0.75, 0.12, 0.12, 0.92)
                    border.color: "#FCA5A5"
                    border.width: 1

                    Text {
                        id: pinLabelTxt
                        anchors.centerIn: parent
                        text: qsTr("TGT PIN: %1").arg(CompanyTelemetry.pinnedTargetLabel)
                        color: "#FFFFFF"
                        font.pointSize: 7
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 12
                    height: 12
                    radius: 6
                    color: "#EF4444"
                    border.color: "#FFFFFF"
                    border.width: 2
                }
            }
        }

        MapQuickItem {
            id: mtiTargetMarker
            coordinate: flightMap._mtiCoord
            visible: root._hasVehicle && root._hasValidCoord && flightMap._mtiCoord.isValid
            z: QGroundControl.zOrderMapItems + 1
            anchorPoint.x: mtiContainer.width / 2
            anchorPoint.y: mtiContainer.height / 2

            sourceItem: Item {
                id: mtiContainer
                width: 96
                height: 44

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    width: 18
                    height: 18
                    radius: 2
                    rotation: 45
                    color: Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.25)
                    border.color: CompanyTheme.danger
                    border.width: 2
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    height: 16
                    implicitWidth: mtiLabel.implicitWidth + 10
                    radius: 3
                    color: Qt.rgba(0, 0, 0, 0.75)
                    border.color: CompanyTheme.danger
                    border.width: 1

                    Text {
                        id: mtiLabel
                        anchors.centerIn: parent
                        text: CompanyTelemetry.hasLrfDistance ? ("MTI " + CompanyTelemetry.lrfDistanceStr) : qsTr("MTI TARGET")
                        color: "#FFFFFF"
                        font.pointSize: 7
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // Smart Return-to-Home Battery Range Ring
        // Dynamic circular range boundary based on live battery discharge & endurance
        // --------------------------------------------------------------------
        MapCircle {
            id: rthBatteryRangeRing
            center: root._hasHomeCoord ? root._homeCoord : (root._hasValidCoord ? root._vehicleCoord : QtPositioning.coordinate())
            radius: root._rthMaxRadiusMeters
            visible: root._hasVehicle && (root._hasHomeCoord || root._hasValidCoord) && root._rthMaxRadiusMeters > 0
            color: {
                if (root._isBeyondRthRadius || CompanyTelemetry.isCriticalEndurance) {
                    return Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.12)
                }
                if (CompanyTelemetry.isLowEndurance) {
                    return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.08)
                }
                return Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.05)
            }
            border.color: {
                if (root._isBeyondRthRadius || CompanyTelemetry.isCriticalEndurance) {
                    return CompanyTheme.danger
                }
                if (CompanyTelemetry.isLowEndurance) {
                    return CompanyTheme.warning
                }
                return CompanyTheme.primary
            }
            border.width: 1.5
            opacity: 0.85
        }

        // --------------------------------------------------------------------
        // Automatic Safety GeoFence Ring (Settings -> Safety)
        // Centered on the drone's position (or home/map center when disconnected)
        // --------------------------------------------------------------------
        MapCircle {
            id: safetyGeoFenceRing
            readonly property var _net: (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : null
            readonly property var _fenceCenter: root._hasValidCoord ? root._vehicleCoord : (root._hasHomeCoord ? root._homeCoord : flightMap.center)
            readonly property double _distFromHome: (root._hasHomeCoord && root._hasValidCoord) ? root._homeCoord.distanceTo(root._vehicleCoord) : 0.0
            readonly property bool _breached: _net !== null && _net.geoFenceEnabled && root._hasHomeCoord && root._hasValidCoord && _distFromHome > _net.geoFenceRadiusM
            center: _fenceCenter
            radius: _net ? _net.geoFenceRadiusM : 500.0
            visible: _net !== null && _net.geoFenceEnabled && _fenceCenter && _fenceCenter.isValid && radius >= 10.0
            color: _breached ? Qt.rgba(0.94, 0.27, 0.27, 0.14) : Qt.rgba(0.98, 0.45, 0.09, 0.07)
            border.color: _breached ? "#ef4444" : "#f97316"
            border.width: _breached ? 3.0 : 2.2
            opacity: 0.92

            on_BreachedChanged: {
                if (_breached) {
                    CompanyTelemetry.say(qsTr("Warning, GeoFence breached"))
                    if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger && CompanyCsvLogger.logEvent) {
                        CompanyCsvLogger.logEvent(
                            "GEOFENCE_BREACH",
                            qsTr("Distance %1 m exceeded GeoFence limit %2 m")
                                .arg(Math.round(_distFromHome))
                                .arg(Math.round(_net ? _net.geoFenceRadiusM : 0))
                        )
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // GeoFence & Restricted Airspace Breach Warning Banners (Top-Center)
    // ------------------------------------------------------------------------
    Column {
        id: safetyAlertStack
        anchors.top: parent.top
        anchors.topMargin: 60
        anchors.horizontalCenter: parent.horizontalCenter
        z: 30
        spacing: 6

        readonly property var _airspaceZone: (root._hasValidCoord && FacilityAirspaceData.features.length > 0)
            ? FacilityAirspaceData.zoneAtCoordinate(root._vehicleCoord.latitude, root._vehicleCoord.longitude)
            : ({ zoneType: "green", facilityName: "" })
        readonly property bool _inRestrictedAirspace: _airspaceZone && _airspaceZone.zoneType !== "green" && _airspaceZone.zoneType !== "unknown"
        readonly property string _airspaceKey: _inRestrictedAirspace ? (_airspaceZone.zoneType + "|" + (_airspaceZone.facilityName || "")) : ""

        function _formatAirspaceZone(zt) {
            if (zt === "red") return qsTr("RED ZONE")
            if (zt === "innerYellow") return qsTr("INNER YELLOW ZONE")
            if (zt === "outerYellow") return qsTr("OUTER YELLOW ZONE")
            if (zt === "approach") return qsTr("APPROACH ZONE")
            if (zt === "boundary") return qsTr("BOUNDARY ZONE")
            return qsTr("RESTRICTED ZONE")
        }

        on_AirspaceKeyChanged: {
            if (_inRestrictedAirspace) {
                var label = _formatAirspaceZone(_airspaceZone.zoneType)
                var fac = (_airspaceZone.facilityName && _airspaceZone.facilityName.length > 0) ? (" (" + _airspaceZone.facilityName + ")") : ""
                CompanyTelemetry.say(qsTr("Warning, you have entered a restricted airspace zone"))
                if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger && CompanyCsvLogger.logEvent) {
                    CompanyCsvLogger.logEvent("AIRSPACE_ZONE_ENTRY", qsTr("Entered %1%2").arg(label).arg(fac))
                }
            }
        }

        Rectangle {
            id: geoFenceBreachBanner
            anchors.horizontalCenter: parent.horizontalCenter
            visible: safetyGeoFenceRing._breached
            radius: CompanyTheme.radiusSm
            color: "#dc2626"
            border.color: "#fecaca"
            border.width: 1.5
            implicitWidth: geoFenceBreachRow.implicitWidth + 28
            implicitHeight: 36

            RowLayout {
                id: geoFenceBreachRow
                anchors.centerIn: parent
                spacing: 8

                IconVector {
                    name: "shield"
                    size: 16
                    color: "#ffffff"
                }
                Text {
                    text: qsTr("GEOFENCE BREACHED  ·  %1 m / %2 m")
                          .arg(Math.round(safetyGeoFenceRing._distFromHome))
                          .arg(Math.round(safetyGeoFenceRing._net ? safetyGeoFenceRing._net.geoFenceRadiusM : 0))
                    color: "#ffffff"
                    font.pointSize: CompanyTheme.fontBody
                    font.bold: true
                }
            }
        }

        Rectangle {
            id: airspaceBreachBanner
            anchors.horizontalCenter: parent.horizontalCenter
            visible: safetyAlertStack._inRestrictedAirspace
            radius: CompanyTheme.radiusSm
            color: (safetyAlertStack._airspaceZone && safetyAlertStack._airspaceZone.zoneType === "red") ? "#dc2626" : "#d97706"
            border.color: (safetyAlertStack._airspaceZone && safetyAlertStack._airspaceZone.zoneType === "red") ? "#fecaca" : "#fde68a"
            border.width: 1.5
            implicitWidth: airspaceBreachRow.implicitWidth + 28
            implicitHeight: 36

            RowLayout {
                id: airspaceBreachRow
                anchors.centerIn: parent
                spacing: 8

                IconVector {
                    name: "alert-triangle"
                    size: 16
                    color: "#ffffff"
                }
                Text {
                    text: {
                        var z = safetyAlertStack._airspaceZone
                        var label = safetyAlertStack._formatAirspaceZone(z ? z.zoneType : "")
                        var fac = (z && z.facilityName && z.facilityName.length > 0) ? (" · " + z.facilityName) : ""
                        return qsTr("ALERT: YOU ARE ENTERING AIRSPACE ZONE · %1%2").arg(label).arg(fac)
                    }
                    color: "#ffffff"
                    font.pointSize: CompanyTheme.fontBody
                    font.bold: true
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // Dynamic Map Scale (Metric & Imperial)
    // ------------------------------------------------------------------------
    MapScale {
        id: mapScale
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.bottomMargin: 52
        mapControl: flightMap
        z: 10

        WheelBlocker { }
    }

    // ------------------------------------------------------------------------
    // Top-Left Floating Tactical Telemetry HUD Card (Compact Modern Dark)
    // ------------------------------------------------------------------------
    Rectangle {
        id: telemetryCard
        property bool collapsed: false
        anchors.top: parent.top
        anchors.topMargin: 60
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        z: 10
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.borderCard
        border.width: 1
        implicitWidth: (collapsed ? telemetryCollapsedRow.implicitWidth : telemetryLayout.implicitWidth) + CompanyTheme.spacingMd * 2
        implicitHeight: (collapsed ? telemetryCollapsedRow.implicitHeight : telemetryLayout.implicitHeight) + CompanyTheme.spacingSm * 2
        clip: true

        WheelBlocker { }

        // Minimized Pill
        RowLayout {
            id: telemetryCollapsedRow
            anchors.centerIn: parent
            visible: telemetryCard.collapsed
            spacing: 6

            Rectangle {
                Layout.preferredWidth: 6
                Layout.preferredHeight: 6
                radius: 3
                color: root._hasVehicle ? (root._isArmed ? CompanyTheme.danger : CompanyTheme.success) : CompanyTheme.warning
            }
            Text {
                text: root._hasVehicle ? qsTr("UAS #%1").arg(root._activeVehicle.id) : qsTr("UAS #1")
                color: CompanyTheme.textPrimary
                font.pointSize: CompanyTheme.fontSmall
                font.bold: true
            }
            Text {
                text: root._isArmed ? qsTr("ARMED") : qsTr("DISARMED")
                color: root._isArmed ? CompanyTheme.danger : CompanyTheme.warning
                font.pointSize: CompanyTheme.fontTiny
                font.bold: true
            }
            Text {
                text: "+"
                color: CompanyTheme.textSecondary
                font.pointSize: 10
                font.bold: true
            }
        }

        MouseArea {
            anchors.fill: parent
            visible: telemetryCard.collapsed
            cursorShape: Qt.PointingHandCursor
            onClicked: telemetryCard.collapsed = false
        }

        ColumnLayout {
            id: telemetryLayout
            anchors.centerIn: parent
            visible: !telemetryCard.collapsed
            spacing: 4

            // Row 1: UAS #1 | DISARMED | MODE | Minimize
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: root._hasVehicle ? (root._isArmed ? CompanyTheme.danger : CompanyTheme.success) : CompanyTheme.warning
                }

                Text {
                    text: root._hasVehicle ? qsTr("UAS #%1").arg(root._activeVehicle.id) : qsTr("UAS #1")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                Text {
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontSmall
                }

                Text {
                    text: root._isArmed ? qsTr("ARMED") : qsTr("DISARMED")
                    color: root._isArmed ? CompanyTheme.danger : CompanyTheme.warning
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                }

                Text {
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontSmall
                }

                Text {
                    text: {
                        if (!root._hasVehicle) return "CUSTOM: 0x0"
                        return root._flightMode !== "" ? root._flightMode.toUpperCase() : "CUSTOM: 0x0"
                    }
                    color: CompanyTheme.primary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    width: 18
                    height: 18
                    radius: 3
                    color: telMinMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "—"
                        color: CompanyTheme.textSecondary
                        font.pointSize: 8
                        font.bold: true
                    }
                    MouseArea {
                        id: telMinMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: telemetryCard.collapsed = true
                    }
                }
            }

            // Row 2: ALT 0.0m | GS 0.0m/s | HDG 0°
            RowLayout {
                spacing: 8

                Text {
                    text: "ALT " + (root._hasVehicle ? CompanyTelemetry.altitudeRelativeStr : "0.0m")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }

                Text {
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                }

                Text {
                    text: "GS " + (root._hasVehicle ? CompanyTelemetry.groundSpeedStr : "0.0m/s")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }

                Text {
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                }

                Text {
                    text: "HDG " + (root._hasVehicle ? CompanyTelemetry.headingStr : "0°")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            // Row 3: GNSS Fix, Satellites, Battery & Home Distance / RTH Range
            RowLayout {
                spacing: 8
                visible: root._hasVehicle

                Text {
                    text: CompanyTelemetry.gpsFixType + " • " + CompanyTelemetry.gpsSatellites + " Sats"
                    color: CompanyTelemetry.isRtkFixed ? CompanyTheme.info : (CompanyTelemetry.gpsLock >= 3 ? CompanyTheme.textSecondary : CompanyTheme.warning)
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }

                Text {
                    visible: CompanyTelemetry.hasBattery
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                }

                Text {
                    visible: CompanyTelemetry.hasBattery
                    text: "BAT " + CompanyTelemetry.batteryPercentStr + " (" + CompanyTelemetry.batteryVoltageStr + ")"
                    color: (CompanyTelemetry.batteryPercent <= 20) ? CompanyTheme.danger : (CompanyTelemetry.batteryPercent <= 35 ? CompanyTheme.warning : CompanyTheme.success)
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }

                Text {
                    visible: root._hasHomeCoord && root._hasValidCoord
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                }

                Text {
                    visible: root._hasHomeCoord && root._hasValidCoord
                    readonly property real homeDistM: (root._hasHomeCoord && root._hasValidCoord) ? root._vehicleCoord.distanceTo(root._homeCoord) : 0
                    text: "HOME " + (homeDistM >= 1000 ? (homeDistM / 1000.0).toFixed(2) + "km" : Math.round(homeDistM) + "m")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                }

                Text {
                    visible: root._rthMaxRadiusMeters > 0
                    text: "•"
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                }

                Text {
                    visible: root._rthMaxRadiusMeters > 0
                    text: "RTH R: " + (root._rthMaxRadiusMeters >= 1000 ? (root._rthMaxRadiusMeters / 1000.0).toFixed(1) + "km" : Math.round(root._rthMaxRadiusMeters) + "m")
                    color: root._isBeyondRthRadius ? CompanyTheme.danger : (CompanyTelemetry.isLowEndurance ? CompanyTheme.warning : CompanyTheme.primary)
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // Active Splash / Target Pin Quick Controls (Jump to Pin / Clear Pins)
    // ------------------------------------------------------------------------
    Rectangle {
        id: mapPinsActionBar
        readonly property var  _splashPins: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.splashEvents.filter(function(s) { return s.hasGeo }) : []
        readonly property bool _hasSplash: _splashPins.length > 0
        readonly property bool _hasTgtPin: CompanyTelemetry.pinnedTargetCoord && CompanyTelemetry.pinnedTargetCoord.isValid
        visible: _hasSplash || _hasTgtPin
        anchors.top: rthBreachWarning.visible ? rthBreachWarning.bottom : telemetryCard.bottom
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.topMargin: 6
        z: 11
        height: 28
        width: pinBarRow.implicitWidth + 16
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: _hasSplash ? "#38BDF8" : "#FCA5A5"
        border.width: 1

        RowLayout {
            id: pinBarRow
            anchors.centerIn: parent
            spacing: 8

            Text {
                text: mapPinsActionBar._hasSplash
                    ? qsTr("SPLASH PIN (%1)").arg(mapPinsActionBar._splashPins.length)
                    : qsTr("TARGET PIN ACTIVE")
                color: mapPinsActionBar._hasSplash ? "#38BDF8" : "#FCA5A5"
                font.pointSize: CompanyTheme.fontTiny
                font.bold: true
                font.family: CompanyTheme.fontMono
            }

            Rectangle {
                height: 20
                implicitWidth: jumpPinTxt.implicitWidth + 12
                radius: 4
                color: CompanyTheme.primary
                Text { id: jumpPinTxt; anchors.centerIn: parent; text: qsTr("Jump to Pin"); color: "#FFFFFF"; font.pointSize: 7; font.bold: true }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (mapPinsActionBar._hasSplash) {
                            var s = mapPinsActionBar._splashPins[0]
                            flightMap.center = QtPositioning.coordinate(s.latitude, s.longitude)
                            flightMap.zoomLevel = Math.max(flightMap.zoomLevel, 17)
                        } else if (mapPinsActionBar._hasTgtPin) {
                            flightMap.center = CompanyTelemetry.pinnedTargetCoord
                            flightMap.zoomLevel = Math.max(flightMap.zoomLevel, 17)
                        }
                    }
                }
            }

            Rectangle {
                height: 20
                implicitWidth: clearPinsTxt.implicitWidth + 10
                radius: 4
                color: CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                Text { id: clearPinsTxt; anchors.centerIn: parent; text: qsTr("Clear"); color: CompanyTheme.textSecondary; font.pointSize: 7; font.bold: true }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) {
                            SeaSplashDetector.clearSplashEvents()
                        }
                        CompanyTelemetry.clearPinnedTarget()
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // RTH Battery Boundary Breach Alert Pill
    // ------------------------------------------------------------------------
    Rectangle {
        id: rthBreachWarning
        anchors.top: telemetryCard.bottom
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.topMargin: 6
        z: 11
        visible: root._isBeyondRthRadius
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.danger
        border.width: 1.5
        implicitWidth: rthBreachLayout.implicitWidth + 24
        implicitHeight: 32

        WheelBlocker { }

        RowLayout {
            id: rthBreachLayout
            anchors.centerIn: parent
            spacing: 8

            IconVector {
                name: "alert-triangle"
                size: 14
                color: CompanyTheme.danger
            }

            Text {
                text: qsTr("RTH WARNING: Outside Safe Battery Return Radius! Return Home Now.")
                color: CompanyTheme.danger
                font.pointSize: CompanyTheme.fontTiny
                font.bold: true
            }
        }
    }

    // ------------------------------------------------------------------------
    // Top-Left Floating Clean Connection / GPS Status Notification
    // ------------------------------------------------------------------------
    Rectangle {
        id: connectionStatusNotification
        anchors.top: root._isBeyondRthRadius ? rthBreachWarning.bottom : telemetryCard.bottom
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.topMargin: 6
        z: 10
        visible: root._hasVehicle && !root._hasValidCoord
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.borderCard
        border.width: 1
        implicitWidth: notifLayout.implicitWidth + CompanyTheme.spacingMd * 2
        implicitHeight: notifLayout.implicitHeight + 10

        WheelBlocker { }

        RowLayout {
            id: notifLayout
            anchors.centerIn: parent
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 6
                Layout.preferredHeight: 6
                radius: 3
                color: root._hasVehicle ? CompanyTheme.warning : CompanyTheme.secondaryBlue
            }

            ColumnLayout {
                spacing: 1
                Text {
                    text: root._hasVehicle ? qsTr("GPS: %1 Sats (No Fix)").arg(CompanyTelemetry.gpsCountStr) : qsTr("No Vehicle Connected")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }
                Text {
                    text: root._hasVehicle ? qsTr("Acquiring 3D satellite navigation lock") : qsTr("Connect telemetry link or USB to start")
                    color: CompanyTheme.textMuted
                    font.pointSize: 8
                }
            }
        }
    }


    // ------------------------------------------------------------------------
    // Top-Right Map Layer Mode Selector (Street / Satellite / Hybrid)
    // ------------------------------------------------------------------------
    Rectangle {
        id: mapTypePill
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: CompanyTheme.spacingMd
        z: 10
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.borderCard
        border.width: 1
        implicitHeight: 28
        implicitWidth: mapTypeLayout.implicitWidth + 8

        WheelBlocker { }

        RowLayout {
            id: mapTypeLayout
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: [
                    { label: "Street",    typeName: "Street" },
                    { label: "Satellite", typeName: "Satellite" },
                    { label: "Hybrid",    typeName: "Hybrid" }
                ]

                delegate: Rectangle {
                    id: typeBtn
                    required property var modelData
                    required property int index

                    Layout.preferredWidth: 54
                    Layout.preferredHeight: 22
                    radius: CompanyTheme.radiusSm
                    color: {
                        var currentType = QGroundControl.settingsManager.flightMapSettings.mapType.rawValue
                        if (currentType.indexOf(typeBtn.modelData.typeName) >= 0) {
                            return CompanyTheme.primaryDim
                        }
                        return typeBtnMouseArea.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                    }

                    Text {
                        anchors.centerIn: parent
                        text: typeBtn.modelData.label
                        color: {
                            var currentType = QGroundControl.settingsManager.flightMapSettings.mapType.rawValue
                            if (currentType.indexOf(typeBtn.modelData.typeName) >= 0) {
                                return CompanyTheme.primary
                            }
                            return CompanyTheme.textSecondary
                        }
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }

                    MouseArea {
                        id: typeBtnMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var mgr = QGroundControl.mapEngineManager
                            var providerFact = QGroundControl.settingsManager.flightMapSettings.mapProvider
                            var typeFact = QGroundControl.settingsManager.flightMapSettings.mapType
                            if (providerFact.rawValue !== "Google") {
                                providerFact.rawValue = "Google"
                            }
                            var types = mgr.mapTypeList("Google")
                            for (var i = 0; i < types.length; i++) {
                                if (types[i].indexOf(typeBtn.modelData.typeName) >= 0) {
                                    typeFact.rawValue = types[i]
                                    return
                                }
                            }
                            if (types.length > 0) {
                                typeFact.rawValue = types[0]
                            }
                        }
                    }
                }
            }
        }
    }

    AirspaceZonesControl {
        anchors.top: mapTypePill.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        anchors.right: parent.right
        anchors.rightMargin: CompanyTheme.spacingMd
        z: 12
    }

    // ------------------------------------------------------------------------
    // Bottom-Right Tactical Navigation Tool Rail
    // ------------------------------------------------------------------------
    Rectangle {
        id: toolRail
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: CompanyTheme.spacingMd
        // Clears the bottom telemetry strip plus DashboardView's GIMBAL and MISSION buttons stacked above it
        anchors.bottomMargin: 170
        z: 10
        radius: 12
        color: CompanyTheme.bgGlass
        width: 38
        implicitHeight: toolRailColumn.implicitHeight + 12

        property string hoveredTooltip: ""
        property real hoveredTooltipY: 0

        function animateZoom(targetZoom) {
            smoothZoomAnim.stop()
            smoothZoomAnim.to = Math.max(flightMap.minimumZoomLevel, Math.min(flightMap.maximumZoomLevel, targetZoom))
            smoothZoomAnim.start()
        }

        NumberAnimation {
            id: smoothZoomAnim
            target: flightMap
            property: "zoomLevel"
            duration: 180
            easing.type: Easing.OutCubic
        }

        Rectangle {
            id: mapRailTooltip
            visible: parent.hoveredTooltip.length > 0
            anchors.right: parent.left
            anchors.rightMargin: 8
            y: parent.hoveredTooltipY
            width: tooltipLabel.implicitWidth + 16
            height: 24
            radius: 6
            color: CompanyTheme.bgOverlayDark
            border.color: CompanyTheme.borderCard
            border.width: 1
            opacity: visible ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 120 } }

            Text {
                id: tooltipLabel
                anchors.centerIn: parent
                text: parent.parent.hoveredTooltip
                color: CompanyTheme.textPrimary
                font.pointSize: 8
                font.bold: true
            }
        }

        WheelBlocker { }

        ColumnLayout {
            id: toolRailColumn
            anchors.centerIn: parent
            spacing: 6

            // Button 1: Zoom In (+)
            Rectangle {
                id: zoomInBtn
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm
                color: zoomInMouseArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                border.color: zoomInMouseArea.containsMouse ? CompanyTheme.primary : CompanyTheme.borderCard
                border.width: 1
                scale: zoomInMouseArea.pressed ? 0.88 : (zoomInMouseArea.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                Text {
                    anchors.centerIn: parent
                    text: "+"
                    color: CompanyTheme.textPrimary
                    font.pointSize: 15
                    font.bold: true
                }

                MouseArea {
                    id: zoomInMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        toolRail.hoveredTooltip = containsMouse ? qsTr("Zoom In") : ""
                        toolRail.hoveredTooltipY = zoomInBtn.y + 8
                    }
                    onClicked: {
                        toolRail.animateZoom(flightMap.zoomLevel + 1)
                    }
                }
            }

            // Button 2: Zoom Out (-)
            Rectangle {
                id: zoomOutBtn
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm
                color: zoomOutMouseArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                border.color: zoomOutMouseArea.containsMouse ? CompanyTheme.primary : CompanyTheme.borderCard
                border.width: 1
                scale: zoomOutMouseArea.pressed ? 0.88 : (zoomOutMouseArea.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                Text {
                    anchors.centerIn: parent
                    text: "−"
                    color: CompanyTheme.textPrimary
                    font.pointSize: 15
                    font.bold: true
                }

                MouseArea {
                    id: zoomOutMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        toolRail.hoveredTooltip = containsMouse ? qsTr("Zoom Out") : ""
                        toolRail.hoveredTooltipY = zoomOutBtn.y + 8
                    }
                    onClicked: {
                        toolRail.animateZoom(flightMap.zoomLevel - 1)
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 1
                Layout.alignment: Qt.AlignHCenter
                color: CompanyTheme.borderCard
            }

            // Button 3: Center on Drone / Follow Vehicle
            Rectangle {
                id: centerVehicleBtn
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm
                color: (root.followVehicle && root._hasValidCoord)
                    ? Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.22)
                    : (centerVehicleMouseArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary)
                border.color: (root.followVehicle && root._hasValidCoord)
                    ? CompanyTheme.primary
                    : (root._hasValidCoord ? CompanyTheme.borderCard : CompanyTheme.borderSubtle)
                border.width: 1
                opacity: root._hasValidCoord ? 1.0 : 0.4
                scale: centerVehicleMouseArea.pressed ? 0.88 : (centerVehicleMouseArea.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                // Follow-drone pulsing glow ring
                Rectangle {
                    id: dronePulseRing
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height
                    radius: parent.radius
                    color: "transparent"
                    border.color: CompanyTheme.primary
                    border.width: 1.5
                    visible: root.followVehicle && root._hasValidCoord
                    opacity: 0

                    SequentialAnimation {
                        running: dronePulseRing.visible
                        loops: Animation.Infinite
                        ParallelAnimation {
                            NumberAnimation { target: dronePulseRing; property: "scale"; from: 1.0; to: 1.45; duration: 900; easing.type: Easing.OutCubic }
                            NumberAnimation { target: dronePulseRing; property: "opacity"; from: 0.75; to: 0.0; duration: 900; easing.type: Easing.OutCubic }
                        }
                        PauseAnimation { duration: 400 }
                    }
                }

                IconVector {
                    id: droneIcon
                    anchors.centerIn: parent
                    name: "drone"
                    size: 16
                    color: (root.followVehicle && root._hasValidCoord) ? CompanyTheme.primary : (root._hasValidCoord ? CompanyTheme.textPrimary : CompanyTheme.textMuted)

                    SequentialAnimation on anchors.verticalCenterOffset {
                        running: root.followVehicle && root._hasValidCoord
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: -1.5; duration: 700; easing.type: Easing.InOutSine }
                        NumberAnimation { from: -1.5; to: 0; duration: 700; easing.type: Easing.InOutSine }
                    }
                }

                MouseArea {
                    id: centerVehicleMouseArea
                    anchors.fill: parent
                    enabled: root._hasValidCoord
                    hoverEnabled: true
                    cursorShape: root._hasValidCoord ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onContainsMouseChanged: {
                        toolRail.hoveredTooltip = containsMouse
                            ? (root._hasValidCoord ? (root.followVehicle ? qsTr("Following Drone") : qsTr("Center on Drone")) : qsTr("No Drone Connected"))
                            : ""
                        toolRail.hoveredTooltipY = centerVehicleBtn.y + 8
                    }
                    onClicked: {
                        if (root._hasValidCoord) {
                            flightMap.center = root._vehicleCoord
                            root.followVehicle = true
                        }
                    }
                }
            }

            // Button 4: Center on Home
            Rectangle {
                id: centerHomeBtn
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm
                color: centerHomeMouseArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                border.color: root._hasHomeCoord ? (centerHomeMouseArea.containsMouse ? CompanyTheme.warning : CompanyTheme.borderCard) : CompanyTheme.borderSubtle
                border.width: 1
                opacity: root._hasHomeCoord ? 1.0 : 0.4
                scale: centerHomeMouseArea.pressed ? 0.88 : (centerHomeMouseArea.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                IconVector {
                    anchors.centerIn: parent
                    name: "rtl"
                    size: 15
                    color: root._hasHomeCoord ? CompanyTheme.warning : CompanyTheme.textMuted
                }

                MouseArea {
                    id: centerHomeMouseArea
                    anchors.fill: parent
                    enabled: root._hasHomeCoord
                    hoverEnabled: true
                    cursorShape: root._hasHomeCoord ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onContainsMouseChanged: {
                        toolRail.hoveredTooltip = containsMouse
                            ? (root._hasHomeCoord ? qsTr("Home Point") : qsTr("No Home Point"))
                            : ""
                        toolRail.hoveredTooltipY = centerHomeBtn.y + 8
                    }
                    onClicked: {
                        if (root._hasHomeCoord) {
                            flightMap.center = root._homeCoord
                            root.followVehicle = false
                        }
                    }
                }
            }

            // Button 5: Center on Operator / Man Location (GCS)
            Rectangle {
                id: centerGcsBtn
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm
                readonly property bool _hasGcs: (flightMap.gcsPosition && flightMap.gcsPosition.isValid) || WeatherData.hasGcsCoordinate
                color: centerGcsMouseArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                border.color: _hasGcs ? (centerGcsMouseArea.containsMouse ? CompanyTheme.primary : CompanyTheme.borderCard) : CompanyTheme.borderSubtle
                border.width: 1
                opacity: _hasGcs ? 1.0 : 0.4
                scale: centerGcsMouseArea.pressed ? 0.88 : (centerGcsMouseArea.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: gcsRippleRing
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height
                    radius: parent.radius
                    color: "transparent"
                    border.color: CompanyTheme.primary
                    border.width: 1.5
                    opacity: 0

                    ParallelAnimation {
                        id: gcsRippleAnim
                        NumberAnimation { target: gcsRippleRing; property: "scale"; from: 1.0; to: 1.6; duration: 450; easing.type: Easing.OutCubic }
                        NumberAnimation { target: gcsRippleRing; property: "opacity"; from: 0.9; to: 0.0; duration: 450; easing.type: Easing.OutCubic }
                    }
                }

                IconVector {
                    anchors.centerIn: parent
                    name: "pilot"
                    size: 15
                    color: centerGcsBtn._hasGcs ? CompanyTheme.primary : CompanyTheme.textMuted
                }

                MouseArea {
                    id: centerGcsMouseArea
                    anchors.fill: parent
                    enabled: centerGcsBtn._hasGcs
                    hoverEnabled: true
                    cursorShape: centerGcsBtn._hasGcs ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onContainsMouseChanged: {
                        toolRail.hoveredTooltip = containsMouse ? qsTr("My Location") : ""
                        toolRail.hoveredTooltipY = centerGcsBtn.y + 8
                    }
                    onClicked: {
                        gcsRippleAnim.restart()
                        if (flightMap.gcsPosition && flightMap.gcsPosition.isValid) {
                            flightMap.center = flightMap.gcsPosition
                            toolRail.animateZoom(QGroundControl.flightMapInitialZoom)
                            root.followVehicle = false
                        } else if (WeatherData.hasGcsCoordinate) {
                            flightMap.center = WeatherData.gcsCoordinate
                            toolRail.animateZoom(QGroundControl.flightMapInitialZoom)
                            root.followVehicle = false
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // Initialization: Center to Vehicle / GCS / Current Location
    // ------------------------------------------------------------------------
    function centerToCurrentLocation() {
        if (root._hasValidCoord) {
            flightMap.center = root._vehicleCoord
            flightMap.zoomLevel = QGroundControl.flightMapInitialZoom
        } else if (flightMap.gcsPosition && flightMap.gcsPosition.isValid) {
            flightMap.center = flightMap.gcsPosition
            flightMap.zoomLevel = QGroundControl.flightMapInitialZoom
        } else if (WeatherData.hasGcsCoordinate) {
            flightMap.center = WeatherData.gcsCoordinate
            flightMap.zoomLevel = QGroundControl.flightMapInitialZoom
        } else {
            WeatherData.ensureGcsCoordinate()
            flightMap.center = QGroundControl.flightMapPosition
            flightMap.zoomLevel = 10.0
        }
    }

    Connections {
        target: WeatherData
        function onGcsCoordinateChanged() {
            if (root.visible && !root._hasValidCoord && !(flightMap.gcsPosition && flightMap.gcsPosition.isValid) && WeatherData.hasGcsCoordinate) {
                flightMap.center = WeatherData.gcsCoordinate
                flightMap.zoomLevel = QGroundControl.flightMapInitialZoom
            }
        }
    }

    onVisibleChanged: {
        if (visible && !root._hasValidCoord) {
            centerToCurrentLocation()
        }
    }

    Component.onCompleted: {
        var providerFact = QGroundControl.settingsManager.flightMapSettings.mapProvider
        var typeFact = QGroundControl.settingsManager.flightMapSettings.mapType
        if (providerFact && (!providerFact.rawValue || providerFact.rawValue === "Bing")) {
            providerFact.rawValue = "Google"
            if (typeFact) {
                typeFact.rawValue = "Hybrid"
            }
        }
        centerToCurrentLocation()
    }
}
