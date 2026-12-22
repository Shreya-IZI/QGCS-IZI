import QtQuick
import Company.UI

// On/off switch: grey track when off, IZI red when on. Emits toggled(); the owner decides what checked binds to.
Item {
    id: root

    property bool checked: false
    signal toggled()

    implicitWidth: 32
    implicitHeight: 18
    opacity: enabled ? 1 : 0.4

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.checked ? SettingsStyle.accent : SettingsStyle.bgSelected
        Behavior on color { ColorAnimation { duration: 120 } }

        Rectangle {
            width: parent.height - 4
            height: width
            radius: width / 2
            y: 2
            x: root.checked ? parent.width - width - 2 : 2
            color: root.checked ? "#FFFFFF" : "#8A939D"
            Behavior on x { NumberAnimation { duration: 120 } }
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.margins: -4
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
