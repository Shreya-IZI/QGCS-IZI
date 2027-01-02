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
    readonly property var factFenceType:     _paramFact("FENCE_TYPE")
    readonly property var factFenceRadius:   _paramFact("FENCE_RADIUS")
    readonly property var factGfAction:      _paramFact("GF_ACTION")
    readonly property var factRtlAltM:       _paramFact("RTL_ALT_M")
    readonly property var factRtlAlt:        _paramFact("RTL_ALT")
    readonly property var factRtlReturnAlt:  _paramFact("RTL_RETURN_ALT")

    readonly property var factBattLowMah:    _paramFact("BATT_LOW_MAH")
    readonly property var factBattCrtMah:    _paramFact("BATT_CRT_MAH")

    /// Names of the failsafes that are switched off or that the vehicle does not report
    readonly property var disabledFailsafes: {
        var disabled = []
        if (!_isAbove(factFsThrEnable || factNavRclAct, 0)) disabled.push(qsTr("remote control lost"))
        if (!_isAbove(factFsGcsEnable || factNavDllAct, 0)) disabled.push(qsTr("link to this computer lost"))
        // ArduPilot's low battery action never triggers unless a voltage or capacity threshold is also set
        var batteryActive = factBattFsLow
                ? _isAbove(factBattFsLow, 0) && (_isAbove(factBattLowVolt, 0) || _isAbove(factBattLowMah, 0))
                : _isAbove(factComLowBatAct, 0)
        if (!batteryActive) disabled.push(qsTr("low battery"))
        // PX4 GF_ACTION 1 only warns
        if (!(factFenceEnable ? _isAbove(factFenceEnable, 0) : _isAbove(factGfAction, 1))) disabled.push(qsTr("fence"))
        return disabled
    }

    function _isAbove(fact, limit) {
        return fact ? fact.value > limit : false
    }

    readonly property string _home:   qsTr("Return home")
    readonly property string _land:   qsTr("Land where it is")
    readonly property string _hold:   qsTr("Stop and hover")
    readonly property string _warn:   qsTr("Only warn you")
    readonly property string _cutOff: qsTr("Stop the motors and fall")

    // ArduPilot uses the same numbers for the loss of the remote control and of this computer
    readonly property var _apmLinkActions: ({
        1: _home, 2: qsTr("Finish the mission, otherwise return home"), 3: _land,
        4: qsTr("Return home the way it came"), 5: qsTr("Return the way it came, or land"),
        6: qsTr("Go to the landing part of the mission"), 7: qsTr("Stop, or land")
    })
    readonly property var _apmGcsActions: ({
        1: _home, 2: qsTr("Finish the mission, otherwise return home"), 3: qsTr("Return home the way it came"),
        4: qsTr("Return the way it came, or land"), 5: _land,
        6: qsTr("Go to the landing part of the mission"), 7: qsTr("Stop, or land")
    })
    readonly property var _apmBatteryActions: ({
        0: _warn, 1: _land, 2: _home, 3: qsTr("Return home the way it came"),
        4: qsTr("Return the way it came, or land"), 5: _cutOff,
        6: qsTr("Go to the landing part of the mission"), 7: qsTr("Stop, or land")
    })
    readonly property var _apmFenceActions: ({
        0: _warn, 1: qsTr("Return home, or land"), 2: _land, 3: qsTr("Return home the way it came"),
        4: qsTr("Stop, or land"), 5: qsTr("Return the way it came, or land")
    })
    readonly property var _px4LinkActions: ({
        1: _hold, 2: _home, 3: _land, 5: _cutOff, 6: qsTr("Switch the motors off")
    })
    readonly property var _px4FenceActions: ({
        0: qsTr("Nothing"), 1: _warn, 2: _hold, 3: _home, 4: _cutOff, 5: _land
    })
    readonly property var _px4BatteryActions: ({
        0: _warn, 1: _home, 2: _land, 3: qsTr("Return home, land if nearly empty")
    })

    readonly property color _good: CompanyTheme.success
    readonly property color _bad: CompanyTheme.warning
    readonly property color _missing: CompanyTelemetry.hasVehicle ? _bad : CompanyTheme.textMuted

    /// { text, color } of what the drone will do. Never guesses what the drone did not report.
    function _action(fact, names, firstActive) {
        if (!fact) {
            return { text: CompanyTelemetry.hasVehicle ? qsTr("Not reported by the drone") : "--",
                     color: CompanyTheme.textMuted }
        }
        var value = Number(fact.rawValue)
        if (value < firstActive) {
            return { text: names[value] || qsTr("Nothing (switched off)"), color: root._bad }
        }
        return { text: names[value] || fact.enumStringValue || qsTr("Setting %1").arg(value),
                 color: CompanyTheme.textPrimary }
    }

    readonly property var _rcAction: factFsThrEnable ? _action(factFsThrEnable, _apmLinkActions, 1)
                                                     : _action(factNavRclAct, _px4LinkActions, 1)
    readonly property var _gcsAction: factFsGcsEnable ? _action(factFsGcsEnable, _apmGcsActions, 1)
                                                      : _action(factNavDllAct, _px4LinkActions, 1)
    readonly property var _lowAction: _batteryAction(factBattFsLow, factBattLowVolt, factBattLowMah)
    readonly property var _criticalAction: _batteryAction(factBattFsCrit, factBattCrtVolt, factBattCrtMah)
    readonly property var _fenceAction: {
        if (factFenceEnable && Number(factFenceEnable.rawValue) === 0) {
            return { text: qsTr("Nothing (fence is off)"), color: root._bad }
        }
        return factFenceEnable ? _action(factFenceAction, _apmFenceActions, 1)
                               : _action(factGfAction, _px4FenceActions, 2)
    }

    function _batteryAction(fact, volts, mah) {
        if (!fact) {
            return _action(factComLowBatAct, _px4BatteryActions, 1)
        }
        if (Number(fact.rawValue) > 0 && !_isAbove(volts, 0) && !_isAbove(mah, 0)) {
            return { text: qsTr("Nothing (no limit is set)"), color: root._bad }
        }
        return _action(fact, _apmBatteryActions, 1)
    }

    function _batteryLimit(volts, mah) {
        var limits = []
        if (_isAbove(volts, 0)) limits.push(qsTr("below %1 V").arg(Number(volts.rawValue).toFixed(1)))
        if (_isAbove(mah, 0)) limits.push(qsTr("less than %1 mAh left").arg(Math.round(mah.rawValue)))
        return limits.join(qsTr(" or "))
    }

    // The drone's own voltage limits, otherwise the percentages of the spoken warnings
    function _batteryBelow(volts, percent) {
        return CompanyTelemetry.hasVehicle
                && ((_isAbove(volts, 0) && CompanyTelemetry.batteryVoltage > 0
                     && CompanyTelemetry.batteryVoltage <= Number(volts.rawValue))
                    || CompanyTelemetry.batteryPercent <= percent)
    }
    readonly property bool _batteryLow: _batteryBelow(factBattLowVolt, 25)
    readonly property bool _batteryCritical: _batteryBelow(factBattCrtVolt, 15)

    // What the verdict above the table names
    readonly property var _switchedOff: factBattFsCrit && _criticalAction.color === _bad
                                        ? disabledFailsafes.concat(qsTr("nearly empty battery")) : disabledFailsafes

    readonly property bool _fenceOn: factFenceEnable ? _isAbove(factFenceEnable, 0) : _isAbove(factGfAction, 0)
    // Bit 1 is the circle around home
    readonly property bool _hasFenceCircle: _fenceOn && _isAbove(factFenceRadius, 0)
                                            && (!factFenceType || (Number(factFenceType.rawValue) & 2) !== 0)

    function getRtlAltitudeSummary() {
        var fact = factRtlAltM || factRtlAlt || factRtlReturnAlt
        if (!fact) {
            return qsTr("Not reported by vehicle")
        }
        var metres = Number(fact.rawValue) * (fact.units === "cm" ? 0.01 : 1)
        return metres > 0 ? qsTr("%1 m above home").arg(Number(metres.toFixed(1))) : qsTr("Current Flight Altitude")
    }

    // One line of the table: what can happen, what the drone does then, and how it is now
    component SafetyRow: Rectangle {
        id: row

        property string icon
        property string title
        property string detail
        property var action: ({ text: "", color: CompanyTheme.textPrimary })
        property string now
        property color nowColor: CompanyTheme.textMuted
        default property alias controls: controlsRow.data

        Layout.fillWidth: true
        implicitHeight: Math.max(54, rowLayout.implicitHeight + 14)
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgCard
        border.color: CompanyTheme.borderCard
        border.width: 1

        RowLayout {
            id: rowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: CompanyTheme.spacingMd
            anchors.rightMargin: CompanyTheme.spacingMd
            spacing: CompanyTheme.spacingMd

            IconVector {
                name: row.icon
                size: 18
                color: CompanyTheme.textSecondary
            }

            ColumnLayout {
                Layout.preferredWidth: root._firstColumn
                Layout.maximumWidth: root._firstColumn
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    text: row.title
                    color: CompanyTheme.textPrimary
                    font.pointSize: 11
                    wrapMode: Text.WordWrap
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: row.detail
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    wrapMode: Text.WordWrap
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: CompanyTheme.spacingSm

                Text {
                    Layout.fillWidth: true
                    text: row.action.text
                    color: row.action.color
                    font.pointSize: 11
                    font.bold: true
                    wrapMode: Text.WordWrap
                }
                RowLayout {
                    id: controlsRow
                    visible: children.length > 0
                    spacing: 6
                }
            }

            RowLayout {
                Layout.preferredWidth: root._lastColumn
                Layout.maximumWidth: root._lastColumn
                spacing: 7

                Rectangle {
                    Layout.preferredWidth: 9
                    Layout.preferredHeight: 9
                    radius: 4.5
                    color: row.nowColor
                }
                Text {
                    Layout.fillWidth: true
                    text: row.now
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    component Heading: Text {
        color: CompanyTheme.textSecondary
        font.pointSize: CompanyTheme.fontSmall
        font.bold: true
    }

    readonly property real _firstColumn: Math.min(270, modalCard.width * 0.32)
    readonly property real _lastColumn: Math.min(180, modalCard.width * 0.21)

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
        height: Math.min(parent.height - 48, content.implicitHeight + 2 * CompanyTheme.spacingLg)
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
            id: content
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
                        Layout.fillWidth: true
                        text: qsTr("Flight safety")
                        color: CompanyTheme.textPrimary
                        font.pointSize: 15
                        font.bold: true
                    }

                    Text {
                        Layout.fillWidth: true
                        text: CompanyTelemetry.hasVehicle
                              ? qsTr("Drone %1  ·  Motors %2  ·  Mode: %3").arg(CompanyTelemetry.vehicleId)
                                    .arg(CompanyTelemetry.armed ? qsTr("on") : qsTr("off")).arg(CompanyTelemetry.flightMode)
                              : qsTr("No drone connected")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall
                        elide: Text.ElideRight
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

            // 2. The answer first: is anything switched off?
            Rectangle {
                id: verdict
                readonly property bool known: root.failsafeParamsReady
                readonly property bool good: known && root._switchedOff.length === 0
                readonly property color mark: good ? root._good : root._bad

                Layout.fillWidth: true
                implicitHeight: verdictText.implicitHeight + 18
                radius: CompanyTheme.radiusSm
                color: Qt.rgba(mark.r, mark.g, mark.b, 0.13)

                Text {
                    id: verdictText
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: CompanyTheme.spacingMd
                    text: verdict.good ? qsTr("The drone's own protections are switched on.")
                          : verdict.known ? qsTr("Switched off or not reported: %1").arg(root._switchedOff.join(", "))
                          : CompanyTelemetry.hasVehicle ? qsTr("Waiting for the drone's settings...")
                                                        : qsTr("Connect a drone to see its settings.")
                    color: verdict.mark
                    font.pointSize: 11
                    font.bold: true
                    wrapMode: Text.WordWrap
                }
            }

            // 3. The table
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: CompanyTheme.spacingMd
                Layout.rightMargin: CompanyTheme.spacingMd
                spacing: CompanyTheme.spacingMd

                Heading {
                    Layout.preferredWidth: root._firstColumn + 18 + CompanyTheme.spacingMd
                    text: qsTr("If this happens")
                }
                Heading { Layout.fillWidth: true; text: qsTr("The drone will") }
                Heading { Layout.preferredWidth: root._lastColumn; text: qsTr("Now") }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: -6
                implicitHeight: table.implicitHeight
                contentHeight: table.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.vertical: ScrollBar { }

                ColumnLayout {
                    id: table
                    width: parent.width
                    spacing: 6

                    SafetyRow {
                        icon: "rc"
                        title: qsTr("Remote control signal is lost")
                        action: root._rcAction
                        now: !CompanyTelemetry.hasVehicle ? "--"
                             : CompanyTelemetry.hasRcRSSI ? qsTr("Signal %1").arg(CompanyTelemetry.rcRSSIStr)
                                                          : qsTr("No signal reported")
                        nowColor: CompanyTelemetry.hasRcRSSI ? root._good : root._missing
                    }

                    SafetyRow {
                        icon: "signal"
                        title: qsTr("Link to this computer is lost")
                        action: root._gcsAction
                        now: !CompanyTelemetry.hasVehicle ? "--"
                             : CompanyTelemetry.communicationLost ? qsTr("Lost")
                                                                  : qsTr("Link %1%").arg(CompanyTelemetry.linkQualityPercent)
                        nowColor: !CompanyTelemetry.hasVehicle ? CompanyTheme.textMuted
                                  : CompanyTelemetry.communicationLost ? CompanyTheme.danger
                                  : CompanyTelemetry.isSignalCritical ? root._bad : root._good
                    }

                    SafetyRow {
                        icon: "battery"
                        title: qsTr("Battery is low")
                        detail: root._batteryLimit(root.factBattLowVolt, root.factBattLowMah)
                        action: root._lowAction
                        now: CompanyTelemetry.hasBattery
                             ? qsTr("%1, %2").arg(CompanyTelemetry.batteryPercentStr).arg(CompanyTelemetry.batteryVoltageStr)
                             : qsTr("No battery data")
                        nowColor: !CompanyTelemetry.hasBattery ? root._missing
                                  : root._batteryCritical ? CompanyTheme.danger
                                  : root._batteryLow ? root._bad : root._good
                    }

                    SafetyRow {
                        // PX4 has one setting for both
                        visible: root.factBattFsCrit !== null
                        icon: "battery"
                        title: qsTr("Battery is nearly empty")
                        detail: root._batteryLimit(root.factBattCrtVolt, root.factBattCrtMah)
                        action: root._criticalAction
                        now: root._batteryCritical ? qsTr("Nearly empty") : CompanyTelemetry.hasBattery ? qsTr("OK") : "--"
                        nowColor: root._batteryCritical ? CompanyTheme.danger
                                  : CompanyTelemetry.hasBattery ? root._good : CompanyTheme.textMuted
                    }

                    SafetyRow {
                        icon: "shield"
                        title: qsTr("Drone reaches the fence")
                        detail: root._hasFenceCircle ? qsTr("%1 m from home").arg(Math.round(root.factFenceRadius.rawValue)) : ""
                        action: root._fenceAction
                        now: !CompanyTelemetry.hasVehicle ? "--"
                             : !root._fenceOn ? (root.factFenceEnable || root.factGfAction ? qsTr("Fence is off") : qsTr("Not reported"))
                             : CompanyTelemetry.hasValidCoord ? qsTr("Fence is on")
                                                              : qsTr("On, but no GPS: the drone may not arm")
                        nowColor: root._fenceOn && CompanyTelemetry.hasValidCoord ? root._good : root._missing
                    }

                    SafetyRow {
                        icon: "alert-triangle"
                        title: qsTr("Wind is too strong")
                        detail: qsTr("%1 m/s or more. Sent by this app.").arg(CompanyTelemetry.highWindThresholdMs.toFixed(0))
                        action: CompanyTelemetry.highWindAutoRtlEnabled
                                ? { text: root._home, color: CompanyTheme.textPrimary }
                                : { text: root._warn, color: root._bad }
                        now: CompanyTelemetry.hasWindData ? CompanyTelemetry.windSpeedStr : qsTr("No wind data")
                        nowColor: CompanyTelemetry.isHighWind ? CompanyTheme.danger
                                  : CompanyTelemetry.hasWindData ? root._good : root._missing

                        CompanyButton {
                            text: "−"
                            implicitWidth: 34
                            isOutline: true
                            // In the air, a limit below the present wind would send the drone home at once
                            enabled: CompanyTelemetry.highWindThresholdMs > 5
                                     && !(CompanyTelemetry.isAirborne && CompanyTelemetry.hasWindData
                                          && CompanyTelemetry.highWindThresholdMs - 1 <= CompanyTelemetry.windSpeedMs)
                            opacity: enabled ? 1 : 0.4
                            onClicked: CompanyNetworkSettings.setHighWindLimitMs(CompanyTelemetry.highWindThresholdMs - 1)
                        }
                        CompanyButton {
                            text: "+"
                            implicitWidth: 34
                            isOutline: true
                            enabled: CompanyTelemetry.highWindThresholdMs < 25
                            opacity: enabled ? 1 : 0.4
                            onClicked: CompanyNetworkSettings.setHighWindLimitMs(CompanyTelemetry.highWindThresholdMs + 1)
                        }
                        CompanyButton {
                            text: CompanyTelemetry.highWindAutoRtlEnabled ? qsTr("Turn off") : qsTr("Turn on")
                            implicitWidth: 92
                            isOutline: true
                            onClicked: CompanyNetworkSettings.setHighWindRtlEnabled(!CompanyTelemetry.highWindAutoRtlEnabled)
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: root.failsafeParamsReady
                text: qsTr("Height for returning home: %1").arg(root.getRtlAltitudeSummary())
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontSmall
                wrapMode: Text.WordWrap
            }

            // Tether-Specific Failsafes (Tethered build only)
            ColumnLayout {
                id: tetherFailsafeSection
                readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager
                                             : ((typeof safeTManager !== "undefined") ? safeTManager : null)
                visible: _tether !== null
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: CompanyTheme.borderCard
                }

                Text {
                    text: qsTr("TETHER SYSTEM FAILSAFES")
                    color: CompanyTheme.primary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                    font.letterSpacing: 0.8
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: modalCard.width >= 840 ? 5 : 2
                    columnSpacing: 8
                    rowSpacing: 6

                    Repeater {
                        model: {
                            var t = tetherFailsafeSection._tether
                            var linkOk = t ? (t.isConnected && !t.isStale) : false
                            var tensionOk = t ? !t.highTensionAlarm : false
                            var slackOk = t ? !t.slackAlarm : false
                            var lenOk = t ? !t.lengthLimitAlarm : false
                            var pwrOk = t ? (t.powerOutputEnabled && !t.powerCutoffAlarm) : false
                            return [
                                { label: qsTr("TETHER LINK"),  ok: linkOk,    state: linkOk ? qsTr("OK") : qsTr("LOST / STALE") },
                                { label: qsTr("TENSION"),      ok: tensionOk, state: tensionOk ? qsTr("NORMAL") : qsTr("HIGH") },
                                { label: qsTr("SLACK"),        ok: slackOk,   state: slackOk ? qsTr("NORMAL") : qsTr("SLACK") },
                                { label: qsTr("LENGTH LIMIT"), ok: lenOk,     state: lenOk ? qsTr("WITHIN LIMIT") : qsTr("AT LIMIT") },
                                { label: qsTr("GROUND POWER"), ok: pwrOk,     state: pwrOk ? qsTr("ON / OK") : qsTr("CUTOFF / OFF") }
                            ]
                        }
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            height: 36
                            radius: CompanyTheme.radiusSm - 1
                            color: CompanyTheme.bgCard
                            border.color: modelData.ok ? CompanyTheme.success : CompanyTheme.danger
                            border.width: 1
                            Column {
                                anchors.centerIn: parent
                                spacing: 1
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.label
                                    color: CompanyTheme.textMuted
                                    font.pointSize: 6.5
                                    font.bold: true
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.state
                                    color: modelData.ok ? CompanyTheme.success : CompanyTheme.danger
                                    font.pointSize: 7.5
                                    font.bold: true
                                    font.family: CompanyTheme.fontMono
                                }
                            }
                        }
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: CompanyTheme.borderCard
            }

            // 4. What the pilot can do now
            // Two rows on narrow windows so the motor kill button is never clipped
            GridLayout {
                Layout.fillWidth: true
                columns: modalCard.width >= 840 ? 4 : 2
                columnSpacing: CompanyTheme.spacingSm
                rowSpacing: CompanyTheme.spacingSm

                CompanyButton {
                    Layout.fillWidth: true
                    text: qsTr("Change settings")
                    isOutline: true
                    onClicked: {
                        root.closed()
                        root.configureSafetyRequested()
                    }
                }

                // Quick RTL
                CompanyButton {
                    Layout.fillWidth: true
                    text: qsTr("Return home now")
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
                    text: qsTr("Land now")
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
                    text: qsTr("Stop motors (E-STOP)")
                    enabled: CompanyTelemetry.hasVehicle && CompanyTelemetry.armed
                    isDanger: true
                    onClicked: {
                        root.closed()
                        root.flightActionRequested("EMERGENCY_STOP")
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: !CompanyTelemetry.armed
                text: qsTr("Return, land and stop work only while the motors are on.")
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontTiny
                horizontalAlignment: Text.AlignRight
            }
        }
    }
}
