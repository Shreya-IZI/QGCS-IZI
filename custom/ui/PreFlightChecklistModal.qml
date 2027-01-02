pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import Company.UI

// ============================================================================
// IZI Enterprise Automated Pre-Flight Safety Audit Modal
// Real-time verification of Sensors, GNSS Fix, Battery/Tether, Failsafes, & Motors
// ============================================================================
Item {
    id: root

    property bool isOpen: false
    onIsOpenChanged: {
        if (isOpen && !WeatherData.hasData && !WeatherData.loading) {
            WeatherData.refresh()
        }
        if (isOpen && OpenSkyData.enabled && !OpenSkyData.hasData && !OpenSkyData.loading) {
            OpenSkyData.refresh()
        }
    }
    signal closed()
    signal proceedToArmRequested()

    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _hasValidGps: CompanyTelemetry.hasVehicle && _activeVehicle !== null && _activeVehicle.coordinate && _activeVehicle.coordinate.isValid
    readonly property var _airspaceZone: {
        // Bind to features length and coordinate so QML re-evaluates automatically
        var _count = FacilityAirspaceData.features.length
        if (!_hasValidGps || _count === 0) {
            return { zoneType: "unknown", facilityName: "" }
        }
        return FacilityAirspaceData.zoneAtCoordinate(_activeVehicle.coordinate.latitude, _activeVehicle.coordinate.longitude)
    }
    readonly property bool _isAirspaceCritical: _hasValidGps && (_airspaceZone.zoneType === "red" || _airspaceZone.zoneType === "innerYellow")
    readonly property bool _isAirspaceCaution: _hasValidGps && (_airspaceZone.zoneType === "outerYellow" || _airspaceZone.zoneType === "boundary" || _airspaceZone.zoneType === "approach" || _airspaceZone.zoneType === "others")
    readonly property bool _isAirspaceGreen: _hasValidGps && _airspaceZone.zoneType === "green"

    property bool   failsafeParamsReady: false
    property var    disabledFailsafes: []
    property string rtlAltitudeText: ""

    // Bits from MAV_SYS_STATUS_SENSOR
    readonly property var _coreSensors: [
        { bit: 0x01, name: qsTr("Gyro") },
        { bit: 0x02, name: qsTr("Accelerometer") },
        { bit: 0x04, name: qsTr("Compass") },
        { bit: 0x08, name: qsTr("Barometer") },
        { bit: 0x200000, name: qsTr("AHRS") }
    ]
    readonly property var _sensorAudit: {
        if (!_activeVehicle) return { status: "fail", detail: qsTr("Awaiting vehicle connection") }
        if (CompanyTelemetry.telemetryStale) return { status: "fail", detail: qsTr("No live telemetry") }
        var unhealthy = _coreSensors.filter(sensor => _activeVehicle.sensorsUnhealthyBits & sensor.bit)
        if (unhealthy.length > 0) {
            return { status: "fail", detail: qsTr("Unhealthy: %1").arg(unhealthy.map(sensor => sensor.name).join(", ")) }
        }
        var inactive = _coreSensors.filter(sensor => !(_activeVehicle.sensorsEnabledBits & sensor.bit))
        if (inactive.length > 0) {
            return { status: "warn", detail: qsTr("Not enabled: %1").arg(inactive.map(sensor => sensor.name).join(", ")) }
        }
        return { status: "pass", detail: qsTr("All reported healthy by autopilot") }
    }
    readonly property string _failsafeStatus: {
        if (!CompanyTelemetry.hasVehicle || CompanyTelemetry.telemetryStale) return "fail"
        return failsafeParamsReady && disabledFailsafes.length === 0 ? "pass" : "warn"
    }
    readonly property string _failsafeDetail: {
        if (!CompanyTelemetry.hasVehicle) return qsTr("Awaiting vehicle connection")
        if (!failsafeParamsReady) return qsTr("Waiting for vehicle parameters")
        if (disabledFailsafes.length > 0) return qsTr("Off or not reported: %1").arg(disabledFailsafes.join(", "))
        return qsTr("All enabled • RTL altitude %1").arg(rtlAltitudeText)
    }

    /// Overall result, most severe first. Only automated checks are covered, so it never clears the vehicle for flight.
    function _verdict() {
        function critical(message) { return { severity: "critical", message: message } }
        function caution(message) { return { severity: "caution", message: message } }

        if (!_activeVehicle) return caution(qsTr("Pre-flight audit incomplete: Connect vehicle first"))
        if (CompanyTelemetry.telemetryStale) return critical(qsTr("Critical: No live telemetry — Do not arm"))
        if (_sensorAudit.status === "fail") return critical(qsTr("Critical: Sensor fault — %1").arg(_sensorAudit.detail))
        if (_activeVehicle.readyToFlyAvailable && !_activeVehicle.readyToFly) {
            return critical(_activeVehicle.prearmError !== ""
                            ? qsTr("Critical: %1").arg(_activeVehicle.prearmError)
                            : qsTr("Critical: Autopilot pre-arm checks failing"))
        }
        if (_airspaceZone.zoneType === "red") return critical(qsTr("Critical: Vehicle in Red No-Fly Zone — Flight prohibited"))
        if (OpenSkyData.trafficStatus === "critical") return critical(qsTr("Critical: Aircraft within 5 km (%1 at %2) — Hold launch").arg(OpenSkyData.nearestAirborneCallsign).arg(OpenSkyData.formatDistance(OpenSkyData.nearestAirborneDistanceKm)))
        if (WeatherData.advisorySeverity === "critical") return critical(WeatherData.advisoryMessage)
        if (!battBadge.isPass) return critical(qsTr("Critical: Battery low or not reported"))
        if (_airspaceZone.zoneType === "innerYellow") return caution(qsTr("Critical: Inner Yellow Zone — Authorization required"))
        if (!gnssBadge.isPass) return caution(qsTr("Caution: Awaiting 3D GNSS fix with 10+ satellites"))
        if (_failsafeStatus !== "pass") return caution(qsTr("Caution: Failsafes — %1").arg(_failsafeDetail))
        if (_sensorAudit.status === "warn") return caution(qsTr("Caution: Sensors — %1").arg(_sensorAudit.detail))
        if (!_activeVehicle.readyToFlyAvailable) return caution(qsTr("Caution: Autopilot pre-arm checks are off or not reported"))
        if (_airspaceZone.zoneType === "outerYellow") return caution(qsTr("Caution: Outer Yellow Zone — Verify flight clearance"))
        if (_isAirspaceCaution) return caution(qsTr("Caution: Advisory Airspace Zone — Verify local rules"))
        if (OpenSkyData.trafficStatus === "warn") return caution(qsTr("Caution: Aircraft within 10 km (%1 at %2) — Monitor traffic").arg(OpenSkyData.nearestAirborneCallsign).arg(OpenSkyData.formatDistance(OpenSkyData.nearestAirborneDistanceKm)))
        if (WeatherData.advisorySeverity === "warn") return caution(WeatherData.advisoryMessage)
        if (!_isAirspaceGreen || !WeatherData.hasData || (OpenSkyData.enabled && OpenSkyData.trafficStatus !== "pass")) {
            return caution(qsTr("Caution: Airspace, weather or traffic unavailable — Verify manually"))
        }
        return { severity: "nominal", message: qsTr("Automated checks nominal — Complete manual checks before flight") }
    }

    component StatusBadge: Rectangle {
        id: badge
        property string status: "fail" // pass, warn, fail or manual

        readonly property color _accent: status === "pass" ? "#22C55E" : (status === "fail" ? "#EF4444" : "#F59E0B")

        Layout.preferredWidth: 78
        Layout.preferredHeight: 24
        radius: 6
        color: Qt.rgba(_accent.r, _accent.g, _accent.b, 0.16)
        border.color: _accent
        border.width: 1

        Text {
            anchors.centerIn: parent
            text: {
                switch (badge.status) {
                case "pass": return qsTr("✓  PASS")
                case "warn": return qsTr("⚠  WARN")
                case "manual": return qsTr("MANUAL")
                default: return qsTr("✕  FAIL")
                }
            }
            color: badge._accent
            font.bold: true
            font.pointSize: 7
        }
    }

    visible: isOpen || backdrop.opacity > 0
    anchors.fill: parent
    z: 2000

    // Backdrop
    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: root.isOpen ? 0.75 : 0.0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.isOpen = false
        }
    }

    // Modal Card
    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 580)
        height: Math.min(parent.height - 40, colLayout.implicitHeight + 44)
        radius: 14
        color: "#0F172A"
        border.color: "#23324A"
        border.width: 1
        clip: true

        scale: root.isOpen ? 1.0 : 0.95
        opacity: root.isOpen ? 1.0 : 0.0
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea { anchors.fill: parent } // consume click

        ColumnLayout {
            id: colLayout
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    width: 30
                    height: 30
                    radius: 8
                    color: Qt.rgba(0.231, 0.510, 0.965, 0.15)
                    border.color: Qt.rgba(0.231, 0.510, 0.965, 0.45)
                    border.width: 1

                    IconVector {
                        anchors.centerIn: parent
                        name: "shield"
                        size: 16
                        color: "#3B82F6"
                    }
                }
                Text {
                    text: qsTr("Automated Pre-Flight Readiness Audit")
                    color: "#F8FAFC"
                    font.bold: true
                    font.pointSize: 11.5
                    Layout.fillWidth: true
                }
                Rectangle {
                    width: 28
                    height: 28
                    radius: 14
                    color: closeXMouse.containsMouse ? "#1E293B" : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: closeXMouse.containsMouse ? "#F8FAFC" : "#94A3B8"
                        font.pointSize: 10
                        font.bold: true
                    }
                    MouseArea {
                        id: closeXMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.isOpen = false
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#1E293B" }

            // Target UAS Context
            Rectangle {
                Layout.fillWidth: true
                height: 32
                radius: 8
                color: "#131D31"
                border.color: "#1E293B"
                border.width: 1

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 12

                    Text {
                        text: CompanyTelemetry.hasVehicle ? qsTr("Target:  UAS #%1").arg(CompanyTelemetry.vehicleId) : qsTr("Target:  No Vehicle Detected")
                        color: "#E2E8F0"
                        font.bold: true
                        font.pointSize: 8
                    }
                    Text { text: "|"; color: "#334155" }
                    Text {
                        text: qsTr("Firmware:  ") + ((CompanyTelemetry.hasVehicle && root._activeVehicle && root._activeVehicle.firmwareTypeString) ? root._activeVehicle.firmwareTypeString : "--")
                        color: "#93C5FD"
                        font.pointSize: 8
                    }
                    Text { text: "|"; color: "#334155" }
                    Text {
                        text: qsTr("Mode:  ") + ((CompanyTelemetry.hasVehicle && CompanyTelemetry.flightMode !== "") ? CompanyTelemetry.flightMode.toUpperCase() : "--")
                        color: "#CBD5E1"
                        font.pointSize: 8
                    }
                }
            }

            // Step 1: Flight Mode Selection -> then Pre-Flight Audit
            Rectangle {
                Layout.fillWidth: true
                height: 42
                radius: 4
                color: CompanyTheme.bgCardSecondary
                border.color: CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 10

                    Text { text: "0"; color: CompanyTheme.primary; font.bold: true; font.pointSize: 8 }
                    Text { text: qsTr("Select Flight Mode (Before Pre-Flight)"); color: CompanyTheme.textPrimary; font.bold: true; font.pointSize: 7.5; Layout.fillWidth: true }
                    ComboBox {
                        id: preFlightModeCombo
                        enabled: CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle && CompanyTelemetry.activeVehicle.flightModes.length > 0
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 28
                        model: (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle) ? CompanyTelemetry.activeVehicle.flightModes : ["STANDBY"]
                        currentIndex: {
                            if (!CompanyTelemetry.hasVehicle || !CompanyTelemetry.activeVehicle) return 0
                            var idx = CompanyTelemetry.activeVehicle.flightModes.indexOf(CompanyTelemetry.flightMode)
                            return idx >= 0 ? idx : 0
                        }
                        onActivated: (idx) => {
                            if (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle) {
                                CompanyTelemetry.activeVehicle.flightMode = textAt(idx)
                            }
                        }
                    }
                }
            }

            // Checklist Items
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                // 1. IMU & Sensors
                Rectangle {
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"; border.color: "#223047"; border.width: 1
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "1"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("IMU, Compass & Barometer"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text { text: root._sensorAudit.detail; color: "#94A3B8"; font.pointSize: 7 }
                        }
                        StatusBadge { status: root._sensorAudit.status }
                    }
                }

                // 2. GNSS Fix
                Rectangle {
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"; border.color: "#223047"; border.width: 1
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "2"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("GNSS & RTK Constellation"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text { text: CompanyTelemetry.hasVehicle ? (CompanyTelemetry.gpsSatellites + " sats • " + CompanyTelemetry.gpsFixType + " (HDOP: " + CompanyTelemetry.gpsHdopStr + ")") : qsTr("No GPS Telemetry"); color: "#94A3B8"; font.pointSize: 7 }
                        }
                        Rectangle {
                            id: gnssBadge
                            readonly property bool isPass: CompanyTelemetry.hasVehicle && !CompanyTelemetry.telemetryStale && CompanyTelemetry.is3DFix && CompanyTelemetry.gpsSatellites >= 10
                            width: 78; height: 24; radius: 6
                            color: gnssBadge.isPass ? Qt.rgba(0.133, 0.773, 0.369, 0.16) : Qt.rgba(0.961, 0.620, 0.043, 0.16)
                            border.color: gnssBadge.isPass ? "#22C55E" : "#F59E0B"; border.width: 1
                            Text { anchors.centerIn: parent; text: gnssBadge.isPass ? "✓  PASS" : "⚠  WARN"; color: gnssBadge.isPass ? "#4ADE80" : "#FBBF24"; font.bold: true; font.pointSize: 7 }
                        }
                    }
                }

                // 3. Battery / Power
                Rectangle {
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"; border.color: "#223047"; border.width: 1
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "3"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("Power System & Battery Voltage"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text { text: CompanyTelemetry.hasVehicle ? (CompanyTelemetry.batteryPercentStr + " • " + CompanyTelemetry.batteryVoltageStr) : qsTr("Awaiting Battery Telemetry"); color: "#94A3B8"; font.pointSize: 7 }
                        }
                        Rectangle {
                            id: battBadge
                            readonly property bool isPass: CompanyTelemetry.hasVehicle && !CompanyTelemetry.telemetryStale && CompanyTelemetry.batteryPercent >= 25
                            width: 78; height: 24; radius: 6
                            color: battBadge.isPass ? Qt.rgba(0.133, 0.773, 0.369, 0.16) : Qt.rgba(0.937, 0.267, 0.267, 0.16)
                            border.color: battBadge.isPass ? "#22C55E" : "#EF4444"; border.width: 1
                            Text { anchors.centerIn: parent; text: battBadge.isPass ? "✓  PASS" : "✕  LOW"; color: battBadge.isPass ? "#4ADE80" : "#F87171"; font.bold: true; font.pointSize: 7 }
                        }
                    }
                }

                // 4. Return to Launch (RTL) & Failsafes
                Rectangle {
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"; border.color: "#223047"; border.width: 1
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "4"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("Failsafe Actions & RTL Altitude"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text { text: root._failsafeDetail; color: "#94A3B8"; font.pointSize: 7 }
                        }
                        StatusBadge { status: root._failsafeStatus }
                    }
                }

                // 5. Propulsion & Motor Testing
                Rectangle {
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"; border.color: "#223047"; border.width: 1
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "5"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("Propulsion & Motor Interlock"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text { text: qsTr("Not measurable from GCS — check motor order & direction, props off"); color: "#94A3B8"; font.pointSize: 7 }
                        }
                        StatusBadge { status: "manual" }
                    }
                }

                // 6. Airspace Zone & Flight Clearance
                Rectangle {
                    id: airspaceCheckRow
                    readonly property string zType: root._airspaceZone.zoneType
                    readonly property string fName: root._airspaceZone.facilityName || ""
                    readonly property color badgeColor: {
                        if (!root._hasValidGps || FacilityAirspaceData.loading || zType === "unknown") return "#F59E0B"
                        if (zType === "red") return "#EF4444"
                        if (zType === "innerYellow" || zType === "outerYellow" || zType === "boundary" || zType === "approach" || zType === "others") return "#F59E0B"
                        return "#22C55E"
                    }
                    readonly property color badgeTextColor: {
                        if (!root._hasValidGps || FacilityAirspaceData.loading || zType === "unknown") return "#FBBF24"
                        if (zType === "red") return "#F87171"
                        if (zType === "innerYellow" || zType === "outerYellow" || zType === "boundary" || zType === "approach" || zType === "others") return "#FBBF24"
                        return "#4ADE80"
                    }
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"
                    border.color: (root._hasValidGps && zType === "red") ? "#EF4444" : "#223047"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "6"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("Airspace Zone & Clearance"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text {
                                text: {
                                    if (FacilityAirspaceData.loading) return qsTr("Checking airspace zones…")
                                    if (FacilityAirspaceData.features.length === 0) return qsTr("Airspace map data unavailable")
                                    if (!root._hasValidGps) return qsTr("Awaiting vehicle GPS position")
                                    if (airspaceCheckRow.zType === "red") return qsTr("RED ZONE (No-Fly): %1").arg(airspaceCheckRow.fName || qsTr("Restricted Facility"))
                                    if (airspaceCheckRow.zType === "innerYellow") return qsTr("INNER YELLOW ZONE: %1").arg(airspaceCheckRow.fName || qsTr("Authorization Required"))
                                    if (airspaceCheckRow.zType === "outerYellow") return qsTr("OUTER YELLOW ZONE: %1").arg(airspaceCheckRow.fName || qsTr("Caution Advisory"))
                                    if (airspaceCheckRow.zType === "green") return qsTr("GREEN ZONE — Clear Airspace")
                                    return qsTr("%1 ZONE: %2").arg(airspaceCheckRow.zType.toUpperCase()).arg(airspaceCheckRow.fName || qsTr("Advisory"))
                                }
                                color: (root._hasValidGps && airspaceCheckRow.zType === "red") ? "#F87171" : "#94A3B8"
                                font.pointSize: 7
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }
                        Rectangle {
                            width: 78; height: 24; radius: 6
                            color: Qt.rgba(airspaceCheckRow.badgeColor.r, airspaceCheckRow.badgeColor.g, airspaceCheckRow.badgeColor.b, 0.16)
                            border.color: airspaceCheckRow.badgeColor; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: {
                                    if (FacilityAirspaceData.loading) return qsTr("WAIT")
                                    if (!root._hasValidGps || airspaceCheckRow.zType === "unknown") return qsTr("⚠  WARN")
                                    if (airspaceCheckRow.zType === "red") return qsTr("✕  RED")
                                    if (airspaceCheckRow.zType === "innerYellow") return qsTr("⚠  IN-YLW")
                                    if (airspaceCheckRow.zType === "outerYellow") return qsTr("⚠  OUT-YLW")
                                    if (airspaceCheckRow.zType === "green") return qsTr("✓  GREEN")
                                    return qsTr("⚠  ZONE")
                                }
                                color: airspaceCheckRow.badgeTextColor
                                font.bold: true
                                font.pointSize: 7
                            }
                        }
                    }
                }

                // 7. Weather & Wind Conditions
                Rectangle {
                    id: weatherCheckRow
                    readonly property string wStatus: !WeatherData.hasData
                        ? "unknown"
                        : (WeatherData.advisorySeverity !== "none" ? WeatherData.advisorySeverity : "pass")
                    readonly property color badgeColor: {
                        if (wStatus === "critical") return "#EF4444"
                        if (wStatus === "warn" || wStatus === "unknown") return "#F59E0B"
                        return "#22C55E"
                    }
                    readonly property color badgeTextColor: {
                        if (wStatus === "critical") return "#F87171"
                        if (wStatus === "warn" || wStatus === "unknown") return "#FBBF24"
                        return "#4ADE80"
                    }
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"
                    border.color: wStatus === "critical" ? "#EF4444" : "#223047"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "7"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("Weather & Wind Conditions"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text {
                                text: WeatherData.flightSummary
                                color: weatherCheckRow.wStatus === "critical" ? "#F87171" : "#94A3B8"
                                font.pointSize: 7
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }
                        Rectangle {
                            width: 78; height: 24; radius: 6
                            color: Qt.rgba(weatherCheckRow.badgeColor.r, weatherCheckRow.badgeColor.g, weatherCheckRow.badgeColor.b, 0.16)
                            border.color: weatherCheckRow.badgeColor; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: {
                                    if (WeatherData.loading && !WeatherData.hasData) return qsTr("WAIT")
                                    if (weatherCheckRow.wStatus === "critical") return qsTr("✕  CRIT")
                                    if (weatherCheckRow.wStatus === "warn" || weatherCheckRow.wStatus === "unknown") return qsTr("⚠  WARN")
                                    return qsTr("✓  PASS")
                                }
                                color: weatherCheckRow.badgeTextColor
                                font.bold: true
                                font.pointSize: 7
                            }
                        }
                    }
                }

                // 8. Nearby Aircraft Traffic (OpenSky)
                Rectangle {
                    id: trafficCheckRow
                    readonly property string tStatus: OpenSkyData.trafficStatus
                    readonly property color badgeColor: {
                        if (tStatus === "critical") return "#EF4444"
                        if (tStatus === "warn" || tStatus === "unknown") return "#F59E0B"
                        return "#22C55E"
                    }
                    readonly property color badgeTextColor: {
                        if (tStatus === "critical") return "#F87171"
                        if (tStatus === "warn" || tStatus === "unknown") return "#FBBF24"
                        return "#4ADE80"
                    }
                    Layout.fillWidth: true; height: 44; radius: 8
                    color: "#152033"
                    border.color: tStatus === "critical" ? "#EF4444" : "#223047"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                        Text { text: "8"; color: "#94A3B8"; font.bold: true; font.pointSize: 8.5; Layout.preferredWidth: 14 }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: qsTr("Nearby Aircraft Traffic (OpenSky)"); color: "#F1F5F9"; font.bold: true; font.pointSize: 8.5 }
                            Text {
                                text: {
                                    if (!OpenSkyData.enabled) return qsTr("OpenSky traffic monitoring disabled")
                                    if (OpenSkyData.loading && !OpenSkyData.hasData) return qsTr("Scanning nearby aircraft…")
                                    if (!OpenSkyData.hasData && OpenSkyData.errorMessage.length > 0) return OpenSkyData.errorMessage
                                    if (!OpenSkyData.hasData) return qsTr("Traffic data unavailable")
                                    if (OpenSkyData.nearbyWarningCount > 0) {
                                        return qsTr("Aircraft nearby (%1 within 5 km) — Nearest: %2 at %3")
                                            .arg(OpenSkyData.nearbyWarningCount)
                                            .arg(OpenSkyData.nearestAirborneCallsign)
                                            .arg(OpenSkyData.formatDistance(OpenSkyData.nearestAirborneDistanceKm))
                                    }
                                    if (OpenSkyData.nearby10KmCount > 0) {
                                        return qsTr("%1 aircraft within 10 km — Nearest: %2 at %3")
                                            .arg(OpenSkyData.nearby10KmCount)
                                            .arg(OpenSkyData.nearestAirborneCallsign)
                                            .arg(OpenSkyData.formatDistance(OpenSkyData.nearestAirborneDistanceKm))
                                    }
                                    if (OpenSkyData.nearestAirborneDistanceKm >= 0) {
                                        return qsTr("Clear within 10 km • Nearest: %1 (%2)")
                                            .arg(OpenSkyData.nearestAirborneCallsign)
                                            .arg(OpenSkyData.formatDistance(OpenSkyData.nearestAirborneDistanceKm))
                                    }
                                    return qsTr("No airborne aircraft detected nearby")
                                }
                                color: trafficCheckRow.tStatus === "critical" ? "#F87171" : "#94A3B8"
                                font.pointSize: 7
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }
                        Rectangle {
                            width: 78; height: 24; radius: 6
                            color: Qt.rgba(trafficCheckRow.badgeColor.r, trafficCheckRow.badgeColor.g, trafficCheckRow.badgeColor.b, 0.16)
                            border.color: trafficCheckRow.badgeColor; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: {
                                    if (OpenSkyData.loading && !OpenSkyData.hasData) return qsTr("WAIT")
                                    if (trafficCheckRow.tStatus === "critical") return qsTr("✕  CRIT")
                                    if (trafficCheckRow.tStatus === "warn" || trafficCheckRow.tStatus === "unknown") return qsTr("⚠  WARN")
                                    return qsTr("✓  CLEAR")
                                }
                                color: trafficCheckRow.badgeTextColor
                                font.bold: true
                                font.pointSize: 7
                            }
                        }
                    }
                }
            }

            // Summary Banner
            Rectangle {
                id: summaryBanner
                readonly property var verdict: root._verdict()
                readonly property color bannerColor: {
                    switch (summaryBanner.verdict.severity) {
                    case "critical": return "#EF4444"
                    case "caution": return "#F59E0B"
                    default: return "#22C55E"
                    }
                }
                Layout.fillWidth: true; height: 36; radius: 8
                color: CompanyTelemetry.hasVehicle ? Qt.rgba(summaryBanner.bannerColor.r, summaryBanner.bannerColor.g, summaryBanner.bannerColor.b, 0.14) : "#131D31"
                border.color: CompanyTelemetry.hasVehicle ? summaryBanner.bannerColor : "#223047"
                border.width: 1

                RowLayout {
                    anchors.centerIn: parent; spacing: 8
                    IconVector {
                        name: summaryBanner.verdict.severity === "nominal" ? "check" : "alert-triangle"
                        size: 15
                        color: summaryBanner.bannerColor
                    }
                    Text {
                        text: summaryBanner.verdict.message
                        color: "#F1F5F9"
                        font.bold: true; font.pointSize: 8
                    }
                }
            }

            // Actions
            RowLayout {
                Layout.fillWidth: true; spacing: 12

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 8
                    color: closeBtnMouse.containsMouse ? "#24324A" : "#1A2538"
                    border.color: "#2D3E58"
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: qsTr("Close")
                        color: "#F8FAFC"
                        font.bold: true
                        font.pointSize: 9
                    }

                    MouseArea {
                        id: closeBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.isOpen = false
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 8
                    color: failsafeBtnMouse.pressed ? "#1D4ED8" : (failsafeBtnMouse.containsMouse ? "#3B82F6" : "#2563EB")

                    Text {
                        anchors.centerIn: parent
                        text: qsTr("Inspect Failsafes")
                        color: "#FFFFFF"
                        font.bold: true
                        font.pointSize: 9
                    }

                    MouseArea {
                        id: failsafeBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.isOpen = false
                            root.closed()
                        }
                    }
                }
            }
        }
    }
}
