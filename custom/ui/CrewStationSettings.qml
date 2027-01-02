pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Layouts
import QGroundControl
import Company.UI

/// Role of this computer when a second operator runs the camera
ColumnLayout {
    id: root

    property int _newRole: -1
    property string _problem: ""
    readonly property var _mavlink: QGroundControl.settingsManager.mavlinkSettings
    readonly property var _roles: [
        { role: CrewStation.Combined, title: qsTr("Pilot and payload"),
          text: qsTr("One operator does everything.") },
        { role: CrewStation.Pilot, title: qsTr("Pilot"),
          text: qsTr("Flies the drone. Can hand the camera to a payload pilot and take it back at any time.") },
        { role: CrewStation.Payload, title: qsTr("Payload pilot"),
          text: qsTr("Runs the camera when the pilot allows it. Cannot fly or change the drone.") }
    ]

    spacing: 12

    component Info: Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: SettingsStyle.textSecondary
        font.family: SettingsStyle.fontUi
        font.pixelSize: 11
    }

    Repeater {
        model: root._roles
        delegate: Rectangle {
            id: roleRow
            required property var modelData
            readonly property bool current: CrewStation.role === modelData.role

            Layout.fillWidth: true
            implicitHeight: 52
            radius: 8
            color: roleMouse.containsMouse && !current ? SettingsStyle.bgElevated : SettingsStyle.bgInput
            border.width: 1
            border.color: current ? SettingsStyle.accent : SettingsStyle.border

            Column {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 14
                spacing: 3
                Text {
                    text: roleRow.modelData.title + (roleRow.current ? "  ·  " + qsTr("this computer") : "")
                    color: SettingsStyle.textPrimary
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    text: roleRow.modelData.text
                    elide: Text.ElideRight
                    color: SettingsStyle.textSecondary
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: 11
                }
            }
            MouseArea {
                id: roleMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root._problem = ""
                    root._newRole = roleRow.current ? -1 : roleRow.modelData.role
                }
            }
        }
    }

    RowLayout {
        visible: root._newRole >= 0
        Layout.fillWidth: true
        spacing: 8
        Info {
            color: SettingsStyle.textPrimary
            text: root._newRole === CrewStation.Payload
                  ? qsTr("Make this computer the payload station? It will no longer be able to fly the drone.")
                  : root._newRole === CrewStation.Pilot ? qsTr("Make this computer the pilot's station?")
                  : qsTr("Give this computer control of both the drone and the camera? Make sure no other computer is flying.")
        }
        SettingsButton { text: qsTr("Cancel"); onClicked: root._newRole = -1 }
        SettingsButton {
            text: qsTr("Change role")
            primary: true
            onClicked: {
                root._problem = CrewStation.setRole(root._newRole)
                root._newRole = -1
            }
        }
    }

    Info {
        visible: text !== ""
        color: SettingsStyle.statusError
        text: root._problem !== "" ? root._problem : CrewStation.error
    }

    RowLayout {
        visible: CrewStation.role !== CrewStation.Combined
        Layout.fillWidth: true
        spacing: 12
        SettingsField {
            id: addressField
            visible: CrewStation.role === CrewStation.Payload
            Layout.fillWidth: true
            label: qsTr("Address of the pilot's computer")
            placeholder: "192.168.1.10"
            value: CrewStation.pilotAddress
        }
        SettingsField {
            id: portField
            Layout.preferredWidth: 110
            label: qsTr("Port (same on both)")
            value: String(CrewStation.port)
        }
        SettingsButton {
            Layout.alignment: Qt.AlignBottom
            small: false
            text: qsTr("Apply")
            primary: true
            onClicked: {
                // The pilot's station needs no address; keep whatever was entered for the other role
                var address = CrewStation.role === CrewStation.Payload ? addressField.text
                                                                       : (CrewStation.pilotAddress || "127.0.0.1")
                root._problem = CrewStation.setPilotStation(address, Number(portField.text))
                    ? "" : qsTr("Enter an address like 192.168.1.10 and a port between 1024 and 65535.")
            }
        }
    }

    RowLayout {
        visible: CrewStation.role === CrewStation.Pilot
        Layout.fillWidth: true
        spacing: 12
        SettingsField {
            id: forwardField
            Layout.fillWidth: true
            label: qsTr("Send a copy of the flight data to (address:port, optional)")
            placeholder: "192.168.1.20:14550"
            value: root._mavlink.forwardMavlink.rawValue ? root._mavlink.forwardMavlinkHostName.rawValue : ""
        }
        SettingsButton {
            Layout.alignment: Qt.AlignBottom
            small: false
            text: qsTr("Apply")
            primary: true
            onClicked: {
                var target = forwardField.text.trim()
                if (target !== "" && !/^[A-Za-z0-9.-]+:[0-9]{2,5}$/.test(target)) {
                    root._problem = qsTr("Enter an address and port like 192.168.1.20:14550.")
                    return
                }
                root._problem = ""
                if (target !== "") root._mavlink.forwardMavlinkHostName.rawValue = target
                root._mavlink.forwardMavlink.rawValue = target !== ""
            }
        }
    }
    Info {
        visible: CrewStation.role === CrewStation.Pilot
        text: qsTr("Only needed if the payload computer cannot receive the drone's data itself. Restart the app after changing the address. The mission and the drone's settings are not part of the copy.")
    }
}
