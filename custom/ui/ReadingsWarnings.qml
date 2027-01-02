import QtQuick
import QtQuick.Layouts
import QGroundControl.Controls
import Company.UI

/// Battery, GPS and link problems whose values the operator has hidden.
RowLayout {
    id: root

    property bool batteryShown: false
    property bool gpsShown: false
    property bool linkShown: false

    readonly property var _battery: ReadingSource { key: "battery" }
    /// Also warns when the operator has removed the limits of the battery
    readonly property int _batteryLevel: Math.max(_battery.level, ReadingsCatalog.levelFor({ below: true, amber: 30, red: 15 }, _battery.number))
    readonly property var warnings: {
        var list = []
        if (!linkShown && CompanyTelemetry.communicationLost) list.push({ text: qsTr("Link lost"), severe: true })
        else if (!linkShown && CompanyTelemetry.hasVehicle && CompanyTelemetry.isSignalWeak) list.push({ text: qsTr("Weak link"), severe: false })
        if (!batteryShown && _batteryLevel > 0) list.push({ text: qsTr("Battery %1").arg(_battery.text), severe: _batteryLevel === 2 })
        if (!gpsShown && CompanyTelemetry.hasVehicle && !CompanyTelemetry.is3DFix) list.push({ text: qsTr("No GPS position"), severe: false })
        return list
    }

    visible: warnings.length > 0
    spacing: 6

    Repeater {
        model: root.warnings
        delegate: Rectangle {
            id: warning
            required property var modelData
            implicitWidth: warningText.implicitWidth + 14
            implicitHeight: 22
            radius: 11
            color: modelData.severe ? CompanyTheme.danger : CompanyTheme.warningDim
            border.width: 1
            border.color: modelData.severe ? CompanyTheme.danger : CompanyTheme.warning
            Text {
                id: warningText
                anchors.centerIn: parent
                text: warning.modelData.text
                color: warning.modelData.severe ? CompanyTheme.textLight : CompanyTheme.warning
                font.family: ScreenTools.normalFontFamily
                font.pointSize: CompanyTheme.fontTiny
                font.weight: Font.DemiBold
            }
        }
    }
}
