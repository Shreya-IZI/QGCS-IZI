pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

Item {
    id: root

    property string currentSubView: "SYSTEM" // "MAP", "PFD", "RGB_CAM", "IR_CAM", "SYSTEM"
    signal navigateToTab(int tabIndex)

    readonly property bool _hasVehicle:         CompanyTelemetry.hasVehicle
    readonly property bool _isArmed:            CompanyTelemetry.armed
    readonly property bool _isFlying:           CompanyTelemetry.flying
    readonly property real _heading:            CompanyTelemetry.heading
    readonly property bool _isNarrow:           width < 1024 || ScreenTools.isMobile

    // The map and camera leave room for the readings, so nothing covers the picture. With the panel closed the
    // bottom strip shows the main values instead.
    property bool readingsPanelOpen:            !_isNarrow
    readonly property bool _feedShown:          currentSubView !== "PFD" && currentSubView !== "SYSTEM"
    readonly property bool _readingsShown:      _feedShown && readingsPanelOpen
    readonly property real _feedLeft:           _readingsShown ? readingsPanel.width : 0

    // ------------------------------------------------------------------------
    // Safety Confirmation Interlock State & Handlers
    // ------------------------------------------------------------------------
    property bool   _confirmDialogOpen: false
    property string _confirmActionType: "" // "ARM", "DISARM", "HOLD", "RTL", "LAND", "START_MISSION"
    property string _confirmTitle:      ""
    property string _confirmMessage:    ""
    property color  _confirmColor:      CompanyTheme.warning
    property string _confirmIcon:       ""
    property bool   _isExecutingAction: false
    property var    _confirmWaypoint:   null
    readonly property bool _confirmingGoTo: _confirmActionType === "GOTO_CONTINUE" || _confirmActionType === "GOTO_HOLD"

    // Safety Feedback / Abort Notification Toast
    property string _safetyNotificationText:    ""
    property color  _safetyNotificationColor:   CompanyTheme.danger
    property bool   _safetyNotificationVisible: false

    function showSafetyNotification(message, isError) {
        _safetyNotificationText = message
        _safetyNotificationColor = (isError === undefined || isError) ? CompanyTheme.danger : CompanyTheme.warning
        _safetyNotificationVisible = true
        safetyNotificationTimer.restart()
    }

    Timer {
        id: safetyNotificationTimer
        interval: 4500
        repeat: false
        onTriggered: root._safetyNotificationVisible = false
    }

    function invalidateConfirmation(reasonMessage) {
        if (!_confirmDialogOpen) return
        _confirmDialogOpen = false
        _confirmActionType = ""
        if (reasonMessage && reasonMessage !== "") {
            showSafetyNotification(reasonMessage, true)
        }
    }

    // Reactive invalidation connections
    Connections {
        target: CompanyTelemetry
        function onHasVehicleChanged() {
            if (root._confirmDialogOpen && !CompanyTelemetry.hasVehicle) {
                root.invalidateConfirmation(qsTr("Command cancelled — vehicle disconnected."))
            }
        }
        function onCommunicationLostChanged() {
            if (root._confirmDialogOpen && CompanyTelemetry.communicationLost) {
                root.invalidateConfirmation(qsTr("Command cancelled — telemetry link lost."))
            }
        }
        function onIsAirborneChanged() {
            if (root._confirmDialogOpen) {
                if (root._confirmActionType === "DISARM" && CompanyTelemetry.isAirborne) {
                    root.invalidateConfirmation(qsTr("DISARM ABORTED — UAS IS AIRBORNE"))
                } else if (root._confirmActionType === "ARM" && CompanyTelemetry.isAirborne) {
                    root.invalidateConfirmation(qsTr("ARM ABORTED — UAS IS AIRBORNE"))
                }
            }
        }
        function onIsGroundedChanged() {
            if (root._confirmDialogOpen && (root._confirmActionType === "ARM" || root._confirmActionType === "DISARM")) {
                if (!CompanyTelemetry.isGrounded) {
                    root.invalidateConfirmation(qsTr("Command cancelled — vehicle no longer grounded."))
                }
            }
        }
    }

    Connections {
        target: WaypointGoTo
        function onWaypointsChanged() {
            if (root._confirmDialogOpen && root._confirmingGoTo) {
                root.invalidateConfirmation(qsTr("Command cancelled — the mission on the drone has changed."))
            }
        }
        function onFinished(ok, message) {
            root.showSafetyNotification(message, !ok)
            CompanyTelemetry.say(message)
        }
    }

    // Kept live while the dialog is open, as the drone may still be moving
    function _goToMessage(actionType, waypoint) {
        var distance = CompanyTelemetry.hasValidCoord
            ? CompanyTelemetry.distanceText(CompanyTelemetry.coordinate.distanceTo(waypoint.coordinate)) : "--"
        var plannedKnown = !isNaN(waypoint.heightM)
        var planned = plannedKnown ? CompanyTelemetry.heightText(waypoint.heightM) : qsTr("its planned height above ground")
        if (actionType === "GOTO_CONTINUE") {
            return qsTr("UAS #%1 will fly to waypoint %2, %3 away, at %4, then carry on with the mission from there.")
                .arg(CompanyTelemetry.vehicleId).arg(waypoint.number).arg(distance).arg(planned)
        }
        var height = CompanyTelemetry.altitudeRelative
        var text = qsTr("UAS #%1 will fly straight to waypoint %2, %3 away, at its present height of %4, and wait there. It does not avoid obstacles.")
            .arg(CompanyTelemetry.vehicleId).arg(waypoint.number).arg(distance)
            .arg(isNaN(height) ? "--" : CompanyTelemetry.heightText(height))
        if (!plannedKnown) {
            text += "\n\n" + qsTr("WARNING: this waypoint is planned by height above ground, so check that the present height is safe there.")
        } else if (isNaN(height) || height < waypoint.heightM - 1) {
            text += "\n\n" + qsTr("WARNING: this is LOWER than the waypoint's planned height of %1.").arg(planned)
        }
        return text
    }

    function requestWaypointGoTo(actionType, waypoint) {
        var reason = WaypointGoTo.blockReason(waypoint, actionType === "GOTO_HOLD")
        if (reason !== "") {
            showSafetyNotification(reason)
            return
        }
        _confirmWaypoint = waypoint
        requestActionConfirmation(actionType)
    }

    property bool _isExecutingAction: false
    property real targetTakeoffAltM: 15.0

    function _safeTetherTakeoffAlt(requestedM) {
        var alt = isNaN(requestedM) ? 15.0 : Math.max(2.0, requestedM)
        var tether = (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager
                   : ((typeof safeTManager !== "undefined") ? safeTManager : null)
        if (tether && tether.maxTetherLength > 2.0) {
            alt = Math.min(alt, Math.max(2.0, tether.maxTetherLength - 2.0))
        }
        return alt
    }

    function _findAltHoldMode(vehicle) {
        if (!vehicle || !vehicle.flightModes) return ""
        var candidates = ["ALT_HOLD", "AltHold", "Altitude", "ALTCTL"]
        for (var i = 0; i < candidates.length; i++) {
            for (var j = 0; j < vehicle.flightModes.length; j++) {
                if (vehicle.flightModes[j].toUpperCase() === candidates[i].toUpperCase()) {
                    return vehicle.flightModes[j]
                }
            }
        }
        return ""
    }

    function requestActionConfirmation(actionType) {
        if (_isExecutingAction) return
        if (!CrewStation.flightAllowed) {
            CrewStation.notifyFlightBlocked()
            return
        }

        // 1. Connection & Comms Pre-check
        if (!CompanyTelemetry.hasVehicle || !CompanyTelemetry.activeVehicle) {
            showSafetyNotification(qsTr("Command unavailable — no vehicle connected."))
            return
        }
        if (CompanyTelemetry.communicationLost || !CompanyTelemetry.communicationValid) {
            showSafetyNotification(qsTr("Command unavailable — telemetry link lost."))
            return
        }

        _confirmActionType = actionType
        switch (actionType) {
        case "ARM":
            if (CompanyTelemetry.isAirborne) {
                showSafetyNotification(qsTr("ARM ABORTED — UAS is airborne."))
                return
            }
            if (CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("Vehicle is already armed."))
                return
            }
            _confirmTitle = qsTr("Confirm Vehicle Arming")
            _confirmMessage = qsTr("Are you sure you want to ARM UAS #%1? Motors will spin if armed.").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.danger
            _confirmIcon = "arm"
            break

        case "DISARM":
            // STRICT SAFETY INVARIANT: Standard DISARM is strictly ground-only!
            if (CompanyTelemetry.isAirborne || !CompanyTelemetry.isGrounded) {
                showSafetyNotification(qsTr("DISARM ABORTED — UAS IS AIRBORNE"))
                return
            }
            if (!CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("Vehicle is already disarmed."))
                return
            }
            _confirmTitle = qsTr("Confirm Vehicle Disarm")
            _confirmMessage = qsTr("Are you sure you want to DISARM UAS #%1?").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.danger
            _confirmIcon = "arm"
            break

        case "TAKEOFF":
            if (CompanyTelemetry.isAirborne) {
                showSafetyNotification(qsTr("TAKEOFF ABORTED — UAS is already airborne."))
                return
            }
            var takeoffAlt = root._safeTetherTakeoffAlt(root.targetTakeoffAltM)
            _confirmTitle = qsTr("Confirm Auto Take-off (No Joystick)")
            _confirmMessage = qsTr("Automatically take off UAS #%1 to %2 m relative altitude without joystick input?\n\nEnsure area above vehicle is clear and tether payout is unobstructed.").arg(CompanyTelemetry.vehicleId).arg(takeoffAlt.toFixed(1))
            _confirmColor = CompanyTheme.primary
            _confirmIcon = "flight"
            break

        case "ALT_HOLD":
            _confirmTitle = qsTr("Confirm GPS-Denied Altitude Hold")
            _confirmMessage = qsTr("Switch UAS #%1 to Altitude Hold mode to maintain altitude using barometer/sensors without GPS?").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.warning
            _confirmIcon = "hold"
            break

        case "HOLD":
        case "PAUSE":
            _confirmTitle = qsTr("Confirm Hold / Loiter")
            _confirmMessage = qsTr("Command UAS #%1 to pause flight and hold its current position?").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.warning
            _confirmIcon = "hold"
            break

        case "RTL":
            _confirmTitle = qsTr("Confirm Return to Launch")
            _confirmMessage = qsTr("Command UAS #%1 to return to launch location (RTL)?").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.warning
            _confirmIcon = "rtl"
            break

        case "LAND":
            _confirmTitle = qsTr("Confirm Land")
            _confirmMessage = qsTr("Command UAS #%1 to land immediately at its current position?").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.warning
            _confirmIcon = "land"
            break

        case "START_MISSION":
            _confirmTitle = qsTr("Confirm Mission Start")
            _confirmMessage = qsTr("Start the uploaded mission for UAS #%1?\nThe vehicle may begin autonomous flight.").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.primary
            _confirmIcon = "flight"
            break

        case "GOTO_CONTINUE":
        case "GOTO_HOLD":
            if (!_confirmWaypoint) return
            _confirmTitle = actionType === "GOTO_HOLD" ? qsTr("Fly to Waypoint %1 and Hold").arg(_confirmWaypoint.number)
                                                       : qsTr("Continue from Waypoint %1").arg(_confirmWaypoint.number)
            _confirmMessage = Qt.binding(() => root._confirmingGoTo && root._confirmWaypoint
                                               ? root._goToMessage(root._confirmActionType, root._confirmWaypoint) : "")
            _confirmColor = CompanyTheme.warning
            _confirmIcon = "flight"
            break

        case "EMERGENCY_STOP":
            _confirmTitle = qsTr("EMERGENCY MOTOR STOP (E-STOP)")
            _confirmMessage = qsTr("CRITICAL SAFETY WARNING:\nThis will IMMEDIATELY CUT ALL MOTOR POWER to UAS #%1.\nIf airborne, flight will terminate immediately.\n\nAre you sure you want to kill motor power now?").arg(CompanyTelemetry.vehicleId)
            _confirmColor = CompanyTheme.danger
            _confirmIcon = "alert-triangle"
            break

        default:
            return
        }
        _confirmDialogOpen = true
    }

    function cancelActionConfirmation() {
        _confirmDialogOpen = false
        _confirmActionType = ""
    }

    function executeConfirmedAction() {
        if (_isExecutingAction) return
        _isExecutingAction = true

        var action = _confirmActionType
        _confirmDialogOpen = false
        _confirmActionType = ""

        // 1. Connection & Comms Validation Immediately Before Execution
        if (!CompanyTelemetry.hasVehicle || !CompanyTelemetry.activeVehicle) {
            showSafetyNotification(qsTr("Command aborted — no active vehicle connected."))
            _isExecutingAction = false
            return
        }

        if (CompanyTelemetry.communicationLost || !CompanyTelemetry.communicationValid) {
            showSafetyNotification(qsTr("Command cancelled — telemetry link lost."))
            _isExecutingAction = false
            return
        }

        var vehicle = CompanyTelemetry.activeVehicle

        // 2. Action-Specific Live Revalidation Immediately Before Execution
        switch (action) {
        case "ARM":
            if (CompanyTelemetry.isAirborne || !CompanyTelemetry.isGrounded) {
                showSafetyNotification(qsTr("ARM ABORTED — UAS is airborne or not grounded."))
                _isExecutingAction = false
                return
            }
            if (CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("ARM ABORTED — Vehicle is already armed."))
                _isExecutingAction = false
                return
            }
            vehicle.armed = true
            break

        case "DISARM":
            // STRICT SAFETY INVARIANT: Standard DISARM must never execute while airborne!
            if (CompanyTelemetry.isAirborne || !CompanyTelemetry.isGrounded) {
                showSafetyNotification(qsTr("DISARM ABORTED — UAS IS AIRBORNE"))
                _isExecutingAction = false
                return
            }
            if (!CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("DISARM ABORTED — Vehicle is already disarmed."))
                _isExecutingAction = false
                return
            }
            vehicle.armed = false
            break

        case "TAKEOFF":
            var execAlt = root._safeTetherTakeoffAlt(root.targetTakeoffAltM)
            if (!CompanyTelemetry.armed) {
                vehicle.armed = true
            }
            vehicle.guidedModeTakeoff(execAlt)
            showSafetyNotification(qsTr("AUTO TAKEOFF commanded to %1 m (no joystick).").arg(execAlt.toFixed(1)))
            break

        case "ALT_HOLD":
            var altHoldMode = root._findAltHoldMode(vehicle)
            if (altHoldMode === "") {
                showSafetyNotification(qsTr("ALT HOLD unavailable — autopilot did not report an altitude-hold mode."))
                _isExecutingAction = false
                return
            }
            vehicle.flightMode = altHoldMode
            showSafetyNotification(qsTr("GPS-Denied mode active: %1").arg(altHoldMode))
            break

        case "HOLD":
        case "PAUSE":
            if (!CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("HOLD ABORTED — Vehicle is disarmed."))
                _isExecutingAction = false
                return
            }
            vehicle.pauseVehicle()
            break

        case "RTL":
            if (!CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("RTL ABORTED — Vehicle is disarmed."))
                _isExecutingAction = false
                return
            }
            vehicle.guidedModeRTL(false)
            break

        case "LAND":
            if (!CompanyTelemetry.armed) {
                showSafetyNotification(qsTr("LAND ABORTED — Vehicle is disarmed."))
                _isExecutingAction = false
                return
            }
            vehicle.guidedModeLand()
            break

        case "START_MISSION":
            if (!CompanyTelemetry.hasVehicle || !CompanyTelemetry.communicationValid) {
                showSafetyNotification(qsTr("MISSION START ABORTED — Telemetry link lost."))
                _isExecutingAction = false
                return
            }
            vehicle.startMission()
            tacticalMapView.enableMissionOverlay()
            root.currentSubView = "MAP"
            break

        case "GOTO_CONTINUE":
        case "GOTO_HOLD":
            var hold = action === "GOTO_HOLD"
            var reason = WaypointGoTo.blockReason(_confirmWaypoint, hold)
            if (reason === "") {
                tacticalMapView.selectedWaypoint = null
                if (hold) WaypointGoTo.flyAndHold(_confirmWaypoint)
                else WaypointGoTo.continueFrom(_confirmWaypoint)
            } else {
                showSafetyNotification(reason)
            }
            _confirmWaypoint = null
            break

        case "EMERGENCY_STOP":
            if (CompanyTelemetry.flying) {
                showSafetyNotification(qsTr("E-STOP BLOCKED — Disabled while airborne. Use HOLD, LAND, or RTL."))
                _isExecutingAction = false
                return
            }
            CompanyTelemetry.say("Emergency motor stop executed")
            vehicle.emergencyStop()
            showSafetyNotification(qsTr("EMERGENCY MOTOR STOP COMMAND SENT"))
            break

        default:
            break
        }

        _isExecutingAction = false
    }

    function clearMissionMapOverlay() {
        tacticalMapView.clearMissionOverlay()
    }

    function enableMissionMapOverlay() {
        tacticalMapView.enableMissionOverlay()
    }

    // ------------------------------------------------------------------------
    // 1. Full-Bleed Primary Visualization Canvas
    // ------------------------------------------------------------------------
    Item {
        id: visualCanvas
        anchors.fill: parent
        anchors.leftMargin: root._feedLeft

        // Viewport 1: Moving Tactical FlightMap (Default QGC View)
        TacticalMapView {
            id: tacticalMapView
            anchors.fill: parent
            visible: root.currentSubView === "MAP"
            onWaypointActionRequested: (action, waypoint) => root.requestWaypointGoTo(action, waypoint)
        }

        // Viewport 2: Glass Cockpit Primary Flight Display (PFD)
        PrimaryFlightDisplay {
            anchors.fill: parent
            visible: root.currentSubView === "PFD"
        }

        // Viewport 3: Comprehensive System Diagnostics
        SystemDiagnosticsView {
            anchors.fill: parent
            visible: root.currentSubView === "SYSTEM"
        }

        // Viewport 4: Unified Payload Camera Workspace (Daylight EO / Thermal IR / Dual Split)
        CameraView {
            id: primaryCameraView
            clockNeeded: root.visible && root._readingsShown
            anchors.fill: parent
            hasMapPip: mapPipWidget.visible
            mapPipClearance: mapPipWidget.visible ? (mapPipWidget.width + CompanyTheme.spacingMd) : 0
            visible: root.currentSubView === "CAM" || root.currentSubView === "RGB_CAM" || root.currentSubView === "EO_CAM" || root.currentSubView === "IR_CAM" || root.currentSubView === "THERMAL_CAM"
        }
    }

    onCurrentSubViewChanged: {
        if (primaryCameraView._vioUi) {
            // VIO: the camera switches the view; the CameraView layout stays single full-screen
            if (root.currentSubView === "EO_CAM" || root.currentSubView === "RGB_CAM") {
                primaryCameraView.selectVioView("EO")
            } else if (root.currentSubView === "IR_CAM" || root.currentSubView === "THERMAL_CAM") {
                primaryCameraView.selectVioView("IR")
            }
            return
        }
        if (root.currentSubView === "EO_CAM" || root.currentSubView === "RGB_CAM") {
            primaryCameraView.currentMode = "EO_CAMERA"
        } else if (root.currentSubView === "IR_CAM") {
            primaryCameraView.currentMode = "IR_CAMERA"
        } else if (root.currentSubView === "THERMAL_CAM") {
            primaryCameraView.currentMode = "THERMAL_CAMERA"
        }
    }

    // ------------------------------------------------------------------------
    // ------------------------------------------------------------------------
    // 2. Floating View Switcher Pill (Top Left - Clean Tactical Header)
    // ------------------------------------------------------------------------
    Rectangle {
        id: viewSwitcherPill
        anchors.top: parent.top
        anchors.left: visualCanvas.left
        anchors.margins: CompanyTheme.spacingMd
        z: 20
        height: 36
        radius: 18
        color: CompanyTheme.bgGlass
        implicitWidth: switcherLayout.implicitWidth + 8

        WheelBlocker { }

        RowLayout {
            id: switcherLayout
            anchors.fill: parent
            anchors.margins: 4
            spacing: 2

            Repeater {
                model: [
                    { id: "MAP",    label: qsTr("MAP"),    icon: "flight" },
                    { id: "CAM",    label: qsTr("CAMERA"), icon: "video" },
                    { id: "PFD",    label: qsTr("PFD"),    icon: "dashboard" },
                    { id: "SYSTEM", label: qsTr("SYSTEM"), icon: "settings" }
                ]

                delegate: Rectangle {
                    id: switchBtn
                    required property var modelData

                    readonly property bool isSelected: root.currentSubView === switchBtn.modelData.id || (switchBtn.modelData.id === "CAM" && (root.currentSubView === "RGB_CAM" || root.currentSubView === "EO_CAM" || root.currentSubView === "IR_CAM" || root.currentSubView === "THERMAL_CAM"))
                    readonly property bool isHovered: switchMouseArea.containsMouse

                    Layout.preferredWidth: 84
                    Layout.fillHeight: true
                    radius: height / 2
                    color: {
                        if (switchBtn.isSelected) return CompanyTheme.djiBlue
                        if (switchBtn.isHovered) return CompanyTheme.bgCardHover
                        return "transparent"
                    }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 5

                        IconVector {
                            name: switchBtn.modelData.icon
                            size: 11
                            color: switchBtn.isSelected ? "#FFFFFF" : (switchBtn.isHovered ? CompanyTheme.textPrimary : CompanyTheme.textSecondary)
                        }

                        Text {
                            text: switchBtn.modelData.label
                            color: switchBtn.isSelected ? "#FFFFFF" : (switchBtn.isHovered ? CompanyTheme.textPrimary : CompanyTheme.textSecondary)
                            font.pointSize: CompanyTheme.fontTiny
                            font.weight: switchBtn.isSelected ? Font.Bold : Font.DemiBold
                            font.letterSpacing: 0.5
                        }
                    }

                    MouseArea {
                        id: switchMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.currentSubView = switchBtn.modelData.id
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // 2a. Who has the camera, with a separate payload pilot
    // ------------------------------------------------------------------------
    CrewStationBar {
        id: crewStationBar
        anchors.top: parent.top
        anchors.topMargin: CompanyTheme.spacingMd
        anchors.left: viewSwitcherPill.right
        anchors.leftMargin: CompanyTheme.spacingSm
        z: 21

        WheelBlocker { }
    }

    // ------------------------------------------------------------------------
    // 2b. Readings beside the map / camera
    // ------------------------------------------------------------------------
    ReadingsPanel {
        id: readingsPanel
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        z: 20
        visible: root._readingsShown
        mapView: tacticalMapView
        cameraView: primaryCameraView
        showHorizon: root.currentSubView === "MAP" || primaryCameraView.showHudOverlay
        onCloseRequested: root.readingsPanelOpen = false

        WheelBlocker { }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        z: 20
        visible: root._feedShown && !root.readingsPanelOpen
        width: 24
        height: 96
        radius: CompanyTheme.radiusSm
        color: openReadingsMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgOverlayDark

        Text {
            anchors.centerIn: parent
            rotation: -90
            text: qsTr("READINGS")
            color: CompanyTheme.textPrimary
            font.pointSize: CompanyTheme.fontTiny
            font.bold: true
        }

        MouseArea {
            id: openReadingsMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.readingsPanelOpen = true
        }
    }

    // ------------------------------------------------------------------------
    // 2c. Tactical Sensor PIP Card (Simultaneous Multi-Viewport on Map)
    // ------------------------------------------------------------------------
    CameraPipCard {
        id: cameraPipWidget
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: CompanyTheme.spacingMd
        // Clears TacticalMapView's top-right map-type selector (28 px tall)
        anchors.topMargin: CompanyTheme.spacingMd + 28 + CompanyTheme.spacingSm
        z: 20
        visible: root.currentSubView === "MAP"
        sourceVideoSink: primaryCameraView.rgbVideoSink
        mirrorActive: root.currentSubView === "MAP" && root.visible
        onSwapRequested: (targetSubView) => {
            root.currentSubView = (targetSubView && targetSubView !== "") ? targetSubView : "EO_CAM"
        }

        WheelBlocker { }
    }

    // ------------------------------------------------------------------------
    // 2d. Tactical Map PIP Card (Bottom-Left: Zero Overlap with Tether Card)
    // ------------------------------------------------------------------------
    MapPipCard {
        id: mapPipWidget
        // Starts bottom-left above the telemetry strip; dragging replaces these bindings for the rest of the
        // session (DashboardView lives for the whole app run, so the position survives page switches)
        x: root._feedLeft + CompanyTheme.spacingMd
        y: bottomTelemetryStrip.y - height - CompanyTheme.spacingMd
        width: implicitWidth
        height: implicitHeight
        z: 20
        visible: root.currentSubView === "RGB_CAM" || root.currentSubView === "EO_CAM" || root.currentSubView === "IR_CAM" || root.currentSubView === "THERMAL_CAM" || root.currentSubView === "CAM"
        onSwapRequested: {
            root.currentSubView = "MAP"
        }
    }

    // ------------------------------------------------------------------------
    // 2e. GIMBAL button: opens the camera view's gimbal panel (the same one the G key toggles)
    // ------------------------------------------------------------------------
    GimbalControlOverlay {
        id: gimbalControlWidget
        anchors.bottom: bottomTelemetryStrip.top
        anchors.right: parent.right
        anchors.margins: CompanyTheme.spacingMd
        z: 25
        // The camera view's own control bar has the gimbal toggle
        visible: !primaryCameraView.visible
        collapsed: true
        expandable: false
        active: primaryCameraView.visible && primaryCameraView.showGimbalPad

        WheelBlocker { }

        onToggleRequested: {
            if (!primaryCameraView.visible) {
                // The gimbal panel lives in the camera view: switch there and open it
                root.currentSubView = "CAM"
                primaryCameraView.showGimbalPad = true
            } else {
                primaryCameraView.showGimbalPad = !primaryCameraView.showGimbalPad
            }
            primaryCameraView.forceActiveFocus()
        }
    }

    // MISSION button above GIMBAL (takes GIMBAL's slot when that is hidden): opens the Mission / Plan page
    Rectangle {
        id: missionPlannerBtn
        anchors.bottom: gimbalControlWidget.visible ? gimbalControlWidget.top : bottomTelemetryStrip.top
        anchors.bottomMargin: gimbalControlWidget.visible ? CompanyTheme.spacingSm : CompanyTheme.spacingMd
        anchors.right: gimbalControlWidget.right
        z: 25
        width: gimbalControlWidget.width
        height: width
        radius: 12
        color: missionPlannerMouse.pressed ? CompanyTheme.primary : (missionPlannerMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.bgGlass)

        Behavior on color { ColorAnimation { duration: 120 } }

        WheelBlocker { }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 2

            IconVector {
                Layout.alignment: Qt.AlignHCenter
                name: "missions"
                size: 15
                color: CompanyTheme.textPrimary
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("MISSION")
                color: CompanyTheme.textPrimary
                font.pointSize: 6.5
                font.bold: true
            }
        }

        MouseArea {
            id: missionPlannerMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.navigateToTab(2)
        }

        ToolTip.visible: missionPlannerMouse.containsMouse
        ToolTip.delay: 300
        ToolTip.text: qsTr("Open Mission Planner")
    }

    // Mapping is set up on the mission planning page; its warnings are shown here during the flight
    Connections {
        target: MappingController
        function onNotice(text, warning) { root.showSafetyNotification(text, warning) }
    }

    // ------------------------------------------------------------------------
    // 3. Floating Bottom Operational Telemetry Strip (DJI Glass HUD)
    // ------------------------------------------------------------------------
    Rectangle {
        id: bottomTelemetryStrip
        // The rest is on the other side of the flight mode
        readonly property int _leftCount: Math.min(4, ReadingsLayout.strip.length)
        clip: true
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: CompanyTheme.spacingMd
        z: 10
        visible: !root._readingsShown
        height: visible ? 38 : 0
        radius: CompanyTheme.radiusMd
        color: CompanyTheme.bgGlass
        border.color: CompanyTheme.borderGlass
        border.width: 1

        WheelBlocker { }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: CompanyTheme.spacingMd
            anchors.rightMargin: CompanyTheme.spacingMd
            spacing: CompanyTheme.spacingMd

            Repeater {
                model: ReadingsLayout.strip.slice(0, bottomTelemetryStrip._leftCount)
                delegate: RowLayout {
                    id: leftValue
                    required property string modelData
                    required property int index
                    visible: !root._isNarrow || index < 2
                    spacing: CompanyTheme.spacingMd
                    ReadingsStripItem { key: leftValue.modelData; zoomText: primaryCameraView._zoomText }
                    Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }
                }
            }

            // MODE (Interactive Flight Mode Selector)
            Rectangle {
                id: dashModePill
                implicitWidth: dashModeRow.implicitWidth + 14
                implicitHeight: 24
                radius: CompanyTheme.radiusSm
                color: dashModeMouse.containsMouse && root._hasVehicle ? CompanyTheme.bgCardElevated : CompanyTheme.bgCardSecondary
                border.color: root._hasVehicle ? CompanyTheme.primary : CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    id: dashModeRow
                    anchors.centerIn: parent
                    spacing: 5
                    Text { text: "MODE"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                    Text {
                        text: CompanyTelemetry.flightMode !== "" ? CompanyTelemetry.flightMode.toUpperCase() : "STANDBY"
                        color: CompanyTheme.primary
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                    }
                    Text {
                        visible: root._hasVehicle
                        text: "▾"
                        color: CompanyTheme.primary
                        font.pointSize: CompanyTheme.fontTiny
                    }
                }

                MouseArea {
                    id: dashModeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root._hasVehicle ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (root._hasVehicle && CompanyTelemetry.activeVehicle && CompanyTelemetry.activeVehicle.flightModes.length > 0) {
                            dashFlightModePopup.open()
                        }
                    }
                }

                FlightModePopup {
                    id: dashFlightModePopup
                    y: parent.height + 4
                }
            }
            Item { Layout.fillWidth: true }

            ReadingsWarnings {
                readonly property var _shownKeys: ReadingsLayout.strip.filter(function(key, index) {
                    return !root._isNarrow || index < 2 || index === ReadingsLayout.strip.length - 1
                })
                batteryShown: _shownKeys.indexOf("battery") >= 0
                gpsShown: _shownKeys.indexOf("gps") >= 0 || _shownKeys.indexOf("satellites") >= 0
                linkShown: _shownKeys.indexOf("link") >= 0
            }

            Repeater {
                model: ReadingsLayout.strip.slice(bottomTelemetryStrip._leftCount)
                delegate: RowLayout {
                    id: rightValue
                    required property string modelData
                    required property int index
                    readonly property bool last: index === ReadingsLayout.strip.length - bottomTelemetryStrip._leftCount - 1
                    visible: !root._isNarrow || last
                    spacing: CompanyTheme.spacingMd
                    Rectangle { visible: rightValue.index > 0; Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }
                    ReadingsStripItem { key: rightValue.modelData; zoomText: primaryCameraView._zoomText }
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // 5. Flight-Critical Safety Confirmation Modal Overlay
    // ------------------------------------------------------------------------
    Rectangle {
        id: confirmModalOverlay
        anchors.fill: parent
        z: 100
        visible: root._confirmDialogOpen
        color: Qt.rgba(0.04, 0.07, 0.10, 0.75)

        // Block all pointer events from reaching underlying dashboard views
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            onClicked: root.cancelActionConfirmation()
            onWheel: (wheel) => wheel.accepted = true
        }

        Rectangle {
            id: confirmModalCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 420)
            implicitHeight: modalColumn.implicitHeight + CompanyTheme.spacingLg * 2
            radius: CompanyTheme.radiusMd
            color: CompanyTheme.bgCardElevated
            border.color: root._confirmColor
            border.width: 1

            // Prevent clicks inside modal card from dismissing it
            MouseArea {
                anchors.fill: parent
                onClicked: { } // consume click
            }

            ColumnLayout {
                id: modalColumn
                anchors.fill: parent
                anchors.margins: CompanyTheme.spacingLg
                spacing: CompanyTheme.spacingMd

                // Header with icon, title, and action badge
                RowLayout {
                    Layout.fillWidth: true
                    spacing: CompanyTheme.spacingSm

                    IconVector {
                        name: root._confirmIcon !== "" ? root._confirmIcon : "warning"
                        size: 20
                        color: root._confirmColor
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root._confirmTitle
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontH3
                        font.bold: true
                    }

                    StatusBadge {
                        text: root._confirmingGoTo ? qsTr("GO-TO") : root._confirmActionType
                        badgeColor: root._confirmColor
                        showDot: true
                    }
                }

                // Divider line
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: CompanyTheme.borderCard
                }

                // Description / Warning message
                Text {
                    Layout.fillWidth: true
                    text: root._confirmMessage
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody
                    wrapMode: Text.WordWrap
                    lineHeight: 1.2
                }

                // Vehicle Status Context Pill
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: CompanyTheme.radiusSm
                    color: CompanyTheme.bgInput
                    border.color: CompanyTheme.borderSubtle
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: CompanyTheme.spacingSm
                        anchors.rightMargin: CompanyTheme.spacingSm

                        Text {
                            text: qsTr("Target: UAS #%1").arg(CompanyTelemetry.vehicleId)
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: true
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: CompanyTelemetry.armed ? (CompanyTelemetry.flying ? qsTr("AIRBORNE") : qsTr("ARMED")) : qsTr("DISARMED")
                            color: CompanyTelemetry.armed ? CompanyTheme.danger : CompanyTheme.warning
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                        }

                        Text {
                            text: "•"
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontSmall
                        }

                        Text {
                            text: CompanyTelemetry.flightMode.toUpperCase()
                            color: CompanyTheme.primary
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                        }
                    }
                }

                // Tactical Slide-to-Confirm Interlock (Flight Critical Protection)
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: CompanyTheme.spacingSm
                    spacing: 8

                    Rectangle {
                        id: slideTrack
                        Layout.fillWidth: true
                        height: 46
                        radius: 23
                        color: CompanyTheme.bgInput
                        border.color: slideHandle.x > 10 ? root._confirmColor : CompanyTheme.borderCard
                        border.width: 1.5
                        clip: true

                        // Progress fill
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: slideHandle.x + slideHandle.width / 2
                            radius: 23
                            color: Qt.rgba(root._confirmColor.r, root._confirmColor.g, root._confirmColor.b, 0.25)
                        }

                        // Track prompt text
                        Text {
                            anchors.centerIn: parent
                            text: qsTr("SLIDE RIGHT TO CONFIRM %1 >>>").arg(root._confirmingGoTo ? qsTr("GO-TO") : root._confirmActionType)
                            color: CompanyTheme.textSecondary
                            font.bold: true
                            font.pointSize: CompanyTheme.fontTiny
                            font.letterSpacing: 1.0
                            opacity: Math.max(0.0, 1.0 - (slideHandle.x / (slideTrack.width * 0.5)))
                        }

                        // Draggable Slider Handle
                        Rectangle {
                            id: slideHandle
                            x: 3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40
                            height: 40
                            radius: 20
                            color: root._confirmColor

                            IconVector {
                                anchors.centerIn: parent
                                name: root._confirmActionType === "EMERGENCY_STOP" ? "alert-triangle" : "arrow-right"
                                size: 18
                                color: "#FFFFFF"
                            }

                            Behavior on x {
                                id: slideAnim
                                enabled: !slideMouse.drag.active
                                NumberAnimation { duration: 250; easing.type: Easing.OutBounce }
                            }

                            MouseArea {
                                id: slideMouse
                                anchors.fill: parent
                                drag.target: slideHandle
                                drag.axis: Drag.XAxis
                                drag.minimumX: 3
                                drag.maximumX: slideTrack.width - slideHandle.width - 3
                                cursorShape: Qt.PointingHandCursor

                                onReleased: {
                                    if (slideHandle.x >= slideTrack.width - slideHandle.width - 12) {
                                        slideHandle.x = 3
                                        root.executeConfirmedAction()
                                    } else {
                                        slideHandle.x = 3
                                    }
                                }
                            }
                        }
                    }

                    CompanyButton {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        text: qsTr("Cancel")
                        isOutline: true
                        onClicked: {
                            slideHandle.x = 3
                            root.cancelActionConfirmation()
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // Transient Safety Feedback / Abort Notification Toast Banner
    // ========================================================================
    Rectangle {
        id: safetyToast
        anchors.top: parent.top
        anchors.topMargin: 56  // Below the message from the drone that often arrives at the same time
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 40, toastRow.implicitWidth + 32)
        height: 42
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgCardElevated
        border.color: root._safetyNotificationColor
        border.width: 1.5
        z: 99999
        visible: root._safetyNotificationVisible

        WheelBlocker { }

        RowLayout {
            id: toastRow
            anchors.centerIn: parent
            spacing: CompanyTheme.spacingSm

            IconVector {
                name: "warning"
                size: 16
                color: root._safetyNotificationColor
            }

            Text {
                text: root._safetyNotificationText
                color: CompanyTheme.textPrimary
                font.pointSize: CompanyTheme.fontSmall
                font.bold: true
            }
        }
    }
}

