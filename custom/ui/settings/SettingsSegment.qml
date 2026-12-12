import QtQuick
import QtQuick.Layouts
import Company.UI

// Segmented selector. model: array of { label, value }; the selected option is a raised neutral chip.
Rectangle {
    id: root

    property var model: []
    property var currentValue
    signal selected(var value)

    implicitWidth: segRow.implicitWidth + 6
    implicitHeight: 32
    radius: 8
    color: SettingsStyle.bgInput
    border.width: 1
    border.color: SettingsStyle.border

    RowLayout {
        id: segRow
        anchors.fill: parent
        anchors.margins: 3
        spacing: 2

        Repeater {
            model: root.model

            delegate: Rectangle {
                id: option
                required property var modelData
                readonly property bool isOn: root.currentValue === option.modelData.value

                Layout.fillHeight: true
                Layout.preferredWidth: optText.implicitWidth + 24
                radius: 6
                color: isOn ? SettingsStyle.bgSelected : "transparent"

                Text {
                    id: optText
                    anchors.centerIn: parent
                    text: option.modelData.label
                    color: option.isOn ? SettingsStyle.textPrimary : (optMouse.containsMouse ? SettingsStyle.textSecondary : SettingsStyle.textMuted)
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

                MouseArea {
                    id: optMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selected(option.modelData.value)
                }
            }
        }
    }
}
