pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

/// Photos for a map: switched on while planning, taken while the mission is flown.
ColumnLayout {
    id: root

    property string _problem: ""
    readonly property bool _shown: MappingController.withMission || MappingController.active
    readonly property bool _distance: MappingController.mode === MappingController.Distance
    readonly property var _units: QGroundControl.unitsConversion

    readonly property string _summary: {
        if (MappingController.active) {
            var text = qsTr("%1 photos").arg(MappingController.photoCount)
            if (MappingController.missedCount > 0) text += qsTr(", %1 missed").arg(MappingController.missedCount)
            if (!isNaN(MappingController.nextPhotoM)) text += qsTr(" · next in %1").arg(_distanceText(MappingController.nextPhotoM))
            return text
        }
        if (_distance) {
            return isNaN(MappingController.spacingM)
                ? qsTr("Starts with the mission. Spacing follows the height.")
                : qsTr("At this height: every %1, up to %2").arg(_distanceText(MappingController.spacingM)).arg(_speedText(MappingController.maxSpeedMps))
        }
        return MappingController.mode === MappingController.Time
            ? qsTr("Starts with the mission")
            : qsTr("Starts with the mission, one photo per survey photo point")
    }

    function _distanceText(meters) {
        var value = _units.metersToAppSettingsHorizontalDistanceUnits(meters)
        return value.toFixed(value < 10 ? 1 : 0) + " " + _units.appSettingsHorizontalDistanceUnitsString
    }
    function _speedText(metersPerSecond) {
        return _units.metersSecondToAppSettingsSpeedUnits(metersPerSecond).toFixed(1) + " " + _units.appSettingsSpeedUnitsString
    }

    spacing: 5

    component Label: Text {
        color: CompanyTheme.textSecondary
        font.pointSize: CompanyTheme.fontTiny
        elide: Text.ElideRight
    }

    component Stepper: RowLayout {
        id: stepper
        required property string label
        required property string value
        signal step(int direction)
        spacing: 3
        Label { Layout.fillWidth: true; text: stepper.label }
        ReadingsButton { implicitWidth: 24; implicitHeight: 24; label: "−"; onClicked: stepper.step(-1) }
        Label {
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignHCenter
            text: stepper.value
            color: CompanyTheme.textPrimary
            font.bold: true
        }
        ReadingsButton { implicitWidth: 24; implicitHeight: 24; label: "+"; onClicked: stepper.step(1) }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Label { Layout.preferredWidth: 58; text: qsTr("Photos:") }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 24
            radius: CompanyTheme.radiusSm
            border.color: root._shown ? CompanyTheme.success : CompanyTheme.borderCard
            color: root._shown ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2) : CompanyTheme.bgCard

            Text {
                anchors.centerIn: parent
                color: root._shown ? CompanyTheme.success : CompanyTheme.textSecondary
                font.bold: true
                font.pointSize: 7
                text: root._shown ? qsTr("Mapping Photos: ON") : qsTr("Mapping Photos: OFF")
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root._problem = ""
                    if (root._shown) {
                        MappingController.stop()
                        MappingController.withMission = false
                    } else {
                        MappingController.withMission = true
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root._shown
        spacing: 4
        Repeater {
            model: [ { mode: MappingController.Distance, label: qsTr("Distance") },
                     { mode: MappingController.Time, label: qsTr("Time") },
                     { mode: MappingController.Survey, label: qsTr("Survey") } ]
            delegate: ReadingsButton {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 24
                label: modelData.label
                selected: MappingController.mode === modelData.mode
                enabled: !MappingController.active
                opacity: enabled || selected ? 1 : 0.4
                onClicked: { root._problem = ""; MappingController.mode = modelData.mode }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root._shown
        spacing: 10
        Stepper {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            visible: root._distance
            label: qsTr("Overlap")
            value: MappingController.overlapPct + "%"
            onStep: direction => MappingController.overlapPct += direction * 5
        }
        Stepper {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            visible: MappingController.mode === MappingController.Time
            label: qsTr("Every")
            value: MappingController.intervalSec.toFixed(1) + " s"
            onStep: direction => MappingController.intervalSec += direction * 0.5
        }
        Stepper {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            label: qsTr("Camera")
            value: MappingController.cameraPauseSec.toFixed(1) + " s"
            onStep: direction => MappingController.cameraPauseSec += direction * 0.5

            HoverHandler { id: cameraHover }
            ToolTip.visible: cameraHover.hovered
            ToolTip.delay: 400
            ToolTip.text: qsTr("Shortest time the camera needs between two photos")
        }
    }

    Label {
        Layout.fillWidth: true
        visible: root._shown
        text: root._summary
        color: MappingController.active ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
        wrapMode: Text.WordWrap
    }

    Label {
        Layout.fillWidth: true
        visible: root._shown && text !== ""
        text: MappingController.active ? MappingController.message : root._problem
        color: MappingController.state === MappingController.Aiming ? CompanyTheme.textPrimary : CompanyTheme.warning
        font.bold: true
        wrapMode: Text.WordWrap
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root._shown
        spacing: 4
        ReadingsButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            implicitHeight: 24
            label: MappingController.active ? qsTr("Stop") : qsTr("Start now")
            selected: MappingController.active
            onClicked: {
                root._problem = ""
                if (MappingController.active) MappingController.stop()
                else root._problem = MappingController.start()
            }
        }
        ReadingsButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            implicitHeight: 24
            label: MappingController.cameraMoved ? qsTr("Point down") : qsTr("Take photo")
            onClicked: MappingController.cameraMoved ? MappingController.aimDown() : MappingController.takePhoto()
        }
    }
}
