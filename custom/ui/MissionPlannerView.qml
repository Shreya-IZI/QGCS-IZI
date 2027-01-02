pragma ComponentBehavior: Bound
import Company.UI

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls
import QGroundControl.FlightMap
import QGroundControl.Geo
import QGroundControl.PlanView
import QtLocation
import QtPositioning
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    // ------------------------------------------------------------------------
    // Vehicle & Telemetry Bindings
    // ------------------------------------------------------------------------
    readonly property var _activeVehicle: CompanyTelemetry.activeVehicle
    readonly property int _currentMissionIndex: (_hasVehicle && _activeVehicle && _activeVehicle.missionItemIndex) ? Number(_activeVehicle.missionItemIndex.rawValue) : 0
    property var _customSurveyItem: null
    readonly property bool _dirtyForSave: planMasterController.dirtyForSave
    readonly property bool _dirtyForUpload: planMasterController.dirtyForUpload
    readonly property int _flightItemCount: Math.max(0, root._itemCount - 1)
    readonly property string _flightMode: CompanyTelemetry.flightMode
    readonly property bool _hasMissionItems: root._flightItemCount > 0 && ((root._missionController && root._missionController.containsItems) || planMasterController.containsItems || root._itemCount > 1)
    readonly property bool _hasValidCoord: CompanyTelemetry.hasValidCoord
    readonly property bool _hasVehicle: CompanyTelemetry.hasVehicle && _activeVehicle !== null
    readonly property bool _inMissionMode: _isMissionExecuting
    readonly property bool _isArmed: CompanyTelemetry.armed
    readonly property bool _isFlying: CompanyTelemetry.flying
    readonly property bool _isMissionActive: (_isMissionExecuting || _isMissionPaused) && !_missionCompleted
    readonly property bool _isMissionExecuting: _hasVehicle && _isArmed && _isFlying && (_flightMode !== "") && (_activeVehicle ? (_flightMode === _activeVehicle.missionFlightMode) : false)
    readonly property bool _isMissionPaused: _hasVehicle && _isArmed && _isFlying && (_flightMode !== "") && (_activeVehicle ? (_flightMode === _activeVehicle.pauseFlightMode) : false) && _wasExecutingMission && !_missionCompleted
    readonly property int _itemCount: _visualItems ? _visualItems.count : 0

    // Mission Execution Lifecycle & Progress Tracking
    property bool _missionCompleted: false
    readonly property var _missionController: planMasterController.missionController
    readonly property real _missionExecutionPct: {
        if (!root._hasVehicle || root._flightItemCount <= 0)
            return 0.0;
        if (root._missionCompleted)
            return 1.0;
        // When disarmed, progress is strictly 0%
        if (!root._isArmed)
            return 0.0;
        // When armed on ground prior to flight, progress is strictly 0%
        if (!root._isFlying && !root._inMissionMode)
            return 0.0;

        var current = root._currentMissionIndex;
        var total = root._flightItemCount;
        if (total <= 0 || current <= 0)
            return 0.0;

        // Completed flight waypoints prior to current active item
        var completedWps = Math.max(0, Math.min(total - 1, current - 1));
        var wpFraction = 0.0;

        // Target waypoint coordinate (flight items start at visual item 1)
        var targetCoord = null;
        if (root._visualItems && current < root._itemCount) {
            var currItem = root._visualItems.get(current);
            if (currItem && currItem.coordinate && currItem.coordinate.isValid) {
                targetCoord = currItem.coordinate;
            }
        }

        // Live vehicle GPS coordinate
        var vehiclePos = (root._hasVehicle && root._activeVehicle && root._activeVehicle.coordinate && root._activeVehicle.coordinate.isValid) ? root._activeVehicle.coordinate : null;

        // Segment start coordinate: home position / takeoff anchor for item 1, previous waypoint for subsequent items
        var startCoord = null;
        if (current === 1) {
            if (root._hasVehicle && root._activeVehicle && root._activeVehicle.homePosition && root._activeVehicle.homePosition.isValid) {
                startCoord = root._activeVehicle.homePosition;
            } else if (root._visualItems && root._itemCount > 0) {
                var item0 = root._visualItems.get(0);
                if (item0 && item0.coordinate && item0.coordinate.isValid) {
                    startCoord = item0.coordinate;
                }
            }
            if (!startCoord) {
                if (root._takeoffCoordinate && root._takeoffCoordinate.isValid) {
                    startCoord = root._takeoffCoordinate;
                } else if (vehiclePos && vehiclePos.isValid) {
                    root._takeoffCoordinate = vehiclePos;
                    startCoord = vehiclePos;
                }
            }
        } else if (current > 1 && root._visualItems && (current - 1) < root._itemCount) {
            var prevItem = root._visualItems.get(current - 1);
            if (prevItem && prevItem.coordinate && prevItem.coordinate.isValid) {
                startCoord = prevItem.coordinate;
            }
        }

        if (targetCoord && startCoord && vehiclePos && !isNaN(targetCoord.latitude) && !isNaN(targetCoord.longitude) && !isNaN(startCoord.latitude) && !isNaN(startCoord.longitude) && !isNaN(vehiclePos.latitude) && !isNaN(vehiclePos.longitude)) {
            var segmentDistance = startCoord.distanceTo(targetCoord);
            var remainingDistance = vehiclePos.distanceTo(targetCoord);

            if (!isNaN(segmentDistance) && segmentDistance > 1.0 && !isNaN(remainingDistance) && remainingDistance >= 0) {
                var fraction = 1.0 - (remainingDistance / segmentDistance);
                wpFraction = Math.max(0.05, Math.min(0.95, fraction));
            }
        }

        // Bounded strictly below 1.0 during flight; true 100% requires _missionCompleted
        var progress = (completedWps + wpFraction) / total;
        return Math.max(0.05, Math.min(0.99, progress));
    }
    readonly property var _selectedItem: _missionController ? _missionController.currentPlanViewItem : null
    readonly property int _selectedSeqNum: _missionController ? _missionController.currentPlanViewSeqNum : 0
    readonly property int _selectedVIIndex: _missionController ? _missionController.currentPlanViewVIIndex : -1
    property bool _showUploadSuccess: false
    readonly property bool _syncInProgress: planMasterController.syncInProgress
    property var _takeoffCoordinate: null
    property bool _userRequestedVehicleDownload: false
    readonly property var _vehicleCoord: CompanyTelemetry.coordinate
    readonly property var _visualItems: _missionController ? _missionController.visualItems : null
    property bool _wasExecutingMission: false
    property bool _wasSyncing: false

    // Interactive Mode Controls
    property bool addWaypointMode: true
    property bool autoReturnToHome: true
    property real defaultAltitude: 30.0
    property bool doubleGridEnabled: false
    property bool followVehicle: false
    property string pathMode: "Waypoint" // "Circle", "Square", "Waypoint"
    property string planTimer: "Immediate" // "Immediate", "Timed", "Recurring"

    // DJI Flight Task Configuration
    property string positioningAccuracy: "RTK" // "RTK" or "GNSS"
    property string workflowMode: "plan"     // "plan" (photogrammetry) or "waypoint" (manual)

    signal closeMissionRequested
    signal flightActionRequested(string actionType)
    signal missionUploaded

    function _activeCenterCoord() {
        if (editorMap.center && editorMap.center.isValid) {
            return editorMap.center;
        }
        if (WeatherData.hasGcsCoordinate) {
            return WeatherData.gcsCoordinate;
        }
        return QGroundControl.flightMapPosition;
    }

    function _autoSaveMissionOnUpload() {
        if (!planMasterController || root._flightItemCount <= 0) {
            return;
        }
        if (planMasterController.currentPlanFile && planMasterController.currentPlanFile.length > 0) {
            planMasterController.saveToCurrent();
        } else {
            var dir = QGroundControl.settingsManager.appSettings.missionSavePath;
            var prefix = root.workflowMode === "plan" ? ("Survey_" + root.pathMode) : "Waypoint";
            var autoPath = FlightLogAnalyzer.buildAutoMissionFilePath(dir, prefix);
            if (autoPath && autoPath.length > 0) {
                planMasterController.saveToFile(autoPath);
            }
        }
    }

    function _ensureTakeoffAndReturnHome(fallbackCoord) {
        if (!root._missionController || !root._visualItems || root._visualItems.count <= 1) {
            return;
        }
        var homeCoord = root._homeLaunchCoordinate(fallbackCoord);

        // 1. Ensure Takeoff at index 1 so the drone launches from its armed Home position
        //    and flies to the 1st waypoint / survey entry point before starting the mission.
        if (!root._hasTakeoffItem()) {
            var takeoffItem = root._missionController.insertTakeoffItem(homeCoord, 1, false);
            if (takeoffItem && takeoffItem.altitude) {
                takeoffItem.altitude.rawValue = root.defaultAltitude;
            }
        }

        // 2. Ensure Return To Launch (RTL) at the end of the mission so the drone
        //    automatically returns to its armed Home position once the mission completes.
        if (root.autoReturnToHome) {
            var lastIdx = root._visualItems.count - 1;
            var lastItem = lastIdx > 0 ? root._visualItems.get(lastIdx) : null;
            if (!root._isRtlOrLandItem(lastItem)) {
                root._missionController.insertLandItem(homeCoord, -1, false);
            }
        }

        // 3. Keep the Survey item selected when present so its flight lines remain visible on the map.
        for (var i = 1; i < root._visualItems.count; ++i) {
            var itm = root._visualItems.get(i);
            if (itm && itm.isSurveyItem) {
                root._missionController.setCurrentPlanViewSeqNum(itm.sequenceNumber, true);
                break;
            }
        }
    }

    function _deleteFenceCircles(geoFenceController) {
        while (geoFenceController.circles && geoFenceController.circles.count > 0) {
            geoFenceController.deleteCircle(0);
        }
    }

    function _applySafetyGeoFence(centerCoord) {
        if (!planMasterController || !planMasterController.geoFenceController) {
            return;
        }
        var gfc = planMasterController.geoFenceController;
        var netSettings = (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : null;
        if (!netSettings || !netSettings.geoFenceEnabled) {
            root._deleteFenceCircles(gfc);
            return;
        }
        var radiusM = Number(netSettings.geoFenceRadiusM);
        if (!isFinite(radiusM) || radiusM < 10.0) {
            return;
        }
        var fenceCenter = (root._hasVehicle && root._activeVehicle && root._activeVehicle.coordinate && root._activeVehicle.coordinate.isValid)
            ? root._activeVehicle.coordinate
            : root._homeLaunchCoordinate(centerCoord);
        if (!fenceCenter || !fenceCenter.isValid) {
            fenceCenter = centerCoord;
        }
        if (!fenceCenter || !fenceCenter.isValid) {
            return;
        }

        // Replace existing fence circles with the configured diameter circle
        root._deleteFenceCircles(gfc);
        var topLeft = fenceCenter.atDistanceAndAzimuth(radiusM, 315);
        var bottomRight = fenceCenter.atDistanceAndAzimuth(radiusM, 135);
        gfc.addInclusionCircle(topLeft, bottomRight);
        if (gfc.circles && gfc.circles.count > 0) {
            var circle = gfc.circles.get(0);
            if (circle) {
                circle.center = fenceCenter;
                if (circle.radius) {
                    circle.radius.rawValue = radiusM;
                }
                circle.interactive = false;
            }
        }
        gfc.clearAllInteractive();
    }

    // Bound to one vehicle at construction, so rebuilt for each one once its parameters are loaded
    Instantiator {
        id: droneParameters
        model: root._activeVehicle && root._activeVehicle.parameterManager
               && root._activeVehicle.parameterManager.parametersReady ? [root._activeVehicle.id] : []
        delegate: FactPanelController {}
    }

    function _droneParameter(name) {
        var controller = droneParameters.object as FactPanelController;
        return controller ? controller.getParameterFact(-1, name, false) : null;
    }

    // The drone's own fence parameters that differ from the radius in the settings
    function _droneFenceChanges(radiusM) {
        var wanted = { "FENCE_ENABLE": 1, "FENCE_RADIUS": radiusM, "GF_MAX_HOR_DIST": radiusM };
        var changes = [];
        for (var name in wanted) {
            var fact = root._droneParameter(name);
            if (fact && Math.abs(fact.rawValue - wanted[name]) > 0.5) {
                changes.push({ fact: fact, value: wanted[name] });
            }
        }
        return changes;
    }

    function _droneFenceText() {
        var enabled = root._droneParameter("FENCE_ENABLE");
        var radius = root._droneParameter("FENCE_RADIUS") || root._droneParameter("GF_MAX_HOR_DIST");
        // PX4 has no switch: a distance of 0 is no fence
        if (enabled ? enabled.rawValue === 0 : (!radius || radius.rawValue === 0)) {
            return qsTr("off");
        }
        return radius ? qsTr("on, radius %1 m").arg(Math.round(radius.rawValue)) : qsTr("on");
    }

    // Asks before changing the drone's own fence, then calls next. Cancel changes nothing and does not call it.
    function _confirmDroneFence(cancelText, next) {
        var settings = CompanyNetworkSettings;
        var changes = settings.geoFenceEnabled && CrewStation.flightAllowed
            ? root._droneFenceChanges(settings.geoFenceRadiusM) : [];
        if (changes.length === 0) {
            next();
            return;
        }
        var radiusM = Math.round(settings.geoFenceRadiusM);
        var vehicle = root._activeVehicle;
        QGroundControl.showMessageDialog(root, qsTr("Change the Drone's Fence?"),
            qsTr("Fence in the drone now: %1\nNew fence: on, radius %2 m (%3 m across)\n\nWhat the drone does at the fence is set in the drone. It may refuse to arm without GPS while its fence is on.\n\n%4")
                .arg(root._droneFenceText()).arg(radiusM).arg(radiusM * 2).arg(cancelText),
            Dialog.Ok | Dialog.Cancel, function () {
                // Another drone, or none, may be active by the time the operator answers
                if (!vehicle || vehicle !== root._activeVehicle) {
                    return;
                }
                changes.forEach(function (change) { change.fact.rawValue = change.value; });
                next();
            });
    }

    function _onSafetyGeoFenceChanged() {
        root._applySafetyGeoFence(root._activeCenterCoord());
        root._confirmDroneFence(qsTr("Cancel leaves the drone's fence as it is."), function () {});
    }

    Connections {
        target: (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : null
        function onGeoFenceEnabledChanged() {
            root._onSafetyGeoFenceChanged();
        }
        function onGeoFenceDiameterMChanged() {
            root._onSafetyGeoFenceChanged();
        }
    }

    // ====================================================================
    // Mission Upload & Pre-Flight Validation Helper
    // ====================================================================
    function _executeUpload() {
        if (!CrewStation.flightAllowed) {
            CrewStation.notifyFlightBlocked();
            return;
        }
        root._confirmDroneFence(qsTr("Cancel uploads nothing."), root._uploadPlan);
    }

    function _uploadPlan() {
        root._ensureTakeoffAndReturnHome(_activeCenterCoord());
        root._applySafetyGeoFence(_activeCenterCoord());
        root._autoSaveMissionOnUpload();
        if (root._missionController && root._missionController.sendToVehiclePreCheck() === MissionController.SendToVehiclePreCheckStateFirwmareVehicleMismatch) {
            QGroundControl.showMessageDialog(root, qsTr("Plan Upload Mismatch"), qsTr("This Plan was created for a different firmware or vehicle type than the vehicle you are uploading to.\n\nClick 'Ok' to upload the Plan anyway."), Dialog.Ok | Dialog.Cancel, function () {
                root._missionCompleted = false;
                root._wasExecutingMission = false;
                root._applySafetyGeoFence(_activeCenterCoord());
                planMasterController.sendToVehicle();
                root._syncMissionPlanToFleet();
                root.missionUploaded();
            });
            return;
        }

        root._missionCompleted = false;
        root._wasExecutingMission = false;
        planMasterController.sendToVehicle();
        root._syncMissionPlanToFleet();
        root.missionUploaded();
    }

    function _hasTakeoffItem() {
        if (!root._visualItems || root._visualItems.count <= 1)
            return false;
        var first = root._visualItems.get(1);
        return first !== null && first.isTakeoffItem === true;
    }

    function _homeLaunchCoordinate(fallbackCoord) {
        if (root._hasVehicle && root._activeVehicle) {
            if (root._activeVehicle.homePosition && root._activeVehicle.homePosition.isValid) {
                return root._activeVehicle.homePosition;
            }
            if (root._activeVehicle.coordinate && root._activeVehicle.coordinate.isValid) {
                return root._activeVehicle.coordinate;
            }
        }
        if (root._missionController && root._missionController.plannedHomePosition && root._missionController.plannedHomePosition.isValid) {
            return root._missionController.plannedHomePosition;
        }
        if (fallbackCoord && fallbackCoord.isValid) {
            return fallbackCoord;
        }
        return _activeCenterCoord();
    }

    function _isRtlOrLandItem(item) {
        if (!item)
            return false;
        if (item.isLandCommand)
            return true;
        if (item.abbreviation === "RTL" || item.abbreviation === "L")
            return true;
        if (item.command !== undefined && (item.command === 20 || item.command === 21))
            return true;
        return false;
    }

    function _syncMissionPlanToFleet() {
        var waypoints = root.exportFleetWaypoints();
        if (waypoints.length === 0) {
            return;
        }
        root.recordMissionPlan(root.exportFleetPlanName(), waypoints);
    }

    function recordMissionPlan(planName, waypoints) {
        var ownerId = (FleetSession.user && FleetSession.user.id) ? String(FleetSession.user.id) : "local-operator";
        var vehicleLabel = root._activeVehicle ? ("UAS #" + root._activeVehicle.id) : "";

        // Always persist mission plan locally in SQLite + queue for VisionLink cloud sync (works offline/guest)
        if (typeof VisionLinkLocalDb !== "undefined" && VisionLinkLocalDb && VisionLinkLocalDb.ready) {
            VisionLinkLocalDb.upsertMission("", ownerId, planName, "planned", waypoints, "", vehicleLabel);
            if (typeof VisionLinkSyncWorker !== "undefined" && VisionLinkSyncWorker) {
                VisionLinkSyncWorker.syncNow();
            }
        }

        if (FleetSession.authenticated && FleetSession.accessToken) {
            FleetSyncManager.publishFlightPlan(FleetSession.accessToken, planName, waypoints);
        }
    }

    // ====================================================================
    // 2. FULL-BLEED INTERACTIVE MISSION FLIGHTMAP (QGC PlanView Canvas)
    // ====================================================================
    function centerEditorToCurrentLocation() {
        if (root._hasValidCoord) {
            editorMap.center = root._vehicleCoord;
            editorMap.zoomLevel = QGroundControl.flightMapInitialZoom;
        } else if (editorMap.gcsPosition && editorMap.gcsPosition.isValid) {
            editorMap.center = editorMap.gcsPosition;
            editorMap.zoomLevel = QGroundControl.flightMapInitialZoom;
        } else if (WeatherData.hasGcsCoordinate) {
            editorMap.center = WeatherData.gcsCoordinate;
            editorMap.zoomLevel = QGroundControl.flightMapInitialZoom;
        } else {
            WeatherData.ensureGcsCoordinate();
        }
    }

    function clearCompletedMission() {
        if (!planMasterController) {
            return;
        }
        root._customSurveyItem = null;
        root._missionCompleted = false;
        root._wasExecutingMission = false;
        root._takeoffCoordinate = null;
        if (root._hasVehicle && !root._isArmed) {
            planMasterController.removeAllFromVehicle();
        } else {
            planMasterController.removeAll();
        }
    }

    function exportFleetPlanName() {
        var fname = planMasterController ? planMasterController.currentPlanFileName : "";
        if (fname && fname.length > 0) {
            return fname;
        }
        return root._activeVehicle ? ("UAS #" + root._activeVehicle.id + " Mission") : "Saved Mission Plan";
    }

    function exportFleetWaypoints() {
        var result = [];
        if (!root._visualItems || root._visualItems.count <= 1) {
            return result;
        }
        var defaultAlt = 30.0;
        if (QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings && QGroundControl.settingsManager.appSettings.defaultMissionItemAltitude) {
            var d = Number(QGroundControl.settingsManager.appSettings.defaultMissionItemAltitude.rawValue);
            if (isFinite(d) && d > 0)
                defaultAlt = d;
        }
        for (var i = 1; i < root._visualItems.count && result.length < 200; ++i) {
            var itm = root._visualItems.get(i);
            if (!itm)
                continue;
            var itemAlt = defaultAlt;
            if (itm.altitude && isFinite(Number(itm.altitude.rawValue)) && Number(itm.altitude.rawValue) > 0) {
                itemAlt = Number(itm.altitude.rawValue);
            } else if (itm.cameraCalc && itm.cameraCalc.distanceToSurface && isFinite(Number(itm.cameraCalc.distanceToSurface.rawValue)) && Number(itm.cameraCalc.distanceToSurface.rawValue) > 0) {
                itemAlt = Number(itm.cameraCalc.distanceToSurface.rawValue);
            }
            if (!itm.isSimpleItem && itm.visualTransectPoints && itm.visualTransectPoints.length > 0) {
                var pts = itm.visualTransectPoints;
                for (var p = 0; p < pts.length && result.length < 200; ++p) {
                    var pt = pts[p];
                    if (pt && isFinite(Number(pt.latitude)) && isFinite(Number(pt.longitude)) && (Math.abs(pt.latitude) > 0.0001 || Math.abs(pt.longitude) > 0.0001)) {
                        result.push({
                            "lat": Number(pt.latitude),
                            "lng": Number(pt.longitude),
                            "alt": itemAlt,
                            "command": "SURVEY"
                        });
                    }
                }
            } else if (!itm.isSimpleItem && itm.flightPathSegments && itm.flightPathSegments.count > 0) {
                for (var s = 0; s < itm.flightPathSegments.count && result.length < 200; ++s) {
                    var seg = itm.flightPathSegments.get(s);
                    if (seg && seg.coordinate1 && seg.coordinate1.isValid) {
                        var sLat = Number(seg.coordinate1.latitude);
                        var sLng = Number(seg.coordinate1.longitude);
                        if (isFinite(sLat) && isFinite(sLng) && (Math.abs(sLat) > 0.0001 || Math.abs(sLng) > 0.0001)) {
                            result.push({
                                "lat": sLat,
                                "lng": sLng,
                                "alt": itemAlt,
                                "command": "SURVEY"
                            });
                        }
                    }
                    if (s === itm.flightPathSegments.count - 1 && seg && seg.coordinate2 && seg.coordinate2.isValid && result.length < 200) {
                        var eLat = Number(seg.coordinate2.latitude);
                        var eLng = Number(seg.coordinate2.longitude);
                        if (isFinite(eLat) && isFinite(eLng) && (Math.abs(eLat) > 0.0001 || Math.abs(eLng) > 0.0001)) {
                            result.push({
                                "lat": eLat,
                                "lng": eLng,
                                "alt": itemAlt,
                                "command": "SURVEY"
                            });
                        }
                    }
                }
            } else if (itm.coordinate && itm.coordinate.isValid) {
                var lat = Number(itm.coordinate.latitude);
                var lng = Number(itm.coordinate.longitude);
                if (isFinite(lat) && isFinite(lng) && (Math.abs(lat) > 0.0001 || Math.abs(lng) > 0.0001)) {
                    var cmd = itm.isTakeoffItem ? "TAKEOFF" : (itm.commandName ? String(itm.commandName) : "WAYPOINT");
                    result.push({
                        "lat": lat,
                        "lng": lng,
                        "alt": itemAlt,
                        "command": cmd
                    });
                }
            } else if (itm.commandName && String(itm.commandName).toLowerCase().indexOf("return") !== -1 && result.length > 0 && result.length < 200) {
                result.push({
                    "lat": result[0].lat,
                    "lng": result[0].lng,
                    "alt": itemAlt,
                    "command": "RTL"
                });
            }
        }
        return result;
    }

    function generateCirclePath() {
        if (!root._missionController)
            return;
        root.workflowMode = "plan";
        root.pathMode = "Circle";
        root.addWaypointMode = false;
        root._customSurveyItem = null;
        if (root._itemCount > 0) {
            planMasterController.removeAll();
        }
        var centerCoord = _activeCenterCoord();
        var surveyItem = root._missionController.insertComplexMissionItem("Survey", centerCoord, -1, true);
        if (surveyItem && surveyItem.surveyAreaPolygon) {
            var poly = surveyItem.surveyAreaPolygon;
            var radiusMeters = 120.0;
            var segments = 16;
            poly.beginReset();
            poly.clear();
            for (var i = 0; i < segments; ++i) {
                var azimuth = (i * 360.0) / segments;
                var pt = centerCoord.atDistanceAndAzimuth(radiusMeters, azimuth);
                poly.appendVertex(pt);
            }
            poly.endReset();
            if (surveyItem.cameraCalc && surveyItem.cameraCalc.distanceToSurface) {
                surveyItem.cameraCalc.distanceToSurface.rawValue = root.defaultAltitude;
            }
            if (surveyItem.refly90Degrees !== undefined) {
                surveyItem.refly90Degrees.rawValue = root.doubleGridEnabled;
            }
        }
        root._ensureTakeoffAndReturnHome(centerCoord);
        mapFitFunctions.fitMapViewportToMissionItems();
    }

    function generateSquarePath() {
        if (!root._missionController)
            return;
        root.workflowMode = "plan";
        root.pathMode = "Square";
        root.addWaypointMode = false;
        root._customSurveyItem = null;
        if (root._itemCount > 0) {
            planMasterController.removeAll();
        }
        var centerCoord = _activeCenterCoord();
        var surveyItem = root._missionController.insertComplexMissionItem("Survey", centerCoord, -1, true);
        if (surveyItem && surveyItem.surveyAreaPolygon) {
            var poly = surveyItem.surveyAreaPolygon;
            var cornerDist = 120.0 * Math.SQRT2;
            var azimuths = [45.0, 135.0, 225.0, 315.0];
            poly.beginReset();
            poly.clear();
            for (var i = 0; i < azimuths.length; ++i) {
                poly.appendVertex(centerCoord.atDistanceAndAzimuth(cornerDist, azimuths[i]));
            }
            poly.endReset();
            if (surveyItem.cameraCalc && surveyItem.cameraCalc.distanceToSurface) {
                surveyItem.cameraCalc.distanceToSurface.rawValue = root.defaultAltitude;
            }
            if (surveyItem.refly90Degrees !== undefined) {
                surveyItem.refly90Degrees.rawValue = root.doubleGridEnabled;
            }
        }
        root._ensureTakeoffAndReturnHome(centerCoord);
        mapFitFunctions.fitMapViewportToMissionItems();
    }

    function initiateMissionUpload() {
        if (root._isMissionActive) {
            return;
        }

        // 1. QGC Structural Save/Upload Gate (Incomplete data or waiting on terrain elevation)
        var saveState = planMasterController.readyForSaveState();
        if (saveState === 1) /* VisualMissionItem.NotReadyForSaveTerrain */ {
            QGroundControl.showMessageDialog(root, qsTr("Unable to Upload"), qsTr("Plan is waiting on terrain elevation data from the server for correct altitude values."));
            return;
        } else if (saveState === 2) /* VisualMissionItem.NotReadyForSaveData */ {
            QGroundControl.showMessageDialog(root, qsTr("Unable to Upload"), qsTr("Plan has incomplete items. Complete all mission parameters and attempt upload again."));
            return;
        }

        // 2. QGC Active Mission Check
        if (root._missionController) {
            var preCheck = root._missionController.sendToVehiclePreCheck();
            if (preCheck === MissionController.SendToVehiclePreCheckStateActiveMission) {
                QGroundControl.showMessageDialog(root, qsTr("Send To Vehicle"), qsTr("Current mission must be paused prior to uploading a new Plan."));
                return;
            }
        }

        // 3. IZI Mission Health Advisory Validation
        if (!missionHealth.ready) {
            var failedList = [];
            for (var i = 0; i < missionHealth.checkItems.length; i++) {
                var check = missionHealth.checkItems[i];
                if (!check.passed) {
                    failedList.push("• " + check.name + ": " + check.detail);
                }
            }
            var failedSummary = failedList.join("\n");
            var warningMsg = qsTr("One or more pre-flight health checks require attention:\n\n%1\n\nDetail: %2\n\nDo you want to proceed with uploading this plan to the vehicle anyway?").arg(failedSummary).arg(missionHealth.statusDetail);

            QGroundControl.showMessageDialog(root, qsTr("Pre-Flight Health Notice"), warningMsg, Dialog.Ok | Dialog.Cancel, function () {
                root._executeUpload();
            });
            return;
        }

        // 4. All checks passed: proceed directly with upload
        root._executeUpload();
    }

    function saveMissionPlan() {
        if (planMasterController.currentPlanFile !== "") {
            planMasterController.saveToCurrent();
        } else {
            planFileDialog.title = qsTr("Save Plan File");
            planFileDialog.openForSave();
        }
    }

    function stepAltitude(delta) {
        if (root._selectedItem && root._selectedItem.isSimpleItem && root._selectedItem.altitude) {
            var cur = Number(root._selectedItem.altitude.rawValue);
            if (isNaN(cur))
                cur = 30.0;
            root._selectedItem.altitude.rawValue = Math.max(5.0, cur + delta);
        } else {
            defaultAltitude = Math.max(5.0, defaultAltitude + delta);
            if (root._visualItems && root._itemCount > 0) {
                for (var i = 1; i < root._itemCount; ++i) {
                    var itm = root._visualItems.get(i);
                    if (itm && itm.isSimpleItem && itm.altitude) {
                        var c = Number(itm.altitude.rawValue);
                        if (!isNaN(c))
                            itm.altitude.rawValue = Math.max(5.0, c + delta);
                    }
                }
            }
        }
    }

    clip: true

    onVisibleChanged: {
        if (!visible) {
            if (root._flightItemCount > 0 && root._dirtyForSave && root._dirtyForUpload && !root._syncInProgress && !root._isMissionActive && !planFileDialog.visible) {
                planMasterController.removeAll();
            }
            return;
        }
        if (!root._hasValidCoord && root._flightItemCount === 0) {
            centerEditorToCurrentLocation();
        }
        if (root._flightItemCount === 0) {
            missionModeModal.visible = true;
        }
    }
    on_ActiveVehicleChanged: {
        _missionCompleted = false;
        _wasExecutingMission = false;
        _takeoffCoordinate = null;
    }
    on_CurrentMissionIndexChanged: {
        if ((_wasExecutingMission || _inMissionMode) && _flightItemCount > 0 && _currentMissionIndex > _flightItemCount) {
            _missionCompleted = true;
            _wasExecutingMission = false;
        }
    }
    on_InMissionModeChanged: {
        if (_inMissionMode) {
            _wasExecutingMission = true;
            _missionCompleted = false;
            if (!_takeoffCoordinate && _activeVehicle && _activeVehicle.coordinate && _activeVehicle.coordinate.isValid) {
                _takeoffCoordinate = _activeVehicle.coordinate;
            }
        }
    }
    on_IsArmedChanged: {
        if (!_isArmed) {
            _missionCompleted = false;
            _wasExecutingMission = false;
            _takeoffCoordinate = null;
        }
    }
    on_ItemCountChanged: {
        _missionCompleted = false;
        _wasExecutingMission = false;
        _takeoffCoordinate = null;
    }

    // ====================================================================
    // 6. MISSION UPLOAD PROGRESS & CONFIRMATION TOAST
    // ====================================================================
    on_SyncInProgressChanged: {
        if (root._syncInProgress) {
            root._wasSyncing = true;
            root._showUploadSuccess = false;
            uploadSuccessTimer.stop();
        } else if (root._wasSyncing) {
            root._wasSyncing = false;
            if (!root._dirtyForUpload && root._itemCount > 0) {
                root._showUploadSuccess = true;
                uploadSuccessTimer.restart();
            }
        }
    }

    Connections {
        function onTextMessageReceived(sysid, componentid, severity, text, description) {
            var lower = text.toLowerCase();
            if (lower.indexOf("mission finished") !== -1 || lower.indexOf("mission complete") !== -1 || lower.indexOf("flight plan complete") !== -1) {
                if (root._wasExecutingMission || root._inMissionMode) {
                    root._missionCompleted = true;
                    root._wasExecutingMission = false;
                }
            }
        }

        target: root._activeVehicle
    }

    // ------------------------------------------------------------------------
    // Core QGC PlanMasterController (Zero Backend Modification - 100% Reuse)
    // ------------------------------------------------------------------------
    PlanMasterController {
        id: planMasterController

        flyView: false

        Component.onCompleted: {
            var defAltFact = QGroundControl.settingsManager.appSettings.defaultMissionItemAltitude;
            if (defAltFact && Number(defAltFact.rawValue) === 50.0) {
                defAltFact.rawValue = 30.0;
            }
            start();
            missionController.setCurrentPlanViewSeqNum(0, true);
        }
    }

    Connections {
        function onNewItemsFromVehicle() {
            if (root._userRequestedVehicleDownload) {
                root._userRequestedVehicleDownload = false;
                return;
            }
            // Keep Mission Planner clean on connect/reload instead of re-loading stale vehicle flash missions
            if (!root._isMissionActive) {
                Qt.callLater(function () {
                    if (planMasterController && !root._userRequestedVehicleDownload && !root._isMissionActive) {
                        planMasterController.removeAll();
                    }
                });
            }
        }

        target: root._missionController
    }

    // ============================================================
    // IZI MISSION HEALTH
    // ============================================================

    MissionHealth {
        id: missionHealth

        missionController: root._missionController
        visualItems: root._visualItems
    }

    SurveyFlightParameters {
        id: surveyParams

        planMasterController: planMasterController
        surveyItem: {
            if (root._selectedItem && root._selectedItem.isSurveyItem) {
                return root._selectedItem;
            }
            if (root._visualItems && root._itemCount > 0) {
                for (var i = 0; i < root._itemCount; ++i) {
                    var itm = root._visualItems.get(i);
                    if (itm && itm.isSurveyItem) {
                        return itm;
                    }
                }
            }
            return null;
        }
        vehicle: root._activeVehicle
    }

    // Fit Viewport helper
    MapFitFunctions {
        id: mapFitFunctions

        map: editorMap
        planMasterController: planMasterController
        usePlannedHomePosition: true
    }

    // Plan File Dialog
    QGCFileDialog {
        id: planFileDialog

        folder: QGroundControl.settingsManager.appSettings.missionSavePath
        nameFilters: planMasterController.loadNameFilters
        title: qsTr("Select Plan File")

        onAcceptedForLoad: file => {
            planMasterController.loadFromFile(file);
            mapFitFunctions.fitMapViewportToMissionItems();
            _missionController.setCurrentPlanViewSeqNum(0, true);
            root._missionCompleted = false;
            root._wasExecutingMission = false;
            close();
        }
        onAcceptedForSave: file => {
            planMasterController.saveToFile(file);
            close();
        }
    }

    // KML / SHP File Dialog
    QGCFileDialog {
        id: kmlFileDialog

        folder: QGroundControl.settingsManager.appSettings.missionSavePath
        nameFilters: ShapeFileHelper.fileDialogKMLOrSHPFilters
        title: qsTr("Upload KML / SHP File")

        onAcceptedForLoad: file => {
            kmlAlignModal.selectedFile = file;
            close();
            kmlAlignModal.visible = true;
        }
    }

    // ====================================================================
    // 1. TOP COMMAND & SYNC STRIP (DJI Glass Architecture)
    // ====================================================================
    Rectangle {
        id: topCommandStrip

        anchors.left: parent.left
        anchors.margins: CompanyTheme.spacingSm
        anchors.right: parent.right
        anchors.top: parent.top
        border.color: CompanyTheme.borderGlass
        border.width: 1
        clip: true
        color: CompanyTheme.bgGlass
        height: 46
        radius: CompanyTheme.radiusMd
        z: 10

        RowLayout {
            id: missionToolbarLayout

            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 6

            // Mission Badge & Name
            RowLayout {
                spacing: 6

                Rectangle {
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 28
                    color: CompanyTheme.primaryDim
                    implicitHeight: 28
                    implicitWidth: 28
                    radius: CompanyTheme.radiusSm

                    IconVector {
                        anchors.centerIn: parent
                        color: CompanyTheme.primary
                        name: "missions"
                        size: 14
                    }
                }

                ColumnLayout {
                    spacing: 0

                    Text {
                        Layout.maximumWidth: 140
                        color: CompanyTheme.textPrimary
                        elide: Text.ElideRight
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        text: planMasterController.currentPlanFileName !== "" ? planMasterController.currentPlanFileName : qsTr("Active Plan")
                    }

                    Text {
                        color: CompanyTheme.textMuted
                        font.pointSize: 7
                        text: qsTr("%1 items").arg(root._flightItemCount)
                    }
                }
            }

            // Vertical Divider
            Rectangle {
                Layout.preferredHeight: 22
                Layout.preferredWidth: 1
                color: CompanyTheme.borderCard
                visible: topCommandStrip.width >= 1060
            }

            // Route Distance Chip
            RowLayout {
                spacing: 3
                visible: topCommandStrip.width >= 1060

                Text {
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                    text: qsTr("Dist:")
                }

                Text {
                    color: CompanyTheme.textPrimary
                    font.bold: true
                    font.family: CompanyTheme.fontMono
                    font.pointSize: CompanyTheme.fontTiny
                    text: {
                        var distMeters = root._missionController ? root._missionController.missionTotalDistance : 0;
                        if (distMeters >= 1000)
                            return (distMeters / 1000).toFixed(2) + " km";
                        return Math.round(distMeters) + " m";
                    }
                }
            }

            // Route Flight Time Chip
            RowLayout {
                spacing: 3
                visible: topCommandStrip.width >= 1140

                Text {
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                    text: qsTr("Time:")
                }

                Text {
                    color: CompanyTheme.textPrimary
                    font.bold: true
                    font.family: CompanyTheme.fontMono
                    font.pointSize: CompanyTheme.fontTiny
                    text: {
                        var sec = root._missionController ? root._missionController.missionTime : 0;
                        if (isNaN(sec) || sec <= 0)
                            return "--:--";
                        var m = Math.floor(sec / 60);
                        var s = Math.floor(sec % 60);
                        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
                    }
                }
            }

            // Sync Status Pill
            StatusBadge {
                badgeColor: {
                    if (root._syncInProgress)
                        return CompanyTheme.warning;
                    if (root._dirtyForUpload)
                        return CompanyTheme.accent;
                    return CompanyTheme.success;
                }
                pulse: root._syncInProgress
                text: {
                    if (root._syncInProgress)
                        return qsTr("SYNCING");
                    if (root._dirtyForUpload)
                        return qsTr("UNSAVED");
                    return qsTr("SYNCED");
                }
                visible: topCommandStrip.width >= 960
            }

            // Mission Pre-Flight Health Pill (wide screens only; also shown in left panel)
            StatusBadge {
                badgeColor: {
                    if (missionHealth.ready)
                        return CompanyTheme.success;
                    if (missionHealth.passedChecks >= 4)
                        return CompanyTheme.warning;
                    return CompanyTheme.danger;
                }
                pulse: !missionHealth.ready && root._hasVehicle
                text: missionHealth.status
                visible: topCommandStrip.width >= 1380
            }

            Item {
                Layout.fillWidth: true
                Layout.minimumWidth: 4
                implicitWidth: 0
            }

            // Mode Selector Button (Create Survey Plan / Add Waypoint / KML)
            Button {
                Layout.preferredHeight: 30
                implicitHeight: 30
                implicitWidth: modeBtnText.implicitWidth + 14

                background: Rectangle {
                    border.color: CompanyTheme.djiCyan
                    color: parent.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                    radius: CompanyTheme.radiusSm
                }
                contentItem: Text {
                    id: modeBtnText

                    color: CompanyTheme.djiCyan
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Mode")
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: missionModeModal.visible = true
            }

            // Actions: Add Waypoint Mode Toggle
            Rectangle {
                Layout.preferredHeight: 30
                border.color: root.addWaypointMode ? CompanyTheme.primary : CompanyTheme.borderCard
                border.width: 1
                color: root.addWaypointMode ? CompanyTheme.primaryDim : CompanyTheme.bgInput
                implicitHeight: 30
                implicitWidth: addWpRow.implicitWidth + 12
                radius: CompanyTheme.radiusSm

                RowLayout {
                    id: addWpRow

                    anchors.centerIn: parent
                    spacing: 4

                    IconVector {
                        color: root.addWaypointMode ? CompanyTheme.primary : CompanyTheme.textSecondary
                        name: "target"
                        size: 11
                    }

                    Text {
                        color: root.addWaypointMode ? CompanyTheme.primary : CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: root.addWaypointMode ? qsTr("Add WP: ON") : qsTr("Add WP: OFF")
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor

                    onClicked: root.addWaypointMode = !root.addWaypointMode
                }
            }

            // Action: Fit Viewport
            Button {
                Layout.preferredHeight: 30
                implicitHeight: 30
                implicitWidth: fitText.implicitWidth + 14

                background: Rectangle {
                    border.color: CompanyTheme.borderCard
                    color: parent.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                    radius: CompanyTheme.radiusSm
                }
                contentItem: Text {
                    id: fitText

                    color: CompanyTheme.textPrimary
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Fit")
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: mapFitFunctions.fitMapViewportToMissionItems()
            }

            // Action: Saved Mission Plans (Quick Reuse)
            Button {
                Layout.preferredHeight: 30
                enabled: !root._syncInProgress
                implicitHeight: 30
                implicitWidth: savedPlansTopText.implicitWidth + 14

                background: Rectangle {
                    border.color: parent.enabled ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                    color: parent.hovered ? CompanyTheme.djiBlueDim : CompanyTheme.bgCard
                    radius: CompanyTheme.radiusSm
                }
                contentItem: Text {
                    id: savedPlansTopText

                    color: parent.enabled ? CompanyTheme.djiCyan : CompanyTheme.textMuted
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Plans")
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: {
                    savedMissionsModal.refreshList();
                    savedMissionsModal.visible = true;
                }
            }

            // Action: Save Mission Plan
            Button {
                Layout.preferredHeight: 30
                enabled: root._flightItemCount > 0 && !root._syncInProgress
                implicitHeight: 30
                implicitWidth: saveTopText.implicitWidth + 14

                background: Rectangle {
                    border.color: parent.enabled ? CompanyTheme.success : CompanyTheme.borderCard
                    color: parent.hovered ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.16) : CompanyTheme.bgCard
                    radius: CompanyTheme.radiusSm
                }
                contentItem: Text {
                    id: saveTopText

                    color: parent.enabled ? CompanyTheme.success : CompanyTheme.textMuted
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Save")
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: root.saveMissionPlan()
            }

            // Action: Download from Vehicle
            Button {
                Layout.preferredHeight: 30
                enabled: root._hasVehicle && !root._syncInProgress
                implicitHeight: 30
                implicitWidth: dlText.implicitWidth + 14
                visible: topCommandStrip.width >= 1000

                background: Rectangle {
                    border.color: CompanyTheme.borderCard
                    color: parent.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                    radius: CompanyTheme.radiusSm
                }
                contentItem: Text {
                    id: dlText

                    color: parent.enabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Download")
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: {
                    root._userRequestedVehicleDownload = true;
                    planMasterController.loadFromVehicle();
                }
            }

            // Action: Upload to Vehicle
            Button {
                id: uploadBtn

                Layout.preferredHeight: 30
                ToolTip.delay: 400
                ToolTip.text: {
                    if (!root._hasVehicle)
                        return qsTr("No vehicle connected");
                    if (root._isMissionActive)
                        return qsTr("Mission is currently executing or paused");
                    if (root._itemCount <= 0)
                        return qsTr("No mission items to upload");
                    if (root._syncInProgress)
                        return qsTr("Sync already in progress");
                    if (!missionHealth.ready)
                        return qsTr("Pre-flight Health Notice: %1").arg(missionHealth.status);
                    return qsTr("Upload mission plan to vehicle");
                }
                ToolTip.visible: uploadBtn.hovered
                enabled: root._hasVehicle && !root._syncInProgress && root._itemCount > 0 && !root._isMissionActive
                implicitHeight: 30
                implicitWidth: upText.implicitWidth + 16

                background: Rectangle {
                    color: {
                        if (!uploadBtn.enabled)
                            return CompanyTheme.bgInput;
                        if (uploadBtn.pressed)
                            return Qt.darker(CompanyTheme.primary, 1.2);
                        return uploadBtn.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary;
                    }
                    radius: CompanyTheme.radiusSm
                }
                contentItem: Text {
                    id: upText

                    color: uploadBtn.enabled ? CompanyTheme.textLight : CompanyTheme.textMuted
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Upload")
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: root.initiateMissionUpload()
            }

            // Action: Open / Save Dropdown Menu
            Rectangle {
                Layout.preferredHeight: 30
                Layout.preferredWidth: 30
                border.color: CompanyTheme.borderCard
                border.width: 1
                color: fileMenuArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                implicitHeight: 30
                implicitWidth: 30
                radius: CompanyTheme.radiusSm

                IconVector {
                    anchors.centerIn: parent
                    color: CompanyTheme.textSecondary
                    name: "config"
                    size: 13
                }

                MouseArea {
                    id: fileMenuArea

                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor

                    onClicked: planMenu.open()
                }

                Popup {
                    id: planMenu

                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                    padding: 6
                    width: 210
                    x: parent.width - width
                    y: parent.height + 6

                    background: Rectangle {
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                    }
                    contentItem: ColumnLayout {
                        spacing: 2

                        Repeater {
                            model: [
                                {
                                    id: "open",
                                    label: qsTr("Open Plan File..."),
                                    enabled: true,
                                    danger: false
                                },
                                {
                                    id: "save",
                                    label: qsTr("Save Plan File..."),
                                    enabled: root._itemCount > 0,
                                    danger: false
                                },
                                {
                                    id: "download",
                                    label: qsTr("Download from Vehicle"),
                                    enabled: root._hasVehicle && !root._syncInProgress,
                                    danger: false
                                },
                                {
                                    id: "takeoff",
                                    label: qsTr("Insert Takeoff Item"),
                                    enabled: true,
                                    danger: false
                                },
                                {
                                    id: "land",
                                    label: qsTr("Insert Land / RTL"),
                                    enabled: true,
                                    danger: false
                                }
                            ]

                            delegate: Rectangle {
                                id: menuRow

                                required property var modelData

                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                color: (menuRow.modelData.enabled && rowMouse.containsMouse) ? CompanyTheme.bgCardHover : "transparent"
                                radius: CompanyTheme.radiusSm

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: menuRow.modelData.enabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                                    elide: Text.ElideRight
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.weight: Font.Medium
                                    text: menuRow.modelData.label
                                }

                                MouseArea {
                                    id: rowMouse

                                    anchors.fill: parent
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    enabled: menuRow.modelData.enabled
                                    hoverEnabled: true

                                    onClicked: {
                                        planMenu.close();
                                        var actionId = menuRow.modelData.id;
                                        if (actionId === "open") {
                                            planFileDialog.title = qsTr("Open Plan File");
                                            planFileDialog.openForLoad();
                                        } else if (actionId === "save") {
                                            planFileDialog.title = qsTr("Save Plan File");
                                            planFileDialog.openForSave();
                                        } else if (actionId === "download") {
                                            root._userRequestedVehicleDownload = true;
                                            planMasterController.loadFromVehicle();
                                        } else if (actionId === "takeoff") {
                                            var nextIdx = root._selectedVIIndex >= 0 ? (root._selectedVIIndex + 1) : root._itemCount;
                                            root._missionController.insertTakeoffItem(editorMap.center, nextIdx, true);
                                        } else if (actionId === "land") {
                                            var landIdx = root._selectedVIIndex >= 0 ? (root._selectedVIIndex + 1) : root._itemCount;
                                            root._missionController.insertLandItem(editorMap.center, landIdx, true);
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.bottomMargin: 3
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            Layout.topMargin: 3
                            color: CompanyTheme.borderSubtle
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            color: (root._itemCount > 0 && clearAllMenuMouse.containsMouse) ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.18) : "transparent"
                            radius: CompanyTheme.radiusSm

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                color: root._itemCount > 0 ? CompanyTheme.danger : CompanyTheme.textMuted
                                font.bold: true
                                font.pointSize: CompanyTheme.fontSmall
                                text: qsTr("Clear All Waypoints")
                            }

                            MouseArea {
                                id: clearAllMenuMouse

                                anchors.fill: parent
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                enabled: root._itemCount > 0
                                hoverEnabled: true

                                onClicked: {
                                    planMenu.close();
                                    planMasterController.removeAll();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        function onGcsCoordinateChanged() {
            if (root.visible && !root._hasValidCoord && root._flightItemCount === 0 && !(editorMap.gcsPosition && editorMap.gcsPosition.isValid) && WeatherData.hasGcsCoordinate) {
                editorMap.center = WeatherData.gcsCoordinate;
                editorMap.zoomLevel = QGroundControl.flightMapInitialZoom;
            }
        }

        target: WeatherData
    }

    FlightMap {
        id: editorMap

        allowGCSLocationCenter: true
        allowVehicleLocationCenter: root.followVehicle
        anchors.fill: parent
        center: QGroundControl.flightMapPosition
        mapName: "CompanyMissionEditor"
        objectName: "companyMissionEditorMap"
        planView: true
        zoomLevel: QGroundControl.flightMapZoom

        onCenterChanged: {
            QGroundControl.flightMapPosition = editorMap.center;
            if (editorMap.center && editorMap.center.isValid) {
                OpenSkyData.setMapCenter(editorMap.center.latitude, editorMap.center.longitude);
            }
        }

        // Automatic Safety GeoFence Boundary Circle (Settings -> Safety)
        // Calculated from drone center point outward by the configured distance
        MapCircle {
            id: safetyGeoFenceCircle
            readonly property var _net: (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : null
            readonly property var _droneCenter: (root._hasVehicle && root._activeVehicle && root._activeVehicle.coordinate && root._activeVehicle.coordinate.isValid)
                ? root._activeVehicle.coordinate
                : root._homeLaunchCoordinate(editorMap.center)
            center: (_droneCenter && _droneCenter.isValid) ? _droneCenter : editorMap.center
            radius: _net ? _net.geoFenceRadiusM : 500.0
            visible: _net !== null && _net.geoFenceEnabled && center && center.isValid && radius >= 10.0
            color: Qt.rgba(0.95, 0.35, 0.15, 0.08)
            border.color: "#f97316"
            border.width: 2.5
            z: QGroundControl.zOrderMapItems + 1
        }

        // Interactive Waypoint Placement on Map Click
        onMapClicked: mouse => {
            var coord = editorMap.toCoordinate(Qt.point(mouse.x, mouse.y), false);
            coord.latitude = Number(coord.latitude.toFixed(8));
            coord.longitude = Number(coord.longitude.toFixed(8));
            coord.altitude = Number(coord.altitude.toFixed(2));

            if (root.addWaypointMode) {
                if (root.workflowMode === "plan") {
                    if (!root._customSurveyItem || root._flightItemCount === 0) {
                        root._customSurveyItem = root._missionController.insertComplexMissionItem("Survey", coord, -1, true);
                        if (root._customSurveyItem && root._customSurveyItem.surveyAreaPolygon) {
                            var poly = root._customSurveyItem.surveyAreaPolygon;
                            poly.beginReset();
                            poly.clear();
                            poly.appendVertex(coord);
                            poly.endReset();
                            if (root._customSurveyItem.cameraCalc && root._customSurveyItem.cameraCalc.distanceToSurface) {
                                root._customSurveyItem.cameraCalc.distanceToSurface.rawValue = root.defaultAltitude;
                            }
                            if (root._customSurveyItem.refly90Degrees !== undefined) {
                                root._customSurveyItem.refly90Degrees.rawValue = root.doubleGridEnabled;
                            }
                        }
                        root._ensureTakeoffAndReturnHome(coord);
                    } else if (root._customSurveyItem.surveyAreaPolygon) {
                        root._customSurveyItem.surveyAreaPolygon.appendVertex(coord);
                    }
                } else {
                    var count = root._itemCount;
                    var lastIsRtl = count > 1 && root._isRtlOrLandItem(root._visualItems.get(count - 1));
                    var maxInsertIdx = lastIsRtl ? (count - 1) : count;
                    var minInsertIdx = root._hasTakeoffItem() ? 2 : 1;
                    var desiredIdx = root._selectedVIIndex >= 0 ? (root._selectedVIIndex + 1) : maxInsertIdx;
                    var nextIndex = Math.max(minInsertIdx, Math.min(desiredIdx, maxInsertIdx));
                    root._missionController.insertSimpleMissionItem(coord, nextIndex, true);
                    root._ensureTakeoffAndReturnHome(coord);
                }
            }
        }
        onZoomLevelChanged: QGroundControl.flightMapZoom = editorMap.zoomLevel

        FacilityAirspaceLayer {
            mapObject: editorMap
        }

        OpenSkyAircraftLayer {
        }

        // 1. Waypoint Visual Markers (Native QGC PlanView component)
        Repeater {
            model: root._visualItems

            delegate: MissionItemMapVisual {
                id: mapVisual

                required property int index
                required property var object

                interactive: true
                map: editorMap
                vehicle: planMasterController.controllerVehicle
                visible: root.workflowMode !== "plan" || !object || !object.isSurveyItem || surveyParams.showSurveyBoundary || surveyParams.showFlightLines

                onClicked: sequenceNumber => {
                    root._missionController.setCurrentPlanViewSeqNum(sequenceNumber, false);
                }
            }
        }

        // On-Pathway Live Distance & Photo Count Badge (Photogrammetry Survey)
        MapQuickItem {
            anchorPoint.x: pathwayBadgeRect.width / 2
            anchorPoint.y: pathwayBadgeRect.height / 2
            coordinate: surveyParams.surveyItem ? surveyParams.surveyItem.centerCoordinate : QtPositioning.coordinate()
            visible: root.workflowMode === "plan" && surveyParams.surveyItem !== null && surveyParams.totalDistanceM > 0
            z: QGroundControl.zOrderMapItems + 3

            sourceItem: Rectangle {
                id: pathwayBadgeRect

                border.color: surveyParams.doubleGrid ? CompanyTheme.djiCyan : CompanyTheme.primary
                border.width: 1.5
                color: Qt.rgba(0.05, 0.08, 0.13, 0.92)
                implicitHeight: pathwayBadgeCol.implicitHeight + 12
                implicitWidth: pathwayBadgeCol.implicitWidth + 18
                radius: 8

                ColumnLayout {
                    id: pathwayBadgeCol

                    anchors.centerIn: parent
                    spacing: 2

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        color: surveyParams.doubleGrid ? CompanyTheme.djiCyan : CompanyTheme.primary
                        font.bold: true
                        font.pointSize: 7
                        text: surveyParams.doubleGrid ? qsTr("DOUBLE GRID (90°)") : qsTr("SINGLE GRID")
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        color: "#FFFFFF"
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                        font.pointSize: 8
                        text: {
                            var distStr = surveyParams.totalDistanceM >= 1000 ? (surveyParams.totalDistanceM / 1000.0).toFixed(2) + " km" : Math.round(surveyParams.totalDistanceM) + " m";
                            return qsTr("%1  •  %2 Photos").arg(distStr).arg(surveyParams.cameraTriggerCount);
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        color: CompanyTheme.textSecondary
                        font.family: CompanyTheme.fontMono
                        font.pointSize: 6.5
                        text: qsTr("Pass 1: %1 m + Pass 2: %2 m").arg(Math.round(surveyParams.pass1DistanceM)).arg(Math.round(surveyParams.pass2DistanceM))
                        visible: surveyParams.doubleGrid
                    }
                }
            }
        }

        // Camera Trigger Points Preview (Photogrammetry Survey)
        MapItemView {
            model: (root.workflowMode === "plan" && surveyParams.showTriggerPoints && surveyParams.surveyItem) ? surveyParams.cameraTriggerCoordinates() : []

            delegate: MapQuickItem {
                required property var modelData

                anchorPoint.x: 4
                anchorPoint.y: 4
                coordinate: modelData
                z: QGroundControl.zOrderMapItems + 2

                sourceItem: Rectangle {
                    border.color: "#0A0E14"
                    border.width: 1
                    color: CompanyTheme.djiCyan
                    height: 8
                    radius: 4
                    width: 8
                }
            }
        }

        // 2. Geodesic Flight Path Lines Connecting Waypoints
        MissionLineView {
            model: root._missionController ? root._missionController.simpleFlightPathSegments : null
        }

        // 3. Direction Arrows along Segments
        MapItemView {
            model: root._missionController ? root._missionController.directionArrows : null

            delegate: MapLineArrow {
                id: dirArrow

                required property var object

                arrowPosition: 3
                fromCoord: dirArrow.object ? dirArrow.object.coordinate1 : undefined
                toCoord: dirArrow.object ? dirArrow.object.coordinate2 : undefined
                z: QGroundControl.zOrderWaypointLines + 1
            }
        }

        // 4. Vehicles on Map
        MapItemView {
            model: QGroundControl.multiVehicleManager.vehicles

            delegate: VehicleMapItem {
                id: vItem

                required property var object

                coordinate: vItem.object.coordinate
                map: editorMap
                size: ScreenTools.defaultFontPixelHeight * 2.8
                vehicle: vItem.object
                z: QGroundControl.zOrderVehicles
            }
        }

        // 5. Planned Home Position Marker
        MapQuickItem {
            id: plannedHomeMarker

            readonly property var homeCoord: root._missionController ? root._missionController.plannedHomePosition : QtPositioning.coordinate()

            anchorPoint.x: homeIcon.width / 2
            anchorPoint.y: homeIcon.height / 2
            coordinate: homeCoord && homeCoord.isValid ? homeCoord : QtPositioning.coordinate()
            visible: homeCoord && homeCoord.isValid
            z: QGroundControl.zOrderMapItems

            sourceItem: Rectangle {
                id: homeIcon

                border.color: CompanyTheme.warning
                border.width: 1.5
                color: Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.25)
                height: 26
                radius: 13
                width: 26

                Image {
                    anchors.centerIn: parent
                    fillMode: Image.PreserveAspectFit
                    height: 14
                    source: "/qmlimages/MapHome.svg"
                    sourceSize.height: 14
                    sourceSize.width: 14
                    width: 14
                }
            }
        }
    }

    AirspaceZonesControl {
        anchors.right: parent.right
        anchors.rightMargin: CompanyTheme.spacingMd
        anchors.top: topCommandStrip.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        z: 12
    }

    // Floating Map Controls (Zoom In/Out + Recenter - Right Side)
    ColumnLayout {
        id: mapZoomTools

        anchors.bottom: bottomExecutionStrip.top
        anchors.margins: CompanyTheme.spacingMd
        anchors.right: parent.right
        spacing: CompanyTheme.spacingXs
        z: 15

        Rectangle {
            Layout.preferredHeight: 32
            Layout.preferredWidth: 32
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCardElevated
            radius: CompanyTheme.radiusSm

            Text {
                anchors.centerIn: parent
                color: CompanyTheme.textPrimary
                font.bold: true
                font.pointSize: CompanyTheme.fontTitle
                text: "+"
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor

                onClicked: editorMap.zoomLevel = Math.min(21, editorMap.zoomLevel + 1)
            }
        }

        Rectangle {
            Layout.preferredHeight: 32
            Layout.preferredWidth: 32
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCardElevated
            radius: CompanyTheme.radiusSm

            Text {
                anchors.centerIn: parent
                color: CompanyTheme.textPrimary
                font.bold: true
                font.pointSize: CompanyTheme.fontTitle
                text: "−"
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor

                onClicked: editorMap.zoomLevel = Math.max(2, editorMap.zoomLevel - 1)
            }
        }

        Rectangle {
            Layout.preferredHeight: 32
            Layout.preferredWidth: 32
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCardElevated
            radius: CompanyTheme.radiusSm

            IconVector {
                anchors.centerIn: parent
                color: CompanyTheme.primary
                name: "location"
                size: 14
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor

                onClicked: {
                    if (root._hasValidCoord) {
                        editorMap.center = root._vehicleCoord;
                    } else {
                        mapFitFunctions.fitMapViewportToMissionItems();
                    }
                }
            }
        }
    }

    // ====================================================================
    // 3. DJI FLIGHT TASK & CREATE PLAN DRAWER (Left Overlay - FlightHub 2)
    // ====================================================================
    Rectangle {
        id: queuePanel

        anchors.bottom: bottomExecutionStrip.top
        anchors.bottomMargin: CompanyTheme.spacingSm
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingSm
        anchors.top: topCommandStrip.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        border.color: CompanyTheme.borderGlass
        border.width: 1
        clip: true
        color: CompanyTheme.bgGlass
        radius: CompanyTheme.radiusMd
        width: 315
        z: 10

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: CompanyTheme.spacingMd
            spacing: CompanyTheme.spacingSm

            // 1. Task Header / Breadcrumb
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    color: CompanyTheme.djiCyan
                    font.bold: true
                    font.pointSize: CompanyTheme.fontSmall
                    text: "❮"
                }

                Text {
                    color: CompanyTheme.textPrimary
                    font.bold: true
                    font.letterSpacing: 0.8
                    font.pointSize: CompanyTheme.fontSmall
                    text: qsTr("AUTONOMOUS FLIGHT TASK")
                }

                Item {
                    Layout.fillWidth: true
                }

                Text {
                    color: CompanyTheme.djiCyan
                    font.bold: true
                    font.pointSize: CompanyTheme.fontTiny
                    text: qsTr("%1 Waypoints").arg(root._flightItemCount)
                }
            }

            // 2. Device & RTK Status Banner
            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgOverlayDark
                border.color: CompanyTheme.borderGlass
                border.width: 1
                color: Qt.rgba(0.04, 0.06, 0.09, 0.85)
                height: 38
                radius: CompanyTheme.radiusSm

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 6

                    Rectangle {
                        Layout.preferredHeight: 6
                        Layout.preferredWidth: 6
                        color: root._hasVehicle ? CompanyTheme.success : CompanyTheme.warning
                        radius: 3
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        Text {
                            color: CompanyTheme.textPrimary
                            font.bold: true
                            font.pointSize: CompanyTheme.fontTiny
                            text: root._hasVehicle ? qsTr("UAS #%1 Telemetry Linked").arg(CompanyTelemetry.vehicleId) : qsTr("No Vehicle Linked (Editor Mode)")
                        }

                        Text {
                            color: CompanyTheme.textMuted
                            font.pointSize: 6
                            text: root._hasVehicle ? (CompanyTelemetry.gpsCountStr + " sats • " + CompanyTelemetry.gpsLockString) : qsTr("Tactical Route Design")
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 18
                        color: root.positioningAccuracy === "RTK" ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                        implicitWidth: 60
                        radius: 3

                        Text {
                            anchors.centerIn: parent
                            color: "#FFFFFF"
                            font.bold: true
                            font.pointSize: 7
                            text: root.positioningAccuracy === "RTK" ? "RTK FIX" : "GNSS 3D"
                        }
                    }
                }
            }

            // 3. Path Shape / Mode Selector (Only shown in Create a Plan mode: Circle, Square, Manual Waypoint)
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: root.workflowMode === "plan"

                Text {
                    Layout.preferredWidth: 58
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    text: qsTr("Mapping:")
                }

                Row {
                    Layout.fillWidth: true
                    spacing: 4

                    Rectangle {
                        border.color: root.pathMode === "Circle" ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                        color: root.pathMode === "Circle" ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                        height: 24
                        radius: CompanyTheme.radiusSm
                        width: 54

                        Row {
                            anchors.centerIn: parent
                            spacing: 4

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                border.color: root.pathMode === "Circle" ? "#FFFFFF" : CompanyTheme.textSecondary
                                border.width: 1.4
                                color: "transparent"
                                height: 8
                                radius: 4
                                width: 8
                            }

                            Text {
                                color: root.pathMode === "Circle" ? "#FFFFFF" : CompanyTheme.textSecondary
                                font.bold: true
                                font.pointSize: 7
                                text: qsTr("Circle")
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.generateCirclePath()
                        }
                    }

                    Rectangle {
                        border.color: root.pathMode === "Square" ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                        color: root.pathMode === "Square" ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                        height: 24
                        radius: CompanyTheme.radiusSm
                        width: 56

                        Row {
                            anchors.centerIn: parent
                            spacing: 4

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                border.color: root.pathMode === "Square" ? "#FFFFFF" : CompanyTheme.textSecondary
                                border.width: 1.4
                                color: "transparent"
                                height: 8
                                radius: 1.5
                                width: 8
                            }

                            Text {
                                color: root.pathMode === "Square" ? "#FFFFFF" : CompanyTheme.textSecondary
                                font.bold: true
                                font.pointSize: 7
                                text: qsTr("Square")
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.generateSquarePath()
                        }
                    }

                    Rectangle {
                        border.color: root.pathMode === "Waypoint" ? CompanyTheme.primary : CompanyTheme.borderCard
                        color: root.pathMode === "Waypoint" ? CompanyTheme.primary : CompanyTheme.bgCard
                        height: 24
                        radius: CompanyTheme.radiusSm
                        width: 64

                        Row {
                            anchors.centerIn: parent
                            spacing: 4

                            IconVector {
                                anchors.verticalCenter: parent.verticalCenter
                                color: root.pathMode === "Waypoint" ? "#FFFFFF" : CompanyTheme.textSecondary
                                name: "target"
                                size: 9
                            }

                            Text {
                                color: root.pathMode === "Waypoint" ? "#FFFFFF" : CompanyTheme.textSecondary
                                font.bold: true
                                font.pointSize: 7
                                text: qsTr("Waypoint")
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: {
                                if (root._itemCount > 0) {
                                    planMasterController.removeAll();
                                }
                                root._customSurveyItem = null;
                                root.workflowMode = "plan";
                                root.pathMode = "Waypoint";
                                root.addWaypointMode = true;
                            }
                        }
                    }
                }
            }

            // 3b. Double Grid Toggle (Only shown in Create a Plan mode)
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: root.workflowMode === "plan"

                Text {
                    Layout.preferredWidth: 58
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    text: qsTr("Grid:")
                }

                Rectangle {
                    Layout.fillWidth: true
                    border.color: root.doubleGridEnabled ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                    color: root.doubleGridEnabled ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                    height: 24
                    radius: CompanyTheme.radiusSm

                    Row {
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            color: root.doubleGridEnabled ? "#FFFFFF" : CompanyTheme.textSecondary
                            font.bold: true
                            font.pointSize: 7
                            text: root.doubleGridEnabled ? qsTr("Double Grid: ON (90° Crosshatch)") : qsTr("Double Grid: OFF (Single Pass)")
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor

                        onClicked: {
                            root.doubleGridEnabled = !root.doubleGridEnabled;
                            surveyParams.doubleGrid = root.doubleGridEnabled;
                            if (root._visualItems && root._itemCount > 0) {
                                for (var i = 0; i < root._itemCount; ++i) {
                                    var itm = root._visualItems.get(i);
                                    if (itm && itm.refly90Degrees !== undefined) {
                                        itm.refly90Degrees.rawValue = root.doubleGridEnabled;
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 3b2. Automatic Return-to-Home (RTL) Toggle
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    Layout.preferredWidth: 58
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    text: qsTr("End:")
                }

                Rectangle {
                    Layout.fillWidth: true
                    border.color: root.autoReturnToHome ? CompanyTheme.success : CompanyTheme.borderCard
                    color: root.autoReturnToHome ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2) : CompanyTheme.bgCard
                    height: 24
                    radius: CompanyTheme.radiusSm

                    Text {
                        anchors.centerIn: parent
                        color: root.autoReturnToHome ? CompanyTheme.success : CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: 7
                        text: root.autoReturnToHome ? qsTr("Auto Return Home (RTL): ON") : qsTr("Auto Return Home (RTL): OFF")
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor

                        onClicked: {
                            root.autoReturnToHome = !root.autoReturnToHome;
                            if (!root._missionController || !root._visualItems || root._visualItems.count <= 1)
                                return;
                            if (root.autoReturnToHome) {
                                root._ensureTakeoffAndReturnHome(_activeCenterCoord());
                            } else {
                                var lastIdx = root._visualItems.count - 1;
                                if (lastIdx > 0 && root._isRtlOrLandItem(root._visualItems.get(lastIdx))) {
                                    root._missionController.removeVisualItem(lastIdx);
                                }
                            }
                        }
                    }
                }
            }

            // 3b3. Photos for a map, taken while the mission is flown
            MappingPanel {
                Layout.fillWidth: true
            }

            // 3c. Collapsible Flight Parameters (Photogrammetry Survey Planner)
            FlightParametersPanel {
                id: flightParamsCard

                Layout.fillWidth: true
                params: surveyParams
                visible: root.workflowMode === "plan"
            }

            // 5. Fast Altitude Stepper Controls
            Rectangle {
                Layout.fillWidth: true
                height: 52
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgOverlayDark
                border.color: CompanyTheme.borderGlass
                border.width: 1
                color: Qt.rgba(0.04, 0.06, 0.09, 0.85)
                height: 52
                radius: CompanyTheme.radiusSm

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 2

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        color: CompanyTheme.djiCyan
                        font.bold: true
                        font.pointSize: 7
                        text: root._selectedItem ? qsTr("WAYPOINT %1 ALTITUDE").arg(root._selectedItem.sequenceNumber) : qsTr("CRUISE ALTITUDE (ALL WPS)")
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        spacing: 3

                        Repeater {
                            model: [-50, -10, -1]

                            Rectangle {
                                id: negStepBtn

                                required property int modelData

                                border.color: CompanyTheme.borderCard
                                color: negStepMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                                height: 22
                                radius: 3
                                width: 34

                                Text {
                                    anchors.centerIn: parent
                                    color: CompanyTheme.textSecondary
                                    font.bold: true
                                    font.family: CompanyTheme.fontMono
                                    font.pointSize: 7
                                    text: negStepBtn.modelData.toString()
                                }

                                MouseArea {
                                    id: negStepMouse

                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor

                                    onClicked: root.stepAltitude(negStepBtn.modelData)
                                }
                            }
                        }

                        // Current Altitude Display Box
                        Rectangle {
                            Layout.fillWidth: true
                            border.color: CompanyTheme.djiCyan
                            border.width: 1
                            color: CompanyTheme.djiBlueDim
                            height: 22
                            radius: 3

                            Text {
                                anchors.centerIn: parent
                                color: "#FFFFFF"
                                font.bold: true
                                font.family: CompanyTheme.fontMono
                                font.pointSize: CompanyTheme.fontSmall
                                text: {
                                    if (root._selectedItem && root._selectedItem.isSimpleItem && root._selectedItem.altitude) {
                                        return Number(root._selectedItem.altitude.rawValue).toFixed(1) + " m";
                                    }
                                    return Math.round(root.defaultAltitude) + " m";
                                }
                            }
                        }

                        Repeater {
                            model: [1, 10, 50]

                            Rectangle {
                                id: posStepBtn

                                required property int modelData

                                border.color: CompanyTheme.borderCard
                                color: posStepMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                                height: 22
                                radius: 3
                                width: 34

                                Text {
                                    anchors.centerIn: parent
                                    color: CompanyTheme.textSecondary
                                    font.bold: true
                                    font.family: CompanyTheme.fontMono
                                    font.pointSize: 7
                                    text: "+" + posStepBtn.modelData.toString()
                                }

                                MouseArea {
                                    id: posStepMouse

                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor

                                    onClicked: root.stepAltitude(posStepBtn.modelData)
                                }
                            }
                        }
                    }
                }
            }

            // 6. Pre-Flight Mission Health Overview
            Rectangle {
                Layout.fillWidth: true
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgOverlayDark
                border.color: missionHealth.ready ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.3) : CompanyTheme.borderCard
                border.width: 1
                color: Qt.rgba(0.04, 0.06, 0.09, 0.85)
                implicitHeight: healthCol.implicitHeight + 12
                radius: CompanyTheme.radiusSm

                ColumnLayout {
                    id: healthCol

                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            color: CompanyTheme.textSecondary
                            font.bold: true
                            font.letterSpacing: 0.5
                            font.pointSize: 7
                            text: qsTr("PRE-FLIGHT CHECKS")
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        Text {
                            color: missionHealth.ready ? CompanyTheme.success : (missionHealth.passedChecks >= 4 ? CompanyTheme.warning : CompanyTheme.danger)
                            font.bold: true
                            font.pointSize: 7
                            text: qsTr("%1/%2 Passed").arg(missionHealth.passedChecks).arg(missionHealth.totalChecks)
                        }
                    }
                }
            }

            // 7. Waypoint List View
            ListView {
                id: queueList

                Layout.fillHeight: true
                Layout.fillWidth: true
                clip: true
                model: root._visualItems
                spacing: 4

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                }
                delegate: Rectangle {
                    id: itemDelegate

                    required property int index
                    readonly property bool isCurrentExec: itemDelegate.object ? itemDelegate.object.isCurrentItem : false
                    readonly property bool isSelected: root._selectedVIIndex === itemDelegate.index
                    required property var object

                    Layout.fillWidth: true
                    border.color: {
                        if (itemDelegate.isCurrentExec)
                            return CompanyTheme.warning;
                        if (itemDelegate.isSelected)
                            return CompanyTheme.djiCyan;
                        return CompanyTheme.borderCard;
                    }
                    border.width: (itemDelegate.isSelected || itemDelegate.isCurrentExec) ? 1.5 : 1
                    color: {
                        if (itemDelegate.isCurrentExec)
                            return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.18);
                        if (itemDelegate.isSelected)
                            return CompanyTheme.djiBlueDim;
                        return queueMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardElevated;
                    }
                    height: 42
                    radius: CompanyTheme.radiusSm
                    width: queueList.width

                    MouseArea {
                        id: queueMouse

                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true

                        onClicked: {
                            if (itemDelegate.object) {
                                root._missionController.setCurrentPlanViewSeqNum(itemDelegate.object.sequenceNumber, true);
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        // Sequence Number Badge
                        Rectangle {
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: 20
                            color: itemDelegate.isSelected ? CompanyTheme.djiBlue : CompanyTheme.bgInput
                            radius: 10

                            Text {
                                anchors.centerIn: parent
                                color: itemDelegate.isSelected ? "#FFFFFF" : CompanyTheme.textSecondary
                                font.bold: true
                                font.pointSize: 7
                                text: itemDelegate.object ? itemDelegate.object.sequenceNumber : (itemDelegate.index + 1)
                            }
                        }

                        // Command Name & Coordinates
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                color: itemDelegate.isSelected ? CompanyTheme.djiCyan : CompanyTheme.textPrimary
                                elide: Text.ElideRight
                                font.bold: true
                                font.pointSize: CompanyTheme.fontTiny
                                text: itemDelegate.object ? itemDelegate.object.commandName : qsTr("Waypoint")
                            }

                            Text {
                                color: CompanyTheme.textMuted
                                elide: Text.ElideRight
                                font.family: CompanyTheme.fontMono
                                font.pointSize: 6
                                text: {
                                    if (!itemDelegate.object)
                                        return "--";
                                    if (itemDelegate.object.specifiesCoordinate) {
                                        var c = itemDelegate.object.coordinate;
                                        return CompanyTelemetry.positionText(c.latitude, c.longitude, 4);
                                    }
                                    return itemDelegate.object.commandDescription || "";
                                }
                            }
                        }

                        // Altitude
                        Text {
                            color: CompanyTheme.textSecondary
                            font.family: CompanyTheme.fontMono
                            font.pointSize: CompanyTheme.fontTiny
                            text: {
                                if (itemDelegate.object && itemDelegate.object.isSimpleItem && itemDelegate.object.altitude) {
                                    return itemDelegate.object.altitude.valueString + " " + itemDelegate.object.altitude.units;
                                }
                                return "";
                            }
                        }

                        // Edit Waypoint Button
                        Rectangle {
                            Layout.preferredHeight: 22
                            Layout.preferredWidth: 22
                            border.color: wpEditMouse.containsMouse ? CompanyTheme.djiCyan : CompanyTheme.borderSubtle
                            border.width: 1
                            color: wpEditMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgInput
                            radius: 5
                            visible: itemDelegate.index > 0 && !root._isMissionActive

                            IconVector {
                                anchors.centerIn: parent
                                color: wpEditMouse.containsMouse ? CompanyTheme.djiCyan : CompanyTheme.textSecondary
                                name: "edit"
                                size: 12
                            }

                            MouseArea {
                                id: wpEditMouse

                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                hoverEnabled: true

                                onClicked: {
                                    if (itemDelegate.object) {
                                        root._missionController.setCurrentPlanViewSeqNum(itemDelegate.object.sequenceNumber, true);
                                        waypointEditModal.openForItem(itemDelegate.object, itemDelegate.index);
                                    }
                                }
                            }
                        }

                        // Delete Waypoint Button
                        Rectangle {
                            Layout.preferredHeight: 22
                            Layout.preferredWidth: 22
                            border.color: wpDeleteMouse.containsMouse ? CompanyTheme.danger : CompanyTheme.borderSubtle
                            border.width: 1
                            color: wpDeleteMouse.containsMouse ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.22) : CompanyTheme.bgInput
                            radius: 5
                            visible: itemDelegate.index > 0 && !root._isMissionActive

                            IconVector {
                                anchors.centerIn: parent
                                color: wpDeleteMouse.containsMouse ? CompanyTheme.danger : CompanyTheme.textSecondary
                                name: "delete"
                                size: 12
                            }

                            MouseArea {
                                id: wpDeleteMouse

                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                hoverEnabled: true

                                onClicked: {
                                    if (root._missionController && itemDelegate.index > 0) {
                                        root._missionController.removeVisualItem(itemDelegate.index);
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 8. Drawer Bottom Action Buttons (Clear & Upload)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Button {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32

                    background: Rectangle {
                        border.color: CompanyTheme.danger
                        color: parent.hovered ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2) : "transparent"
                        radius: CompanyTheme.radiusSm
                    }
                    contentItem: Text {
                        color: CompanyTheme.danger
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Clear All")
                    }

                    onClicked: {
                        if (root._itemCount > 0)
                            planMasterController.removeAll();
                    }
                }

                Button {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    enabled: root._flightItemCount > 0 && !root._syncInProgress

                    background: Rectangle {
                        border.color: parent.enabled ? CompanyTheme.success : CompanyTheme.borderCard
                        color: parent.hovered ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2) : "transparent"
                        radius: CompanyTheme.radiusSm
                    }
                    contentItem: Text {
                        color: parent.enabled ? CompanyTheme.success : CompanyTheme.textMuted
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Save")
                    }

                    onClicked: root.saveMissionPlan()
                }

                Button {
                    id: djiUploadBtn

                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    enabled: root._hasVehicle && !root._syncInProgress && root._itemCount > 0 && !root._isMissionActive

                    background: Rectangle {
                        border.color: djiUploadBtn.enabled ? CompanyTheme.djiCyan : "transparent"
                        border.width: 1
                        color: {
                            if (!djiUploadBtn.enabled)
                                return CompanyTheme.bgInput;
                            return djiUploadBtn.hovered ? CompanyTheme.djiBlueHover : CompanyTheme.djiBlue;
                        }
                        radius: CompanyTheme.radiusSm
                    }
                    contentItem: Text {
                        color: djiUploadBtn.enabled ? "#FFFFFF" : CompanyTheme.textMuted
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Upload Mission")
                    }

                    onClicked: root.initiateMissionUpload()
                }
            }
        }
    }

    // ====================================================================
    // 3b. DOCKED SURVEY FLIGHT PARAMETERS INSPECTOR DRAWER
    // ====================================================================
    FlightParametersDrawer {
        id: flightParamsDrawer

        anchors.bottom: bottomExecutionStrip.top
        anchors.bottomMargin: CompanyTheme.spacingSm
        anchors.left: queuePanel.right
        anchors.leftMargin: CompanyTheme.spacingSm
        anchors.top: topCommandStrip.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        params: surveyParams
        visible: root.workflowMode === "plan" && flightParamsCard.drawerOpen
        z: 25

        onCloseRequested: flightParamsCard.drawerOpen = false
        onVisibleChanged: {
            if (visible) {
                if (root._missionController && surveyParams.surveyItem) {
                    root._missionController.setCurrentPlanViewSeqNum(surveyParams.surveyItem.sequenceNumber, true);
                }
                editorMap.pan(-165, 0);
            } else {
                editorMap.pan(165, 0);
            }
        }
    }

    MapCoverageNotice {
        anchors.bottom: bottomExecutionStrip.top
        anchors.bottomMargin: CompanyTheme.spacingSm
        anchors.horizontalCenter: parent.horizontalCenter
        missionItems: root._visualItems
        z: 10
    }

    // ====================================================================
    // 4. FLOATING BOTTOM MISSION EXECUTION & PROGRESS BAR (DJI Glass HUD)
    // ====================================================================
    Rectangle {
        id: bottomExecutionStrip

        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: CompanyTheme.spacingSm
        anchors.right: parent.right
        border.color: CompanyTheme.borderGlass
        border.width: 1
        color: CompanyTheme.bgGlass
        height: 56
        radius: CompanyTheme.radiusMd
        z: 10

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: CompanyTheme.spacingMd
            anchors.rightMargin: CompanyTheme.spacingMd
            spacing: CompanyTheme.spacingLg

            // Execution Status Icon & Heading
            RowLayout {
                spacing: 8

                Rectangle {
                    Layout.preferredHeight: 32
                    Layout.preferredWidth: 32
                    border.color: {
                        if (root._missionCompleted)
                            return CompanyTheme.success;
                        if (root._inMissionMode || (root._isArmed && root._isFlying))
                            return CompanyTheme.warning;
                        return CompanyTheme.borderCard;
                    }
                    color: {
                        if (root._missionCompleted)
                            return Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2);
                        if (root._inMissionMode || (root._isArmed && root._isFlying))
                            return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.2);
                        return CompanyTheme.bgInput;
                    }
                    radius: CompanyTheme.radiusSm

                    IconVector {
                        anchors.centerIn: parent
                        color: {
                            if (root._missionCompleted)
                                return CompanyTheme.success;
                            if (root._inMissionMode || (root._isArmed && root._isFlying))
                                return CompanyTheme.warning;
                            return CompanyTheme.textSecondary;
                        }
                        name: "flight"
                        size: 16
                    }
                }

                ColumnLayout {
                    spacing: 1

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: qsTr("MISSION PROGRESS")
                    }

                    Text {
                        color: {
                            if (root._missionCompleted)
                                return CompanyTheme.success;
                            if (root._inMissionMode || (root._isArmed && root._isFlying))
                                return CompanyTheme.warning;
                            return CompanyTheme.textPrimary;
                        }
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        text: {
                            if (!root._hasVehicle)
                                return qsTr("No Vehicle");
                            if (root._missionCompleted)
                                return qsTr("Mission Complete");
                            if (root._inMissionMode) {
                                var currentFlightWP = Math.max(1, Math.min(root._flightItemCount, root._currentMissionIndex));
                                return qsTr("Tracking Waypoint %1 of %2").arg(currentFlightWP).arg(root._flightItemCount);
                            }
                            if (root._isArmed && root._isFlying) {
                                if (root._hasVehicle && root._activeVehicle && root._flightMode === root._activeVehicle.pauseFlightMode) {
                                    return qsTr("Mission Paused");
                                }
                                return qsTr("Standby (In Flight)");
                            }
                            if (root._isArmed)
                                return qsTr("Armed (Standby)");
                            return qsTr("Vehicle Disarmed");
                        }
                    }
                }
            }

            // Progress Bar
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        color: CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        text: qsTr("Completion")
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Text {
                        color: CompanyTheme.textPrimary
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                        font.pointSize: CompanyTheme.fontTiny
                        text: Math.round(root._missionExecutionPct * 100) + "%"
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    color: CompanyTheme.bgInput
                    radius: 3

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.top: parent.top
                        color: root._missionCompleted ? CompanyTheme.success : CompanyTheme.primary
                        radius: 3
                        width: parent.width * Math.max(0, Math.min(1.0, root._missionExecutionPct))
                    }
                }
            }

            // Execution Controls: Start, Pause, Resume, RTL
            RowLayout {
                spacing: CompanyTheme.spacingSm

                // Start Mission Button
                Button {
                    id: startMissionBtn

                    Layout.preferredHeight: 34
                    enabled: root._hasVehicle && CompanyTelemetry.communicationValid && root._hasMissionItems && !root._inMissionMode
                    implicitWidth: 120

                    background: Rectangle {
                        color: {
                            if (!startMissionBtn.enabled)
                                return CompanyTheme.bgInput;
                            return startMissionBtn.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary;
                        }
                        radius: CompanyTheme.radiusSm
                    }
                    contentItem: Text {
                        color: startMissionBtn.enabled ? CompanyTheme.textLight : CompanyTheme.textMuted
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Start Mission")
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        if (root._hasVehicle && CompanyTelemetry.communicationValid && root._hasMissionItems && !root._inMissionMode) {
                            root.flightActionRequested("START_MISSION");
                        }
                    }
                }

                // Pause / Hold Button
                Button {
                    id: pauseBtn

                    Layout.preferredHeight: 34
                    enabled: root._hasVehicle && CompanyTelemetry.communicationValid && root._isArmed
                    implicitWidth: 80

                    background: Rectangle {
                        border.color: CompanyTheme.borderCard
                        color: pauseBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusSm
                    }
                    contentItem: Text {
                        color: pauseBtn.enabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Pause")
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        if (root._hasVehicle && CompanyTelemetry.communicationValid && root._isArmed) {
                            root.flightActionRequested("HOLD");
                        }
                    }
                }

                // Return To Launch (RTL) Button
                Button {
                    id: rtlMissionBtn

                    Layout.preferredHeight: 34
                    enabled: root._hasVehicle && CompanyTelemetry.communicationValid && root._isArmed
                    implicitWidth: 70

                    background: Rectangle {
                        border.color: CompanyTheme.borderCard
                        color: rtlMissionBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusSm
                    }
                    contentItem: Text {
                        color: rtlMissionBtn.enabled ? CompanyTheme.textSecondary : CompanyTheme.textMuted
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("RTL")
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        if (root._hasVehicle && CompanyTelemetry.communicationValid && root._isArmed) {
                            root.flightActionRequested("RTL");
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: uploadSuccessTimer

        interval: 4500
        repeat: false

        onTriggered: root._showUploadSuccess = false
    }

    Rectangle {
        id: uploadStatusBanner

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: topCommandStrip.bottom
        anchors.topMargin: 10
        border.color: root._syncInProgress ? CompanyTheme.djiCyan : CompanyTheme.success
        border.width: 1.5
        color: root._syncInProgress ? CompanyTheme.bgOverlayDark : Qt.rgba(0.06, 0.22, 0.12, 0.94)
        height: uploadBannerCol.implicitHeight + 16
        radius: CompanyTheme.radiusMd
        visible: root._syncInProgress || root._showUploadSuccess
        width: Math.max(290, uploadBannerCol.implicitWidth + 28)
        z: 35

        ColumnLayout {
            id: uploadBannerCol

            anchors.centerIn: parent
            spacing: 6

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                IconVector {
                    color: root._syncInProgress ? CompanyTheme.djiCyan : CompanyTheme.success
                    name: root._syncInProgress ? "upload" : "check_circle"
                    size: 15
                }

                Text {
                    color: "#FFFFFF"
                    font.bold: true
                    font.pointSize: CompanyTheme.fontSmall
                    text: root._syncInProgress ? qsTr("Uploading Mission to Drone (%1 Waypoints)…").arg(root._flightItemCount) : qsTr("Mission Uploaded to Drone · %1 Waypoints Synced").arg(root._flightItemCount)
                }
            }

            ProgressBar {
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                from: 0
                indeterminate: !(root._missionController && root._missionController.progressPct > 0)
                to: 1
                value: root._missionController && root._missionController.progressPct !== undefined ? root._missionController.progressPct : 0
                visible: root._syncInProgress
            }
        }
    }

    // ====================================================================
    // 7. WAYPOINT EDIT MODAL
    // ====================================================================
    Rectangle {
        id: waypointEditModal

        property string altUnits: "m"
        property int targetIndex: -1
        property var targetItem: null
        /// Coordinate system the position is typed in
        property int entrySystem: CoordinateDisplay.Geographic
        property string openedPosition: ""

        function typedPosition() {
            return [latInput.text, lonInput.text, zoneInput.text].join("|");
        }

        function openForItem(item, viIndex) {
            if (!item)
                return;
            targetItem = item;
            targetIndex = viIndex;
            var grid = item.specifiesCoordinate ? CompanyTelemetry.gridPosition(item.coordinate.latitude, item.coordinate.longitude) : {};
            entrySystem = grid.name !== undefined ? CoordinateDisplay.system : CoordinateDisplay.Geographic;
            if (grid.name !== undefined) {
                latInput.text = grid.easting.toFixed(2);
                lonInput.text = grid.northing.toFixed(2);
            } else {
                latInput.text = item.specifiesCoordinate ? item.coordinate.latitude.toFixed(7) : "";
                lonInput.text = item.specifiesCoordinate ? item.coordinate.longitude.toFixed(7) : "";
            }
            zoneInput.text = grid.zone || "";
            openedPosition = typedPosition();
            if (item.isSimpleItem && item.altitude) {
                altInput.text = Number(item.altitude.value).toFixed(1);
                altUnits = item.altitude.units || "m";
            } else {
                altInput.text = "";
                altUnits = "m";
            }
            if (item.gridAngle) {
                surveyAngleInput.text = Number(item.gridAngle.rawValue).toFixed(1);
                surveyAltInput.text = (item.cameraCalc && item.cameraCalc.distanceToSurface) ? Number(item.cameraCalc.distanceToSurface.rawValue).toFixed(1) : "30.0";
            } else {
                surveyAngleInput.text = "";
                surveyAltInput.text = "";
            }
            editErrorText.text = "";
            visible = true;
        }

        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
        visible: false
        z: 50

        MouseArea {
            anchors.fill: parent

            onClicked: waypointEditModal.visible = false
        }

        Rectangle {
            anchors.centerIn: parent
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCard
            implicitHeight: wpEditCol.implicitHeight + 32
            radius: CompanyTheme.radiusLg
            width: 340

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                id: wpEditCol

                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        color: CompanyTheme.textPrimary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontMedium
                        text: waypointEditModal.targetItem ? qsTr("Edit Waypoint #%1").arg(waypointEditModal.targetItem.sequenceNumber) : qsTr("Edit Waypoint")
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Button {
                        flat: true
                        text: "✕"

                        onClicked: waypointEditModal.visible = false
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: waypointEditModal.entrySystem === CoordinateDisplay.Utm

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: qsTr("UTM zone (for example 45N)")
                    }

                    TextField {
                        id: zoneInput

                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: CompanyTheme.bgInput
                            radius: CompanyTheme.radiusSm
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: waypointEditModal.targetItem && waypointEditModal.targetItem.specifiesCoordinate

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: waypointEditModal.entrySystem === CoordinateDisplay.Utm ? qsTr("Easting (UTM, m)")
                            : waypointEditModal.entrySystem === CoordinateDisplay.KalianpurIIb ? qsTr("Easting (Kalianpur Zone IIB, m)")
                            : qsTr("Latitude")
                    }

                    TextField {
                        id: latInput

                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: CompanyTheme.bgInput
                            radius: CompanyTheme.radiusSm
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: waypointEditModal.targetItem && waypointEditModal.targetItem.specifiesCoordinate

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: waypointEditModal.entrySystem === CoordinateDisplay.Utm ? qsTr("Northing (UTM, m)")
                            : waypointEditModal.entrySystem === CoordinateDisplay.KalianpurIIb ? qsTr("Northing (Kalianpur Zone IIB, m)")
                            : qsTr("Longitude")
                    }

                    TextField {
                        id: lonInput

                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: CompanyTheme.bgInput
                            radius: CompanyTheme.radiusSm
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: waypointEditModal.targetItem && waypointEditModal.targetItem.isSimpleItem && waypointEditModal.targetItem.altitude

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: qsTr("Altitude (%1)").arg(waypointEditModal.altUnits)
                    }

                    TextField {
                        id: altInput

                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: CompanyTheme.bgInput
                            radius: CompanyTheme.radiusSm
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: waypointEditModal.targetItem && waypointEditModal.targetItem.gridAngle !== undefined

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: qsTr("Survey Altitude (m)")
                    }

                    TextField {
                        id: surveyAltInput

                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: CompanyTheme.bgInput
                            radius: CompanyTheme.radiusSm
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: waypointEditModal.targetItem && waypointEditModal.targetItem.gridAngle !== undefined

                    Text {
                        color: CompanyTheme.textSecondary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontTiny
                        text: qsTr("Survey Grid Angle (°)")
                    }

                    TextField {
                        id: surveyAngleInput

                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: CompanyTheme.bgInput
                            radius: CompanyTheme.radiusSm
                        }
                    }
                }

                Text {
                    id: editErrorText

                    Layout.fillWidth: true
                    color: CompanyTheme.danger
                    font.pointSize: CompanyTheme.fontTiny
                    visible: text.length > 0
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Button {
                        enabled: waypointEditModal.targetIndex > 0
                        text: qsTr("Delete")

                        background: Rectangle {
                            border.color: CompanyTheme.danger
                            color: parent.hovered ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2) : "transparent"
                            radius: CompanyTheme.radiusSm
                        }
                        contentItem: Text {
                            color: CompanyTheme.danger
                            font.bold: true
                            font.pointSize: CompanyTheme.fontTiny
                            horizontalAlignment: Text.AlignHCenter
                            text: parent.text
                            verticalAlignment: Text.AlignVCenter
                        }

                        onClicked: {
                            if (root._missionController && waypointEditModal.targetIndex > 0) {
                                root._missionController.removeVisualItem(waypointEditModal.targetIndex);
                            }
                            waypointEditModal.visible = false;
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Button {
                        text: qsTr("Cancel")

                        onClicked: waypointEditModal.visible = false
                    }

                    Button {
                        text: qsTr("Save")

                        background: Rectangle {
                            color: parent.hovered ? CompanyTheme.djiBlueHover : CompanyTheme.djiBlue
                            radius: CompanyTheme.radiusSm
                        }
                        contentItem: Text {
                            color: "#FFFFFF"
                            font.bold: true
                            font.pointSize: CompanyTheme.fontTiny
                            horizontalAlignment: Text.AlignHCenter
                            text: parent.text
                            verticalAlignment: Text.AlignVCenter
                        }

                        onClicked: {
                            var item = waypointEditModal.targetItem;
                            if (!item) {
                                waypointEditModal.visible = false;
                                return;
                            }
                            // Rounding must not move a position that was not edited
                            if (item.specifiesCoordinate && waypointEditModal.typedPosition() !== waypointEditModal.openedPosition) {
                                var typed = CoordinateDisplay.parse(waypointEditModal.entrySystem, latInput.text, lonInput.text, zoneInput.text);
                                if (typed.error !== undefined) {
                                    editErrorText.text = typed.error;
                                    return;
                                }
                                var curAlt = item.coordinate ? item.coordinate.altitude : 0;
                                item.coordinate = QtPositioning.coordinate(typed.latitude, typed.longitude, curAlt);
                            }
                            if (item.isSimpleItem && item.altitude) {
                                var alt = Number(altInput.text);
                                if (isNaN(alt)) {
                                    editErrorText.text = qsTr("Enter a valid numeric altitude.");
                                    return;
                                }
                                item.altitude.value = alt;
                            }
                            if (item.gridAngle !== undefined) {
                                var sAlt = Number(surveyAltInput.text);
                                var sAngle = Number(surveyAngleInput.text);
                                if (isNaN(sAlt) || sAlt < 5 || isNaN(sAngle)) {
                                    editErrorText.text = qsTr("Enter valid Survey Altitude (>= 5 m) and Grid Angle.");
                                    return;
                                }
                                if (item.cameraCalc && item.cameraCalc.distanceToSurface) {
                                    item.cameraCalc.distanceToSurface.rawValue = sAlt;
                                }
                                item.gridAngle.rawValue = sAngle;
                            }
                            waypointEditModal.visible = false;
                        }
                    }
                }
            }
        }
    }

    // ====================================================================
    // 8. MISSION MODE SELECTION POPUP (CREATE A PLAN / ADD WAYPOINT)
    // ====================================================================
    Rectangle {
        id: missionModeModal

        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.62)
        visible: false
        z: 60

        MouseArea {
            anchors.fill: parent

            onClicked: {
                missionModeModal.visible = false;
                if (root._flightItemCount === 0) {
                    root.closeMissionRequested();
                }
            }
        }

        Rectangle {
            anchors.centerIn: parent
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCard
            implicitHeight: modeModalCol.implicitHeight + 40
            radius: CompanyTheme.radiusLg
            width: Math.min(parent.width - 48, 780)

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                id: modeModalCol

                anchors.fill: parent
                anchors.margins: 20
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true

                    ColumnLayout {
                        spacing: 2

                        Text {
                            color: CompanyTheme.textPrimary
                            font.bold: true
                            font.pointSize: CompanyTheme.fontLarge
                            text: qsTr("Select Mission Workflow")
                        }

                        Text {
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            text: qsTr("Choose how you want to build your flight plan on the map.")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        border.color: closeModeMouse.containsMouse ? CompanyTheme.danger : CompanyTheme.borderCard
                        border.width: 1
                        color: closeModeMouse.containsMouse ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2) : CompanyTheme.bgCardElevated
                        height: 30
                        implicitWidth: closeModeTxt.implicitWidth + 20
                        radius: 6

                        Text {
                            id: closeModeTxt

                            anchors.centerIn: parent
                            color: closeModeMouse.containsMouse ? "#FFFFFF" : CompanyTheme.textPrimary
                            font.bold: true
                            font.pointSize: CompanyTheme.fontSmall
                            text: qsTr("✕  Close")
                        }

                        MouseArea {
                            id: closeModeMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true

                            onClicked: {
                                missionModeModal.visible = false;
                                if (root._flightItemCount === 0) {
                                    root.closeMissionRequested();
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    // Card 1: Create a Plan (Survey Based)
                    Rectangle {
                        id: surveyPlanCard

                        Layout.fillWidth: true
                        Layout.preferredHeight: 164
                        border.color: surveyCardMouse.containsMouse ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                        border.width: surveyCardMouse.containsMouse ? 1.5 : 1
                        color: surveyCardMouse.containsMouse ? CompanyTheme.djiBlueDim : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusMd
                        scale: surveyCardMouse.pressed ? 0.98 : 1.0

                        Behavior on scale {
                            NumberAnimation {
                                duration: 100
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true

                                Rectangle {
                                    border.color: CompanyTheme.djiCyan
                                    color: Qt.rgba(CompanyTheme.djiBlue.r, CompanyTheme.djiBlue.g, CompanyTheme.djiBlue.b, 0.22)
                                    height: 36
                                    radius: 9
                                    width: 36

                                    IconVector {
                                        anchors.centerIn: parent
                                        color: CompanyTheme.djiCyan
                                        name: "missions"
                                        size: 18
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                Rectangle {
                                    color: Qt.rgba(CompanyTheme.djiBlue.r, CompanyTheme.djiBlue.g, CompanyTheme.djiBlue.b, 0.22)
                                    implicitHeight: 20
                                    implicitWidth: surveyBadge.implicitWidth + 12
                                    radius: 4

                                    Text {
                                        id: surveyBadge

                                        anchors.centerIn: parent
                                        color: CompanyTheme.djiCyan
                                        font.bold: true
                                        font.pointSize: 7
                                        text: qsTr("SURVEY")
                                    }
                                }
                            }

                            Text {
                                color: CompanyTheme.textPrimary
                                font.bold: true
                                font.pointSize: CompanyTheme.fontMedium
                                text: qsTr("Create a Plan")
                            }

                            Text {
                                Layout.fillWidth: true
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontTiny
                                text: qsTr("Automated grid survey mapping over an area polygon with camera transects.")
                                wrapMode: Text.WordWrap
                            }
                        }

                        MouseArea {
                            id: surveyCardMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true

                            onClicked: {
                                missionModeModal.visible = false;
                                root._customSurveyItem = null;
                                root.workflowMode = "plan";
                                root.pathMode = "";
                                root.addWaypointMode = false;
                            }
                        }
                    }

                    // Card 2: Add Waypoint (Manual Navigation)
                    Rectangle {
                        id: addWaypointCard

                        Layout.fillWidth: true
                        Layout.preferredHeight: 164
                        border.color: wpCardMouse.containsMouse ? CompanyTheme.primary : CompanyTheme.borderCard
                        border.width: wpCardMouse.containsMouse ? 1.5 : 1
                        color: wpCardMouse.containsMouse ? Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.16) : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusMd
                        scale: wpCardMouse.pressed ? 0.98 : 1.0

                        Behavior on scale {
                            NumberAnimation {
                                duration: 100
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true

                                Rectangle {
                                    border.color: CompanyTheme.primary
                                    color: Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.2)
                                    height: 36
                                    radius: 9
                                    width: 36

                                    IconVector {
                                        anchors.centerIn: parent
                                        color: CompanyTheme.primary
                                        name: "target"
                                        size: 18
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                Rectangle {
                                    color: Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.2)
                                    implicitHeight: 20
                                    implicitWidth: wpBadge.implicitWidth + 12
                                    radius: 4

                                    Text {
                                        id: wpBadge

                                        anchors.centerIn: parent
                                        color: CompanyTheme.primary
                                        font.bold: true
                                        font.pointSize: 7
                                        text: qsTr("WAYPOINTS")
                                    }
                                }
                            }

                            Text {
                                color: CompanyTheme.textPrimary
                                font.bold: true
                                font.pointSize: CompanyTheme.fontMedium
                                text: qsTr("Add Waypoint")
                            }

                            Text {
                                Layout.fillWidth: true
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontTiny
                                text: qsTr("Click on the map to place, edit, and delete individual navigation waypoints.")
                                wrapMode: Text.WordWrap
                            }
                        }

                        MouseArea {
                            id: wpCardMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true

                            onClicked: {
                                missionModeModal.visible = false;
                                root._customSurveyItem = null;
                                root.workflowMode = "waypoint";
                                root.pathMode = "Waypoint";
                                root.addWaypointMode = true;
                            }
                        }
                    }

                    // Card 3: Upload KML File
                    Rectangle {
                        id: uploadKmlCard

                        Layout.fillWidth: true
                        Layout.preferredHeight: 164
                        border.color: kmlCardMouse.containsMouse ? CompanyTheme.success : CompanyTheme.borderCard
                        border.width: kmlCardMouse.containsMouse ? 1.5 : 1
                        color: kmlCardMouse.containsMouse ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.16) : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusMd
                        scale: kmlCardMouse.pressed ? 0.98 : 1.0

                        Behavior on scale {
                            NumberAnimation {
                                duration: 100
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true

                                Rectangle {
                                    border.color: CompanyTheme.success
                                    color: Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2)
                                    height: 36
                                    radius: 9
                                    width: 36

                                    IconVector {
                                        anchors.centerIn: parent
                                        color: CompanyTheme.success
                                        name: "upload"
                                        size: 18
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                Rectangle {
                                    color: Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2)
                                    implicitHeight: 20
                                    implicitWidth: kmlBadge.implicitWidth + 12
                                    radius: 4

                                    Text {
                                        id: kmlBadge

                                        anchors.centerIn: parent
                                        color: CompanyTheme.success
                                        font.bold: true
                                        font.pointSize: 7
                                        text: qsTr("KML / SHP")
                                    }
                                }
                            }

                            Text {
                                color: CompanyTheme.textPrimary
                                font.bold: true
                                font.pointSize: CompanyTheme.fontMedium
                                text: qsTr("Upload KML")
                            }

                            Text {
                                Layout.fillWidth: true
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontTiny
                                text: qsTr("Import a KML/SHP file and align it as a survey path or waypoints.")
                                wrapMode: Text.WordWrap
                            }
                        }

                        MouseArea {
                            id: kmlCardMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true

                            onClicked: {
                                missionModeModal.visible = false;
                                kmlFileDialog.openForLoad();
                            }
                        }
                    }
                }
            }
        }
    }

    // ====================================================================
    // 9. KML ALIGNMENT POPUP (ALIGN WITH PATH / ALIGN WITH WAYPOINT)
    // ====================================================================
    Rectangle {
        id: kmlAlignModal

        property string selectedFile: ""

        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.65)
        visible: false
        z: 65

        MouseArea {
            anchors.fill: parent

            onClicked: kmlAlignModal.visible = false
        }

        Rectangle {
            anchors.centerIn: parent
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCard
            implicitHeight: kmlModalCol.implicitHeight + 40
            radius: CompanyTheme.radiusLg
            width: Math.min(parent.width - 48, 520)

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                id: kmlModalCol

                anchors.fill: parent
                anchors.margins: 20
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true

                    ColumnLayout {
                        spacing: 2

                        Text {
                            color: CompanyTheme.textPrimary
                            font.bold: true
                            font.pointSize: CompanyTheme.fontLarge
                            text: qsTr("KML / SHP Import Alignment")
                        }

                        Text {
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            text: qsTr("Choose how to generate the flight mission from the uploaded KML file.")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Button {
                        flat: true
                        text: "✕"

                        onClicked: kmlAlignModal.visible = false
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    // Option 1: Align with Path (Photogrammetry Survey Grid)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 150
                        border.color: alignPathMouse.containsMouse ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                        border.width: alignPathMouse.containsMouse ? 1.5 : 1
                        color: alignPathMouse.containsMouse ? CompanyTheme.djiBlueDim : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusMd

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 8

                            Text {
                                color: CompanyTheme.djiCyan
                                font.bold: true
                                font.pointSize: CompanyTheme.fontMedium
                                text: qsTr("Align with Path")
                            }

                            Text {
                                Layout.fillWidth: true
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontTiny
                                text: qsTr("Generate an aerial photogrammetry mapping survey pathway inside the KML boundary.")
                                wrapMode: Text.WordWrap
                            }
                        }

                        MouseArea {
                            id: alignPathMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true

                            onClicked: {
                                kmlAlignModal.visible = false;
                                if (!root._missionController || !kmlAlignModal.selectedFile)
                                    return;
                                if (root._itemCount > 0)
                                    planMasterController.removeAll();
                                root._customSurveyItem = null;
                                root.workflowMode = "plan";
                                root.pathMode = "KML";
                                root.addWaypointMode = false;
                                var surveyItem = root._missionController.insertComplexMissionItemFromKMLOrSHP("Survey", kmlAlignModal.selectedFile, -1, true);
                                if (surveyItem) {
                                    if (surveyItem.cameraCalc && surveyItem.cameraCalc.distanceToSurface) {
                                        surveyItem.cameraCalc.distanceToSurface.rawValue = root.defaultAltitude;
                                    }
                                    if (surveyItem.refly90Degrees !== undefined) {
                                        surveyItem.refly90Degrees.rawValue = root.doubleGridEnabled;
                                    }
                                }
                                root._ensureTakeoffAndReturnHome(_activeCenterCoord());
                                mapFitFunctions.fitMapViewportToMissionItems();
                            }
                        }
                    }

                    // Option 2: Align with Waypoint (Point-to-Point Route)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 150
                        border.color: alignWpMouse.containsMouse ? CompanyTheme.primary : CompanyTheme.borderCard
                        border.width: alignWpMouse.containsMouse ? 1.5 : 1
                        color: alignWpMouse.containsMouse ? Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.16) : CompanyTheme.bgCardElevated
                        radius: CompanyTheme.radiusMd

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 8

                            Text {
                                color: CompanyTheme.primary
                                font.bold: true
                                font.pointSize: CompanyTheme.fontMedium
                                text: qsTr("Align with Waypoint")
                            }

                            Text {
                                Layout.fillWidth: true
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontTiny
                                text: qsTr("Convert KML coordinates into sequential navigation waypoints from one point to the next.")
                                wrapMode: Text.WordWrap
                            }
                        }

                        MouseArea {
                            id: alignWpMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true

                            onClicked: {
                                kmlAlignModal.visible = false;
                                if (!root._missionController || !kmlAlignModal.selectedFile)
                                    return;
                                var coords = surveyParams.loadKmlWaypoints(kmlAlignModal.selectedFile);
                                if (!coords || coords.length === 0) {
                                    QGroundControl.showMessageDialog(root, qsTr("KML Import"), qsTr("No valid coordinates found in the selected KML/SHP file."));
                                    return;
                                }
                                if (root._itemCount > 0)
                                    planMasterController.removeAll();
                                root._customSurveyItem = null;
                                root.workflowMode = "waypoint";
                                root.pathMode = "Waypoint";
                                root.addWaypointMode = true;
                                for (var i = 0; i < coords.length; ++i) {
                                    var pt = coords[i];
                                    pt.altitude = root.defaultAltitude;
                                    root._missionController.insertSimpleMissionItem(pt, -1, i === 0);
                                }
                                root._ensureTakeoffAndReturnHome(coords[0]);
                                mapFitFunctions.fitMapViewportToMissionItems();
                            }
                        }
                    }
                }
            }
        }
    }

    // ====================================================================
    // 10. SAVED MISSIONS QUICK-LOAD MODAL (REUSE PREVIOUS PLANS)
    // ====================================================================
    Rectangle {
        id: savedMissionsModal

        property var savedPlans: []

        function refreshList() {
            var dir = QGroundControl.settingsManager.appSettings.missionSavePath;
            savedPlans = FlightLogAnalyzer.listSavedMissions(dir);
        }

        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.62)
        visible: false
        z: 65

        MouseArea {
            anchors.fill: parent

            onClicked: savedMissionsModal.visible = false
        }

        Rectangle {
            anchors.centerIn: parent
            border.color: CompanyTheme.borderCard
            border.width: 1
            color: CompanyTheme.bgCard
            height: Math.min(parent.height - 80, 480)
            radius: CompanyTheme.radiusLg
            width: Math.min(parent.width - 48, 580)

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            color: CompanyTheme.textPrimary
                            font.bold: true
                            font.pointSize: CompanyTheme.fontLarge
                            text: qsTr("Saved Mission Plans")
                        }

                        Text {
                            Layout.fillWidth: true
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            text: qsTr("Missions are auto-saved on upload. Select any plan to reload and reuse it.")
                            wrapMode: Text.WordWrap
                        }
                    }

                    CompanyButton {
                        text: qsTr("Browse…")

                        onClicked: {
                            savedMissionsModal.visible = false;
                            planFileDialog.title = qsTr("Open Plan File");
                            planFileDialog.openForLoad();
                        }
                    }

                    CompanyButton {
                        isOutline: true
                        text: qsTr("Close")

                        onClicked: savedMissionsModal.visible = false
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: CompanyTheme.borderSubtle
                }

                Text {
                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("No saved .plan files found in:\n%1\n\nSave or upload a mission and it will appear here automatically.").arg(QGroundControl.settingsManager.appSettings.missionSavePath)
                    verticalAlignment: Text.AlignVCenter
                    visible: savedMissionsModal.savedPlans.length === 0
                    wrapMode: Text.WordWrap
                }

                ListView {
                    id: savedPlansList

                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    clip: true
                    model: savedMissionsModal.savedPlans
                    spacing: 8
                    visible: savedMissionsModal.savedPlans.length > 0

                    delegate: Rectangle {
                        id: planRow

                        required property var modelData

                        border.color: CompanyTheme.borderSubtle
                        border.width: 1
                        color: planRowMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                        height: 54
                        radius: CompanyTheme.radiusSm
                        width: savedPlansList.width

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    color: CompanyTheme.textPrimary
                                    elide: Text.ElideMiddle
                                    font.bold: true
                                    font.pointSize: CompanyTheme.fontSmall
                                    text: planRow.modelData.baseName || planRow.modelData.fileName
                                }

                                Text {
                                    color: CompanyTheme.textSecondary
                                    font.family: CompanyTheme.fontMono
                                    font.pointSize: CompanyTheme.fontTiny
                                    text: "%1  •  %2".arg(planRow.modelData.modifiedStr || "").arg(planRow.modelData.sizeStr || "")
                                }
                            }

                            CompanyButton {
                                isPrimary: true
                                text: qsTr("Load Plan")

                                onClicked: {
                                    savedMissionsModal.visible = false;
                                    missionModeModal.visible = false;
                                    planMasterController.loadFromFile(planRow.modelData.filePath);
                                    Qt.callLater(mapFitFunctions.fitMapViewportToMissionItems);
                                }
                            }
                        }

                        MouseArea {
                            id: planRowMouse

                            acceptedButtons: Qt.NoButton
                            anchors.fill: parent
                            hoverEnabled: true
                        }
                    }
                }
            }
        }
    }
}
