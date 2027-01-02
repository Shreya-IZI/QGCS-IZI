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
    Layout.fillWidth: true
    Layout.fillHeight: true

    signal connectVehicleRequested()

    // Active top-level Analyze sub-tab: "LOGS", "SUMMARY", "VIEWER", "ANALYTICS", "DIAGNOSTICS"
    property string activeSection: "LOGS"
    // Active tool inside DIAGNOSTICS: "VIBRATION", "INSPECTOR", "CONSOLE", "GEOTAG"
    property string activeDiagTool: "VIBRATION"

    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _hasLiveVehicle: _activeVehicle !== null && !_activeVehicle.isOfflineEditingVehicle

    QGCPalette {
        id: qgcPal
        colorGroupEnabled: true
    }

    function openLogForAnalysis(filePath) {
        if (!filePath || filePath.length === 0) {
            return
        }
        var pilot = (FleetSession.user && FleetSession.user.username) ? FleetSession.user.username : "Pilot"
        var drone = root._hasLiveVehicle ? ("UAS-" + root._activeVehicle.id) : "UAS-1"
        root.activeSection = "SUMMARY"
        FlightLogAnalyzer.analyzeFile(filePath, drone, "PACK-01", pilot)
    }

    Rectangle {
        anchors.fill: parent
        color: CompanyTheme.bgApp
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // --------------------------------------------------------------------
        // Top Analyze Navigation Bar
        // --------------------------------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 50
            color: CompanyTheme.bgCard
            border.color: CompanyTheme.borderCard
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: CompanyTheme.spacingMd
                anchors.rightMargin: CompanyTheme.spacingMd
                spacing: CompanyTheme.spacingSm

                Text {
                    text: qsTr("ANALYZE")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontH2
                    font.bold: true
                    font.letterSpacing: 0.9
                }

                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 22
                    color: CompanyTheme.borderSubtle
                }

                Repeater {
                    model: [
                        { id: "LOGS",        label: qsTr("Flight Logs") },
                        { id: "SUMMARY",     label: qsTr("Summary & Replay") },
                        { id: "VIEWER",      label: qsTr("Log Viewer") },
                        { id: "ANALYTICS",   label: qsTr("Battery & Fleet") },
                        { id: "IMAGES",      label: qsTr("Image Acquisition") },
                        { id: "DIAGNOSTICS", label: qsTr("Diagnostics") }
                    ]

                    delegate: Rectangle {
                        id: tabBtn
                        required property var modelData
                        readonly property bool isActive: root.activeSection === tabBtn.modelData.id

                        Layout.preferredHeight: 32
                        implicitWidth: tabLabel.implicitWidth + 24
                        radius: CompanyTheme.radiusSm
                        color: tabBtn.isActive
                            ? CompanyTheme.primary
                            : (tabMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent")
                        border.color: tabBtn.isActive ? CompanyTheme.primary : CompanyTheme.borderSubtle
                        border.width: 1

                        Text {
                            id: tabLabel
                            anchors.centerIn: parent
                            text: tabBtn.modelData.label
                            color: tabBtn.isActive ? CompanyTheme.textLight : CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: tabBtn.isActive
                        }

                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.activeSection = tabBtn.modelData.id
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // PDF of the last flight
                Rectangle {
                    id: reportButton
                    Layout.preferredHeight: 32
                    implicitWidth: reportText.implicitWidth + 24
                    radius: CompanyTheme.radiusSm
                    color: reportMouse.containsMouse ? CompanyTheme.primaryHover : CompanyTheme.primary
                    opacity: MissionReport.busy ? 0.6 : 1

                    Text {
                        id: reportText
                        anchors.centerIn: parent
                        text: MissionReport.busy ? qsTr("Making report...") : qsTr("Mission Report")
                        color: CompanyTheme.textLight
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                    }

                    MouseArea {
                        id: reportMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !MissionReport.busy
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MissionReport.make()
                    }

                    Connections {
                        target: MissionReport
                        function onFinished(file, error) {
                            if (file === "") {
                                QGroundControl.showMessageDialog(root, qsTr("Mission Report"), error)
                                return
                            }
                            QGroundControl.showMessageDialog(root, qsTr("Mission Report"),
                                qsTr("The report of the last flight is saved:\n%1\n\nOpen it now?").arg(file),
                                Dialog.Yes | Dialog.No, function() { MissionReport.open(file) })
                        }
                    }
                }

                // Live Cloud Auto-Sync status pill
                Rectangle {
                    visible: FleetSyncManager.autoSyncStatus.length > 0
                    Layout.preferredHeight: 28
                    implicitWidth: cloudSyncTxt.implicitWidth + 18
                    radius: CompanyTheme.radiusPill
                    readonly property bool isSyncing: FleetSyncManager.pendingAutoUploads > 0 || FleetSyncManager.busy
                    color: isSyncing
                        ? (CompanyTheme.isSunlightMode ? "#DBEAFE" : CompanyTheme.djiBlueDim)
                        : (CompanyTheme.isSunlightMode ? "#DCFCE7" : CompanyTheme.successDim)
                    border.color: isSyncing ? "#2563EB" : "#16A34A"
                    border.width: 1

                    Text {
                        id: cloudSyncTxt
                        anchors.centerIn: parent
                        text: FleetSyncManager.autoSyncStatus
                        color: parent.isSyncing ? "#2563EB" : (CompanyTheme.isSunlightMode ? "#15803D" : "#4ADE80")
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }
                }

                // Maintenance alert pill shortcut
                Rectangle {
                    visible: (FlightLogAnalyzer.fleetOverview.alertCount || 0) > 0
                    Layout.preferredHeight: 28
                    implicitWidth: alertPillTxt.implicitWidth + 18
                    radius: CompanyTheme.radiusPill
                    color: CompanyTheme.warningDim
                    border.color: CompanyTheme.warning
                    border.width: 1

                    Text {
                        id: alertPillTxt
                        anchors.centerIn: parent
                        text: qsTr("%1 Maintenance Alert(s)").arg(FlightLogAnalyzer.fleetOverview.alertCount || 0)
                        color: CompanyTheme.warning
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSection = "ANALYTICS"
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // Active Sub-View Container
        // --------------------------------------------------------------------
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // 1. Flight Logs (Onboard + Telemetry download manager)
            FlightLogsView {
                anchors.fill: parent
                visible: root.activeSection === "LOGS"
                onConnectVehicleRequested: root.connectVehicleRequested()
                onAnalyzeLogRequested: (filePath) => root.openLogForAnalysis(filePath)
            }

            // 2. Summary, Track Replay & Automated Issue Detection
            FlightAnalysisSummaryView {
                anchors.fill: parent
                visible: root.activeSection === "SUMMARY"
                onOpenInLogViewerRequested: (filePath) => {
                    root.activeSection = "VIEWER"
                }
            }

            // 3. Stock QGroundControl Unified Log Viewer (.bin / .ulg / .tlog plotting)
            Item {
                anchors.fill: parent
                visible: root.activeSection === "VIEWER"

                Loader {
                    id: logViewerLoader
                    anchors.fill: parent
                    active: root.activeSection === "VIEWER" || item !== null
                    source: "qrc:/qml/QGroundControl/AnalyzeView/LogViewer/LogViewerPage.qml"
                    onLoaded: {
                        if (item && item.allowPopout !== undefined) {
                            item.allowPopout = false
                        }
                    }
                }
            }

            // 4. Battery Health, Fleet Utilization, Maintenance & Pilot Logbook
            FleetAnalyticsView {
                anchors.fill: parent
                visible: root.activeSection === "ANALYTICS"
                onOpenFlightInSummary: (filePath, droneId, batteryId, pilotName) => {
                    root.activeSection = "SUMMARY"
                    FlightLogAnalyzer.analyzeFile(filePath, droneId, batteryId, pilotName)
                }
            }

            // 4.5 Image Acquisition Management (Auto-Trigger, Geotagging, Quality Validation, Mission Folders)
            ImageAcquisitionView {
                anchors.fill: parent
                visible: root.activeSection === "IMAGES"
                onOpenULogGeoTagRequested: {
                    root.activeSection = "DIAGNOSTICS"
                    root.activeDiagTool = "GEOTAG"
                }
            }

            // 5. Live & Utility Diagnostics (Vibration, MAVLink Inspector, MAVLink Console, GeoTag)
            ColumnLayout {
                anchors.fill: parent
                visible: root.activeSection === "DIAGNOSTICS"
                spacing: 0

                // Secondary tool switcher bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    color: CompanyTheme.bgCardSecondary
                    border.color: CompanyTheme.borderSubtle
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: CompanyTheme.spacingMd
                        anchors.rightMargin: CompanyTheme.spacingMd
                        spacing: CompanyTheme.spacingSm

                        Repeater {
                            model: [
                                { id: "VIBRATION", label: qsTr("Vibration"),         requiresVehicle: true  },
                                { id: "INSPECTOR", label: qsTr("MAVLink Inspector"), requiresVehicle: true  },
                                { id: "CONSOLE",   label: qsTr("MAVLink Console"),   requiresVehicle: true  },
                                { id: "GEOTAG",    label: qsTr("GeoTag Images"),     requiresVehicle: false }
                            ]

                            delegate: Rectangle {
                                id: diagBtn
                                required property var modelData
                                readonly property bool selected: root.activeDiagTool === diagBtn.modelData.id

                                Layout.preferredHeight: 28
                                implicitWidth: diagLbl.implicitWidth + 20
                                radius: CompanyTheme.radiusPill
                                color: diagBtn.selected
                                    ? CompanyTheme.djiBlue
                                    : (diagMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent")
                                border.color: diagBtn.selected ? CompanyTheme.djiBlue : CompanyTheme.borderCard
                                border.width: 1

                                Text {
                                    id: diagLbl
                                    anchors.centerIn: parent
                                    text: diagBtn.modelData.label
                                    color: diagBtn.selected ? "#FFFFFF" : CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: diagBtn.selected
                                }

                                MouseArea {
                                    id: diagMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.activeDiagTool = diagBtn.modelData.id
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            visible: !root._hasLiveVehicle && root.activeDiagTool !== "GEOTAG"
                            text: qsTr("Connect a vehicle for live telemetry diagnostics")
                            color: CompanyTheme.warning
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Vehicle-required guard overlay
                    Rectangle {
                        anchors.fill: parent
                        visible: !root._hasLiveVehicle && root.activeDiagTool !== "GEOTAG"
                        color: CompanyTheme.bgApp

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: CompanyTheme.spacingMd

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("No Vehicle Connected")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontH1
                                font.bold: true
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Connect a drone to inspect live vibration metrics, MAVLink message rates, or open the MAVLink console.")
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontBody
                            }

                            CompanyButton {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Connect Vehicle")
                                isPrimary: true
                                onClicked: root.connectVehicleRequested()
                            }
                        }
                    }

                    // Vibration Page
                    Loader {
                        anchors.fill: parent
                        visible: root.activeDiagTool === "VIBRATION" && root._hasLiveVehicle
                        active: root.activeSection === "DIAGNOSTICS" && root.activeDiagTool === "VIBRATION" && root._hasLiveVehicle
                        source: "qrc:/qml/QGroundControl/AnalyzeView/Vibration/VibrationPage.qml"
                        onLoaded: if (item && item.allowPopout !== undefined) item.allowPopout = false
                    }

                    // MAVLink Inspector Page
                    Loader {
                        anchors.fill: parent
                        visible: root.activeDiagTool === "INSPECTOR" && root._hasLiveVehicle
                        active: root.activeSection === "DIAGNOSTICS" && root.activeDiagTool === "INSPECTOR" && root._hasLiveVehicle
                        source: "qrc:/qml/QGroundControl/AnalyzeView/MAVLinkInspector/MAVLinkInspectorPage.qml"
                        onLoaded: if (item && item.allowPopout !== undefined) item.allowPopout = false
                    }

                    // MAVLink Console Page
                    Loader {
                        anchors.fill: parent
                        visible: root.activeDiagTool === "CONSOLE" && root._hasLiveVehicle
                        active: root.activeSection === "DIAGNOSTICS" && root.activeDiagTool === "CONSOLE" && root._hasLiveVehicle
                        source: "qrc:/qml/QGroundControl/AnalyzeView/MAVLinkConsole/MAVLinkConsolePage.qml"
                        onLoaded: if (item && item.allowPopout !== undefined) item.allowPopout = false
                    }

                    // GeoTag Images Page (works offline)
                    Loader {
                        anchors.fill: parent
                        visible: root.activeDiagTool === "GEOTAG"
                        active: root.activeSection === "DIAGNOSTICS" && root.activeDiagTool === "GEOTAG"
                        source: "qrc:/qml/QGroundControl/AnalyzeView/GeoTag/GeoTagPage.qml"
                        onLoaded: if (item && item.allowPopout !== undefined) item.allowPopout = false
                    }
                }
            }
        }
    }
}
