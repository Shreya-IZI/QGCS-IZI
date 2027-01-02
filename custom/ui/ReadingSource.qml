import QtQuick
import Company.UI

/// Live text and colour of one value from ReadingsCatalog.
QtObject {
    id: root

    required property string key
    /// Text of the camera's zoom, which the camera view knows
    property string zoomText: "--"

    readonly property bool _fromDrone: ["link", "gimbalPan", "gimbalTilt", "gimbalHeading", "laser", "zoom"].indexOf(key) < 0
    /// The last value received is not the present one
    readonly property bool _stale: CompanyTelemetry.communicationLost
                                   && (_fromDrone || (key === "laser" ? CompanyTelemetry.isMavlinkLrf : key.startsWith("gimbal") && !CompanyTelemetry._hasRealPayload))

    readonly property string text: {
        if (_stale) return "--"
        var t = CompanyTelemetry
        switch (key) {
        case "altitude": return t.altitudeRelativeStr
        case "altitudeAmsl": return t.altitudeAMSLStr
        case "speed": return t.groundSpeedStr
        case "airSpeed": return t.airSpeedStr
        case "climb": return t.climbRateStr
        case "heading": return t.headingStr
        case "homeDistance": return t.distToHomeStr
        case "homeDirection": return t.headingToHomeStr
        case "battery": return t.batteryPercentStr
        case "batteryVoltage": return t.batteryVoltageStr
        case "batteryCurrent": return t.batteryCurrentStr
        case "batteryUsed": return t.batteryConsumedMahStr
        case "batteryTime": return t.hasBatteryTimeRemaining ? t.batteryEnduranceShortStr : "--"
        case "gps": return t.gpsFixType
        case "satellites": return t.gpsCountStr
        case "link":
            if (!t.hasVehicle) return "--"
            if (t.communicationLost) return qsTr("Lost")
            return t.hasRadioStatus ? t.radioLrssiStr + " (" + t.linkQualityPercent + "%)" : t.linkQualityPercent + "%"
        case "gimbalPan": return t.payloadGimbalAvailable || t._activeGimbal ? t.gimbalBodyYawStr : "--"
        case "gimbalTilt": return t.payloadGimbalAvailable || t._activeGimbal ? t.gimbalPitchStr : "--"
        case "gimbalHeading": return t.payloadGimbalAvailable || t._activeGimbal ? t.gimbalYawStr : "--"
        case "targetDistance":
            if (!t.targetGeoValid) return "--"
            return t.targetGroundDistM >= 1000 ? (t.targetGroundDistM / 1000).toFixed(2) + " km" : Math.round(t.targetGroundDistM) + " m"
        case "laser": return t.hasLrfDistance ? t.lrfDistanceStr : "--"
        case "zoom": return zoomText
        }
        return "--"
    }

    /// In the units shown, except target distance which is always in metres
    readonly property real number: {
        if (_stale) return NaN
        if (key === "link") return CompanyTelemetry.hasVehicle && !CompanyTelemetry.communicationLost ? CompanyTelemetry.linkQualityPercent : NaN
        if (key === "targetDistance") return CompanyTelemetry.targetGeoValid ? CompanyTelemetry.targetGroundDistM : NaN
        if (key === "battery") return CompanyTelemetry.batteryPercent
        return parseFloat(text)
    }

    /// 0: normal, 1: amber, 2: red. The operator's limits never hide a warning the app gives itself.
    readonly property int level: {
        var t = CompanyTelemetry
        var own = 0
        if (key === "battery" && t.hasBattery) own = t.isCriticalEndurance ? 2 : (t.isLowEndurance ? 1 : 0)
        else if (key === "link") own = t.communicationLost ? 2 : (t.hasVehicle && t.isSignalWeak ? 1 : 0)
        else if (key === "gps" && t.hasVehicle) own = t.is3DFix ? 0 : 1
        return Math.max(own, ReadingsCatalog.levelFor(ReadingsLayout.limits[key], number))
    }

    readonly property color color: {
        if (level === 2) return CompanyTheme.danger
        if (level === 1) return CompanyTheme.warning
        if (key === "battery") return CompanyTelemetry.hasBattery && !_stale ? CompanyTheme.success : CompanyTheme.textMuted
        if (key === "gps" && CompanyTelemetry.is3DFix && !_stale) return CompanyTheme.success
        return CompanyTheme.textPrimary
    }
}
