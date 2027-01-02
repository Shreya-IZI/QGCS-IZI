pragma ComponentBehavior: Bound

import QtQuick
import Company.UI

/// Shown on a map while the drone or the mission is outside the saved maps and no internet is allowed
Rectangle {
    id: root

    property var missionItems: null

    visible: OfflineMaps.warning !== ""
    implicitWidth: Math.min(notice.implicitWidth + 24, parent ? parent.width - 24 : 600)
    implicitHeight: notice.implicitHeight + 12
    radius: CompanyTheme.radiusSm
    color: CompanyTheme.bgOverlayDark
    border.width: 1
    border.color: CompanyTheme.warning

    Timer {
        interval: 5000
        repeat: true
        triggeredOnStart: true
        running: root.parent !== null && root.parent.visible
        onTriggered: OfflineMaps.check(root.missionItems)
    }

    Text {
        id: notice
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: OfflineMaps.warning
        textFormat: Text.PlainText
        color: CompanyTheme.warning
        font.pointSize: CompanyTheme.fontSmall
        font.bold: true
    }
}
