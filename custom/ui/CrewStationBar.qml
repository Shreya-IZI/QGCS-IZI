pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QGroundControl.Controls
import Company.UI

/// Shows who has the camera when a separate payload pilot is used, and hands it over.
Rectangle {
    id: root

    readonly property bool pilot: CrewStation.role === CrewStation.Pilot
    readonly property bool payload: CrewStation.role === CrewStation.Payload
    readonly property bool asked: pilot && CrewStation.requestPending

    visible: pilot || payload
    implicitWidth: row.implicitWidth + 20
    implicitHeight: 36
    radius: 18
    color: CompanyTheme.bgOverlayDark
    border.width: 1
    border.color: asked ? CompanyTheme.warning : (CrewStation.connected ? CompanyTheme.success : CompanyTheme.borderCard)

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 8

        Rectangle {
            implicitWidth: 8
            implicitHeight: 8
            radius: 4
            color: root.asked ? CompanyTheme.warning : (CrewStation.connected ? CompanyTheme.success : CompanyTheme.textMuted)
        }

        ColumnLayout {
            spacing: 0

            Text {
                text: root.pilot ? qsTr("PILOT STATION") : qsTr("PAYLOAD STATION - CANNOT FLY")
                color: CompanyTheme.textSecondary
                font.family: ScreenTools.normalFontFamily
                font.pointSize: 6.5
                font.weight: Font.Bold
            }
            Text {
                objectName: "crewStatus"
                text: {
                    if (CrewStation.error !== "") return qsTr("Check the crew station settings")
                    if (!CrewStation.connected) return root.pilot ? qsTr("No payload pilot. You have the camera") : qsTr("Pilot's station not connected")
                    if (root.asked) return qsTr("Payload pilot asks for the camera")
                    if (root.pilot) return CrewStation.cameraAllowed ? qsTr("You have the camera") : qsTr("Payload pilot has the camera")
                    if (CrewStation.cameraAllowed) return qsTr("You have the camera")
                    return CrewStation.requestPending ? qsTr("Waiting for the pilot…") : qsTr("Pilot has the camera")
                }
                color: CompanyTheme.textPrimary
                font.family: ScreenTools.normalFontFamily
                font.pointSize: CompanyTheme.fontTiny
                font.weight: Font.DemiBold
            }
        }

        ReadingsButton {
            visible: root.asked
            label: qsTr("Give")
            selected: true
            onClicked: CrewStation.giveCamera()
        }
        ReadingsButton {
            visible: root.asked
            label: qsTr("Not now")
            onClicked: CrewStation.declineCamera()
        }
        ReadingsButton {
            visible: root.pilot && !CrewStation.cameraAllowed
            label: qsTr("Take back")
            selected: true
            onClicked: CrewStation.takeCamera()
        }
        ReadingsButton {
            visible: root.payload && CrewStation.connected && !CrewStation.cameraAllowed && !CrewStation.requestPending
            label: qsTr("Request camera")
            selected: true
            onClicked: CrewStation.requestCamera()
        }
        ReadingsButton {
            visible: root.payload && (CrewStation.cameraAllowed || CrewStation.requestPending)
            label: CrewStation.cameraAllowed ? qsTr("Release") : qsTr("Cancel")
            onClicked: CrewStation.releaseCamera()
        }
    }
}
