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

    signal openFlightInSummary(string filePath, string droneId, string batteryId, string pilotName)

    property bool showAllFlights: false
    property string noticeText: ""
    property bool noticeIsError: false

    readonly property bool _isLight:  CompanyTheme.isSunlightMode
    readonly property var  _overview: FlightLogAnalyzer.fleetOverview
    readonly property var  _alerts:   FlightLogAnalyzer.maintenanceAlerts
    readonly property var  _packs:    FlightLogAnalyzer.batteryPacks
    readonly property var  _history:  FlightLogAnalyzer.flightHistory

    // Live GCS / Drone Telemetry state
    readonly property bool   _hasVehicle: CompanyTelemetry.hasVehicle
    readonly property bool   _isArmed:    CompanyTelemetry.armed
    readonly property bool   _isFlying:   CompanyTelemetry.flying
    readonly property bool   _hasAlerts:  root._alerts && root._alerts.length > 0

    // Combine Fleet Cloud totals with local analyzed totals so GCS & Admin Panel stay consistent
    readonly property int _displayTotalFlights: {
        var localCnt = root._overview.totalFlights || 0
        var cloudCnt = (FleetSession.authenticated && FleetSyncManager.logs) ? FleetSyncManager.logs.length : 0
        return Math.max(localCnt, cloudCnt)
    }

    readonly property string _displayFlightTime: {
        var cloudHrs = (FleetSession.authenticated && FleetSession.user && FleetSession.user.totalFlightHours !== undefined)
            ? Number(FleetSession.user.totalFlightHours) : 0
        if (cloudHrs > 0) {
            return cloudHrs.toFixed(1) + " h"
        }
        return root._overview.totalHoursStr || "0m 00s"
    }

    // Live Drone Status derived from CompanyTelemetry + maintenance alerts
    readonly property string _droneStatusText: {
        if (!root._hasVehicle) return qsTr("Not Connected")
        if (root._isFlying) return qsTr("In Flight (%1)").arg(CompanyTelemetry.flightMode || "AUTO")
        if (root._isArmed) return qsTr("Armed (%1)").arg(CompanyTelemetry.flightMode || "STANDBY")
        if (root._hasAlerts) return qsTr("Service Recommended (%1)").arg(root._alerts.length)
        if (CompanyTelemetry.hasBattery && CompanyTelemetry.batteryPercent < 25) return qsTr("Low Battery (%1)").arg(CompanyTelemetry.batteryPercentStr)
        if (!CompanyTelemetry.is3DFix) return qsTr("Waiting for GPS Lock")
        return qsTr("Ready to Fly")
    }

    readonly property string _droneStatusSubtext: {
        if (!root._hasVehicle) return qsTr("Connect a vehicle to check live drone status")
        var parts = [qsTr("UAS #%1").arg(CompanyTelemetry.vehicleId)]
        if (CompanyTelemetry.hasBattery) parts.push(CompanyTelemetry.batteryPercentStr + " (" + CompanyTelemetry.batteryVoltageStr + ")")
        parts.push(CompanyTelemetry.gpsCountStr)
        return parts.join("  •  ")
    }

    readonly property color _droneStatusColor: {
        if (!root._hasVehicle) return CompanyTheme.textMuted
        if (root._isFlying || root._isArmed) return root._blueFg
        if (root._hasAlerts || (CompanyTelemetry.hasBattery && CompanyTelemetry.batteryPercent < 25) || !CompanyTelemetry.is3DFix) return root._amberFg
        return root._greenFg
    }

    // Soft pastel KPI card fills (light mode) & subtle glass tints (dark mode)
    readonly property color _blueBg:   _isLight ? "#EFF6FF" : Qt.rgba(0.145, 0.388, 0.922, 0.14)
    readonly property color _purpleBg: _isLight ? "#F5F3FF" : Qt.rgba(0.388, 0.400, 0.945, 0.14)
    readonly property color _mintBg:   _isLight ? "#ECFDF5" : Qt.rgba(0.063, 0.725, 0.506, 0.14)
    readonly property color _greenBg:  _isLight ? "#F0FDF4" : Qt.rgba(0.133, 0.773, 0.369, 0.14)
    readonly property color _amberBg:  _isLight ? "#FFFBEB" : Qt.rgba(0.961, 0.620, 0.043, 0.14)

    readonly property color _blueFg:   "#2563EB"
    readonly property color _purpleFg: "#4F46E5"
    readonly property color _mintFg:   "#10B981"
    readonly property color _greenFg:  "#22C55E"
    readonly property color _amberFg:  "#F59E0B"

    // Overall battery health percentage (100% minus cycle wear, averaged across packs)
    readonly property int _batteryHealthPct: {
        if (!root._packs || root._packs.length === 0) {
            return root._overview.avgHealthScore !== undefined ? root._overview.avgHealthScore : 100
        }
        var total = 0
        for (var i = 0; i < root._packs.length; ++i) {
            var p = root._packs[i]
            var cycles = p.activeCycles || 0
            var sagPenalty = (p.maxSag || 0) > 2.5 ? 15 : 0
            var pct = Math.max(10, Math.min(100, Math.round(100 - (cycles * 100.0 / 200.0) - sagPenalty)))
            total += pct
        }
        return Math.round(total / root._packs.length)
    }

    readonly property int _totalBatteryCycles: {
        if (!root._packs || root._packs.length === 0) return 0
        var sum = 0
        for (var i = 0; i < root._packs.length; ++i) {
            sum += (root._packs[i].activeCycles || 0)
        }
        return sum
    }

    readonly property string _batteryConditionText: {
        var base = root._batteryHealthPct >= 75 ? qsTr("Good Condition")
            : (root._batteryHealthPct >= 45 ? qsTr("Fair Condition — Monitor Pack") : qsTr("Replace Soon"))
        if (root._totalBatteryCycles > 0) {
            return qsTr("%1  •  %2 / 200 cycles").arg(base).arg(root._totalBatteryCycles)
        }
        return base
    }

    readonly property int  _visibleFlightCount: root.showAllFlights
        ? (root._history ? root._history.length : 0)
        : Math.min(5, root._history ? root._history.length : 0)

    Rectangle {
        anchors.fill: parent
        color: CompanyTheme.bgApp
    }

    ScrollView {
        anchors.fill: parent
        anchors.margins: 20
        contentWidth: availableWidth
        clip: true

        ColumnLayout {
            width: parent.width
            spacing: 16

            // ================================================================
            // 1. HEADER: Battery & Fleet
            // ================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                IconVector {
                    name: "battery"
                    size: 22
                    color: root._mintFg
                }

                Text {
                    text: qsTr("Battery & Fleet")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTitle + 3
                    font.bold: true
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    visible: root._history && root._history.length > 0
                    Layout.preferredHeight: 32
                    implicitWidth: expTxt.implicitWidth + 22
                    radius: 8
                    color: expMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1

                    Text {
                        id: expTxt
                        anchors.centerIn: parent
                        text: qsTr("Export CSV")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }

                    MouseArea {
                        id: expMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: exportLogbookDialog.openForSave()
                    }
                }
            }

            // Notice banner (after export or marking service done)
            Rectangle {
                Layout.fillWidth: true
                visible: root.noticeText.length > 0
                Layout.preferredHeight: 34
                radius: 8
                color: root.noticeIsError ? CompanyTheme.dangerDim : root._greenBg
                border.color: root.noticeIsError ? CompanyTheme.danger : root._greenFg
                border.width: 1
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    text: root.noticeText
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                }
            }

            // ================================================================
            // 2. FIVE SOFT-TINTED KPI STAT CARDS
            // ================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // Card 1: Total Flights
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 112
                    radius: 14
                    color: root._blueBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        IconVector {
                            Layout.alignment: Qt.AlignHCenter
                            name: "drone"
                            size: 22
                            color: root._blueFg
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: String(root._displayTotalFlights)
                            color: CompanyTheme.textPrimary
                            font.pointSize: 18
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Total Flights")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                // Card 2: Flight Time
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 112
                    radius: 14
                    color: root._purpleBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "◷"
                            color: root._purpleFg
                            font.pixelSize: 22
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root._displayFlightTime
                            color: CompanyTheme.textPrimary
                            font.pointSize: 18
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Flight Time")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                // Card 3: Distance
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 112
                    radius: 14
                    color: root._mintBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        IconVector {
                            Layout.alignment: Qt.AlignHCenter
                            name: "target"
                            size: 22
                            color: root._mintFg
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root._overview.totalDistanceKmStr || "0 m"
                            color: CompanyTheme.textPrimary
                            font.pointSize: 18
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Distance")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                // Card 4: Health
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 112
                    radius: 14
                    color: root._greenBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "♥"
                            color: root._greenFg
                            font.pixelSize: 22
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "%1%".arg(root._overview.avgHealthScore !== undefined ? root._overview.avgHealthScore : 100)
                            color: CompanyTheme.textPrimary
                            font.pointSize: 18
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Flight Health")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                // Card 5: Service
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 112
                    radius: 14
                    color: root._amberBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "🔔"
                            color: root._amberFg
                            font.pixelSize: 20
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (root._overview.alertCount || 0) === 0 ? qsTr("All Good") : qsTr("%1 Due").arg(root._overview.alertCount)
                            color: CompanyTheme.textPrimary
                            font.pointSize: 17
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Service")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }
            }

            // ================================================================
            // 3. BATTERY HEALTH + DRONE STATUS CARDS (SIDE BY SIDE)
            // ================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                // Left: Battery Health Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 50
                    Layout.preferredHeight: 118
                    radius: 14
                    color: CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        RowLayout {
                            spacing: 8
                            IconVector {
                                name: "battery"
                                size: 18
                                color: root._mintFg
                            }
                            Text {
                                text: qsTr("Battery Health")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontH2
                                font.bold: true
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 10
                                radius: 5
                                color: root._isLight ? "#E2E8F0" : CompanyTheme.bgInput

                                Rectangle {
                                    width: Math.max(10, parent.width * (root._batteryHealthPct / 100.0))
                                    height: parent.height
                                    radius: 5
                                    color: root._batteryHealthPct >= 75 ? root._greenFg
                                        : (root._batteryHealthPct >= 45 ? root._amberFg : CompanyTheme.danger)
                                }
                            }

                            Text {
                                text: "%1%".arg(root._batteryHealthPct)
                                color: CompanyTheme.textPrimary
                                font.pointSize: 15
                                font.bold: true
                            }
                        }

                        Text {
                            text: (root._hasVehicle && CompanyTelemetry.hasBattery)
                                ? qsTr("%1  •  Live: %2 (%3)").arg(root._batteryConditionText).arg(CompanyTelemetry.batteryPercentStr).arg(CompanyTelemetry.batteryVoltageStr)
                                : root._batteryConditionText
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // Right: Drone Status Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 50
                    Layout.preferredHeight: 118
                    radius: 14
                    color: CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 10

                            RowLayout {
                                spacing: 8
                                IconVector {
                                    name: "setup"
                                    size: 18
                                    color: root._blueFg
                                }
                                Text {
                                    text: qsTr("Drone Status")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontH2
                                    font.bold: true
                                }
                            }

                            RowLayout {
                                spacing: 8
                                Rectangle {
                                    Layout.preferredWidth: 10
                                    Layout.preferredHeight: 10
                                    radius: 5
                                    color: root._droneStatusColor
                                }
                                Text {
                                    text: root._droneStatusText
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontBody
                                    font.bold: true
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root._droneStatusSubtext
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontTiny
                                elide: Text.ElideRight
                            }
                        }

                        // Clean Drone Silhouette on Right
                        IconVector {
                            name: "drone"
                            size: 62
                            color: root._isLight ? "#64748B" : "#94A3B8"
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }
                }
            }

            // Maintenance Alerts Strip (only visible if any service alert is active)
            Rectangle {
                Layout.fillWidth: true
                visible: root._alerts && root._alerts.length > 0
                implicitHeight: alertsBoxCol.implicitHeight + 24
                radius: 12
                color: root._amberBg
                border.color: root._amberFg
                border.width: 1

                ColumnLayout {
                    id: alertsBoxCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    Repeater {
                        model: root._alerts
                        delegate: RowLayout {
                            id: alertItem
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                Layout.fillWidth: true
                                text: "%1 — %2".arg(alertItem.modelData.title || "").arg(alertItem.modelData.detail || "")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontSmall
                                elide: Text.ElideRight
                            }

                            CompanyButton {
                                text: qsTr("Mark Done")
                                onClicked: {
                                    FlightLogAnalyzer.markMaintenanceServiced(
                                        alertItem.modelData.assetKey,
                                        alertItem.modelData.componentType)
                                    root.noticeText = qsTr("Service recorded for %1.").arg(alertItem.modelData.assetKey)
                                    root.noticeIsError = false
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 4. RECENT FLIGHTS CARD
            // ================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: recentCol.implicitHeight + 32
                radius: 14
                color: CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                ColumnLayout {
                    id: recentCol
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 10

                    // Card Header
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: "◷"
                            color: CompanyTheme.textPrimary
                            font.pixelSize: 18
                        }

                        Text {
                            text: qsTr("Recent Flights")
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontH2
                            font.bold: true
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            visible: root._history && root._history.length > 5
                            text: root.showAllFlights ? qsTr("Show Less") : qsTr("View All →")
                            color: root._blueFg
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: true

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.showAllFlights = !root.showAllFlights
                            }
                        }
                    }

                    // Column Header Row
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        visible: root._visibleFlightCount > 0
                        radius: 8
                        color: CompanyTheme.bgCardSecondary

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            Text { Layout.fillWidth: true; Layout.preferredWidth: 28; text: qsTr("Date");     color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                            Text { Layout.fillWidth: true; Layout.preferredWidth: 18; text: qsTr("Drone");    color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                            Text { Layout.fillWidth: true; Layout.preferredWidth: 18; text: qsTr("Battery");  color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                            Text { Layout.fillWidth: true; Layout.preferredWidth: 18; text: qsTr("Duration"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                            Text { Layout.preferredWidth: 96;                         text: qsTr("Action");   color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        }
                    }

                    // Empty State
                    Text {
                        visible: root._visibleFlightCount === 0
                        Layout.fillWidth: true
                        Layout.topMargin: 12
                        Layout.bottomMargin: 12
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("No analyzed flights yet. Go to Flight Logs and click Analyze on any flight.")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall
                    }

                    // Flight Rows
                    Repeater {
                        model: root._visibleFlightCount

                        delegate: Item {
                            id: flightRow
                            required property int index
                            readonly property var entry: root._history[index]

                            Layout.fillWidth: true
                            Layout.preferredHeight: 48

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 12

                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 28
                                    text: flightRow.entry.dateStr || "--"
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 18
                                    text: flightRow.entry.droneId || "UAS-1"
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 18
                                    text: flightRow.entry.batteryId || "PACK-01"
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 18
                                    text: flightRow.entry.durationStr || "--"
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                    elide: Text.ElideRight
                                }

                                // Rounded blue pill View button
                                Rectangle {
                                    Layout.preferredWidth: 96
                                    Layout.preferredHeight: 32
                                    radius: 16
                                    color: viewBtnMouse.containsMouse ? root._blueBg : "transparent"
                                    border.color: root._blueFg
                                    border.width: 1

                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Text {
                                            text: "◉"
                                            color: root._blueFg
                                            font.pixelSize: 12
                                        }
                                        Text {
                                            text: qsTr("View")
                                            color: root._blueFg
                                            font.pointSize: CompanyTheme.fontSmall
                                            font.bold: true
                                        }
                                    }

                                    MouseArea {
                                        id: viewBtnMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openFlightInSummary(
                                            flightRow.entry.filePath || "",
                                            flightRow.entry.droneId || "UAS-1",
                                            flightRow.entry.batteryId || "PACK-01",
                                            flightRow.entry.pilotName || "Pilot")
                                    }
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: CompanyTheme.borderSubtle
                                visible: flightRow.index < root._visibleFlightCount - 1
                            }
                        }
                    }
                }
            }
        }
    }

    QGCFileDialog {
        id: exportLogbookDialog
        title: qsTr("Export Pilot Logbook CSV")
        nameFilters: [ qsTr("CSV File (*.csv)") ]
        defaultSuffix: "csv"
        onAcceptedForSave: (file) => {
            close()
            var ok = FlightLogAnalyzer.exportLogbookCsv(file)
            root.noticeText = ok ? qsTr("Pilot logbook saved to %1").arg(file) : qsTr("Failed to save pilot logbook.")
            root.noticeIsError = !ok
        }
    }
}
