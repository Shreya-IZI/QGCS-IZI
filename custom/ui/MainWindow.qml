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
                        contentArea.switchTab(1)
                        dashboardView.requestActionConfirmation(actionType)
                    }
                }

                // Tab 3: Fleet Management
                Placeholders {
                    id: fleetView
                    pageTitle: "Fleet Management"
                    pageSubtitle: "Multi-vehicle tracking, swarm telemetry & UAS asset allocation"
                    iconName: "fleet"
                    moduleTag: "FLEET"
                    Component.onCompleted: fleetView.navigateToTab.connect(contentArea.switchTab)
                }

                // Tab 4: Flight Logs & Dataflash
                FlightLogsView {
                    id: logsView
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
                        active: sidebar.currentTab === 6 || item !== null
                        source: "ParametersView.qml"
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
        onClosed: {
            safetyModal.isOpen = true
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

    Component.onCompleted: {
        if (!appSettings.onboardingComplete) {
            onboardingLoader.active = true
        }
        initDefaultLinks()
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

        _removeBrokenPresetLinks()
        _ensureUdpLink("Standard MAVLink (UDP 14550)", 14550)
    }

    // Preset UDP links are named "... (UDP <port>)". Older builds saved them on port 14550 (autoConnect was set
    // after localPort), duplicating them on every start; drop those so only correctly-ported links remain.
    function _removeBrokenPresetLinks() {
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
            if (cfg.localPort !== namedPort || seen[key]) {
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
        running: true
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
