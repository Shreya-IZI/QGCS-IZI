pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

/// Recent gimbal movements and field-of-view changes, newest first. The telemetry CSV keeps the full history.
ColumnLayout {
    id: root

    readonly property int maxEntries: 200
    readonly property real minGimbalChangeDeg: 0.5
    readonly property real minFovChangeDeg: 0.1

    readonly property bool _gimbalLive: CompanyTelemetry._activeGimbal !== null || CompanyTelemetry.payloadGimbalAvailable
    readonly property bool _fovLive: CompanyTelemetry._hasRealPayload && CompanyTelemetry._payloadIface.cameraConnected
                                     && CompanyTelemetry._payloadIface.fov > 0.1

    property bool _showFov: false
    property var _lastGimbal: null
    property var _lastFov: null

    function _timeText() {
        return new Date(CompanyTelemetry.getCurrentDroneTimeMs()).toISOString().substring(11, 19)
    }

    function _add(model, values) {
        model.insert(0, { time: _timeText(), first: values[0], second: values[1], third: values[2] })
        if (model.count > maxEntries) {
            model.remove(maxEntries, model.count - maxEntries)
        }
    }

    function _sampleGimbal() {
        var now = { pitch: CompanyTelemetry.gimbalPitch, yaw: CompanyTelemetry.gimbalBodyYaw, roll: CompanyTelemetry.gimbalRoll }
        if (isNaN(now.pitch) || isNaN(now.yaw) || isNaN(now.roll)) {
            return
        }
        if (_lastGimbal !== null
                && Math.abs(now.pitch - _lastGimbal.pitch) < minGimbalChangeDeg
                && Math.abs(now.yaw - _lastGimbal.yaw) < minGimbalChangeDeg
                && Math.abs(now.roll - _lastGimbal.roll) < minGimbalChangeDeg) {
            return
        }
        _lastGimbal = now
        _add(gimbalModel, [now.pitch.toFixed(1) + "°", now.yaw.toFixed(1) + "°", now.roll.toFixed(1) + "°"])
    }

    function _sampleFov() {
        var ir = CompanyTelemetry.irShown
        var hfov = CompanyTelemetry.shownHfov
        if (_lastFov !== null && _lastFov.ir === ir && Math.abs(hfov - _lastFov.hfov) < minFovChangeDeg) {
            return
        }
        _lastFov = { ir: ir, hfov: hfov }
        var vfov = ir ? CompanyTelemetry.effectiveThermalVfov : CompanyTelemetry.effectiveRgbVfov
        _add(fovModel, [ir ? qsTr("IR") : qsTr("Day"), hfov.toFixed(1) + "×" + vfov.toFixed(1) + "°", CompanyTelemetry.zoomLevelStr])
    }

    Layout.fillWidth: true
    spacing: 4

    ListModel { id: gimbalModel }
    ListModel { id: fovModel }

    Timer {
        interval: 500
        repeat: true
        running: root._gimbalLive || root._fovLive
        onTriggered: {
            if (root._gimbalLive) {
                root._sampleGimbal()
            }
            if (root._fovLive) {
                root._sampleFov()
            }
        }
    }

    component LogRow: RowLayout {
        id: logRow
        required property var cells
        property color textColor: CompanyTheme.textPrimary
        property real pointSize: CompanyTheme.fontTiny

        spacing: 4

        Repeater {
            model: logRow.cells
            delegate: Text {
                required property string modelData
                required property int index
                Layout.fillWidth: true
                // The field-of-view column holds two numbers
                Layout.preferredWidth: (root._showFov && index === 2) ? 100 : 60
                text: modelData
                color: logRow.textColor
                font.pointSize: logRow.pointSize
                font.family: ScreenTools.normalFontFamily
                elide: Text.ElideRight
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        spacing: 6

        ReadingsButton {
            label: qsTr("Gimbal log")
            selected: !root._showFov
            onClicked: root._showFov = false
        }

        ReadingsButton {
            label: qsTr("FOV log")
            selected: root._showFov
            onClicked: root._showFov = true
        }

        Item { Layout.fillWidth: true }

        ReadingsButton {
            label: qsTr("Saved files")
            onClicked: CompanyCsvLogger.openLogFolder()
        }
    }

    LogRow {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.rightMargin: 10
        cells: root._showFov ? [qsTr("Time"), qsTr("Camera"), qsTr("View W×H"), qsTr("Zoom")]
                             : [qsTr("Time"), qsTr("Pitch"), qsTr("Yaw"), qsTr("Roll")]
        textColor: CompanyTheme.textSecondary
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 132
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgInput

        ListView {
            id: logList
            anchors.fill: parent
            anchors.margins: 6
            clip: true
            spacing: 3
            boundsBehavior: Flickable.StopAtBounds
            model: root._showFov ? fovModel : gimbalModel
            ScrollBar.vertical: ScrollBar { width: 5 }

            delegate: LogRow {
                required property string time
                required property string first
                required property string second
                required property string third
                width: ListView.view.width - 4
                cells: [time, first, second, third]
            }
        }

        Text {
            anchors.centerIn: parent
            visible: logList.count === 0
            text: root._showFov ? qsTr("No field of view reported yet") : qsTr("No gimbal movement reported yet")
            color: CompanyTheme.textMuted
            font.family: ScreenTools.normalFontFamily
            font.pointSize: CompanyTheme.fontTiny
        }
    }
}
