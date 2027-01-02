import QtQuick
import QGroundControl.Controls
import Company.UI

Rectangle {
    id: root

    required property string label
    property bool selected: false

    signal clicked()

    implicitWidth: buttonText.implicitWidth + 18
    implicitHeight: 28
    radius: CompanyTheme.radiusMd
    color: selected ? CompanyTheme.primary : (buttonMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardElevated)

    Text {
        id: buttonText
        anchors.centerIn: parent
        width: Math.min(implicitWidth, root.width - 8)
        text: root.label
        color: root.selected ? CompanyTheme.textLight : CompanyTheme.textPrimary
        font.family: ScreenTools.normalFontFamily
        font.pointSize: CompanyTheme.fontTiny
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }

    MouseArea {
        id: buttonMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
