pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Layouts
import Company.UI

Item {
    id: root

    width: 250
    implicitHeight: controlCard.implicitHeight

    Rectangle {
        id: controlCard
        anchors.fill: parent
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.borderCard
        border.width: 1
        implicitHeight: controlLayout.implicitHeight + CompanyTheme.spacingMd * 2

        ColumnLayout {
            id: controlLayout
            anchors.fill: parent
            anchors.margins: CompanyTheme.spacingSm
            spacing: CompanyTheme.spacingSm

            RowLayout {
                Layout.fillWidth: true
                spacing: CompanyTheme.spacingSm

                Text {
                    text: qsTr("Airspace zones")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                    Layout.fillWidth: true
                }

                CompanyButton {
                    text: FacilityAirspaceData.enabled ? qsTr("Zones on") : qsTr("Zones off")
                    isOutline: true
                    onClicked: FacilityAirspaceData.enabled = !FacilityAirspaceData.enabled
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: {
                        if (FacilityAirspaceData.loading) return qsTr("Loading zone data...")
                        if (FacilityAirspaceData.errorMessage.length > 0 && FacilityAirspaceData.features.length === 0) {
                            return qsTr("Zone data unavailable")
                        }
                        return qsTr("%1 zones from %2 facilities")
                                .arg(FacilityAirspaceData.features.length)
                                .arg(FacilityAirspaceData.facilityCount)
                    }
                    color: FacilityAirspaceData.errorMessage.length > 0
                           ? CompanyTheme.warning
                           : CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                CompanyButton {
                    text: FacilityAirspaceData.loading ? qsTr("Loading") : qsTr("Refresh")
                    isOutline: true
                    enabled: !FacilityAirspaceData.loading
                    onClicked: FacilityAirspaceData.refresh()
                }
            }

            Text {
                visible: FacilityAirspaceData.errorMessage.length > 0
                text: FacilityAirspaceData.errorMessage
                color: CompanyTheme.warning
                font.pointSize: CompanyTheme.fontTiny
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Text {
                text: qsTr("Reference only. Verify current restrictions before flight.")
                color: CompanyTheme.textMuted
                font.pointSize: CompanyTheme.fontTiny
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                spacing: CompanyTheme.spacingMd

                Rectangle {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    radius: 4
                    color: "#EF4444"
                }
                Text { text: qsTr("Red"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }

                Rectangle {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    radius: 4
                    color: "#F59E0B"
                }
                Text { text: qsTr("Yellow"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }

                Rectangle {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    radius: 4
                    color: "#FFFFFF"
                }
                Text { text: qsTr("Approach"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
            }
        }
    }
}
