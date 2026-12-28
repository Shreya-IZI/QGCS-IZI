pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls
import Company.UI

// ============================================================================
// Enterprise Safety & Failsafes Dashboard Modal
// Real-time inspection of RC loss, GCS telemetry loss, battery failsafe,
// and geofence breach settings, plus emergency action triggers.
// ============================================================================
Item {
    id: root

    property bool isOpen: false

    signal closed()
    signal flightActionRequested(string actionType)
    signal configureSafetyRequested()

    visible: isOpen || backdrop.opacity > 0
    anchors.fill: parent
    z: 1000

    // FactPanelController binds to the active vehicle once, at construction. This modal is created before any vehicle
    // connects, so the controller is rebuilt per vehicle once that vehicle's parameters have been loaded.
    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _paramsReady: _activeVehicle && _activeVehicle.parameterManager
                                         && _activeVehicle.parameterManager.parametersReady
    readonly property bool failsafeParamsReady: controllerInstantiator.object !== null

    Instantiator {
        id: controllerInstantiator
        model: root._paramsReady ? [root._activeVehicle.id] : []
        delegate: FactPanelController { }
    }

    function _paramFact(name) {
        var controller = controllerInstantiator.object as FactPanelController
        return controller ? controller.getParameterFact(-1, name, false) : null
    }

    // --- Safety Parameter Fact Resolvers (ArduPilot & PX4) ---
    readonly property var factFsThrEnable:   _paramFact("FS_THR_ENABLE")
    readonly property var factNavRclAct:     _paramFact("NAV_RCL_ACT")
    readonly property var factFsGcsEnable:   _paramFact("FS_GCS_ENABLE")
    readonly property var factNavDllAct:     _paramFact("NAV_DLL_ACT")
    readonly property var factBattFsLow:     _paramFact("BATT_FS_LOW_ACT")
    readonly property var factBattFsCrit:    _paramFact("BATT_FS_CRT_ACT")
    readonly property var factComLowBatAct:  _paramFact("COM_LOW_BAT_ACT")
    readonly property var factBattLowVolt:   _paramFact("BATT_LOW_VOLT")
    readonly property var factBattCrtVolt:   _paramFact("BATT_CRT_VOLT")
    readonly property var factFenceEnable:   _paramFact("FENCE_ENABLE")
    readonly property var factFenceAction:   _paramFact("FENCE_ACTION")
    readonly property var factGfAction:      _paramFact("GF_ACTION")
    readonly property var factRtlAltM:       _paramFact("RTL_ALT_M")
    readonly property var factRtlAlt:        _paramFact("RTL_ALT")
    readonly property var factRtlReturnAlt:  _paramFact("RTL_RETURN_ALT")

    readonly property var factBattLowMah:    _paramFact("BATT_LOW_MAH")

    /// Names of the failsafes that are switched off or that the vehicle does not report
    readonly property var disabledFailsafes: {
        var disabled = []
        if (!_isAbove(factFsThrEnable || factNavRclAct, 0)) disabled.push(qsTr("RC loss"))
        if (!_isAbove(factFsGcsEnable || factNavDllAct, 0)) disabled.push(qsTr("GCS loss"))
        // ArduPilot's low battery action never triggers unless a voltage or capacity threshold is also set
        var batteryActive = factBattFsLow
                ? _isAbove(factBattFsLow, 0) && (_isAbove(factBattLowVolt, 0) || _isAbove(factBattLowMah, 0))
                : _isAbove(factComLowBatAct, 0)
        if (!batteryActive) disabled.push(qsTr("Low battery"))
        // PX4 GF_ACTION 1 only warns
        if (!(factFenceEnable ? _isAbove(factFenceEnable, 0) : _isAbove(factGfAction, 1))) disabled.push(qsTr("Geofence"))
        return disabled
    }

    function _isAbove(fact, limit) {
        return fact ? fact.value > limit : false
    }

    // Formatted Failsafe Strings
    function getRcFailsafeAction() {
        if (factFsThrEnable && factFsThrEnable.value !== undefined) {
            switch (factFsThrEnable.value) {
            case 0: return qsTr("Disabled / Ignored")
            case 1: return qsTr("Always RTL (Return to Launch)")
            case 2: return qsTr("Continue in AUTO, else RTL")
            case 3: return qsTr("Always Land Immediately")
            case 4: return qsTr("SmartRTL or RTL")
            case 5: return qsTr("SmartRTL or Land")
            default: return qsTr("Configured (Code %1)").arg(factFsThrEnable.value)
            }
        }
        if (factNavRclAct && factNavRclAct.value !== undefined) {
            switch (factNavRclAct.value) {
            case 0: return qsTr("Disabled")
            case 1: return qsTr("Hold / Loiter")
            case 2: return qsTr("RTL (Return to Launch)")
            case 3: return qsTr("Land Immediately")
            case 4: return qsTr("Flight Termination")
            case 5: return qsTr("Disarm")
            default: return qsTr("PX4 Action %1").arg(factNavRclAct.value)
            }
        }
        return CompanyTelemetry.hasVehicle ? qsTr("Active (Flight Controller Managed)") : qsTr("No Vehicle Connected")
    }

    function getGcsFailsafeAction() {
        if (factFsGcsEnable && factFsGcsEnable.value !== undefined) {
            switch (factFsGcsEnable.value) {
            case 0: return qsTr("Disabled (Warning Only)")
            case 1: return qsTr("Always RTL (Return to Launch)")
            case 2: return qsTr("Continue in AUTO, else RTL")
            case 3: return qsTr("SmartRTL or RTL")
            case 4: return qsTr("SmartRTL or Land")
            case 5: return qsTr("Always Land Immediately")
            default: return qsTr("Configured (Code %1)").arg(factFsGcsEnable.value)
            }
        }
        if (factNavDllAct && factNavDllAct.value !== undefined) {
            switch (factNavDllAct.value) {
            case 0: return qsTr("Disabled")
            case 1: return qsTr("Hold / Loiter")
            case 2: return qsTr("RTL (Return to Launch)")
            case 3: return qsTr("Land Immediately")
            case 4: return qsTr("Flight Termination")
            default: return qsTr("PX4 Action %1").arg(factNavDllAct.value)
            }
        }
        return CompanyTelemetry.hasVehicle ? qsTr("Active (Heartbeat Timeout Managed)") : qsTr("No Vehicle Connected")
    }

    function getBatteryFailsafeSummary() {
        var actions = []
        if (factBattFsLow && factBattFsLow.value !== undefined) {
            var lowAct = ""
            switch (factBattFsLow.value) {
            case 0: lowAct = qsTr("Warning Only"); break
            case 1: lowAct = qsTr("Land"); break
            case 2: lowAct = qsTr("RTL"); break
            case 3: lowAct = qsTr("SmartRTL/RTL"); break
            case 4: lowAct = qsTr("SmartRTL/Land"); break
            case 5: lowAct = qsTr("Terminate"); break
            default: lowAct = qsTr("Action %1").arg(factBattFsLow.value); break
            }
            var lowVolt = (factBattLowVolt && factBattLowVolt.value > 0) ? (factBattLowVolt.value.toFixed(1) + "V") : "20%"
            actions.push(qsTr("Low: %1 (%2)").arg(lowAct).arg(lowVolt))
        }
        if (factBattFsCrit && factBattFsCrit.value !== undefined) {
            var critAct = ""
            switch (factBattFsCrit.value) {
            case 0: critAct = qsTr("Warning Only"); break
            case 1: critAct = qsTr("Land Immediately"); break
            case 2: critAct = qsTr("RTL"); break
            case 5: critAct = qsTr("Terminate"); break
            default: critAct = qsTr("Action %1").arg(factBattFsCrit.value); break
            }
            var critVolt = (factBattCrtVolt && factBattCrtVolt.value > 0) ? (factBattCrtVolt.value.toFixed(1) + "V") : "10%"
            actions.push(qsTr("Critical: %1 (%2)").arg(critAct).arg(critVolt))
        }
        if (factComLowBatAct && factComLowBatAct.value !== undefined) {
            switch (factComLowBatAct.value) {
            case 0: actions.push(qsTr("Warning Only")); break
            case 1: actions.push(qsTr("RTL on Low Battery")); break
            case 2: actions.push(qsTr("Land on Low Battery")); break
            default: break
            }
        }
        if (actions.length > 0) {
            return actions.join(" • ")
        }
        return CompanyTelemetry.hasVehicle ? qsTr("Smart Auto-RTL on Low Battery") : qsTr("No Vehicle Connected")
    }

    function getGeofenceSummary() {
        var enabled = false
        if (factFenceEnable && factFenceEnable.value !== undefined) {
            enabled = (factFenceEnable.value > 0)
        }
        var actStr = ""
        if (factFenceAction && factFenceAction.value !== undefined) {
            switch (factFenceAction.value) {
            case 0: actStr = qsTr("Report / Log Only"); break
            case 1: actStr = qsTr("RTL or Land"); break
            case 2: actStr = qsTr("Land"); break
            case 3: actStr = qsTr("SmartRTL / RTL"); break
            case 4: actStr = qsTr("Brake / Hold"); break
            default: actStr = qsTr("Breach Action %1").arg(factFenceAction.value); break
            }
        } else if (factGfAction && factGfAction.value !== undefined) {
            switch (factGfAction.value) {
            case 0: actStr = qsTr("None"); break
            case 1: actStr = qsTr("Warning"); break
            case 2: actStr = qsTr("Hold"); break
            case 3: actStr = qsTr("Return (RTL)"); break
            case 4: actStr = qsTr("Land"); break
            default: actStr = qsTr("PX4 GF %1").arg(factGfAction.value); break
            }
        }

        if (enabled) {
            return actStr !== "" ? qsTr("ENABLED • Action: %1").arg(actStr) : qsTr("ENABLED")
        }
        return qsTr("DISABLED (Configured via Flight Controller)")
    }

    function isGeofenceEnabled() {
        if (factFenceEnable && factFenceEnable.value !== undefined) {
            return factFenceEnable.value > 0
        }
        return false
    }

    function getRtlAltitudeSummary() {
        // Fact values are already converted to the user's units, so show the fact's own unit label
        var fact = factRtlAltM || factRtlAlt || factRtlReturnAlt
        if (fact) {
            return fact.value > 0 ? qsTr("%1 %2 AGL").arg(fact.valueString).arg(fact.units) : qsTr("Current Flight Altitude")
        }
        return qsTr("Not reported by vehicle")
    }

    // --- Dimmed Backdrop ---
    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#E0000000"
        opacity: root.isOpen ? 1.0 : 0.0

        Behavior on opacity {
            NumberAnimation { duration: 200 }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.closed()
        }
    }

    // --- Modal Window Container ---
    Rectangle {
        id: modalCard
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 880)
        height: Math.min(parent.height - 48, 640)
        radius: CompanyTheme.radiusMd
        color: CompanyTheme.bgCardElevated
        border.color: CompanyTheme.borderActive
        border.width: 1.5
        clip: true

        scale: root.isOpen ? 1.0 : 0.95
        opacity: root.isOpen ? 1.0 : 0.0

        Behavior on scale {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            NumberAnimation { duration: 200 }
        }

        // Catch clicks inside card to prevent backdrop dismiss
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: CompanyTheme.spacingLg
            spacing: CompanyTheme.spacingMd

            // 1. Header Bar: Title, Shield Icon, Status Badge, Close Button
            RowLayout {
                Layout.fillWidth: true
                spacing: CompanyTheme.spacingSm

                Rectangle {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    radius: CompanyTheme.radiusSm
                    color: Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.15)
                    border.color: CompanyTheme.primary
                    border.width: 1

                    IconVector {
                        anchors.centerIn: parent
                        name: "shield"
                        size: 20
                        color: CompanyTheme.primary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("FLIGHT SAFETY & FAILSAFE DASHBOARD")
                        color: CompanyTheme.textPrimary
                        font.pointSize: 13
                        font.bold: true
                        font.letterSpacing: 0.8
                    }

                    Text {
                        text: {
                            if (!CompanyTelemetry.hasVehicle) return qsTr("STANDBY • NO VEHICLE CONNECTED")
                            return qsTr("UAS #%1 • %2 • %3 • FIX: %4")
                                .arg(CompanyTelemetry.vehicleId)
                                .arg(CompanyTelemetry.armed ? qsTr("ARMED") : qsTr("DISARMED"))
                                .arg(CompanyTelemetry.flightMode.toUpperCase())
                                .arg(CompanyTelemetry.gpsFixType)
                        }
                        color: CompanyTelemetry.hasVehicle ? (CompanyTelemetry.armed ? CompanyTheme.danger : CompanyTheme.success) : CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                    }
                }

                // Close Button
                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    radius: CompanyTheme.radiusSm
                    color: closeMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                    border.color: closeMouse.containsMouse ? CompanyTheme.borderCard : "transparent"
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: CompanyTheme.textSecondary
                        font.pointSize: 14
                    }

                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closed()
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: CompanyTheme.borderCard
            }

            // 2. Failsafe Matrix: 4 High-Reliability Status Cards
            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 2
                rowSpacing: CompanyTheme.spacingMd
                columnSpacing: CompanyTheme.spacingMd

                // --- Card 1: RC Link Loss Failsafe ---
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: CompanyTheme.radiusSm
                    color: CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: CompanyTheme.spacingMd
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            IconVector {
                                name: "rc"
                                size: 16
                                color: CompanyTelemetry.hasRcRSSI ? CompanyTheme.success : CompanyTheme.warning
                            }

                            Text {
                                text: qsTr("RC CONTROLLER LOSS")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                Layout.preferredHeight: 20
                                implicitWidth: rcStatusText.implicitWidth + 12
                                radius: 10
                                color: Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.15)
                                border.color: CompanyTheme.success
                                border.width: 1

                                Text {
                                    id: rcStatusText
                                    anchors.centerIn: parent
                                    text: CompanyTelemetry.hasRcRSSI ? qsTr("CONNECTED") : qsTr("STANDBY")
                                    color: CompanyTheme.success
                                    font.pointSize: 9
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            text: qsTr("Failsafe Action:")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        Text {
                            text: root.getRcFailsafeAction()
                            color: CompanyTheme.info
                            font.pointSize: 11
                            font.bold: true
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Item { Layout.fillHeight: true }

                        Text {
                            text: CompanyTelemetry.hasRcRSSI ? qsTr("Signal: %1").arg(CompanyTelemetry.rcRSSIStr) : qsTr("Receiver: Monitored via MAVLink")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 9
                            font.family: CompanyTheme.fontMono
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // --- Card 2: Telemetry / Data Link Loss Failsafe ---
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: CompanyTheme.radiusSm
                    color: CompanyTheme.bgCard
                    border.color: CompanyTelemetry.communicationLost ? CompanyTheme.danger : CompanyTheme.borderCard
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: CompanyTheme.spacingMd
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            IconVector {
                                name: "signal"
                                size: 16
                                color: CompanyTelemetry.communicationLost ? CompanyTheme.danger : CompanyTheme.success
                            }

                            Text {
                                text: qsTr("GCS TELEMETRY LOSS")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                Layout.preferredHeight: 20
                                implicitWidth: gcsStatusText.implicitWidth + 12
                                radius: 10
                                color: CompanyTelemetry.communicationLost ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.18) : Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.15)
                                border.color: CompanyTelemetry.communicationLost ? CompanyTheme.danger : CompanyTheme.success
                                border.width: 1

                                Text {
                                    id: gcsStatusText
                                    anchors.centerIn: parent
                                    text: CompanyTelemetry.communicationLost ? qsTr("LINK LOST") : qsTr("ONLINE")
                                    color: CompanyTelemetry.communicationLost ? CompanyTheme.danger : CompanyTheme.success
                                    font.pointSize: 9
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            text: qsTr("Failsafe Action:")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        Text {
                            text: root.getGcsFailsafeAction()
                            color: CompanyTheme.info
                            font.pointSize: 11
                            font.bold: true
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Item { Layout.fillHeight: true }

                        Text {
                            text: qsTr("Link Quality: %1% • Loss: %2%").arg(CompanyTelemetry.linkQualityPercent).arg(Math.round(CompanyTelemetry.mavlinkLossPercent))
                            color: CompanyTelemetry.isSignalCritical ? CompanyTheme.danger : CompanyTheme.textSecondary
                            font.pointSize: 9
                            font.family: CompanyTheme.fontMono
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // --- Card 3: Battery Low & Critical Failsafe ---
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: CompanyTheme.radiusSm
                    color: CompanyTheme.bgCard
                    border.color: CompanyTelemetry.isBatteryCritical ? CompanyTheme.danger : (CompanyTelemetry.isBatteryLow ? CompanyTheme.warning : CompanyTheme.borderCard)
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: CompanyTheme.spacingMd
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            IconVector {
                                name: "battery"
                                size: 16
                                color: CompanyTelemetry.isBatteryCritical ? CompanyTheme.danger : (CompanyTelemetry.isBatteryLow ? CompanyTheme.warning : CompanyTheme.success)
                            }

                            Text {
                                text: qsTr("BATTERY FAILSAFES")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                Layout.preferredHeight: 20
                                implicitWidth: battStatusText.implicitWidth + 12
                                radius: 10
                                color: CompanyTelemetry.isBatteryCritical ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2) : Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.15)
                                border.color: CompanyTelemetry.isBatteryCritical ? CompanyTheme.danger : CompanyTheme.success
                                border.width: 1

                                Text {
                                    id: battStatusText
                                    anchors.centerIn: parent
                                    text: CompanyTelemetry.batteryPercentStr
                                    color: CompanyTelemetry.isBatteryCritical ? CompanyTheme.danger : CompanyTheme.textPrimary
                                    font.pointSize: 9
                                    font.bold: true
                                    font.family: CompanyTheme.fontMono
                                }
                            }
                        }

                        Text {
                            text: qsTr("Failsafe Actions & Triggers:")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        Text {
                            text: root.getBatteryFailsafeSummary()
                            color: CompanyTheme.info
                            font.pointSize: 11
                            font.bold: true
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Item { Layout.fillHeight: true }

                        Text {
                            text: qsTr("Pack: %1 • Endurance: %2 • Temp: %3")
                                .arg(CompanyTelemetry.batteryVoltageStr)
                                .arg(CompanyTelemetry.batteryEnduranceShortStr)
                                .arg(CompanyTelemetry.batteryTemperature > 0 ? (CompanyTelemetry.batteryTemperature.toFixed(0) + "°C") : "NORM")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 9
                            font.family: CompanyTheme.fontMono
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // --- Card 4: Geofence & RTL Altitude Settings ---
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: CompanyTheme.radiusSm
                    color: CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: CompanyTheme.spacingMd
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            IconVector {
                                name: "shield"
                                size: 16
                                color: CompanyTheme.primary
                            }

                            Text {
                                text: qsTr("GEOFENCE & RTL")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 11
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                Layout.preferredHeight: 20
                                implicitWidth: gfStatusText.implicitWidth + 14
                                radius: 10
                                color: root.isGeofenceEnabled() ?
                                    Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.15) :
                                    Qt.rgba(CompanyTheme.textSecondary.r, CompanyTheme.textSecondary.g, CompanyTheme.textSecondary.b, 0.15)
                                border.color: root.isGeofenceEnabled() ? CompanyTheme.success : CompanyTheme.borderCard
                                border.width: 1

                                Text {
                                    id: gfStatusText
                                    anchors.centerIn: parent
                                    text: root.isGeofenceEnabled() ? qsTr("ACTIVE") : qsTr("STANDBY")
                                    color: root.isGeofenceEnabled() ? CompanyTheme.success : CompanyTheme.textSecondary
                                    font.pointSize: 9
                                    font.bold: true
                                    font.family: CompanyTheme.fontMono
                                }
                            }
                        }

                        Text {
                            text: qsTr("Geofence Containment:")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        Text {
                            text: root.getGeofenceSummary()
                            color: CompanyTheme.info
                            font.pointSize: 11
                            font.bold: true
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Item { Layout.fillHeight: true }

                        Text {
                            text: qsTr("RTL Minimum Return Climb: %1").arg(root.getRtlAltitudeSummary())
                            color: CompanyTheme.textSecondary
                            font.pointSize: 9
                            font.family: CompanyTheme.fontMono
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }
            }

            // High Wind Auto-RTL Failsafe Bar
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                radius: CompanyTheme.radiusSm
                color: CompanyTelemetry.isHighWind ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.16) : CompanyTheme.bgCard
                border.color: CompanyTelemetry.isHighWind ? CompanyTheme.danger : CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    IconVector {
                        name: "alert-triangle"
                        size: 14
                        color: CompanyTelemetry.isHighWind ? CompanyTheme.danger : CompanyTheme.info
                    }

                    Text {
                        text: qsTr("HIGH WIND FAILSAFE: %1 (Limit: %2 m/s)").arg(CompanyTelemetry.windSpeedStr).arg(CompanyTelemetry.highWindThresholdMs.toFixed(0))
                        color: CompanyTelemetry.isHighWind ? CompanyTheme.danger : CompanyTheme.textPrimary
                        font.pointSize: 9.5
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    CompanyButton {
                        text: CompanyTelemetry.highWindAutoRtlEnabled ? qsTr("AUTO-RTL: ON") : qsTr("AUTO-RTL: OFF")
                        isOutline: !CompanyTelemetry.highWindAutoRtlEnabled
                        onClicked: CompanyTelemetry.highWindAutoRtlEnabled = !CompanyTelemetry.highWindAutoRtlEnabled
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: CompanyTheme.borderCard
            }

            // 3. Emergency Actions Bottom Row: RTL, Land, E-Stop, Configure
            // Two rows on narrow windows so the motor kill button is never clipped
            GridLayout {
                Layout.fillWidth: true
                columns: modalCard.width >= 840 ? 4 : 2
                columnSpacing: CompanyTheme.spacingSm
                rowSpacing: CompanyTheme.spacingSm

                CompanyButton {
                    Layout.fillWidth: true
                    text: qsTr("Full Vehicle Setup...")
                    isOutline: true
                    onClicked: {
                        root.closed()
                        root.configureSafetyRequested()
                    }
                }

                // Quick RTL
                CompanyButton {
                    Layout.fillWidth: true
                    text: qsTr("TRIGGER RTL")
                    enabled: CompanyTelemetry.hasVehicle && CompanyTelemetry.armed
                    customColor: CompanyTheme.warning
                    onClicked: {
                        root.closed()
                        root.flightActionRequested("RTL")
                    }
                }

                // Quick Land
                CompanyButton {
                    Layout.fillWidth: true
                    text: qsTr("TRIGGER LAND")
                    enabled: CompanyTelemetry.hasVehicle && CompanyTelemetry.armed
                    customColor: CompanyTheme.warning
                    onClicked: {
                        root.closed()
                        root.flightActionRequested("LAND")
                    }
                }

                // EMERGENCY MOTOR KILL
                CompanyButton {
                    Layout.fillWidth: true
                    text: qsTr("KILL MOTORS (E-STOP)")
                    enabled: CompanyTelemetry.hasVehicle && CompanyTelemetry.armed
                    isDanger: true
                    onClicked: {
                        root.closed()
                        root.flightActionRequested("EMERGENCY_STOP")
                    }
                }
            }
        }
    }
}
