pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import Company.UI

/// Lets the operator pick one of the active vehicle's flight modes.
Popup {
    id: root

    width: 210
    height: Math.min(implicitHeight, (Overlay.overlay ? Overlay.overlay.height : implicitHeight) - 2 * margins)
    margins: 8
    padding: 8
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        color: CompanyTheme.bgSidebar
        radius: CompanyTheme.radiusMd
        border.color: CompanyTheme.borderCard
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 4

        Text {
            text: qsTr("SELECT FLIGHT MODE")
            color: CompanyTheme.textMuted
            font.pointSize: CompanyTheme.fontTiny
            font.bold: true
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: contentHeight
            spacing: 4
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { width: 6 }
            model: CompanyTelemetry.activeVehicle ? CompanyTelemetry.activeVehicle.flightModes : []
            delegate: Rectangle {
                required property string modelData
                readonly property bool isCurrent: modelData === CompanyTelemetry.flightMode
                width: ListView.view.width
                implicitHeight: 28
                radius: CompanyTheme.radiusSm
                color: isCurrent ? CompanyTheme.primary : (modeItemMouse.containsMouse ? CompanyTheme.bgCardElevated : CompanyTheme.bgCardSecondary)

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData
                    color: isCurrent ? CompanyTheme.textLight : CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: isCurrent
                }

                MouseArea {
                    id: modeItemMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (CompanyTelemetry.activeVehicle) {
                            CompanyTelemetry.activeVehicle.flightMode = modelData
                        }
                        root.close()
                    }
                }
            }
        }
    }
}
