import QtQuick
import QtQuick.Templates as T
import Company.UI

// Compact rectangular button for the Settings page: neutral by default, IZI red when primary
T.Button {
    id: root

    property bool primary: false
    property bool danger: false     // quiet text button that turns red on hover
    property bool small: true

    implicitHeight: small ? 30 : 36
    implicitWidth: Math.max(small ? 64 : 84, label.implicitWidth + (small ? 22 : 28))
    hoverEnabled: true
    opacity: enabled ? 1 : 0.38

    contentItem: Text {
        id: label
        text: root.text
        color: {
            if (root.primary) return "#FFFFFF"
            if (root.danger) return root.hovered ? SettingsStyle.statusError : SettingsStyle.textSecondary
            return SettingsStyle.textPrimary
        }
        font.family: SettingsStyle.fontUi
        font.pixelSize: root.small ? 11 : 12
        font.weight: Font.DemiBold
        font.letterSpacing: 0.2
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    background: Rectangle {
        radius: SettingsStyle.radiusControl
        color: {
            if (root.primary) return root.hovered ? SettingsStyle.accentHover : SettingsStyle.accent
            if (root.danger) return root.hovered ? Qt.rgba(SettingsStyle.statusError.r, SettingsStyle.statusError.g, SettingsStyle.statusError.b, 0.08) : "transparent"
            return root.hovered ? SettingsStyle.bgHover : SettingsStyle.bgElevated
        }
        border.width: root.danger ? 0 : 1
        border.color: root.primary ? SettingsStyle.accent : SettingsStyle.borderStrong
    }
}
