// qmllint disable unqualified
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Company.UI

Rectangle {
    id: root

    required property var params
    property bool drawerOpen: false

    function _formatDuration(seconds) {
        var total = Math.max(0, Math.round(seconds))
        var mins = Math.floor(total / 60)
        var secs = total % 60
        return mins + ":" + (secs < 10 ? "0" + secs : secs)
    }

    radius: CompanyTheme.radiusSm
    color: Qt.rgba(0.04, 0.06, 0.09, 0.88)
    border.color: root.params && !root.params.isValid ? CompanyTheme.danger : (root.drawerOpen ? CompanyTheme.djiCyan : CompanyTheme.borderCard)
    border.width: 1
    implicitHeight: summaryCol.implicitHeight + 14

    ColumnLayout {
        id: summaryCol
        anchors.fill: parent
        anchors.margins: 8
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                text: qsTr("FLIGHT PARAMETERS")
                color: CompanyTheme.textPrimary
                font.pointSize: 7.5
                font.bold: true
                font.letterSpacing: 0.4
            }

            Rectangle {
                radius: 3
                color: root.params && root.params.isValid
                    ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2)
                    : Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2)
                implicitWidth: gsdLbl.implicitWidth + 10
                implicitHeight: 16
                Text {
                    id: gsdLbl
                    anchors.centerIn: parent
                    text: root.params ? (root.params.gsdCmPerPx.toFixed(2) + " cm/px") : "--"
                    color: root.params && root.params.isValid ? CompanyTheme.success : CompanyTheme.danger
                    font.pointSize: 6.5
                    font.bold: true
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                height: 22
                implicitWidth: cfgBtnTxt.implicitWidth + 16
                radius: 4
                color: cfgMouse.containsMouse ? CompanyTheme.djiBlueHover : (root.drawerOpen ? CompanyTheme.bgCard : CompanyTheme.djiBlue)
                border.color: CompanyTheme.djiCyan
                border.width: 1

                Text {
                    id: cfgBtnTxt
                    anchors.centerIn: parent
                    text: root.drawerOpen ? qsTr("Close ◂") : qsTr("Configure ▸")
                    color: "#FFFFFF"
                    font.pointSize: 7
                    font.bold: true
                }

                MouseArea {
                    id: cfgMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.drawerOpen = !root.drawerOpen
                        if (root.drawerOpen && root.params) {
                            root.params.snapshotParameters()
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: root.params ? qsTr("Trig: %1m (%2s)").arg(root.params.triggerDistanceM.toFixed(1)).arg(root.params.imageIntervalSec.toFixed(1)) : qsTr("Trig: --")
                color: CompanyTheme.textSecondary
                font.pointSize: 7
                font.family: CompanyTheme.fontMono
            }
            Text {
                Layout.fillWidth: true
                text: root.params ? qsTr("Shots: %1").arg(root.params.cameraTriggerCount) : qsTr("Shots: --")
                color: CompanyTheme.textSecondary
                font.pointSize: 7
                font.family: CompanyTheme.fontMono
            }
            Text {
                text: root.params ? qsTr("Est: %1").arg(root._formatDuration(root.params.estimatedDurationS)) : qsTr("Est: --")
                color: CompanyTheme.djiCyan
                font.pointSize: 7
                font.family: CompanyTheme.fontMono
                font.bold: true
            }
        }
    }
}
