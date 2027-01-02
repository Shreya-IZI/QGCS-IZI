// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Company.UI

Rectangle {
    id: root

    readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager : (typeof safeTManager !== "undefined" ? safeTManager : null)
    readonly property bool _hasTether: _tether !== null && _tether.isConnected
    property real _targetAltM: 15.0

    radius: CompanyTheme.radiusSm
    color: CompanyTheme.bgCard
    border.color: {
        if (!_hasTether) return CompanyTheme.borderCard
        if (_tether.highTensionAlarm) return CompanyTheme.danger
        if (_tether.isStale) return CompanyTheme.warning
        return CompanyTheme.borderCard
    }
    border.width: (_tether && (_tether.highTensionAlarm || _tether.isStale)) ? 1.5 : 1

    implicitWidth: 320
    implicitHeight: tetherLayout.implicitHeight + (CompanyTheme.spacingSm * 2)

    ColumnLayout {
        id: tetherLayout
        anchors.fill: parent
        anchors.margins: CompanyTheme.spacingSm
        spacing: 6

        // Header: Title & Link Badge
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            IconVector {
                name: "activity"
                size: 13
                color: root._hasTether ? (_tether.highTensionAlarm ? CompanyTheme.danger : CompanyTheme.success) : CompanyTheme.textMuted
            }

            Text {
                text: qsTr("SAFE-T TETHER SYSTEM")
                color: CompanyTheme.textPrimary
                font.pointSize: CompanyTheme.fontTiny
                font.bold: true
                font.letterSpacing: 0.6
                Layout.fillWidth: true
            }

            Rectangle {
                height: 16
                implicitWidth: statusText.implicitWidth + 8
                radius: 2
                color: {
                    if (!root._hasTether) return CompanyTheme.bgCardSecondary
                    if (_tether.highTensionAlarm) return Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.25)
                    if (_tether.isStale) return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.25)
                    return Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2)
                }
                border.color: {
                    if (!root._hasTether) return CompanyTheme.borderCard
                    if (_tether.highTensionAlarm) return CompanyTheme.danger
                    if (_tether.isStale) return CompanyTheme.warning
                    return CompanyTheme.success
                }

                Text {
                    id: statusText
                    anchors.centerIn: parent
                    text: root._hasTether ? (_tether.highTensionAlarm ? "HIGH TENSION" : (_tether.isStale ? "STALE" : _tether.winchStatus)) : "STANDBY"
                    color: {
                        if (!root._hasTether) return CompanyTheme.textMuted
                        if (_tether.highTensionAlarm) return CompanyTheme.danger
                        if (_tether.isStale) return CompanyTheme.warning
                        return CompanyTheme.success
                    }
                    font.pointSize: 7
                    font.bold: true
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: CompanyTheme.borderCard
        }

        // Metrics Grid (Tension, Length, Station Power, Drum Temp)
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: 6
            columnSpacing: 8

            // 1. Line Tension (N)
            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: CompanyTheme.radiusSm - 1
                color: CompanyTheme.bgInput
                border.color: (root._hasTether && _tether.highTensionAlarm) ? CompanyTheme.danger : CompanyTheme.borderCard

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    Text {
                        text: qsTr("TENSION")
                        color: CompanyTheme.textMuted
                        font.pointSize: 6.5
                        font.bold: true
                    }
                    Text {
                        text: root._hasTether ? (_tether.tensionN.toFixed(1) + " N") : "-- N"
                        color: (root._hasTether && _tether.highTensionAlarm) ? CompanyTheme.danger : CompanyTheme.textPrimary
                        font.pointSize: 10
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }
            }

            // 2. Tether Deployed Length (m)
            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: CompanyTheme.radiusSm - 1
                color: CompanyTheme.bgInput
                border.color: CompanyTheme.borderCard

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    Text {
                        text: qsTr("PAYOUT")
                        color: CompanyTheme.textMuted
                        font.pointSize: 6.5
                        font.bold: true
                    }
                    Text {
                        text: root._hasTether ? (_tether.tetherLengthM.toFixed(1) + " m") : "-- m"
                        color: CompanyTheme.primary
                        font.pointSize: 10
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }
            }

            // 3. Station Voltage (V) & Power (kW)
            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: CompanyTheme.radiusSm - 1
                color: CompanyTheme.bgInput
                border.color: CompanyTheme.borderCard

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    Text {
                        text: qsTr("STATION POWER")
                        color: CompanyTheme.textMuted
                        font.pointSize: 6.5
                        font.bold: true
                    }
                    Text {
                        text: root._hasTether ? (_tether.stationPowerKW.toFixed(2) + " kW • " + _tether.stationVoltageV.toFixed(0) + "V") : "-- kW"
                        color: CompanyTheme.textPrimary
                        font.pointSize: 9
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }
            }

            // 4. Drum Temp & Speed
            Rectangle {
                Layout.fillWidth: true
                height: 38
                radius: CompanyTheme.radiusSm - 1
                color: CompanyTheme.bgInput
                border.color: CompanyTheme.borderCard

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    Text {
                        text: qsTr("DRUM TEMP / SPEED")
                        color: CompanyTheme.textMuted
                        font.pointSize: 6.5
                        font.bold: true
                    }
                    Text {
                        text: root._hasTether ? (_tether.drumTempC.toFixed(0) + "°C • " + (_tether.cableSpeedMps >= 0 ? "+" : "") + _tether.cableSpeedMps.toFixed(1) + "m/s") : "--°C"
                        color: CompanyTheme.textSecondary
                        font.pointSize: 9
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                text: qsTr("HOVER:")
                color: CompanyTheme.textMuted
                font.pointSize: 6.5
            }
            Text {
                text: root._hasTether ? _tether.hoverDurationStr : "00:00:00"
                color: CompanyTheme.warning
                font.pointSize: 6.5
                font.bold: true
                font.family: CompanyTheme.fontMono
            }

            Item { Layout.fillWidth: true }

            Text {
                text: qsTr("LINK:")
                color: CompanyTheme.textMuted
                font.pointSize: 6.5
            }
            Text {
                text: root._hasTether ? _tether.linkTransport : "OFFLINE"
                color: root._hasTether ? CompanyTheme.primary : CompanyTheme.textMuted
                font.pointSize: 6.5
                font.bold: true
                font.family: CompanyTheme.fontMono
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: CompanyTheme.borderCard
        }

        // Tethered Auto-Takeoff (No Joystick) & GPS-Denied Altitude Hold Controls
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            // GPS-Denied Readiness Pill
            Rectangle {
                height: 22
                implicitWidth: gpsDeniedText.implicitWidth + 10
                radius: 3
                color: (CompanyTelemetry.hasVehicle && CompanyTelemetry.gpsLock < 3)
                       ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.2)
                       : Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.16)
                border.color: (CompanyTelemetry.hasVehicle && CompanyTelemetry.gpsLock < 3) ? CompanyTheme.warning : CompanyTheme.success
                border.width: 1

                Text {
                    id: gpsDeniedText
                    anchors.centerIn: parent
                    text: (CompanyTelemetry.hasVehicle && CompanyTelemetry.gpsLock < 3) ? qsTr("GPS-DENIED") : qsTr("BARO+ALT OK")
                    color: (CompanyTelemetry.hasVehicle && CompanyTelemetry.gpsLock < 3) ? CompanyTheme.warning : CompanyTheme.success
                    font.pointSize: 6.5
                    font.bold: true
                    font.family: CompanyTheme.fontMono
                }
            }

            Item { Layout.fillWidth: true }

            // Target Altitude Stepper (clamped safely to maxTetherLength - 2m)
            RowLayout {
                spacing: 3
                Rectangle {
                    width: 22; height: 22; radius: 3
                    color: CompanyTheme.bgInput
                    border.color: CompanyTheme.borderCard
                    Text { anchors.centerIn: parent; text: "−"; color: CompanyTheme.textPrimary; font.pointSize: 9; font.bold: true }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root._targetAltM = Math.max(2, root._targetAltM - 5)
                    }
                }
                Text {
                    text: Math.round(root._targetAltM) + " m"
                    color: CompanyTheme.textPrimary
                    font.pointSize: 8
                    font.bold: true
                    font.family: CompanyTheme.fontMono
                }
                Rectangle {
                    width: 22; height: 22; radius: 3
                    color: CompanyTheme.bgInput
                    border.color: CompanyTheme.borderCard
                    Text { anchors.centerIn: parent; text: "+"; color: CompanyTheme.textPrimary; font.pointSize: 9; font.bold: true }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var cap = (root._tether && root._tether.maxTetherLength > 2) ? (root._tether.maxTetherLength - 2) : 100
                            root._targetAltM = Math.min(cap, root._targetAltM + 5)
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            // Auto Take-off (Direct GCS command — no joystick required)
            Rectangle {
                Layout.fillWidth: true
                height: 26
                radius: CompanyTheme.radiusSm - 1
                enabled: CompanyTelemetry.hasVehicle && !CompanyTelemetry.isAirborne
                opacity: enabled ? 1.0 : 0.45
                color: takeoffMouse.containsMouse ? CompanyTheme.primaryHover : CompanyTheme.primary

                Text {
                    anchors.centerIn: parent
                    text: qsTr("AUTO TAKEOFF (%1m)").arg(Math.round(root._targetAltM))
                    color: CompanyTheme.textLight
                    font.pointSize: 7.5
                    font.bold: true
                }
                MouseArea {
                    id: takeoffMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: parent.enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var v = CompanyTelemetry.activeVehicle
                        if (!v) return
                        if (!CompanyTelemetry.armed) {
                            v.armed = true
                        }
                        v.guidedModeTakeoff(root._targetAltM)
                    }
                }
            }

            // GPS-Denied Altitude Hold mode button
            Rectangle {
                Layout.preferredWidth: 88
                height: 26
                radius: CompanyTheme.radiusSm - 1
                enabled: CompanyTelemetry.hasVehicle
                opacity: enabled ? 1.0 : 0.45
                color: altHoldMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgInput
                border.color: CompanyTheme.warning
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: qsTr("ALT HOLD")
                    color: CompanyTheme.warning
                    font.pointSize: 7.5
                    font.bold: true
                }
                MouseArea {
                    id: altHoldMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: parent.enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var v = CompanyTelemetry.activeVehicle
                        if (!v || !v.flightModes) return
                        var candidates = ["ALT_HOLD", "AltHold", "Altitude", "ALTCTL"]
                        for (var i = 0; i < candidates.length; i++) {
                            for (var j = 0; j < v.flightModes.length; j++) {
                                if (v.flightModes[j].toUpperCase() === candidates[i].toUpperCase()) {
                                    v.flightMode = v.flightModes[j]
                                    return
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
