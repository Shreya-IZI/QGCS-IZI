pragma Singleton
pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtCore
import QtQuick
import QtPositioning
import QGroundControl
import Company.UI

Item {
    id: root
    visible: false

    // ========================================================================
    // 1. Authoritative Vehicle Reference
    // ========================================================================
    readonly property var activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool hasVehicle:   activeVehicle !== null

    // Internal FactGroup and Link helpers (null-guarded)
    readonly property var _battery:      (hasVehicle && activeVehicle.batteries && activeVehicle.batteries.count > 0) ? activeVehicle.batteries.get(0) : null
    readonly property var _gps:          (hasVehicle && activeVehicle.gps) ? activeVehicle.gps : null
    readonly property var _gps2:         (hasVehicle && activeVehicle.gps2) ? activeVehicle.gps2 : null
    readonly property var _linkMgr:      (hasVehicle && activeVehicle.vehicleLinkManager) ? activeVehicle.vehicleLinkManager : null
    readonly property var _gimbalMgr:    (hasVehicle && activeVehicle.gimbalController) ? activeVehicle.gimbalController : null
    readonly property var _activeGimbal: (_gimbalMgr && _gimbalMgr.activeGimbal) ? _gimbalMgr.activeGimbal : null
    readonly property var _cameraMgr:    (hasVehicle && activeVehicle.cameraManager) ? activeVehicle.cameraManager : null
    readonly property var _activeCamera: (_cameraMgr && _cameraMgr.currentCameraInstance) ? _cameraMgr.currentCameraInstance : null

    // ========================================================================
    // 2. Core Vehicle State
    // ========================================================================
    readonly property int    vehicleId:          hasVehicle ? activeVehicle.id : 0
    readonly property bool   armed:              hasVehicle && activeVehicle.armed
    readonly property bool   flying:             hasVehicle && activeVehicle.flying
    readonly property bool   isAirborne:         hasVehicle && activeVehicle.flying
    readonly property bool   isGrounded:         hasVehicle && !activeVehicle.flying && !activeVehicle.landing
    readonly property string flightMode:         hasVehicle ? activeVehicle.flightMode : ""

    // ========================================================================
    // 3. Battery Telemetry
    // ========================================================================
    readonly property bool   hasBattery:         _battery !== null && _battery.percentRemaining && !isNaN(_battery.percentRemaining.value)
    readonly property real   batteryPercent:     hasBattery ? _battery.percentRemaining.value : NaN
    readonly property string batteryPercentStr:  hasBattery ? (Math.round(batteryPercent) + "%") : "--%"
    readonly property real   batteryVoltage:     (_battery && _battery.voltage && !isNaN(_battery.voltage.value)) ? _battery.voltage.value : NaN
    readonly property string batteryVoltageStr:  !isNaN(batteryVoltage) ? (batteryVoltage.toFixed(1) + "V") : "--"
    readonly property real   batteryCurrent:     (_battery && _battery.current && !isNaN(_battery.current.value)) ? _battery.current.value : NaN
    readonly property string batteryCurrentStr:  !isNaN(batteryCurrent) ? (batteryCurrent.toFixed(1) + "A") : "--"
    readonly property bool   hasBatteryConsumed: (_battery && _battery.mahConsumed && !isNaN(_battery.mahConsumed.rawValue) && _battery.mahConsumed.rawValue >= 0)
    readonly property real   batteryConsumedMah: hasBatteryConsumed ? Number(_battery.mahConsumed.rawValue) : NaN
    readonly property string batteryConsumedMahStr: hasBatteryConsumed ? (Math.round(batteryConsumedMah) + " mAh") : "-- mAh"

    // Battery Pack Temperature
    readonly property real   batteryTemperature: (_battery && _battery.temperature && !isNaN(_battery.temperature.value)) ? _battery.temperature.value : NaN
    readonly property bool   hasBatteryTemperature: !isNaN(batteryTemperature) && batteryTemperature > -40 && batteryTemperature < 120
    readonly property string batteryTemperatureStr: hasBatteryTemperature ? (Math.round(batteryTemperature) + "°C") : "--°C"

    // Real-Time Estimated Flight Time Remaining (Endurance)
    readonly property real   batteryTimeRemainingSec: {
        if (_battery && _battery.timeRemaining && !isNaN(_battery.timeRemaining.rawValue) && _battery.timeRemaining.rawValue > 0) {
            return Number(_battery.timeRemaining.rawValue)
        }
        if (hasBattery && !isNaN(batteryCurrent) && batteryCurrent > 0.5 && !isNaN(batteryPercent) && batteryPercent > 0) {
            if (hasBatteryConsumed && batteryConsumedMah > 20 && batteryPercent < 98) {
                var estTotalMah = batteryConsumedMah / (1.0 - (batteryPercent / 100.0))
                var estRemainingMah = estTotalMah * (batteryPercent / 100.0)
                var estSec = (estRemainingMah / (batteryCurrent * 1000.0)) * 3600.0
                if (estSec > 0 && estSec < 86400) {
                    return estSec
                }
            }
        }
        return NaN
    }
    readonly property bool   hasBatteryTimeRemaining: !isNaN(batteryTimeRemainingSec) && batteryTimeRemainingSec > 0
    readonly property string batteryTimeRemainingStr: {
        if (!hasBatteryTimeRemaining) return "--:--"
        var totalSec = Math.round(batteryTimeRemainingSec)
        var m = Math.floor(totalSec / 60)
        var s = totalSec % 60
        if (m >= 60) {
            var h = Math.floor(m / 60)
            m = m % 60
            return h + "h " + m + "m"
        }
        return m + "m " + (s < 10 ? "0" : "") + s + "s"
    }
    readonly property string batteryEnduranceShortStr: {
        if (!hasBatteryTimeRemaining) return ""
        var mins = Math.round(batteryTimeRemainingSec / 60)
        return mins + " min"
    }
    readonly property bool   isLowEndurance: hasBatteryTimeRemaining && batteryTimeRemainingSec <= 300
    readonly property bool   isCriticalEndurance: hasBatteryTimeRemaining && batteryTimeRemainingSec <= 120

    // ========================================================================
    // 4. GPS & Positioning Telemetry
    // ========================================================================
    readonly property int    gpsLock:            (_gps && _gps.lock && !isNaN(_gps.lock.rawValue)) ? Number(_gps.lock.rawValue) : 0
    readonly property string gpsLockString:      (_gps && _gps.lock && _gps.lock.enumStringValue !== "") ? _gps.lock.enumStringValue : (hasVehicle ? "No Fix" : "--")
    readonly property int    gpsSatellites:      (_gps && _gps.count && !isNaN(_gps.count.rawValue) && _gps.count.rawValue >= 0) ? Number(_gps.count.rawValue) : 0
    readonly property string gpsCountStr:        (hasVehicle && _gps && _gps.count && !isNaN(_gps.count.value) && _gps.count.value >= 0) ? (_gps.count.valueString + " Sats") : "-- Sats"

    readonly property bool   isRtkFixed:         gpsLock === 6
    readonly property bool   isRtkFloat:         gpsLock === 5
    readonly property bool   isRtkActive:        isRtkFixed || isRtkFloat
    readonly property bool   isDgps:             gpsLock === 4
    readonly property bool   is3DFix:            gpsLock >= 3

    readonly property string gpsFixType: {
        if (!hasVehicle) return "--"
        if (isRtkFixed) return "RTK FIXED"
        if (isRtkFloat) return "RTK FLOAT"
        if (isDgps) return "DGPS"
        if (gpsLock === 3) return "3D FIX"
        if (gpsLock === 2) return "2D FIX"
        return "NO FIX"
    }

    readonly property real   gpsHdop:            (_gps && _gps.hdop && !isNaN(_gps.hdop.value)) ? _gps.hdop.value : NaN
    readonly property string gpsHdopStr:         !isNaN(gpsHdop) ? gpsHdop.toFixed(2) : "--"
    readonly property string hdopStr:            gpsHdopStr
    readonly property real   gpsVdop:            (_gps && _gps.vdop && !isNaN(_gps.vdop.value)) ? _gps.vdop.value : NaN
    readonly property string gpsVdopStr:         !isNaN(gpsVdop) ? gpsVdop.toFixed(2) : "--"

    // Secondary GNSS Receiver (GPS 2)
    readonly property bool   hasGps2:            _gps2 !== null
    readonly property int    gps2Lock:           (_gps2 && _gps2.lock && !isNaN(_gps2.lock.rawValue)) ? Number(_gps2.lock.rawValue) : 0
    readonly property int    gps2Satellites:     (_gps2 && _gps2.count && !isNaN(_gps2.count.rawValue) && _gps2.count.rawValue >= 0) ? Number(_gps2.count.rawValue) : 0
    readonly property bool   gps2IsRtkFixed:     gps2Lock === 6
    readonly property bool   gps2IsRtkFloat:     gps2Lock === 5
    readonly property string gps2FixType: {
        if (!hasVehicle || !hasGps2) return "--"
        if (gps2IsRtkFixed) return "3D RTK FIX"
        if (gps2IsRtkFloat) return "3D RTK FLOAT"
        if (gps2Lock === 4) return "DGPS"
        if (gps2Lock === 3) return "3D FIX"
        if (gps2Lock === 2) return "2D FIX"
        return "NO FIX"
    }
    readonly property real   gps2Hdop:           (_gps2 && _gps2.hdop && !isNaN(_gps2.hdop.value)) ? _gps2.hdop.value : NaN
    readonly property string gps2HdopStr:        !isNaN(gps2Hdop) ? gps2Hdop.toFixed(2) : "--"

    // Ground Station RTK Base Receiver Facts (QGroundControl.gpsRtk)
    readonly property var    _gpsRtk:            QGroundControl.gpsRtk
    readonly property bool   hasRtkBase:         _gpsRtk !== null && _gpsRtk.connected && _gpsRtk.connected.value === true
    readonly property bool   isRtkBaseSurveying: _gpsRtk !== null && _gpsRtk.active && _gpsRtk.active.value === true
    readonly property bool   isRtkBaseValid:     _gpsRtk !== null && _gpsRtk.valid && _gpsRtk.valid.value === true
    readonly property real   rtkBaseAccuracy:    (_gpsRtk && _gpsRtk.currentAccuracy && !isNaN(_gpsRtk.currentAccuracy.value)) ? _gpsRtk.currentAccuracy.value : NaN
    readonly property string rtkBaseAccuracyStr: !isNaN(rtkBaseAccuracy) ? (rtkBaseAccuracy.toFixed(2) + " m") : "--"
    readonly property int    rtkBaseDuration:    (_gpsRtk && _gpsRtk.currentDuration && !isNaN(_gpsRtk.currentDuration.value)) ? Math.round(_gpsRtk.currentDuration.value) : 0

    readonly property var    coordinate:         (hasVehicle && activeVehicle.coordinate && activeVehicle.coordinate.isValid) ? activeVehicle.coordinate : null
    readonly property bool   hasValidCoord:      coordinate !== null && !isNaN(coordinate.latitude) && !isNaN(coordinate.longitude) && (coordinate.latitude !== 0 || coordinate.longitude !== 0)
    readonly property real   latitude:           hasValidCoord ? coordinate.latitude : NaN
    readonly property real   longitude:          hasValidCoord ? coordinate.longitude : NaN
    readonly property string coordString:        hasValidCoord ? positionText(latitude, longitude, 6) : (hasVehicle ? qsTr("Awaiting GPS Fix...") : qsTr("Standby for Telemetry"))

    readonly property var    homeCoordinate:     (hasVehicle && activeVehicle.homePosition && activeVehicle.homePosition.isValid) ? activeVehicle.homePosition : null
    readonly property bool   hasHomeCoord:       homeCoordinate !== null && !isNaN(homeCoordinate.latitude) && !isNaN(homeCoordinate.longitude) && (homeCoordinate.latitude !== 0 || homeCoordinate.longitude !== 0)

    // ========================================================================
    // 5. Altitudes & Speeds
    // ========================================================================
    readonly property real   altitudeRelative:      (hasVehicle && activeVehicle.altitudeRelative && !isNaN(activeVehicle.altitudeRelative.rawValue)) ? activeVehicle.altitudeRelative.rawValue : 0
    readonly property string altitudeRelativeStr:   (hasVehicle && activeVehicle.altitudeRelative && !isNaN(activeVehicle.altitudeRelative.rawValue)) ? (activeVehicle.altitudeRelative.valueString + " " + activeVehicle.altitudeRelative.units) : "--"
    readonly property string altitudeRelativeUnits: (hasVehicle && activeVehicle.altitudeRelative && activeVehicle.altitudeRelative.units !== "") ? activeVehicle.altitudeRelative.units : "m"

    readonly property real   altitudeAMSL:          (hasVehicle && activeVehicle.altitudeAMSL && !isNaN(activeVehicle.altitudeAMSL.rawValue)) ? activeVehicle.altitudeAMSL.rawValue : 0
    readonly property string altitudeAMSLStr:       (hasVehicle && activeVehicle.altitudeAMSL && !isNaN(activeVehicle.altitudeAMSL.rawValue)) ? (activeVehicle.altitudeAMSL.valueString + " " + activeVehicle.altitudeAMSL.units) : "--"
    readonly property string altitudeAMSLUnits:     (hasVehicle && activeVehicle.altitudeAMSL && activeVehicle.altitudeAMSL.units !== "") ? activeVehicle.altitudeAMSL.units : "m"

    readonly property real   groundSpeed:           (hasVehicle && activeVehicle.groundSpeed && !isNaN(activeVehicle.groundSpeed.rawValue)) ? activeVehicle.groundSpeed.rawValue : 0
    readonly property string groundSpeedStr:        (hasVehicle && activeVehicle.groundSpeed && !isNaN(activeVehicle.groundSpeed.rawValue)) ? (activeVehicle.groundSpeed.valueString + " " + activeVehicle.groundSpeed.units) : "--"
    readonly property string groundSpeedUnits:      (hasVehicle && activeVehicle.groundSpeed && activeVehicle.groundSpeed.units !== "") ? activeVehicle.groundSpeed.units : "m/s"

    readonly property real   airSpeed:              (hasVehicle && activeVehicle.airSpeed && !isNaN(activeVehicle.airSpeed.rawValue)) ? activeVehicle.airSpeed.rawValue : 0
    readonly property bool   hasAirSpeed:           hasVehicle && !isNaN(airSpeed) && airSpeed > 0.5
    readonly property string airSpeedStr:           (hasVehicle && activeVehicle.airSpeed && !isNaN(activeVehicle.airSpeed.rawValue)) ? (activeVehicle.airSpeed.valueString + " " + activeVehicle.airSpeed.units) : "--"
    readonly property string airSpeedUnits:         (hasVehicle && activeVehicle.airSpeed && activeVehicle.airSpeed.units !== "") ? activeVehicle.airSpeed.units : "m/s"

    readonly property real   climbRate:             (hasVehicle && activeVehicle.climbRate && !isNaN(activeVehicle.climbRate.rawValue)) ? activeVehicle.climbRate.rawValue : 0
    readonly property string climbRateStr:          (hasVehicle && activeVehicle.climbRate && !isNaN(activeVehicle.climbRate.rawValue)) ? (((climbRate >= 0) ? "+" : "") + activeVehicle.climbRate.valueString + " " + activeVehicle.climbRate.units) : "--"
    readonly property string climbRateUnits:        (hasVehicle && activeVehicle.climbRate && activeVehicle.climbRate.units !== "") ? activeVehicle.climbRate.units : "m/s"

    readonly property real   heading:               (hasVehicle && activeVehicle.heading && !isNaN(activeVehicle.heading.rawValue)) ? activeVehicle.heading.rawValue : 0
    readonly property string headingStr:            hasVehicle ? (heading.toFixed(0) + "°") : "--°"

    // ========================================================================
    // 6. Attitude (Roll / Pitch)
    // ========================================================================
    readonly property real   roll:                  (hasVehicle && activeVehicle.roll && !isNaN(activeVehicle.roll.rawValue)) ? activeVehicle.roll.rawValue : 0
    readonly property real   pitch:                 (hasVehicle && activeVehicle.pitch && !isNaN(activeVehicle.pitch.rawValue)) ? activeVehicle.pitch.rawValue : 0

    // ========================================================================
    // 7. Home Navigation Facts
    // ========================================================================
    readonly property string distToHomeStr:         (hasVehicle && activeVehicle.distanceToHome && !isNaN(activeVehicle.distanceToHome.rawValue)) ? (activeVehicle.distanceToHome.valueString + " " + activeVehicle.distanceToHome.units) : "--"
    readonly property string headingToHomeStr:      (hasVehicle && activeVehicle.headingToHome && !isNaN(activeVehicle.headingToHome.rawValue)) ? (activeVehicle.headingToHome.valueString + "°") : "--"

    // ========================================================================
    // 8. Communications & MAVLink Loss
    // ========================================================================
    readonly property real   mavlinkLossPercent:    (hasVehicle && !isNaN(activeVehicle.mavlinkLossPercent)) ? activeVehicle.mavlinkLossPercent : 0
    readonly property int    linkQualityPercent:    hasVehicle ? Math.max(0, Math.min(100, Math.round(100 - mavlinkLossPercent))) : 0

    // Network jitter buffer (Ethernet UDP resilience against transient drops during video streaming)
    property bool _commGraceActive: false
    Timer {
        id: commGraceTimer
        interval: 3000 // 3.0s grace window before declaring hard communication loss
        repeat: false
        onTriggered: {
            root._commGraceActive = false
        }
    }

    onHasVehicleChanged: {
        _commGraceActive = false
        commGraceTimer.stop()
    }

    readonly property bool _rawCommLost: hasVehicle && _linkMgr ? _linkMgr.communicationLost : false
    on_RawCommLostChanged: {
        if (_rawCommLost) {
            _commGraceActive = true
            commGraceTimer.restart()
        } else {
            _commGraceActive = false
            commGraceTimer.stop()
        }
    }

    /// No heartbeats are arriving, so displayed values are old. Unlike communicationLost this skips the grace window.
    readonly property bool   telemetryStale:        _rawCommLost
    readonly property bool   communicationLost:     hasVehicle ? (_rawCommLost && !_commGraceActive) : false
    readonly property bool   communicationValid:    hasVehicle ? (!_rawCommLost || _commGraceActive) : false

    // Radio & RSSI Telemetry (SiK / RFD / Microhard / RC)
    readonly property var    _radioStatus:          (hasVehicle && activeVehicle.radioStatus) ? activeVehicle.radioStatus : null
    readonly property bool   hasRadioStatus:        _radioStatus !== null && _radioStatus.lrssi && _radioStatus.lrssi.rawValue !== 0
    readonly property real   radioLrssi:            hasRadioStatus ? Number(_radioStatus.lrssi.rawValue) : NaN
    readonly property real   radioRrssi:            (hasRadioStatus && _radioStatus.rrssi) ? Number(_radioStatus.rrssi.rawValue) : NaN
    readonly property string radioLrssiStr:         !isNaN(radioLrssi) ? (radioLrssi + " dBm") : "-- dBm"
    readonly property string radioRrssiStr:         !isNaN(radioRrssi) ? (radioRrssi + " dBm") : "-- dBm"

    readonly property bool   hasRcRSSI:             hasVehicle && activeVehicle.rcRSSI && !isNaN(activeVehicle.rcRSSI.rawValue) && activeVehicle.rcRSSI.rawValue > 0 && activeVehicle.rcRSSI.rawValue <= 100
    readonly property real   rcRSSI:                hasRcRSSI ? Number(activeVehicle.rcRSSI.rawValue) : NaN
    readonly property string rcRSSIStr:             hasRcRSSI ? (Math.round(rcRSSI) + "%") : "--%"

    readonly property string rssiDisplayStr: {
        if (hasRadioStatus) return radioLrssiStr
        if (hasRcRSSI) return rcRSSIStr
        if (hasVehicle) return linkQualityPercent + "%"
        return "--"
    }

    readonly property bool   isSignalWeak:          (hasRadioStatus && radioLrssi < -95) || (hasRcRSSI && rcRSSI < 25) || (hasVehicle && linkQualityPercent < 60)
    readonly property bool   isSignalCritical:      communicationLost || (hasRadioStatus && radioLrssi < -105) || (hasRcRSSI && rcRSSI < 15) || (hasVehicle && linkQualityPercent < 30)

    // ========================================================================
    // 9. Gimbal Telemetry (Pitch / Yaw / Roll) & Movement Controls
    // ========================================================================
    readonly property bool   hasGimbal:             _activeGimbal !== null || (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface !== null)
    readonly property real   gimbalPitch:           (_activeGimbal && _activeGimbal.absolutePitch && !isNaN(_activeGimbal.absolutePitch.rawValue)) ? _activeGimbal.absolutePitch.rawValue : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface.pitch : NaN)
    readonly property string gimbalPitchStr:        !isNaN(gimbalPitch) ? (gimbalPitch.toFixed(1) + "°") : "--"
    readonly property real   gimbalYaw:             (_activeGimbal && _activeGimbal.absoluteYaw && !isNaN(_activeGimbal.absoluteYaw.rawValue)) ? _activeGimbal.absoluteYaw.rawValue : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? (((heading || 0) + CompanyPayloadInterface.yaw + 540.0) % 360.0 - 180.0) : NaN)
    readonly property string gimbalYawStr:          !isNaN(gimbalYaw) ? (gimbalYaw.toFixed(1) + "°") : "--"
    readonly property real   gimbalRoll:            (_activeGimbal && _activeGimbal.absoluteRoll && !isNaN(_activeGimbal.absoluteRoll.rawValue)) ? _activeGimbal.absoluteRoll.rawValue : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface.roll : NaN)
    readonly property string gimbalRollStr:         !isNaN(gimbalRoll) ? (gimbalRoll.toFixed(1) + "°") : "--"

    // Detailed Gimbal Movement & State
    readonly property real   gimbalBodyYaw:         (_activeGimbal && _activeGimbal.bodyYaw && !isNaN(_activeGimbal.bodyYaw.rawValue)) ? _activeGimbal.bodyYaw.rawValue : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface.yaw : 0.0)
    readonly property string gimbalBodyYawStr:      gimbalBodyYaw.toFixed(1) + "°"
    readonly property real   gimbalPitchRate:       _activeGimbal ? _activeGimbal.pitchRate : 0.0
    readonly property real   gimbalYawRate:         _activeGimbal ? _activeGimbal.yawRate : 0.0
    readonly property bool   gimbalYawLock:         _activeGimbal ? _activeGimbal.yawLock : false
    readonly property bool   gimbalRetracted:       _activeGimbal ? _activeGimbal.retracted : false
    readonly property bool   gimbalHaveControl:     _activeGimbal ? _activeGimbal.gimbalHaveControl : false
    readonly property string gimbalMotionState: {
        if (!_activeGimbal) {
            return payloadGimbalAvailable ? (_payloadIface.isStabilized ? "STABILIZED" : "ONLINE") : "OFFLINE"
        }
        if (_activeGimbal.retracted) return "RETRACTED"
        if (Math.abs(_activeGimbal.pitchRate) > 0.5 || Math.abs(_activeGimbal.yawRate) > 0.5) return "SLEWING"
        if (_activeGimbal.yawLock) return "YAW LOCK"
        return "STABILIZED"
    }

    readonly property var _payloadIface: (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface : ((typeof companyPayload !== "undefined" && companyPayload) ? companyPayload : null)
    // Gimbal reachable only through the payload link (e.g. Gremsy VIO on the camera network), not the vehicle
    readonly property bool payloadGimbalAvailable: _activeGimbal === null && _payloadIface !== null && !_payloadIface.isSimulation && _payloadIface.cameraConnected

    function sendPayloadGimbalAngles(pitchDeg, yawDeg) {
        if (payloadGimbalAvailable) {
            _payloadIface.setPitchYaw(pitchDeg, yawDeg)
        }
    }

    function sendPayloadGimbalRate(pitchRateDegS, yawRateDegS) {
        if (payloadGimbalAvailable) {
            _payloadIface.setGimbalRate(pitchRateDegS, yawRateDegS)
        }
    }

    function stopTracking() {
        if (_payloadIface) {
            _payloadIface.stopTracking()
        }
    }

    /// Compass direction the camera keeps while the drone turns, or NaN if it turns with the drone
    readonly property real heldDirection: payloadGimbalAvailable ? _payloadIface.heldDirection
                                          : (_activeGimbal && _activeGimbal.yawLock ? (_activeGimbal.absoluteYaw.rawValue + 360) % 360 : NaN)
    readonly property bool headingKnown: hasVehicle && !communicationLost && activeVehicle.heading && !isNaN(activeVehicle.heading.rawValue)

    /// Points the camera at a compass direction. Returns why it cannot, or an empty text.
    function pointGimbalToward(pitchDeg, directionDeg, hold) {
        if (!headingKnown) return qsTr("Drone heading unknown")
        var fromNose = (directionDeg - heading + 540) % 360 - 180
        if (payloadGimbalAvailable) {
            stopTracking()
            if (!hold) _payloadIface.setPitchYaw(pitchDeg, fromNose)
            else if (!_payloadIface.holdDirection(pitchDeg, directionDeg)) return qsTr("The camera cannot hold a direction now")
            return ""
        }
        if (!_activeGimbal || !_gimbalMgr) return qsTr("No gimbal that reports its direction")
        stopTracking()
        if (hold) _gimbalMgr.sendPitchAbsoluteYaw(pitchDeg, (directionDeg + 540) % 360 - 180, true)
        else _gimbalMgr.sendPitchBodyYaw(pitchDeg, fromNose, true)
        return ""
    }

    function endGimbalHold() {
        if (payloadGimbalAvailable) _payloadIface.endHold()
        else if (_activeGimbal && _gimbalMgr) _gimbalMgr.sendPitchBodyYaw(gimbalPitch, gimbalBodyYaw, true)
    }

    function centerGimbal() {
        stopTracking()
        if (payloadGimbalAvailable) {
            _payloadIface.center()
        } else if (_gimbalMgr && _gimbalMgr.centerGimbal) {
            _gimbalMgr.centerGimbal()
        }
    }

    function resetGimbal() {
        stopTracking()
        if (payloadGimbalAvailable) {
            _payloadIface.resetGimbal()
        } else if (_gimbalMgr) {
            if (_gimbalMgr.sendGimbalRate) {
                _gimbalMgr.sendGimbalRate(0.0, 0.0)
            }
            if (_gimbalMgr.centerGimbal) {
                _gimbalMgr.centerGimbal()
            }
        }
    }

    function pointGimbalNadir() {
        stopTracking()
        if (payloadGimbalAvailable) {
            sendPayloadGimbalAngles(-90.0, 0.0)
        } else if (_gimbalMgr && _gimbalMgr.sendPitchBodyYaw) {
            _gimbalMgr.sendPitchBodyYaw(-90.0, 0.0)
        }
    }

    function pointGimbalHorizon() {
        stopTracking()
        if (payloadGimbalAvailable) {
            sendPayloadGimbalAngles(0.0, 0.0)
        } else if (_gimbalMgr && _gimbalMgr.sendPitchBodyYaw) {
            _gimbalMgr.sendPitchBodyYaw(0.0, 0.0)
        }
    }

    function pointGimbalOblique() {
        stopTracking()
        if (payloadGimbalAvailable) {
            sendPayloadGimbalAngles(-45.0, 0.0)
        } else if (_gimbalMgr && _gimbalMgr.sendPitchBodyYaw) {
            _gimbalMgr.sendPitchBodyYaw(-45.0, 0.0)
        }
    }

    // ========================================================================
    // 10. Camera & Sensor FOV Telemetry (HFOV, VFOV, DFOV, IR FOV, Swath, GSD)
    // ========================================================================
    // Sensor views measured by the payload follow its zoom; the ones in the stream description do not.
    // They stay at the last reported value while the camera link is down.
    readonly property bool   _hasRealPayload:       _payloadIface !== null && !_payloadIface.isSimulation
    readonly property real   rgbHfov:               (_hasRealPayload && _payloadIface.eoFov > 0.1) ? _payloadIface.eoFov : ((QGroundControl.videoManager.hfov > 1.0) ? QGroundControl.videoManager.hfov : (_activeCamera && _activeCamera.currentStreamInstance && _activeCamera.currentStreamInstance.hfov > 0 ? _activeCamera.currentStreamInstance.hfov : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.fov > 0.1) ? CompanyPayloadInterface.fov : NaN)))
    readonly property bool   hasRgbHfov:            !isNaN(rgbHfov) && rgbHfov > 1.0
    readonly property real   effectiveRgbHfov:      hasRgbHfov ? rgbHfov : (2.0 * Math.atan(6.4 / (2.0 * Math.max(1.0, focalLengthMm))) * 180.0 / Math.PI)
    readonly property real   effectiveRgbVfov:      2.0 * Math.atan(Math.tan((effectiveRgbHfov * 0.5) * Math.PI / 180.0) * (9.0 / 16.0)) * 180.0 / Math.PI
    readonly property real   effectiveRgbDfov: {
        var th = Math.tan((effectiveRgbHfov * 0.5) * Math.PI / 180.0)
        var tv = Math.tan((effectiveRgbVfov * 0.5) * Math.PI / 180.0)
        return 2.0 * Math.atan(Math.sqrt(th * th + tv * tv)) * 180.0 / Math.PI
    }
    // View of the sensor on screen
    readonly property bool   irShown:               _hasRealPayload && _payloadIface.activeSensor === "IR"
    readonly property real   shownHfov:             (irShown && hasThermalHfov) ? thermalHfov : rgbHfov
    readonly property string rgbHfovStr:            effectiveRgbHfov.toFixed(1) + "°"
    readonly property string rgbVfovStr:            effectiveRgbVfov.toFixed(1) + "°"
    readonly property string rgbDfovStr:            effectiveRgbDfov.toFixed(1) + "°"

    readonly property real   thermalHfov:           (_hasRealPayload && _payloadIface.irFov > 0.1) ? _payloadIface.irFov : (QGroundControl.videoManager.thermalHfov > 1.0) ? QGroundControl.videoManager.thermalHfov : NaN
    readonly property bool   hasThermalHfov:        !isNaN(thermalHfov) && thermalHfov > 1.0
    readonly property real   effectiveThermalHfov:  hasThermalHfov ? thermalHfov : 32.0
    readonly property real   effectiveThermalVfov:  2.0 * Math.atan(Math.tan((effectiveThermalHfov * 0.5) * Math.PI / 180.0) * 0.75) * 180.0 / Math.PI
    readonly property string thermalHfovStr:        effectiveThermalHfov.toFixed(1) + "°"
    readonly property string thermalVfovStr:        effectiveThermalVfov.toFixed(1) + "°"

    // Live Ground Swath / Footprint & Estimated GSD at current slant range
    readonly property real   liveSlantRangeM: {
        if (hasLrfDistance) return lrfDistance
        if (targetGeoValid && !isNaN(targetGroundDistM)) {
            var h = !isNaN(altitudeRelative) ? Math.max(1.0, altitudeRelative) : 25.0
            return Math.sqrt(targetGroundDistM * targetGroundDistM + h * h)
        }
        return !isNaN(altitudeRelative) && altitudeRelative > 1.0 ? altitudeRelative : 30.0
    }
    readonly property real   liveSwathWidthM:       2.0 * liveSlantRangeM * Math.tan((effectiveRgbHfov * 0.5) * Math.PI / 180.0)
    readonly property real   liveSwathHeightM:      2.0 * liveSlantRangeM * Math.tan((effectiveRgbVfov * 0.5) * Math.PI / 180.0)
    readonly property real   liveGsdCmPerPx:        (liveSwathWidthM / 1920.0) * 100.0

    readonly property bool   canZoom:               (_activeCamera !== null && _activeCamera.hasZoom) || (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface !== null && CompanyPayloadInterface.cameraConnected) || (typeof companyPayload !== "undefined" && companyPayload !== null && companyPayload.cameraConnected)
    // The camera magnifies by itself, so the picture must not be enlarged on top of that
    readonly property bool   cameraZooms:           (_activeCamera !== null && _activeCamera.hasZoom) || (_hasRealPayload && _payloadIface.cameraConnected)
    readonly property real   zoomLevel:             (_activeCamera !== null && _activeCamera.hasZoom) ? _activeCamera.zoomLevel : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface.zoom : ((typeof companyPayload !== "undefined" && companyPayload) ? companyPayload.zoom : NaN))
    readonly property string zoomLevelStr:          canZoom ? (!isNaN(zoomLevel) ? (zoomLevel.toFixed(1) + "x") : "--") : "--"

    readonly property bool   canCapturePhoto:       _activeCamera !== null ? _activeCamera.capturesPhotos : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface.capturesPhotos : ((typeof companyPayload !== "undefined" && companyPayload) ? companyPayload.capturesPhotos : QGroundControl.videoManager.decoding))
    readonly property bool   canRecordVideo:        _activeCamera !== null ? _activeCamera.capturesVideo : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface.capturesVideo : ((typeof companyPayload !== "undefined" && companyPayload) ? companyPayload.capturesVideo : QGroundControl.videoManager.decoding))

    // Focal Length, f-number & Magnetometer Telemetry for Video HUD
    readonly property real   focalLengthMm:         (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.focalLength > 0.1) ? CompanyPayloadInterface.focalLength : (!isNaN(zoomLevel) ? (4.8 * zoomLevel) : 4.8)
    readonly property string focalLengthStr:        focalLengthMm.toFixed(1) + " mm"
    readonly property string fNumberStr:            "f/2.8"
    readonly property bool   hasMag:                (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) ? CompanyCsvLogger.hasMag : false
    readonly property real   magX:                  (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) ? CompanyCsvLogger.lastMagX : 0.0
    readonly property real   magY:                  (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) ? CompanyCsvLogger.lastMagY : 0.0
    readonly property real   magZ:                  (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) ? CompanyCsvLogger.lastMagZ : 0.0
    readonly property string magStr:                hasMag ? (magX.toFixed(0) + ", " + magY.toFixed(0) + ", " + magZ.toFixed(0) + " mG") : "N/A"

    // ========================================================================
    // 10C. High Wind Failsafe & Auto-RTL Monitoring
    // ========================================================================
    readonly property real   windSpeedMs:           (hasVehicle && activeVehicle.wind && activeVehicle.wind.speed && !isNaN(activeVehicle.wind.speed.rawValue)) ? activeVehicle.wind.speed.rawValue : NaN
    readonly property bool   hasWindData:           !isNaN(windSpeedMs) && windSpeedMs >= 0.0
    readonly property string windSpeedStr:          hasWindData ? (windSpeedMs.toFixed(1) + " m/s") : "0.0 m/s"
    readonly property real   highWindThresholdMs:   CompanyNetworkSettings.highWindLimitMs
    readonly property bool   highWindAutoRtlEnabled: CompanyNetworkSettings.highWindRtlEnabled
    property bool            _highWindRtlTriggered: false
    readonly property bool   isHighWind:            hasWindData && windSpeedMs >= highWindThresholdMs

    onIsHighWindChanged: {
        if (isHighWind) {
            if (highWindAutoRtlEnabled && CrewStation.flightAllowed && hasVehicle && isAirborne && !_highWindRtlTriggered) {
                _highWindRtlTriggered = true
                addCustomMessage(qsTr("HIGH WIND FAILSAFE (%1 >= %2 m/s) — Triggering Auto-RTL").arg(windSpeedMs.toFixed(1)).arg(highWindThresholdMs.toFixed(0)), "ERROR")
                if (activeVehicle) {
                    activeVehicle.guidedModeRTL(false)
                }
            } else {
                addCustomMessage(qsTr("High wind warning: %1 (threshold %2 m/s)").arg(windSpeedStr).arg(highWindThresholdMs.toFixed(0)), "WARNING")
            }
        } else {
            _highWindRtlTriggered = false
        }
    }

    // ========================================================================
    // 10B. Laser Rangefinder (LRF) Telemetry
    // ========================================================================
    readonly property var    _distSensors:          (hasVehicle && activeVehicle.distanceSensors) ? activeVehicle.distanceSensors : null
    readonly property real   _mavlinkLrfDist: {
        if (!_distSensors) return NaN
        if (_distSensors.rotationNone && !isNaN(_distSensors.rotationNone.rawValue) && _distSensors.rotationNone.rawValue > 0.05) {
            return _distSensors.rotationNone.rawValue
        }
        return NaN
    }
    // Points straight down from the drone, so it says nothing about how far the camera's target is
    readonly property real   heightSensorM:         (_distSensors && _distSensors.rotationPitch270 && _distSensors.rotationPitch270.rawValue > 0.05) ? _distSensors.rotationPitch270.rawValue : NaN
    readonly property bool   isMavlinkLrf:          !isNaN(_mavlinkLrfDist)
    readonly property real   lrfDistance:           isMavlinkLrf ? _mavlinkLrfDist : ((typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.lrfValid) ? CompanyPayloadInterface.lrfDistance : NaN)
    readonly property bool   hasLrfDistance:        !isNaN(lrfDistance) && lrfDistance > 0.01
    readonly property string lrfDistanceStr:        hasLrfDistance ? (lrfDistance.toFixed(1) + " m") : "N/A"

    // ========================================================================
    // 10D. VIO Camera Target Geolocation (LRF Slant-Range + AGL Ray Projection)
    // ========================================================================
    readonly property real   targetWorldAzimuthDeg: ((heading || 0) + (gimbalBodyYaw || 0) + 360.0) % 360.0
    readonly property real   _targetPitchAbsDeg:    Math.min(89.5, Math.max(0.0, Math.abs(gimbalPitch || 0)))
    readonly property real   _targetPitchRad:       _targetPitchAbsDeg * Math.PI / 180.0
    readonly property string targetGeoSource:       hasLrfDistance ? "LRF" : ((gimbalPitch < -5.0 && altitudeRelative > 1.0) ? "AGL" : "NONE")
    // Near the horizon a small angle error moves the target by kilometres
    readonly property real   maxTargetDistM:        5000.0
    readonly property real   targetGroundDistM: {
        if (hasLrfDistance) {
            return Math.min(3000.0, Math.max(0.5, lrfDistance * Math.cos(_targetPitchRad)))
        }
        if (gimbalPitch < -5.0 && !isNaN(altitudeRelative) && altitudeRelative > 1.0) {
            var distance = altitudeRelative / Math.tan(_targetPitchRad)
            return distance > maxTargetDistM ? NaN : Math.max(0.5, distance)
        }
        return NaN
    }
    readonly property var targetGeoCoord: {
        if (!hasVehicle || !activeVehicle.coordinate || !activeVehicle.coordinate.isValid) {
            return QtPositioning.coordinate()
        }
        if (isNaN(targetGroundDistM) || targetGroundDistM <= 0.1) {
            return QtPositioning.coordinate()
        }
        var projected = activeVehicle.coordinate.atDistanceAndAzimuth(targetGroundDistM, targetWorldAzimuthDeg)
        var droneAmsl = !isNaN(altitudeAMSL) ? altitudeAMSL : 0.0
        var targetAlt = hasLrfDistance
            ? (droneAmsl - lrfDistance * Math.sin(_targetPitchRad))
            : (droneAmsl - (!isNaN(altitudeRelative) ? altitudeRelative : 0.0))
        return QtPositioning.coordinate(projected.latitude, projected.longitude, targetAlt)
    }
    readonly property bool   targetGeoValid:        targetGeoCoord.isValid && (Math.abs(targetGeoCoord.latitude) > 0.00001 || Math.abs(targetGeoCoord.longitude) > 0.00001)
    readonly property string targetAltStr:          targetGeoValid ? (targetGeoCoord.altitude.toFixed(1) + " m") : "--"

    readonly property string locationProblem: {
        if (!hasVehicle) return qsTr("No drone connected")
        if (!hasValidCoord) return qsTr("Waiting for GPS (%1)").arg(gpsCountStr)
        return ""
    }
    readonly property string targetLocationProblem: {
        if (locationProblem !== "") return locationProblem
        if (targetGeoValid) return ""
        if (altitudeRelative <= 1.0) return qsTr("Drone is on the ground")
        if (!(gimbalPitch < -5.0)) return qsTr("Point the camera down")
        return qsTr("Too far away")
    }

    property alias cameraFootprintEnabled: mapOverlaySettings.cameraFootprintEnabled

    Settings {
        id: mapOverlaySettings
        category: "Company_MapOverlays"
        property bool cameraFootprintEnabled: true
    }

    // Ground the camera sees: far left, far right, near right, near left. Empty when none, switched off, or its angle is unknown.
    readonly property var cameraFootprint: {
        // The locator reads these itself, so name them here to follow their changes
        void [gimbalPitch, gimbalRoll, gimbalBodyYaw, heading, altitudeRelative]
        if (!cameraFootprintEnabled || !hasVehicle || !hasValidCoord || !coordinate.isValid) return []
        return TargetLocator.footprint(irShown ? effectiveThermalHfov : effectiveRgbHfov,
                                       irShown ? effectiveThermalVfov : effectiveRgbVfov,
                                       hasLrfDistance ? lrfDistance : NaN)
    }

    // In the coordinate system chosen in the settings
    function positionText(latitude, longitude, decimals) {
        return CoordinateDisplay.format(CoordinateDisplay.system, Number(latitude), Number(longitude), decimals)
    }
    // Empty for latitude and longitude, and outside the grid
    function gridPosition(latitude, longitude) {
        return CoordinateDisplay.toGrid(CoordinateDisplay.system, latitude, longitude)
    }

    // In the units chosen in the settings
    function heightText(meters) {
        return QGroundControl.unitsConversion.metersToAppSettingsVerticalDistanceUnits(meters).toFixed(0) + " "
            + QGroundControl.unitsConversion.appSettingsVerticalDistanceUnitsString
    }
    function distanceText(meters) {
        return QGroundControl.unitsConversion.metersToAppSettingsHorizontalDistanceUnits(meters).toFixed(0) + " "
            + QGroundControl.unitsConversion.appSettingsHorizontalDistanceUnitsString
    }

    property var    pinnedTargetCoord: QtPositioning.coordinate()
    property string _pinnedTargetSource: ""
    readonly property string pinnedTargetLabel: pinnedTargetCoord && pinnedTargetCoord.isValid
        ? positionText(pinnedTargetCoord.latitude, pinnedTargetCoord.longitude, 6) + " (" + _pinnedTargetSource + ")" : ""

    function pinCurrentTarget() {
        if (!targetGeoValid) {
            return false
        }
        _pinTarget(targetGeoCoord, targetGeoSource)
        return true
    }

    // The locator uses the laser only when the camera looks far enough down
    readonly property bool locatesWithLaser: hasLrfDistance && gimbalPitch <= -5.0

    // Direction relative to the camera axis, as tangents. Returns the location, or null if there is none.
    function locateToward(right, down) {
        var found = TargetLocator.locate(right, down, hasLrfDistance ? lrfDistance : NaN)
        return found.latitude === undefined ? null : found
    }

    // The same, and marks it on the map
    function pinTargetToward(right, down) {
        var found = locateToward(right, down)
        if (!found) {
            return null
        }
        _pinTarget(QtPositioning.coordinate(found.latitude, found.longitude, found.altitude),
                   locatesWithLaser ? "LRF" : "AGL")
        return found
    }

    function _pinTarget(coord, source) {
        _pinnedTargetSource = source
        pinnedTargetCoord = QtPositioning.coordinate(coord.latitude, coord.longitude, coord.altitude)
        _pinFromPayloadPilot = false
        CrewStation.sharePin(pinnedTargetCoord)
        addCustomMessage(qsTr("Target pinned [%1]: %2 @ %3").arg(source).arg(positionText(coord.latitude, coord.longitude, 6)).arg(coord.altitude.toFixed(1) + " m"), "INFO")
        if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) {
            CompanyCsvLogger.logSnapshotEvent(
                "TARGET_PIN_" + source,
                coord.latitude,
                coord.longitude,
                coord.altitude,
                0.0,
                isNaN(pitch) ? 0.0 : pitch,
                isNaN(roll) ? 0.0 : roll,
                isNaN(heading) ? 0.0 : heading,
                gimbalPitch,
                gimbalRoll,
                gimbalYaw,
                hasRgbHfov ? rgbHfov : 0.0
            )
        }
    }

    property bool _pinFromPayloadPilot: false

    Connections {
        target: CrewStation
        function onPinReceived(coordinate) {
            root._pinFromPayloadPilot = true
            root._pinnedTargetSource = qsTr("PAYLOAD PILOT")
            root.pinnedTargetCoord = coordinate
            root.addCustomMessage(qsTr("Target pinned by the payload pilot: %1")
                .arg(root.positionText(coordinate.latitude, coordinate.longitude, 6)), "INFO")
        }
        function onPinCleared() {
            if (root._pinFromPayloadPilot) root.clearPinnedTarget()
        }
        function onNotice(text, warning) {
            root.addCustomMessage(text, warning ? "WARNING" : "INFO")
            root.say(text)
        }
    }

    function clearPinnedTarget() {
        CrewStation.clearPin()
        pinnedTargetCoord = QtPositioning.coordinate()
    }

    // ========================================================================
    // 11. Authoritative Time Reference
    // ========================================================================
    // Synchronized to drone GPS epoch via MAVLink SYSTEM_TIME & GPS_RAW_INT.
    // Runs on from the last message without contact. Local GCS UTC only until the first one.
    readonly property bool   hasDroneGpsTime:       (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger !== null) ? CompanyCsvLogger.hasDroneGpsTime : false
    // "DRONE", "DRONE (held)" without contact, or "PC"
    readonly property string timeSource:            (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger !== null) ? CompanyCsvLogger.timeSource : "PC"
    readonly property real   currentDroneTimeMs:    (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger !== null) ? CompanyCsvLogger.currentDroneTimeMs : Date.now()
    readonly property string droneTimestampHmsMs:   (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger !== null) ? CompanyCsvLogger.formattedHmsMs : ""
    readonly property string droneTimestampFull:    (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger !== null) ? CompanyCsvLogger.droneUtcTimestamp : ""

    // Live millisecond-interpolated UTC epoch (avoids stale cached property between 1 Hz MAVLink SYSTEM_TIME packets)
    function getCurrentDroneTimeMs() {
        if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger !== null && typeof CompanyCsvLogger.liveDroneTimeMs === "function") {
            return CompanyCsvLogger.liveDroneTimeMs()
        }
        return Date.now()
    }

    // ========================================================================
    // 12. Voice & Audio Annunciator (Speech Synthesis)
    // ========================================================================
    property bool voiceMuted: (QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings && QGroundControl.settingsManager.appSettings.audioMuted) ? QGroundControl.settingsManager.appSettings.audioMuted.rawValue : false

    function toggleVoiceMute() {
        if (QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings && QGroundControl.settingsManager.appSettings.audioMuted) {
            var newVal = !QGroundControl.settingsManager.appSettings.audioMuted.rawValue
            QGroundControl.settingsManager.appSettings.audioMuted.rawValue = newVal
            voiceMuted = newVal
        } else {
            voiceMuted = !voiceMuted
        }
    }

    function say(text) {
        if (voiceMuted) return
        if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.say) {
            CompanyPayloadInterface.say(text)
        }
    }

    // Startup settling timer to avoid spurious announcements during application launch
    property bool _systemInitialized: false
    Timer {
        id: startupTimer
        interval: 3500
        running: true
        repeat: false
        onTriggered: root._systemInitialized = true
    }

    // 1. Armed State Announcements
    property bool _prevArmed: false
    onArmedChanged: {
        if (_systemInitialized && hasVehicle) {
            if (armed && !_prevArmed) {
                say("Vehicle armed")
            } else if (!armed && _prevArmed) {
                say("Vehicle disarmed")
            }
        }
        _prevArmed = armed
    }

    // 2. Flight Mode Announcements
    property string _prevFlightMode: ""
    onFlightModeChanged: {
        if (_systemInitialized && hasVehicle && flightMode !== "" && flightMode !== _prevFlightMode) {
            say("Flight mode, " + flightMode)
        }
        _prevFlightMode = flightMode
    }

    // 3. Battery Percentage Threshold Announcements
    property int _lastAnnouncedBatThresh: 100
    onBatteryPercentChanged: {
        if (!_systemInitialized || !hasBattery || isNaN(batteryPercent)) return
        if (batteryPercent <= 10 && _lastAnnouncedBatThresh > 10) {
            _lastAnnouncedBatThresh = 10
            say("Emergency, battery 10 percent, land immediately")
        } else if (batteryPercent <= 15 && _lastAnnouncedBatThresh > 15) {
            _lastAnnouncedBatThresh = 15
            say("Alert, battery critical, 15 percent")
        } else if (batteryPercent <= 25 && _lastAnnouncedBatThresh > 25) {
            _lastAnnouncedBatThresh = 25
            say("Warning, battery 25 percent")
        } else if (batteryPercent > 30) {
            _lastAnnouncedBatThresh = 100
        }
    }

    // 4. Battery Endurance Time Remaining Announcements
    property int _lastAnnouncedEnduranceThresh: 9999
    onBatteryTimeRemainingSecChanged: {
        if (!_systemInitialized || !hasBatteryTimeRemaining || isNaN(batteryTimeRemainingSec)) return
        if (batteryTimeRemainingSec <= 120 && _lastAnnouncedEnduranceThresh > 120) {
            _lastAnnouncedEnduranceThresh = 120
            say("Alert, 2 minutes flight time remaining")
        } else if (batteryTimeRemainingSec <= 300 && _lastAnnouncedEnduranceThresh > 300) {
            _lastAnnouncedEnduranceThresh = 300
            say("Warning, 5 minutes flight time remaining")
        } else if (batteryTimeRemainingSec > 360) {
            _lastAnnouncedEnduranceThresh = 9999
        }
    }

    // 5. GPS 3D Fix & RTK Acquisition Announcements
    property int _prevGpsLock: 0
    onGpsLockChanged: {
        if (_systemInitialized && hasVehicle) {
            if (gpsLock === 6 && _prevGpsLock !== 6) {
                say("RTK Fixed lock acquired, sub-centimeter precision")
            } else if (gpsLock === 5 && _prevGpsLock < 5) {
                say("RTK Float precision active")
            } else if (gpsLock >= 3 && _prevGpsLock < 3) {
                say("GPS 3D Fix acquired, " + gpsSatellites + " satellites")
            }
        }
        _prevGpsLock = gpsLock
    }

    // 6. Telemetry Link Lost / Restored Announcements
    property bool _prevCommLost: false
    onCommunicationLostChanged: {
        if (_systemInitialized && hasVehicle) {
            if (communicationLost && !_prevCommLost) {
                say("Warning, telemetry link lost")
            } else if (!communicationLost && _prevCommLost) {
                say("Telemetry link restored")
            }
        }
        _prevCommLost = communicationLost
    }

    // ========================================================================
    // 12. Warning Messages & System StatusText Alerts
    // ========================================================================
    readonly property bool   messageTypeWarning:    hasVehicle && activeVehicle.messageTypeWarning
    readonly property bool   messageTypeError:      hasVehicle && activeVehicle.messageTypeError
    readonly property bool   messageTypeNormal:     hasVehicle && activeVehicle.messageTypeNormal
    readonly property string formattedMessages:     hasVehicle ? activeVehicle.formattedMessages : ""

    property string latestWarningText: ""
    property string latestWarningSeverity: "" // "ERROR", "WARNING", "INFO"
    property int warningCount: 0
    property int errorCount: 0
    property var messageHistory: []

    signal customMessageAdded(string text, string severity)

    function addCustomMessage(text, severity) {
        var clean = String(text || "").trim()
        if (clean.length === 0) return
        var sev = severity ? String(severity).toUpperCase() : "INFO"
        if (sev !== "ERROR" && sev !== "WARNING" && sev !== "INFO") sev = "INFO"

        latestWarningText = clean
        latestWarningSeverity = sev
        if (sev === "ERROR") {
            errorCount++
        } else if (sev === "WARNING") {
            warningCount++
        }

        var list = messageHistory.slice(0, 49)
        list.unshift({
            text: clean,
            timestamp: Qt.formatDateTime(new Date(), "hh:mm:ss"),
            severity: sev
        })
        messageHistory = list
        customMessageAdded(clean, sev)
    }

    function resetMessages() {
        if (hasVehicle && activeVehicle.resetAllMessages) {
            activeVehicle.resetAllMessages()
        }
        warningCount = 0
        errorCount = 0
        messageHistory = []
        latestWarningText = ""
        latestWarningSeverity = ""
    }

    onActiveVehicleChanged: {
        if (activeVehicle && activeVehicle.formattedMessages && activeVehicle.formattedMessages !== "" && messageHistory.length === 0) {
            var lines = activeVehicle.formattedMessages.replace(/<[^>]*>/g, "\n").split("\n")
            var seeded = []
            for (var i = lines.length - 1; i >= 0 && seeded.length < 50; i--) {
                var ln = lines[i].trim()
                if (ln.length > 0) {
                    seeded.push({
                        text: ln,
                        timestamp: Qt.formatDateTime(new Date(), "hh:mm:ss"),
                        severity: "INFO"
                    })
                }
            }
            if (seeded.length > 0) {
                messageHistory = seeded
            }
        }
    }

    Connections {
        target: root.activeVehicle
        ignoreUnknownSignals: true
        function onNewFormattedMessage(formattedMessage) {
            var plain = formattedMessage.replace(/<[^>]*>/g, "").trim()
            if (plain.length > 0) {
                var sev = "INFO"
                if (root.activeVehicle && root.activeVehicle.messageTypeError) {
                    sev = "ERROR"
                } else if (root.activeVehicle && root.activeVehicle.messageTypeWarning) {
                    sev = "WARNING"
                }
                root.addCustomMessage(plain, sev)
            }
        }
    }
}
