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

    function requestActionConfirmation(actionType) {
        if (_isExecutingAction) return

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

    // ------------------------------------------------------------------------
    // 1. Full-Bleed Primary Visualization Canvas
    // ------------------------------------------------------------------------
    Item {
        id: visualCanvas
        anchors.fill: parent

        // Viewport 1: Moving Tactical FlightMap (Default QGC View)
        TacticalMapView {
            anchors.fill: parent
            visible: root.currentSubView === "MAP"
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
            anchors.fill: parent
            hasMapPip: mapPipWidget.visible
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
        anchors.left: parent.left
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
    // 2b. Tactical Attitude Horizon HUD Overlay (Collapsible Avionics Widget)
    // ------------------------------------------------------------------------
    // Starts bottom-left above the telemetry strip; the operator can drag it anywhere on screen (position is not persisted)
    AttitudeHorizonHUD {
        id: attitudeHudOverlay
        x: CompanyTheme.spacingMd
        // y: viewSwitcherPill.y + viewSwitcherPill.height + CompanyTheme.spacingMd
        y: bottomTelemetryStrip.y - height - CompanyTheme.spacingMd
        z: 20
        visible: root.currentSubView === "MAP"

        WheelBlocker { }

        DragHandler {
            target: attitudeHudOverlay
            cursorShape: Qt.ClosedHandCursor
            xAxis.minimum: 0
            xAxis.maximum: root.width - attitudeHudOverlay.width
            yAxis.minimum: 0
            yAxis.maximum: root.height - attitudeHudOverlay.height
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
        x: CompanyTheme.spacingMd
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

    // ------------------------------------------------------------------------
    // 3. Floating Bottom Operational Telemetry Strip (DJI Glass HUD)
    // ------------------------------------------------------------------------
    Rectangle {
        id: bottomTelemetryStrip
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: CompanyTheme.spacingMd
        z: 10
        height: 38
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

            // Column 1: ALT
            RowLayout {
                spacing: 5
                Text { text: "ALT"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: CompanyTelemetry.altitudeRelativeStr
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 2: GS
            RowLayout {
                spacing: 5
                Text { text: "GS"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: CompanyTelemetry.groundSpeedStr
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { visible: !root._isNarrow; Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 3: VS
            RowLayout {
                visible: !root._isNarrow
                spacing: 5
                Text { text: "VS"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: CompanyTelemetry.climbRateStr
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { visible: !root._isNarrow; Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 4: HDG
            RowLayout {
                visible: !root._isNarrow
                spacing: 5
                Text { text: "HDG"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: CompanyTelemetry.headingStr
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 5: MODE (Interactive Flight Mode Selector)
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
                        text: root._hasVehicle && root._flightMode !== "" ? root._flightMode.toUpperCase() : "STANDBY"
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

                Popup {
                    id: dashFlightModePopup
                    y: parent.height + 4
                    width: 210
                    padding: 8
                    modal: true
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: CompanyTheme.bgSidebar
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 4

                        Text {
                            text: qsTr("SELECT FLIGHT MODE")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                        }

                        Repeater {
                            model: (root._hasVehicle && CompanyTelemetry.activeVehicle) ? CompanyTelemetry.activeVehicle.flightModes : []
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool isCurrent: modelData === root._flightMode
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: CompanyTheme.radiusSm
                                color: isCurrent ? CompanyTheme.primary : (modeItemMouse.containsMouse ? CompanyTheme.bgCardElevated : CompanyTheme.bgCardSecondary)

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData
                                    color: isCurrent ? CompanyTheme.textLight : CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: isCurrent
                                }

                                MouseArea {
                                    id: modeItemMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (CompanyTelemetry.activeVehicle) {
                                            CompanyTelemetry.activeVehicle.flightMode = modelData
                                        }
                                        dashFlightModePopup.close()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Column 6: LINK
            RowLayout {
                visible: !root._isNarrow
                spacing: 5
                IconVector {
                    name: "signal"
                    size: 13
                    color: {
                        if (!root._hasVehicle) return CompanyTheme.textMuted
                        return CompanyTelemetry.communicationLost ? CompanyTheme.danger : CompanyTheme.success
                    }
                }
                Text { text: "LINK"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: {
                        if (!root._hasVehicle) return "--%"
                        if (CompanyTelemetry.communicationLost) return "LOST"
                        if (CompanyTelemetry.hasRadioStatus) {
                            return CompanyTelemetry.radioLrssiStr + " (" + CompanyTelemetry.linkQualityPercent + "%)"
                        }
                        return CompanyTelemetry.linkQualityPercent + "%"
                    }
                    color: {
                        if (!root._hasVehicle) return CompanyTheme.textMuted
                        if (CompanyTelemetry.communicationLost) return CompanyTheme.danger
                        if (CompanyTelemetry.isSignalWeak) return CompanyTheme.warning
                        return CompanyTheme.textPrimary
                    }
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { visible: !root._isNarrow; Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 7: SATS
            RowLayout {
                visible: !root._isNarrow
                spacing: 5
                IconVector {
                    name: "satellite"
                    size: 13
                    color: {
                        if (!root._hasVehicle) return CompanyTheme.textMuted
                        if (CompanyTelemetry.gpsLock >= 3) return CompanyTheme.success
                        if (CompanyTelemetry.gpsLock >= 2) return CompanyTheme.warning
                        return CompanyTheme.danger
                    }
                }
                Text { text: "SATS"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: {
                        if (!CompanyTelemetry.hasVehicle) return "--"
                        var countStr = CompanyTelemetry.gpsCountStr
                        if (CompanyTelemetry.gpsLockString !== "" && CompanyTelemetry.gpsLockString !== "No Fix" && CompanyTelemetry.gpsLockString !== "--") {
                            countStr += " (" + CompanyTelemetry.gpsLockString + ")"
                        }
                        return countStr
                    }
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                }
            }

            Rectangle { visible: !root._isNarrow; Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 7b: HDOP
            RowLayout {
                visible: !root._isNarrow
                spacing: 5
                Text { text: "HDOP"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: CompanyTelemetry.gpsHdopStr
                    color: isNaN(CompanyTelemetry.gpsHdop) ? CompanyTheme.textMuted
                         : (CompanyTelemetry.gpsHdop <= 1.5 ? CompanyTheme.success
                         : (CompanyTelemetry.gpsHdop <= 2.5 ? CompanyTheme.warning : CompanyTheme.danger))
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { visible: !root._isNarrow; Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 7c: HOME Distance
            RowLayout {
                visible: !root._isNarrow
                spacing: 5
                Text { text: "HOME"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: CompanyTelemetry.distToHomeStr
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
                }
            }

            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 14; color: CompanyTheme.borderCard }

            // Column 8: BAT
            RowLayout {
                spacing: 5
                IconVector {
                    name: "battery"
                    size: 13
                    color: {
                        if (!CompanyTelemetry.hasBattery) return CompanyTheme.textMuted
                        var pct = CompanyTelemetry.batteryPercent
                        if (pct > 30) return CompanyTheme.success
                        if (pct > 15) return CompanyTheme.warning
                        return CompanyTheme.danger
                    }
                }
                Text { text: "BAT"; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                Text {
                    text: {
                        if (!CompanyTelemetry.hasBattery) return "--%"
                        var str = CompanyTelemetry.batteryPercentStr
                        if (!isNaN(CompanyTelemetry.batteryVoltage)) {
                            str += " • " + CompanyTelemetry.batteryVoltageStr
                        }
                        if (!isNaN(CompanyTelemetry.batteryCurrent)) {
                            str += " • " + CompanyTelemetry.batteryCurrentStr
                        }
                        if (CompanyTelemetry.hasBatteryConsumed) {
                            str += " • " + CompanyTelemetry.batteryConsumedMahStr
                        }
                        if (CompanyTelemetry.hasBatteryTimeRemaining) {
                            str += " (" + CompanyTelemetry.batteryEnduranceShortStr + ")"
                        }
                        return str
                    }
                    color: {
                        if (!CompanyTelemetry.hasBattery) return CompanyTheme.textMuted
                        if (CompanyTelemetry.isCriticalEndurance) return CompanyTheme.danger
                        if (CompanyTelemetry.isLowEndurance) return CompanyTheme.warning
                        var pct = CompanyTelemetry.batteryPercent
                        if (pct > 30) return CompanyTheme.success
                        if (pct > 15) return CompanyTheme.warning
                        return CompanyTheme.danger
                    }
                    font.pointSize: CompanyTheme.fontSmall
                    font.family: CompanyTheme.fontMono
                    font.bold: true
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
                        text: root._confirmActionType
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
                            text: qsTr("SLIDE RIGHT TO CONFIRM %1 >>>").arg(root._confirmActionType)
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
        anchors.topMargin: CompanyTheme.spacingLg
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

