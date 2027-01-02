// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import QtMultimedia
import QtCore as QtSys
import QGroundControl
import QGroundControl.Controls
import Company.UI

ApplicationWindow {
    id: mainWindow

    title: "IZI GCS - Enterprise Flight Control"
    visible: true
    flags: Qt.Window | (ScreenTools.isMobile ? 0 : Qt.FramelessWindowHint)
    width: ScreenTools.isMobile ? 860 : 1280
    height: ScreenTools.isMobile ? 450 : 800
    minimumWidth: ScreenTools.isMobile ? 360 : 640
    minimumHeight: ScreenTools.isMobile ? 240 : 400

    color: CompanyTheme.bgApp

    readonly property bool _isNarrow: width < 1024 || ScreenTools.isMobile

    // Primary Landing Navigation State (Home Screen vs Active Workspace)
    property bool isHomeView: true

    // ------------------------------------------------------------------------
    // Persistent App Settings (QtCore.Settings)
    // ------------------------------------------------------------------------
    QtSys.Settings {
        id: appSettings
        category: "IZI_GCS"
        property bool onboardingComplete: false
    }

    // ------------------------------------------------------------------------
    // Global Scope Objects & Functions (Required by QGC Dialogs & Controls)
    // ------------------------------------------------------------------------
    QtObject {
        id: globals

        readonly property var  activeVehicle:            QGroundControl.multiVehicleManager.activeVehicle
        property int           validationErrorCount:     0
        property string        navigationBlockedReason:  ""
        property bool          commingFromRIDIndicator:  false
    }

    function allowViewSwitch(previousValidationErrorCount, showErrorOnDisallow) {
        if (globals.navigationBlockedReason !== "") {
            return false
        }
        var prev = (previousValidationErrorCount !== undefined && previousValidationErrorCount !== null) ? previousValidationErrorCount : 0
        return globals.validationErrorCount <= prev
    }

    // ------------------------------------------------------------------------
    // Global Application Message Dialogs (Invoked by QGCApplication C++)
    // ------------------------------------------------------------------------
    function _showMessageDialogWorker(owner, dialogTitle, dialogText, buttons, acceptFunction, closeFunction, bypassNavigationCheck) {
        var dialog = simpleMessageDialogComponent.createObject(owner, {
            title: dialogTitle,
            text: dialogText,
            buttons: (buttons !== undefined && buttons !== null) ? buttons : Dialog.Ok,
            acceptFunction: (acceptFunction !== undefined) ? acceptFunction : null,
            closeFunction: (closeFunction !== undefined) ? closeFunction : null,
            bypassNavigationCheck: (bypassNavigationCheck !== undefined) ? bypassNavigationCheck : true
        })
        if (dialog) {
            dialog.open()
        }
    }

    function _showMessageDialog(dialogTitle, dialogText) {
        _showMessageDialogWorker(mainWindow, dialogTitle, dialogText)
    }

    function _showRebootVehicleDialog(dialogTitle, dialogText) {
        _showMessageDialogWorker(mainWindow, dialogTitle,
            dialogText + " " + qsTr("Click Ok to reboot the vehicle now."),
            Dialog.Ok | Dialog.Cancel,
            function() {
                var activeVehicle = QGroundControl.multiVehicleManager.activeVehicle
                if (activeVehicle) {
                    activeVehicle.rebootVehicle()
                }
            })
    }

    Connections {
        target: QGroundControl
        function onShowMessageDialogRequested(owner, title, text, buttons, acceptFunction, closeFunction) {
            mainWindow._showMessageDialogWorker(owner ? owner : mainWindow, title, text, buttons, acceptFunction, closeFunction)
        }
    }

    Component {
        id: simpleMessageDialogComponent
        QGCSimpleMessageDialog { }
    }

    // ------------------------------------------------------------------------
    // Window Closing & Application Shutdown Lifecycle
    // ------------------------------------------------------------------------
    property bool _forceClose: false
    property bool _reentrantCloseGuard: false

    function attemptWindowClose() {
        if (!_forceClose) {
            performCloseChecks()
        }
    }

    function checkForActiveConnections() {
        if (QGroundControl.multiVehicleManager && QGroundControl.multiVehicleManager.activeVehicle) {
            var activeVeh = QGroundControl.multiVehicleManager.activeVehicle
            if (activeVeh.armed) {
                _reentrantCloseGuard = true
                _showMessageDialogWorker(mainWindow, qsTr("Vehicle Armed"),
                    qsTr("A vehicle is currently ARMED! Are you sure you want to exit IZI GCS?"),
                    Dialog.Yes | Dialog.No,
                    function() {
                        _reentrantCloseGuard = false
                        finishCloseProcess()
                    },
                    function() {
                        _reentrantCloseGuard = false
                    },
                    true)
                return false
            }
        }
        return true
    }

    function performCloseChecks() {
        if (!checkForActiveConnections()) {
            return false
        }
        finishCloseProcess()
        return true
    }

    function finishCloseProcess() {
        _forceClose = true
        if (QGroundControl.linkManager) {
            QGroundControl.linkManager.shutdown()
        }
        if (QGroundControl.videoManager) {
            QGroundControl.videoManager.stopVideo()
        }
        mainWindow.close()
        Qt.quit()
    }

    onClosing: (close) => {
        if (!_forceClose) {
            if (_reentrantCloseGuard) {
                close.accepted = false
                return
            }
            close.accepted = performCloseChecks()
        }
    }

    // ------------------------------------------------------------------------
    // Mission Control Top Status Header
    // ------------------------------------------------------------------------
    TopBar {
        id: topBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        z: 10
        visible: !mainWindow.isHomeView
        drawerOpen: navDrawer.isOpen
        onHomeRequested: () => {
            mainWindow.isHomeView = true
        }
        onConnectVehicleRequested: () => {
            connectVehicleCard.isOpen = true
        }
        onTabRequested: (tabIndex) => {
            contentArea.switchTab(tabIndex)
        }
        onToggleDrawerRequested: () => {
            navDrawer.isOpen = !navDrawer.isOpen
        }
        onShowUserGuideRequested: () => {
            onboardingLoader.active = true
        }
        onFlightActionRequested: (actionType) => {
            contentArea.switchTab(1)
            dashboardView.requestActionConfirmation(actionType)
        }
        onSafetyModalRequested: () => {
            safetyModal.isOpen = true
        }
        onPreFlightModalRequested: () => {
            preFlightModal.isOpen = true
        }
        onOpenJoystickSettingsRequested: () => {
            contentArea.switchTab(5)
            settingsView.activeSubTab = "JOYSTICK"
        }
        onOpenCommLinksRequested: () => {
            contentArea.switchTab(5)
            settingsView.activeSubTab = "NETWORK"
        }
    }

    // ------------------------------------------------------------------------
    // Main Workspace Layout
    // ------------------------------------------------------------------------
    Item {
        id: workspaceRoot
        anchors.top: mainWindow.isHomeView ? parent.top : topBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        visible: !mainWindow.isHomeView

        // Drawer controller state
        QtObject {
            id: navDrawer
            property bool isOpen: false
        }

        // --------------------------------------------------------------------
        // Central Content Area (full width; navigation opens as an overlay drawer)
        // --------------------------------------------------------------------
        Item {
            id: contentArea
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right

            function switchTab(index) {
                mainWindow.isHomeView = false
                sidebar.currentTab = index
                viewStack.currentIndex = index
                if (index <= 1) {
                    sidebar.activeSection = "OPERATIONS"
                    sidebar.activeTool = -1
                    sidebar.activeVehicleItem = -1
                    if (index === 0) {
                        dashboardView.currentSubView = "PFD"
                    }
                } else if (index === 6 || index === 7) {
                    sidebar.activeSection = "VEHICLE"
                    sidebar.activeVehicleItem = index
                    sidebar.activeTool = -1
                } else {
                    sidebar.activeSection = "TOOLS"
                    sidebar.activeTool = index
                    sidebar.activeVehicleItem = -1
                }
            }

            // Single unified DashboardView instance for Flight Operations (Tabs 0 & 1)
            DashboardView {
                id: dashboardView
                anchors.fill: parent
                visible: sidebar.currentTab === 0 || sidebar.currentTab === 1
                Component.onCompleted: dashboardView.navigateToTab.connect(contentArea.switchTab)
            }

            Connections {
                target: dashboardView
                function onCurrentSubViewChanged() {
                    sidebar.activeSubView = dashboardView.currentSubView
                    if (sidebar.currentTab >= 2) {
                        contentArea.switchTab(1)
                    }
                }
            }

            StackLayout {
                id: viewStack
                anchors.fill: parent
                anchors.margins: 0
                currentIndex: sidebar.currentTab
                visible: sidebar.currentTab >= 2

                // Tab 0 & 1: Placeholders (DashboardView is rendered above)
                Item { id: tab0Placeholder }
                Item { id: tab1Placeholder }

                // Tab 2: Mission Planning
                MissionPlannerView {
                    id: missionsView
                    onFlightActionRequested: (actionType) => {
                        if (actionType === "START_MISSION") {
                            mainWindow._openMapView()
                        } else {
                            contentArea.switchTab(1)
                        }
                        dashboardView.requestActionConfirmation(actionType)
                    }
                    onCloseMissionRequested: mainWindow._openMapView()
                    onMissionUploaded: {
                        mainWindow._missionFromOtherProgram = false
                        mainWindow._pendingVehicleMissionClear = false
                        dashboardView.enableMissionMapOverlay()
                    }
                }

                // Tab 3: Fleet Management
                FleetManagementView {
                    id: fleetView
                }

                // Tab 4: Analyze Workspace (Flight Logs, Summary & Replay, Log Viewer, Battery & Fleet, Diagnostics)
                AnalyzeWorkspaceView {
                    id: logsView
                    onConnectVehicleRequested: connectVehicleCard.isOpen = true
                }

                // Tab 5: System Settings & Telemetry
                SettingsView {
                    id: settingsView
                }

                // Tab 6: Parameters & Flight Controller Tuning
                Item {
                    id: parametersPage
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: parametersLoader
                        anchors.fill: parent
                        active: sidebar.currentTab === 6 && !parametersReloadTimer.running
                        source: "ParametersView.qml"

                        Timer {
                            id: parametersReloadTimer
                            interval: 50
                            repeat: false
                        }

                        Connections {
                            target: QGroundControl.multiVehicleManager
                            function onActiveVehicleChanged() {
                                if (sidebar.currentTab === 6) {
                                    parametersReloadTimer.restart()
                                }
                            }
                        }
                    }
                }

                // Tab 7: Vehicle Setup & Hardware Calibration
                Item {
                    id: vehicleSetupPage
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: vehicleConfigLoader
                        anchors.fill: parent
                        active: sidebar.currentTab === 7
                        source: "qrc:/qml/QGroundControl/VehicleSetup/VehicleConfigView.qml"
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // Mobile Edge Tap Opener (Thin strip along left edge to open drawer)
        // --------------------------------------------------------------------
        MouseArea {
            id: edgeSwipeArea
            visible: mainWindow._isNarrow && !navDrawer.isOpen
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 20
            z: 50
            onClicked: navDrawer.isOpen = true
        }

        // --------------------------------------------------------------------
        // Dimming Backdrop (click outside to close the drawer)
        // --------------------------------------------------------------------
        Rectangle {
            id: drawerBackdrop
            visible: navDrawer.isOpen || sidebar.x > -sidebar.width
            anchors.fill: parent
            color: "#80000000"
            opacity: navDrawer.isOpen ? 1.0 : 0.0
            z: 180

            Behavior on opacity {
                NumberAnimation { duration: 180 }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: navDrawer.isOpen = false
            }
        }

        // --------------------------------------------------------------------
        // Unified Navigation Sidebar: overlay drawer, hidden until the top bar's menu button opens it
        // --------------------------------------------------------------------
        Sidebar {
            id: sidebar
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            // Absolutely NO anchors.left here!
            x: navDrawer.isOpen ? 0 : -sidebar.width
            z: 200
            visible: navDrawer.isOpen || x > -sidebar.width
            isExpanded: true

            Behavior on x {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }

            currentTab: 1
            activeSubView: dashboardView.currentSubView

            onCloseRequested: {
                navDrawer.isOpen = false
            }

            onTabSelected: (index) => {
                navDrawer.isOpen = false
                contentArea.switchTab(index)
            }
            onSubViewSelected: (viewId) => {
                navDrawer.isOpen = false
                dashboardView.currentSubView = viewId
                contentArea.switchTab(1)
            }
            onFlightActionRequested: (actionType) => {
                navDrawer.isOpen = false
                contentArea.switchTab(1)
                dashboardView.requestActionConfirmation(actionType)
            }
            onToolSelected: (tabIndex) => {
                navDrawer.isOpen = false
                contentArea.switchTab(tabIndex)
            }
            onVehicleItemSelected: (tabIndex) => {
                navDrawer.isOpen = false
                contentArea.switchTab(tabIndex)
            }
            onSafetyDashboardRequested: () => {
                navDrawer.isOpen = false
                safetyModal.isOpen = true
            }
        }
    }

    function _openMapView() {
        contentArea.switchTab(1)
        dashboardView.currentSubView = "MAP"
    }

    // A newly connected vehicle opens the Fly map view; switching between vehicles or a comm-loss does not.
    // While the connect animation runs, it opens the map itself once "Connection established" has shown.
    Connections {
        target: CompanyTelemetry
        function onHasVehicleChanged() {
            if (CompanyTelemetry.hasVehicle && connectAnimation.phase === "idle") {
                mainWindow._openMapView()
            }
        }
    }

    // ------------------------------------------------------------------------
    // IZI GCS Dedicated Home Screen (Approved Brand Redesign)
    // ------------------------------------------------------------------------
    HomeScreen {
        id: homeScreen
        anchors.fill: parent
        visible: mainWindow.isHomeView
        z: 30
        currentTabIndex: sidebar.currentTab
        onNavigateToWorkspace: (tabIndex, subView) => {
            contentArea.switchTab(tabIndex)
            if (subView && subView !== "") {
                dashboardView.currentSubView = subView
            }
        }
        onOpenCommLinksRequested: () => {
            contentArea.switchTab(5)
            settingsView.activeSubTab = "NETWORK"
        }
        onConnectVehicleRequested: () => {
            connectVehicleCard.isOpen = true
        }
        onOpenPreFlightChecklistRequested: () => {
            preFlightModal.isOpen = true
        }
    }

    // ------------------------------------------------------------------------
    // Flight Safety & Failsafes Dashboard Modal
    // ------------------------------------------------------------------------
    SafetyFailsafesModal {
        id: safetyModal
        isOpen: false
        onClosed: {
            isOpen = false
        }
        onFlightActionRequested: (actionType) => {
            contentArea.switchTab(1)
            dashboardView.requestActionConfirmation(actionType)
        }
        onConfigureSafetyRequested: {
            contentArea.switchTab(7)
        }
    }

    // Automated Pre-Flight Safety Readiness Modal
    PreFlightChecklistModal {
        id: preFlightModal
        isOpen: false
        failsafeParamsReady: safetyModal.failsafeParamsReady
        disabledFailsafes: safetyModal.disabledFailsafes
        rtlAltitudeText: safetyModal.getRtlAltitudeSummary()
        onClosed: {
            safetyModal.isOpen = true
        }
    }

    // Above every modal so stale values can never be mistaken for live ones
    Rectangle {
        id: linkLossBanner
        anchors.top: parent.top
        anchors.topMargin: topBar.height + CompanyTheme.spacingSm
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - CompanyTheme.spacingSm * 2, linkLossText.implicitWidth + 48)
        height: linkLossText.implicitHeight + 20
        z: 2500
        radius: CompanyTheme.radiusMd
        color: CompanyTelemetry.communicationLost ? CompanyTheme.danger : CompanyTheme.warning
        border.color: CompanyTheme.textLight
        border.width: 2
        visible: CompanyTelemetry.telemetryStale

        Text {
            id: linkLossText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, mainWindow.width - 64)
            text: CompanyTelemetry.communicationLost
                  ? qsTr("TELEMETRY LINK LOST — values on screen are NOT live")
                  : qsTr("NO TELEMETRY — values on screen are NOT live")
            color: CompanyTelemetry.communicationLost ? CompanyTheme.textLight : "#111827"
            font.pointSize: CompanyTheme.fontH2
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
    }

    // ------------------------------------------------------------------------
    // Global Mission Completion Tracker & Popup
    // ------------------------------------------------------------------------
    property bool   _missionWasRunning:          false
    property bool   _missionCompletePopupOpen:   false
    property bool   _pendingVehicleMissionClear: false
    property string _missionCompleteDetail:      ""

    // True while the vehicle holds a mission that was not uploaded from this app's planner
    property bool   _missionFromOtherProgram:    false

    function _flownMissionName() {
        return _missionFromOtherProgram ? qsTr("UAS #%1 Mission (other program)").arg(CompanyTelemetry.vehicleId)
                                        : missionsView.exportFleetPlanName()
    }

    Connections {
        target: VehicleMissionMonitor
        function onExternalMissionFound(waypoints) {
            mainWindow._missionFromOtherProgram = true
            // A mission already being flown is reported by onReloaded instead
            if (!mainWindow._missionWasRunning) {
                missionsView.recordMissionPlan(mainWindow._flownMissionName(), waypoints)
            }
        }
        function onReloaded(waypoints) {
            if (mainWindow._missionWasRunning) {
                FleetSyncManager.updateMission(mainWindow._flownMissionName(), waypoints)
            }
        }
    }

    Connections {
        target: QGroundControl.multiVehicleManager
        function onActiveVehicleChanged() {
            mainWindow._missionFromOtherProgram = false
        }
    }

    function _checkMissionStarted() {
        var mode = (CompanyTelemetry.flightMode || "").toUpperCase()
        // "Auto RTL" ends a mission and "Autotune" is not one
        var missionMode = (mode.indexOf("AUTO") !== -1 || mode.indexOf("MISSION") !== -1)
            && mode.indexOf("RTL") === -1 && mode.indexOf("TUNE") === -1
        if (!CompanyTelemetry.armed || !missionMode) return
        if (!mainWindow._missionWasRunning) {
            var flown = VehicleMissionMonitor.waypoints()
            FleetSyncManager.startMission(mainWindow._flownMissionName(),
                                          flown.length > 0 ? flown : missionsView.exportFleetWaypoints(),
                                          CompanyCsvLogger.currentDroneTimeMs - Date.now())
            // Another program may have replaced the mission unnoticed; onReloaded corrects the report
            VehicleMissionMonitor.reload()
        }
        mainWindow._missionWasRunning = true
        dashboardView.enableMissionMapOverlay()
    }

    function _triggerMissionCompleted(detailText) {
        if (!mainWindow._missionWasRunning) return
        mainWindow._missionWasRunning = false
        mainWindow._missionCompleteDetail = detailText || qsTr("UAS #%1 has completed the flight mission and is returning to Home.").arg(CompanyTelemetry.vehicleId)
        mainWindow._missionCompletePopupOpen = true
        CompanyTelemetry.say(qsTr("Mission completed"))
        FleetSyncManager.completeMission()
        if (typeof VisionLinkLocalDb !== "undefined" && VisionLinkLocalDb && VisionLinkLocalDb.ready && mainWindow._visionLinkSessionId.length > 0) {
            var pilotId = (FleetSession.user && FleetSession.user.id) ? String(FleetSession.user.id) : "local-operator"
            VisionLinkLocalDb.recordFlightSession(mainWindow._visionLinkSessionId, pilotId, "", "", "completed")
            mainWindow._visionLinkSessionId = ""
            if (typeof VisionLinkSyncWorker !== "undefined" && VisionLinkSyncWorker) {
                VisionLinkSyncWorker.syncNow()
            }
        }
        missionCompleteLogUploadTimer.restart()
        if (FleetSession.authenticated) {
            companyFlightLogManager.downloadLogAfterLanding()
            mainWindow._flightLogDue = true
            if (!CompanyTelemetry.armed) {
                finishFlightLogTimer.restart()
            }
        }
    }

    // After a mission the pilot is emailed the .csv and .bin, so the .csv must end with the flight
    property bool _flightLogDue: false

    function _finishFlightLog() {
        finishFlightLogTimer.stop()
        mainWindow._flightLogDue = false
        CompanyCsvLogger.startNewFile()
        mainWindow._syncLogsToFleetCloud()
    }

    Timer {
        id: finishFlightLogTimer
        interval: 3000
        repeat: false
        onTriggered: mainWindow._finishFlightLog()
    }

    Timer {
        id: missionCompleteLogUploadTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!FleetSession.authenticated || !FleetSession.accessToken) {
                return
            }
            mainWindow._syncLogsToFleetCloud()
        }
    }

    function _acknowledgeMissionCompleted() {
        mainWindow._missionCompletePopupOpen = false
        dashboardView.clearMissionMapOverlay()
        if (CompanyTelemetry.hasVehicle && CompanyTelemetry.armed) {
            // Vehicle is still airborne (e.g., finishing RTL); clear planner now and clear vehicle once disarmed
            mainWindow._pendingVehicleMissionClear = true
        } else {
            mainWindow._pendingVehicleMissionClear = false
        }
        missionsView.clearCompletedMission()
        mainWindow._openMapView()
    }

    Connections {
        target: CompanyTelemetry
        function onFlightModeChanged() {
            mainWindow._checkMissionStarted()
        }
        function onArmedChanged() {
            if (CompanyTelemetry.armed) {
                finishFlightLogTimer.stop()
                mainWindow._checkMissionStarted()
            } else {
                if (mainWindow._flightLogDue) {
                    finishFlightLogTimer.restart()
                }
                if (mainWindow._missionWasRunning) {
                    mainWindow._triggerMissionCompleted(
                        qsTr("UAS #%1 completed its mission and landed safely at Home.").arg(CompanyTelemetry.vehicleId))
                } else if (mainWindow._pendingVehicleMissionClear) {
                    mainWindow._pendingVehicleMissionClear = false
                    missionsView.clearCompletedMission()
                }
            }
        }
        function onHasVehicleChanged() {
            if (!CompanyTelemetry.hasVehicle) {
                mainWindow._missionWasRunning = false
                mainWindow._pendingVehicleMissionClear = false
                if (mainWindow._flightLogDue) {
                    mainWindow._finishFlightLog()
                }
            }
        }
    }

    Connections {
        target: CompanyTelemetry.activeVehicle
        ignoreUnknownSignals: true
        function onTextMessageReceived(sysid, componentid, severity, text, description) {
            if (!mainWindow._missionWasRunning || !text) return
            var lower = text.toLowerCase()
            if (lower.indexOf("mission finished") !== -1
                || lower.indexOf("mission complete") !== -1
                || lower.indexOf("flight plan complete") !== -1) {
                mainWindow._triggerMissionCompleted(
                    qsTr("UAS #%1 completed all mission waypoints and is returning to Home.").arg(CompanyTelemetry.vehicleId))
            }
        }
    }

    Connections {
        target: (CompanyTelemetry.activeVehicle && CompanyTelemetry.activeVehicle.missionManager)
            ? CompanyTelemetry.activeVehicle.missionManager
            : null
        ignoreUnknownSignals: true
        function onCurrentIndexChanged(currentIndex) {
            if (!mainWindow._missionWasRunning) return
            var mm = CompanyTelemetry.activeVehicle ? CompanyTelemetry.activeVehicle.missionManager : null
            if (!mm || !mm.missionItems) return
            var total = mm.missionItems.count
            if (total <= 1) return
            if (currentIndex >= total) {
                mainWindow._triggerMissionCompleted(
                    qsTr("UAS #%1 completed all mission waypoints.").arg(CompanyTelemetry.vehicleId))
            } else if (currentIndex === total - 1) {
                var lastItem = mm.missionItems.get(total - 1)
                if (lastItem && (lastItem.command === 20 || lastItem.command === 21)) {
                    mainWindow._triggerMissionCompleted(
                        qsTr("UAS #%1 completed the mission and is returning to the Home position (RTL).").arg(CompanyTelemetry.vehicleId))
                }
            }
        }
    }

    Rectangle {
        id: missionCompleteModal
        anchors.fill: parent
        visible: mainWindow._missionCompletePopupOpen
        color: Qt.rgba(0, 0, 0, 0.58)
        z: 2000

        MouseArea {
            anchors.fill: parent
            onClicked: mainWindow._acknowledgeMissionCompleted()
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 440)
            implicitHeight: missionCompleteCol.implicitHeight + 48
            radius: CompanyTheme.radiusLg
            color: CompanyTheme.bgCard
            border.color: CompanyTheme.success
            border.width: 1.5

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: missionCompleteCol
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 54
                    height: 54
                    radius: 27
                    color: Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.18)
                    border.color: CompanyTheme.success
                    border.width: 2

                    Text {
                        anchors.centerIn: parent
                        text: "✓"
                        color: CompanyTheme.success
                        font.pixelSize: 26
                        font.bold: true
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Mission Completed")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTitle
                    font.bold: true
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: mainWindow._missionCompleteDetail
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody
                }

                CompanyButton {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 6
                    Layout.preferredWidth: 160
                    text: qsTr("OK")
                    isPrimary: true
                    onClicked: mainWindow._acknowledgeMissionCompleted()
                }
            }
        }
    }

    // Global Weather Flight Advisory Banner (intimate user of unsafe or upcoming bad weather)
    Rectangle {
        id: weatherAdvisoryBanner
        property string dismissedMessage: ""
        readonly property bool isCritical: WeatherData.advisorySeverity === "critical"
        readonly property color accentColor: isCritical ? "#EF4444" : "#F59E0B"
        visible: mainWindow.isHomeView && WeatherData.advisorySeverity !== "none" && WeatherData.advisoryMessage !== dismissedMessage
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 56
        width: Math.min(parent.width - 48, weatherBannerRow.implicitWidth + 28)
        height: 38
        radius: 10
        color: isCritical ? Qt.rgba(0.24, 0.06, 0.08, 0.95) : Qt.rgba(0.22, 0.14, 0.04, 0.95)
        border.color: accentColor
        border.width: 1.2
        z: 1500

        RowLayout {
            id: weatherBannerRow
            anchors.centerIn: parent
            spacing: 10

            IconVector {
                name: "alert-triangle"
                size: 16
                color: weatherAdvisoryBanner.accentColor
            }

            Text {
                text: WeatherData.advisoryMessage
                color: "#F8FAFC"
                font.bold: true
                font.pointSize: 9
            }

            Rectangle {
                width: 22
                height: 22
                radius: 11
                color: dismissWeatherMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "✕"
                    color: "#CBD5E1"
                    font.pointSize: 9
                    font.bold: true
                }

                MouseArea {
                    id: dismissWeatherMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: weatherAdvisoryBanner.dismissedMessage = WeatherData.advisoryMessage
                }
            }
        }
    }

    ConnectVehicleCard {
        id: connectVehicleCard
        onConnectionStarted: connectAnimation.start()
        onConnectionSucceeded: connectAnimation.succeed()
        onConnectionFailed: (reason) => connectAnimation.fail(reason)
    }

    ConnectAnimationOverlay {
        id: connectAnimation
        linkOpen: connectVehicleCard.attemptLinkOpen
        onRetryRequested: connectVehicleCard.retryLastConnection()
        onSuccessFinished: mainWindow._openMapView()
    }

    // ------------------------------------------------------------------------
    // First-Run / Field Onboarding Guide Overlay
    // ------------------------------------------------------------------------
    Loader {
        id: onboardingLoader
        anchors.fill: parent
        z: 500
        active: false
        source: "OnboardingGuide.qml"
    }

    property bool _hadLiveFleetVehicle: false
    property int _lastSentPlanCount: -1
    property bool _pendingLiveTrailReset: false
    property bool _lastLiveArmedState: false
    property string _visionLinkSessionId: ""

    function _publishLiveFleetTelemetry() {
        if (!FleetSession.authenticated || !FleetSession.accessToken) {
            return
        }
        var vehicle = QGroundControl.multiVehicleManager ? QGroundControl.multiVehicleManager.activeVehicle : null
        if (!vehicle) {
            if (_hadLiveFleetVehicle) {
                _hadLiveFleetVehicle = false
                _lastSentPlanCount = -1
                FleetSyncManager.publishLiveTelemetry(FleetSession.accessToken, { "active": false })
            }
            return
        }

        var coord = vehicle.coordinate
        if (!coord || !coord.isValid) {
            return
        }
        var lat = Number(coord.latitude)
        var lng = Number(coord.longitude)
        if (!isFinite(lat) || !isFinite(lng) || (Math.abs(lat) < 0.0001 && Math.abs(lng) < 0.0001)) {
            return
        }

        var alt = 0
        if (vehicle.altitudeRelative && isFinite(Number(vehicle.altitudeRelative.rawValue))) {
            alt = Number(vehicle.altitudeRelative.rawValue)
        } else if (isFinite(Number(coord.altitude))) {
            alt = Number(coord.altitude)
        }
        var heading = (vehicle.heading && isFinite(Number(vehicle.heading.rawValue))) ? Number(vehicle.heading.rawValue) : 0
        var groundSpeed = (vehicle.groundSpeed && isFinite(Number(vehicle.groundSpeed.rawValue))) ? Number(vehicle.groundSpeed.rawValue) : 0

        var armedNow = vehicle.armed === true
        if (armedNow && !_lastLiveArmedState) {
            _pendingLiveTrailReset = true
        }
        _lastLiveArmedState = armedNow

        var payload = {
            "active": true,
            "vehicleName": "UAS #" + vehicle.id,
            "lat": lat,
            "lng": lng,
            "alt": alt,
            "heading": heading,
            "groundSpeed": groundSpeed
        }
        if (_pendingLiveTrailReset) {
            payload.resetTrail = true
            _pendingLiveTrailReset = false
        }

        if (vehicle.batteries && vehicle.batteries.count > 0) {
            var batt = vehicle.batteries.get(0)
            if (batt && batt.percentRemaining && isFinite(Number(batt.percentRemaining.rawValue))) {
                var pct = Number(batt.percentRemaining.rawValue)
                if (pct >= 0 && pct <= 100) {
                    payload.battery = pct
                }
            }
        }

        // Attach Safety GeoFence breach telemetry so the backend saves a critical alert
        // and the Admin Panel flags the active pilot immediately.
        var netSettings = (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : null
        if (netSettings && netSettings.geoFenceEnabled) {
            var homePos = vehicle.homePosition
            var distM = (homePos && homePos.isValid) ? homePos.distanceTo(coord) : 0.0
            var limitM = Number(netSettings.geoFenceRadiusM)
            var breached = homePos && homePos.isValid && isFinite(limitM) && limitM > 0 && distM > limitM
            payload.geofence = {
                "enabled": true,
                "breached": breached,
                "distanceM": distM,
                "limitM": limitM
            }
        } else {
            payload.geofence = {
                "enabled": false,
                "breached": false,
                "distanceM": 0,
                "limitM": 0
            }
        }

        // Attach Restricted Airspace Zone entry telemetry (anything except green zone)
        if (FacilityAirspaceData && FacilityAirspaceData.features && FacilityAirspaceData.features.length > 0) {
            var airZone = FacilityAirspaceData.zoneAtCoordinate(lat, lng)
            var isRestricted = airZone && airZone.zoneType !== "green" && airZone.zoneType !== "unknown"
            payload.airspace = {
                "breached": Boolean(isRestricted),
                "zoneType": airZone ? String(airZone.zoneType) : "green",
                "facilityName": (airZone && airZone.facilityName) ? String(airZone.facilityName) : ""
            }
        } else {
            payload.airspace = {
                "breached": false,
                "zoneType": "green",
                "facilityName": ""
            }
        }

        // Attach active mission plan waypoints from MissionPlannerView whenever the plan changes
        if (typeof missionsView !== "undefined" && missionsView && missionsView.exportFleetWaypoints) {
            var planList = missionsView.exportFleetWaypoints()
            if (planList.length > 0 && planList.length !== _lastSentPlanCount) {
                payload.plan = planList
                if (missionsView.exportFleetPlanName) {
                    payload.planName = missionsView.exportFleetPlanName()
                }
                _lastSentPlanCount = planList.length
            }
        }

        _hadLiveFleetVehicle = true
        if (typeof VisionLinkLocalDb !== "undefined" && VisionLinkLocalDb && VisionLinkLocalDb.ready) {
            if (mainWindow._visionLinkSessionId.length === 0) {
                var vlPilotId = (FleetSession.user && FleetSession.user.id) ? String(FleetSession.user.id) : "local-operator"
                mainWindow._visionLinkSessionId = VisionLinkLocalDb.recordFlightSession("", vlPilotId, "", "", "active")
            }
            if (mainWindow._visionLinkSessionId.length > 0) {
                var sample = {
                    "lat": lat,
                    "lon": lng,
                    "alt_rel_m": alt,
                    "ground_speed_mps": groundSpeed,
                    "yaw_deg": heading
                }
                if (vehicle.pitch && isFinite(Number(vehicle.pitch.rawValue))) sample.pitch_deg = Number(vehicle.pitch.rawValue)
                if (vehicle.roll && isFinite(Number(vehicle.roll.rawValue))) sample.roll_deg = Number(vehicle.roll.rawValue)
                if (payload.battery !== undefined) sample.battery_pct = payload.battery
                if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) {
                    if (CompanyCsvLogger.hasGimbalAttitude) {
                        sample.gimbal_pitch_deg = CompanyCsvLogger.lastGimbalPitch
                        sample.gimbal_roll_deg = CompanyCsvLogger.lastGimbalRoll
                        sample.gimbal_yaw_deg = CompanyCsvLogger.lastGimbalYaw
                    }
                    if (CompanyCsvLogger.hasLrfDistance) sample.lrf_dist_m = CompanyCsvLogger.lastLrfDistance
                    if (CompanyCsvLogger.hasBaroPressure) sample.baro_pressure_hpa = CompanyCsvLogger.lastBaroPressure
                    if (CompanyCsvLogger.hasMag) {
                        sample.mag_x_mg = CompanyCsvLogger.lastMagX
                        sample.mag_y_mg = CompanyCsvLogger.lastMagY
                        sample.mag_z_mg = CompanyCsvLogger.lastMagZ
                    }
                }
                VisionLinkLocalDb.appendTelemetrySample(mainWindow._visionLinkSessionId, sample)
            }
        }
        FleetSyncManager.publishLiveTelemetry(FleetSession.accessToken, payload)
    }

    Timer {
        id: liveFleetTelemetryTimer
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: FleetSession.authenticated && (QGroundControl.multiVehicleManager && QGroundControl.multiVehicleManager.activeVehicle !== null || mainWindow._hadLiveFleetVehicle)
        onTriggered: mainWindow._publishLiveFleetTelemetry()
    }

    Binding {
        target: FleetSyncManager
        property: "onboardLogDownloading"
        value: companyFlightLogManager.isDownloading
    }

    function _syncLogsToFleetCloud() {
        if (!FleetSession.authenticated || !FleetSession.accessToken || typeof companyFlightLogManager === "undefined" || !companyFlightLogManager) {
            return
        }
        var dirs = []
        if (companyFlightLogManager.telemetrySavePath && companyFlightLogManager.telemetrySavePath.length > 0) {
            dirs.push(companyFlightLogManager.telemetrySavePath)
        }
        if (companyFlightLogManager.onboardLogSavePath && companyFlightLogManager.onboardLogSavePath.length > 0) {
            dirs.push(companyFlightLogManager.onboardLogSavePath)
        }
        // A .tlog only appears in the folder once it is complete, but the .csv is written in place
        var activeFile = CompanyCsvLogger.loggingActive
            ? CompanyCsvLogger.logSavePath + "/" + CompanyCsvLogger.currentLogFileName : ""
        FleetSyncManager.syncLocalDirectories(FleetSession.accessToken, dirs, activeFile)
    }

    readonly property string _signedInPilotId: FleetSession.accessToken.length > 0 && FleetSession.user && FleetSession.user.id
        ? String(FleetSession.user.id) : ""
    on_SignedInPilotIdChanged: FleetSyncManager.setCurrentPilot(_signedInPilotId, FleetSession.accessToken)

    Connections {
        target: CompanyCsvLogger
        function onLoggingActiveChanged() {
            if (FleetSession.authenticated && !CompanyCsvLogger.loggingActive) {
                cloudAutoSyncDelayTimer.restart()
            }
        }
    }

    Timer {
        id: cloudAutoSyncDelayTimer
        interval: 2500
        repeat: false
        onTriggered: mainWindow._syncLogsToFleetCloud()
    }

    Connections {
        target: typeof companyFlightLogManager !== "undefined" ? companyFlightLogManager : null
        function onGroundTelemetryChanged() {
            if (FleetSession.authenticated && !companyFlightLogManager.groundTelemetryRecording) {
                cloudAutoSyncDelayTimer.restart()
            }
        }
        function onIsDownloadingChanged() {
            if (FleetSession.authenticated && !companyFlightLogManager.isDownloading) {
                cloudAutoSyncDelayTimer.restart()
            }
        }
    }

    function _initializeAfterLogin() {
        if (!FleetSession.authenticated) {
            return
        }
        if (!appSettings.onboardingComplete) {
            onboardingLoader.active = true
        }
        initDefaultLinks()
        cloudAutoSyncDelayTimer.restart()
    }

    Connections {
        target: FleetSyncManager
        function onUploadCompleted(success, message) {
            if (success && FleetSession.authenticated && FleetSyncManager.pendingAutoUploads === 0) {
                FleetSession.refreshProfile()
            }
        }
        function onUploadRetryDue() {
            mainWindow._syncLogsToFleetCloud()
        }
    }

    Connections {
        target: FleetSession
        function onAuthenticatedChanged() {
            if (FleetSession.authenticated) {
                mainWindow._initializeAfterLogin()
            }
        }
    }

    Component.onCompleted: {
        FleetSyncManager.setCurrentPilot(_signedInPilotId, FleetSession.accessToken)
        _initializeAfterLogin()
    }

    function initDefaultLinks() {
        if (!QGroundControl.linkManager || !QGroundControl.linkManager.linkConfigurations) return

        // 1. Ensure core auto-connect settings are active
        if (QGroundControl.settingsManager && QGroundControl.settingsManager.autoConnectSettings) {
            var ac = QGroundControl.settingsManager.autoConnectSettings
            if (ac.autoConnectUDP && !ac.autoConnectUDP.rawValue) {
                ac.autoConnectUDP.rawValue = true
            }
            if (ac.autoConnectPixhawk && !ac.autoConnectPixhawk.rawValue) {
                ac.autoConnectPixhawk.rawValue = true
            }
            if (ac.autoConnectSiKRadio && !ac.autoConnectSiKRadio.rawValue) {
                ac.autoConnectSiKRadio.rawValue = true
            }
        }
        if (Qt.platform.os === "android" && QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings) {
            var app = QGroundControl.settingsManager.appSettings
            // Hidden settings reset to default on every launch, so forcing one would raise the
            // "restart required" popup at each start
            if (app.androidUsePosixSerial && app.androidUsePosixSerial.userVisible
                    && !app.androidUsePosixSerial.rawValue) {
                app.androidUsePosixSerial.rawValue = true
            }
        }

        var autoUdpEnabled = QGroundControl.settingsManager
            && QGroundControl.settingsManager.autoConnectSettings
            && QGroundControl.settingsManager.autoConnectSettings.autoConnectUDP
            && QGroundControl.settingsManager.autoConnectSettings.autoConnectUDP.rawValue

        _removeBrokenPresetLinks(autoUdpEnabled)
        if (!autoUdpEnabled) {
            _ensureUdpLink("Standard MAVLink (UDP 14550)", 14550)
        }
    }

    // Preset UDP links are named "... (UDP <port>)". Older builds saved them on port 14550 (autoConnect was set
    // after localPort), duplicating them on every start; drop those and avoid duplicating AutoConnect on 14550.
    function _removeBrokenPresetLinks(autoUdpEnabled) {
        var configs = QGroundControl.linkManager.linkConfigurations
        var seen = {}
        for (var i = configs.count - 1; i >= 0; i--) {
            var cfg = configs.get(i)
            if (!cfg || cfg.linkType !== LinkConfiguration.TypeUdp || cfg.dynamic) {
                continue
            }
            var match = /\(UDP (\d+)\)$/.exec(cfg.name)
            if (!match) {
                continue
            }
            var namedPort = parseInt(match[1])
            var key = cfg.name + "|" + cfg.localPort
            if (cfg.localPort !== namedPort || seen[key]
                    || (autoUdpEnabled && cfg.localPort === 14550 && cfg.name === "Standard MAVLink (UDP 14550)")) {
                QGroundControl.linkManager.removeConfiguration(cfg)
            } else {
                seen[key] = true
            }
        }
    }

    function _ensureUdpLink(name, port) {
        var configs = QGroundControl.linkManager.linkConfigurations
        for (var i = 0; i < configs.count; i++) {
            var cfg = configs.get(i)
            if (cfg && cfg.linkType === LinkConfiguration.TypeUdp && cfg.localPort === port) {
                if (!cfg.linkActive) {
                    QGroundControl.linkManager.createConnectedLink(cfg)
                }
                return
            }
        }
        var created = QGroundControl.linkManager.createConfiguration(LinkConfiguration.TypeUdp, name)
        if (created) {
            // autoConnect first: UDPConfiguration::setAutoConnect resets localPort to the auto-connect port
            created.autoConnect = true
            created.localPort = port
            created.dynamic = false
            QGroundControl.linkManager.endCreateConfiguration(created)
            QGroundControl.linkManager.createConnectedLink(created)
        }
    }

    Timer {
        id: linkRetryTimer
        interval: 1500
        running: FleetSession.authenticated
        repeat: false
        onTriggered: initDefaultLinks()
    }

    Connections {
        target: onboardingLoader.item
        function onDismissed() {
            appSettings.onboardingComplete = true
            onboardingLoader.active = false
        }
        ignoreUnknownSignals: true
    }

    LoginView {
        anchors.fill: parent
        z: 10000
        visible: !FleetSession.authenticated
    }

    // ------------------------------------------------------------------------
    // Frameless Window Resize Handles (Desktop Only)
    // ------------------------------------------------------------------------
    Item {
        id: resizeBorders
        anchors.fill: parent
        z: 9999
        visible: !ScreenTools.isMobile && (mainWindow.flags & Qt.FramelessWindowHint) && mainWindow.visibility !== Window.Maximized && mainWindow.visibility !== Window.FullScreen

        readonly property int borderThickness: 5

        MouseArea {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: resizeBorders.borderThickness
            cursorShape: Qt.SizeVerCursor
            onPressed: mainWindow.startSystemResize(Qt.TopEdge)
        }
        MouseArea {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: resizeBorders.borderThickness
            cursorShape: Qt.SizeVerCursor
            onPressed: mainWindow.startSystemResize(Qt.BottomEdge)
        }
        MouseArea {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: resizeBorders.borderThickness
            cursorShape: Qt.SizeHorCursor
            onPressed: mainWindow.startSystemResize(Qt.LeftEdge)
        }
        MouseArea {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: resizeBorders.borderThickness
            cursorShape: Qt.SizeHorCursor
            onPressed: mainWindow.startSystemResize(Qt.RightEdge)
        }
        MouseArea {
            anchors.left: parent.left
            anchors.top: parent.top
            width: resizeBorders.borderThickness * 2
            height: resizeBorders.borderThickness * 2
            cursorShape: Qt.SizeFDiagCursor
            onPressed: mainWindow.startSystemResize(Qt.TopEdge | Qt.LeftEdge)
        }
        MouseArea {
            anchors.right: parent.right
            anchors.top: parent.top
            width: resizeBorders.borderThickness * 2
            height: resizeBorders.borderThickness * 2
            cursorShape: Qt.SizeBDiagCursor
            onPressed: mainWindow.startSystemResize(Qt.TopEdge | Qt.RightEdge)
        }
        MouseArea {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            width: resizeBorders.borderThickness * 2
            height: resizeBorders.borderThickness * 2
            cursorShape: Qt.SizeBDiagCursor
            onPressed: mainWindow.startSystemResize(Qt.BottomEdge | Qt.LeftEdge)
        }
        MouseArea {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: resizeBorders.borderThickness * 2
            height: resizeBorders.borderThickness * 2
            cursorShape: Qt.SizeFDiagCursor
            onPressed: mainWindow.startSystemResize(Qt.BottomEdge | Qt.RightEdge)
        }
    }
}
