import QtQuick
import QtQuick.Layouts
import Company.UI

/// One value in the strip at the bottom of the map and camera
RowLayout {
    id: root

    required property string key
    property string zoomText: "--"

    readonly property var _names: ReadingsCatalog.value(key)
    readonly property var _source: ReadingSource { key: root.key; zoomText: root.zoomText }

    spacing: 5

    IconVector {
        visible: root._names.icon !== undefined
        name: root._names.icon || ""
        size: 13
        color: {
            if (!CompanyTelemetry.hasVehicle) return CompanyTheme.textMuted
            if (root.key === "satellites") {
                if (CompanyTelemetry.communicationLost) return CompanyTheme.textMuted
                return CompanyTelemetry.is3DFix ? CompanyTheme.success : (CompanyTelemetry.gpsLock >= 2 ? CompanyTheme.warning : CompanyTheme.danger)
            }
            if (root._source.level > 0 || root.key === "battery") return root._source.color
            return CompanyTheme.success
        }
    }
    Text { text: root._names.tag; color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
    Text {
        objectName: "stripValue"
        text: {
            var t = CompanyTelemetry
            if (t.communicationLost) return root._source.text
            if (root.key === "battery" && t.hasBattery) {
                return t.batteryPercentStr + (!isNaN(t.batteryVoltage) ? " • " + t.batteryVoltageStr : "")
                       + (t.hasBatteryConsumed ? " • " + t.batteryConsumedMahStr : "")
                       + (t.hasBatteryTimeRemaining ? " (" + t.batteryEnduranceShortStr + ")" : "")
            }
            if (root.key === "satellites" && t.hasVehicle && ["", "No Fix", "--"].indexOf(t.gpsLockString) < 0) {
                return t.gpsCountStr + " (" + t.gpsLockString + ")"
            }
            return root._source.text
        }
        color: root._source.color
        font.pointSize: CompanyTheme.fontSmall
        font.family: CompanyTheme.fontMono
        font.bold: true
    }
}
