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
    readonly property real rthRadiusM:       _rthMaxRadiusMeters
    readonly property bool beyondRthRadius:  _isBeyondRthRadius

    // Waypoints of the mission on the drone, for sending it to one of them
    property bool _missionCleared:           false
    readonly property bool _waypointsShown:  showMissionReferenceGrid || (CompanyTelemetry.isAirborne && !_missionCleared)
    property var  selectedWaypoint:          null

    /// The operator asked to fly to a waypoint: "GOTO_CONTINUE" or "GOTO_HOLD". Not confirmed yet.
    signal waypointActionRequested(string action, var waypoint)

    on_WaypointsShownChanged: if (!_waypointsShown) selectedWaypoint = null

    Connections {
        target: WaypointGoTo
        function onWaypointsChanged() {
            root.selectedWaypoint = null
            root._missionCleared = false
        }
    }

    function clearMissionOverlay() {
        showMissionReferenceGrid = false
        _missionCleared = true
        trajectoryPolyline.path = []
    }

    function enableMissionOverlay() {
        _missionCleared = false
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
    property bool seaLevelFovMode:           true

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
            model: (root._waypointsShown && flyPlanController && flyPlanController.missionController)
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
        // Numbered waypoints: click one to fly there
        // --------------------------------------------------------------------
        MapItemView {
            model: root._waypointsShown ? WaypointGoTo.waypoints : []
            delegate: MapQuickItem {
                id: waypointMarker
                required property var modelData
                readonly property bool isTarget: modelData.index === WaypointGoTo.currentIndex
                readonly property bool isSelected: root.selectedWaypoint !== null
                                                   && root.selectedWaypoint.index === modelData.index
                coordinate: modelData.coordinate
                z: QGroundControl.zOrderWaypointIndicators + (isSelected ? 2 : (isTarget ? 1 : 0))
                anchorPoint.x: waypointDot.width / 2
                anchorPoint.y: waypointDot.height / 2

                sourceItem: Rectangle {
                    id: waypointDot
                    width: Math.max(26, waypointNumber.implicitWidth + 12)
                    height: 26
                    radius: 13
                    color: waypointMarker.isTarget ? CompanyTheme.primary : Qt.rgba(0.05, 0.08, 0.12, 0.9)
                    border.color: waypointMarker.isSelected ? CompanyTheme.warning : "#FFFFFF"
                    border.width: waypointMarker.isSelected ? 3 : 1.5

                    Text {
                        id: waypointNumber
                        anchors.centerIn: parent
                        text: waypointMarker.modelData.number
                        color: "#FFFFFF"
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -5
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectedWaypoint = waypointMarker.isSelected ? null : waypointMarker.modelData
                    }
                }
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
        // Ground the camera sees
        // --------------------------------------------------------------------
        MapPolygon {
            id: cameraFovPolygon
            visible: CompanyTelemetry.cameraFootprint.length === 4
            z: QGroundControl.zOrderMapItems
            color: Qt.rgba(0.0, 0.85, 1.0, 0.16)
            border.color: CompanyTheme.primary
            border.width: 2.0
            path: CompanyTelemetry.cameraFootprint
        }

        // Frustum sightlines from drone to far-left and far-right ground corners
        MapPolyline {
            id: cameraFovSightlines
            visible: cameraFovPolygon.visible
            z: QGroundControl.zOrderMapItems
            line.color: Qt.rgba(0.0, 0.85, 1.0, 0.45)
            line.width: 1.2
            path: CompanyTelemetry.cameraFootprint.length === 4
                  ? [CompanyTelemetry.cameraFootprint[0], root._vehicleCoord, CompanyTelemetry.cameraFootprint[1]]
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
                            text: (splashMapPin.modelData.simulated ? qsTr("TEST ") : "") + qsTr("SPLASH #%1 • %2")
                                .arg(splashMapPin.modelData.id || 1)
                                .arg((splashMapPin.modelData.approximate ? "~" : "")
                                     + CompanyTelemetry.positionText(splashMapPin.modelData.latitude || 0, splashMapPin.modelData.longitude || 0, 5))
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
            id: cameraTargetMarker
            coordinate: CompanyTelemetry.targetGeoCoord
            visible: CompanyTelemetry.targetGeoValid
            z: QGroundControl.zOrderMapItems + 1
            anchorPoint.x: cameraTargetContainer.width / 2
            anchorPoint.y: cameraTargetContainer.height / 2

            sourceItem: Item {
                id: cameraTargetContainer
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
                    implicitWidth: cameraTargetLabel.implicitWidth + 10
                    radius: 3
                    color: Qt.rgba(0, 0, 0, 0.75)
                    border.color: CompanyTheme.danger
                    border.width: 1

                    Text {
                        id: cameraTargetLabel
                        anchors.centerIn: parent
                        text: CompanyTelemetry.hasLrfDistance ? qsTr("CAMERA TARGET %1").arg(CompanyTelemetry.lrfDistanceStr)
                                                              : qsTr("CAMERA TARGET")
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
    // Active Splash / Target Pin Quick Controls (Jump to Pin / Clear Pins)
    // ------------------------------------------------------------------------
    Rectangle {
        id: mapPinsActionBar
        readonly property var  _splashPins: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.splashEvents.filter(function(s) { return s.hasGeo }) : []
        readonly property bool _hasSplash: _splashPins.length > 0
        readonly property bool _hasTgtPin: CompanyTelemetry.pinnedTargetCoord && CompanyTelemetry.pinnedTargetCoord.isValid
        visible: _hasSplash || _hasTgtPin
        anchors.top: rthBreachWarning.visible ? rthBreachWarning.bottom : parent.top
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.topMargin: rthBreachWarning.visible ? 6 : 60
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

            // Row 4: Drone Attitude (R/P/Y), Gimbal PAN, Battery V & A
            RowLayout {
                spacing: 8
                visible: root._hasVehicle

                Text {
                    text: "R " + CompanyTelemetry.roll.toFixed(1) + "°  P " + CompanyTelemetry.pitch.toFixed(1) + "°  Y " + CompanyTelemetry.headingStr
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
                    text: "PAN " + CompanyTelemetry.gimbalBodyYaw.toFixed(1) + "°"
                    color: CompanyTheme.primary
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
                    text: CompanyTelemetry.batteryVoltageStr + " / " + CompanyTelemetry.batteryCurrentStr
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // RTH Battery Boundary Breach Alert Pill
    // ------------------------------------------------------------------------
    Rectangle {
        id: rthBreachWarning
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.topMargin: 60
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

    MapCoverageNotice {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: CompanyTheme.spacingMd
        z: 12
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

            // Button 6: FOV Altitude Reference Toggle (SEA / AMSL vs REL / AGL)
            Rectangle {
                id: fovRefBtn
                Layout.preferredWidth: 34
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm
                color: root.seaLevelFovMode ? Qt.rgba(0.0, 0.85, 1.0, 0.18) : CompanyTheme.bgCardSecondary
                border.color: root.seaLevelFovMode ? CompanyTheme.primary : CompanyTheme.borderCard
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: root.seaLevelFovMode ? qsTr("SEA") : qsTr("REL")
                    color: root.seaLevelFovMode ? CompanyTheme.primary : CompanyTheme.textSecondary
                    font.pointSize: 8
                    font.bold: true
                }

                MouseArea {
                    id: fovRefMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.seaLevelFovMode = !root.seaLevelFovMode
                }

                ToolTip.visible: fovRefMouseArea.containsMouse
                ToolTip.delay: 250
                ToolTip.text: root.seaLevelFovMode
                              ? qsTr("Camera FOV using AMSL (Sea Level = 0 m). Click for Relative (AGL).")
                              : qsTr("Camera FOV using Home-Relative altitude. Click for Sea Level (AMSL).")
            }
        }
    }

    // ------------------------------------------------------------------------
    // Selected waypoint: details and go-to commands
    // ------------------------------------------------------------------------
    Rectangle {
        id: waypointCard
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: CompanyTheme.spacingLg
        width: Math.min(parent.width - 24, 340)
        height: waypointCardColumn.implicitHeight + CompanyTheme.spacingMd * 2
        radius: CompanyTheme.radiusMd
        color: CompanyTheme.bgCardElevated
        border.color: CompanyTheme.borderCard
        border.width: 1
        visible: root.selectedWaypoint !== null
        z: 30

        // Read again whenever something it depends on changes
        function _reason(hold) {
            void [CompanyTelemetry.isAirborne, CompanyTelemetry.armed, CompanyTelemetry.communicationLost,
                  CompanyTelemetry.flightMode, CompanyTelemetry.coordinate, WaypointGoTo.busy]
            return root.selectedWaypoint ? WaypointGoTo.blockReason(root.selectedWaypoint, hold) : ""
        }
        readonly property string continueReason: visible ? _reason(false) : ""
        readonly property string holdReason:     visible ? _reason(true) : ""

        MouseArea { anchors.fill: parent }
        WheelBlocker { }

        ColumnLayout {
            id: waypointCardColumn
            anchors.fill: parent
            anchors.margins: CompanyTheme.spacingMd
            spacing: CompanyTheme.spacingSm

            RowLayout {
                Layout.fillWidth: true

                Text {
                    Layout.fillWidth: true
                    text: root.selectedWaypoint ? qsTr("Waypoint %1").arg(root.selectedWaypoint.number) : ""
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontH3
                    font.bold: true
                }

                Text {
                    text: "\u2715"
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -8
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectedWaypoint = null
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.selectedWaypoint
                      ? qsTr("Planned height: %1    Distance: %2")
                            .arg(isNaN(root.selectedWaypoint.heightM) ? qsTr("above ground")
                                                                      : CompanyTelemetry.heightText(root.selectedWaypoint.heightM))
                            .arg(root._hasValidCoord
                                 ? CompanyTelemetry.distanceText(root._vehicleCoord.distanceTo(root.selectedWaypoint.coordinate)) : "--")
                      : ""
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontSmall
                wrapMode: Text.WordWrap
            }

            CompanyButton {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                text: qsTr("Continue mission from here")
                isPrimary: true
                enabled: waypointCard.continueReason === ""
                onClicked: root.waypointActionRequested("GOTO_CONTINUE", root.selectedWaypoint)
            }

            CompanyButton {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                text: qsTr("Fly here and hold")
                isOutline: true
                enabled: waypointCard.holdReason === ""
                onClicked: root.waypointActionRequested("GOTO_HOLD", root.selectedWaypoint)
            }

            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: waypointCard.continueReason === waypointCard.holdReason
                      ? waypointCard.continueReason
                      : [waypointCard.continueReason, waypointCard.holdReason].filter(r => r !== "").join("\n")
                color: CompanyTheme.warning
                font.pointSize: CompanyTheme.fontSmall
                wrapMode: Text.WordWrap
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
