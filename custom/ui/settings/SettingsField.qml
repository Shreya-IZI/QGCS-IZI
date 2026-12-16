import QtQuick
import QtQuick.Layouts
import Company.UI

// Labelled text input. `value` is what to show (live or staged); edits are reported through edited(text).
// The text is re-read from `value` whenever `revision` changes, so Cancel restores the saved value.
ColumnLayout {
    id: root

    property string label: ""
    property string value: ""
    property int revision: 0
    property string placeholder: ""
    property string errorText: ""          // shown next to the label when non-empty
    property bool mono: true
    property bool fieldEnabled: true
    property alias input: textInput
    readonly property string text: textInput.text

    signal edited(string text)

    spacing: 6

    onValueChanged: textInput.text = value
    onRevisionChanged: textInput.text = value
    Component.onCompleted: textInput.text = value

    RowLayout {
        spacing: 6
        visible: root.label !== ""

        Text {
            text: root.label
            color: SettingsStyle.textSecondary
            font.family: SettingsStyle.fontUi
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        Text {
            text: root.errorText
            visible: root.errorText !== ""
            color: SettingsStyle.statusError
            font.family: SettingsStyle.fontUi
            font.pixelSize: 10
            font.weight: Font.DemiBold
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 36
        radius: SettingsStyle.radiusControl
        color: SettingsStyle.bgInput
        opacity: root.fieldEnabled ? 1 : 0.4
        border.width: 1
        border.color: root.errorText !== "" ? Qt.rgba(SettingsStyle.statusError.r, SettingsStyle.statusError.g, SettingsStyle.statusError.b, 0.6)
                                            : (textInput.activeFocus ? Qt.rgba(SettingsStyle.accent.r, SettingsStyle.accent.g, SettingsStyle.accent.b, 0.6) : SettingsStyle.borderStrong)

        TextInput {
            id: textInput
            anchors.fill: parent
            anchors.leftMargin: 11
            anchors.rightMargin: 11
            verticalAlignment: TextInput.AlignVCenter
            color: SettingsStyle.textPrimary
            selectionColor: SettingsStyle.accent
            font.family: root.mono ? SettingsStyle.fontMono : SettingsStyle.fontUi
            font.pixelSize: 13
            selectByMouse: true
            clip: true
            enabled: root.fieldEnabled
            onTextEdited: root.edited(text)

            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: root.placeholder
                visible: textInput.text === "" && root.placeholder !== ""
                color: SettingsStyle.textMuted
                font: textInput.font
            }
        }
    }
}
