pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Layouts
import QtPositioning
import QtLocation
import QGroundControl
import Company.UI

MapItemView {
    id: root

    property string selectedIcao: ""

    model: OpenSkyData.enabled ? OpenSkyData.aircraftList : []

    delegate: MapQuickItem {
        id: aircraftMarker
        required property var modelData

        readonly property var ac: modelData || ({
            icao24: "", callsign: "", country: "",
            latitude: 0, longitude: 0, altitudeM: -1,
            velocityKmh: 0, headingDeg: 0, onGround: false, distanceKm: 999
        })
        readonly property bool isSelected: root.selectedIcao === ac.icao24
        readonly property color markerColor: {
            if (ac.onGround) return "#94A3B8"
            if (ac.distanceKm <= 5.0) return "#EF4444"
            if (ac.distanceKm <= 15.0) return "#F59E0B"
            return "#38BDF8"
        }

        coordinate: QtPositioning.coordinate(ac.latitude, ac.longitude)
        anchorPoint.x: markerRoot.width * 0.5
        anchorPoint.y: 14
        z: isSelected ? QGroundControl.zOrderMapItems + 25 : QGroundControl.zOrderMapItems + 5

        sourceItem: Item {
            id: markerRoot
            width: Math.max(labelPill.width, detailsCard.visible ? detailsCard.width : 28)
            height: 28 + labelPill.height + (detailsCard.visible ? detailsCard.height + 6 : 0)

            // Rotated Airplane Icon
            Item {
                id: iconBox
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: 28
                height: 28

                Canvas {
                    anchors.fill: parent
                    rotation: aircraftMarker.ac.headingDeg
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.save()
                        ctx.translate(14, 14)

                        // Airplane silhouette pointing UP (0 deg = North)
                        ctx.fillStyle = aircraftMarker.markerColor
                        ctx.strokeStyle = "#0F172A"
                        ctx.lineWidth = 1.2
                        ctx.beginPath()
                        ctx.moveTo(0, -10)
                        ctx.lineTo(2.2, -3)
                        ctx.lineTo(10, 2)
                        ctx.lineTo(10, 4.5)
                        ctx.lineTo(2.2, 2.2)
                        ctx.lineTo(1.8, 7.5)
                        ctx.lineTo(4.5, 9.5)
                        ctx.lineTo(4.5, 11)
                        ctx.lineTo(0, 9.8)
                        ctx.lineTo(-4.5, 11)
                        ctx.lineTo(-4.5, 9.5)
                        ctx.lineTo(-1.8, 7.5)
                        ctx.lineTo(-2.2, 2.2)
                        ctx.lineTo(-10, 4.5)
                        ctx.lineTo(-10, 2)
                        ctx.lineTo(-2.2, -3)
                        ctx.closePath()
                        ctx.fill()
                        ctx.stroke()
                        ctx.restore()
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.selectedIcao = aircraftMarker.isSelected ? "" : aircraftMarker.ac.icao24
                    }
                }
            }

            // Compact Callsign + Altitude Tag
            Rectangle {
                id: labelPill
                anchors.top: iconBox.bottom
                anchors.topMargin: 2
                anchors.horizontalCenter: parent.horizontalCenter
                width: labelText.implicitWidth + 10
                height: 16
                radius: 4
                color: Qt.rgba(0.06, 0.09, 0.16, 0.88)
                border.color: aircraftMarker.markerColor
                border.width: 1

                Text {
                    id: labelText
                    anchors.centerIn: parent
                    text: aircraftMarker.ac.callsign + (aircraftMarker.ac.altitudeM >= 0 ? " · " + aircraftMarker.ac.altitudeM + "m" : "")
                    color: "#F8FAFC"
                    font.pixelSize: 9
                    font.bold: true
                }
            }

            // Expandable Detail Card on Click
            Rectangle {
                id: detailsCard
                visible: aircraftMarker.isSelected
                anchors.top: labelPill.bottom
                anchors.topMargin: 4
                anchors.horizontalCenter: parent.horizontalCenter
                width: 175
                height: detailCol.implicitHeight + 14
                radius: 6
                color: "#0F172A"
                border.color: aircraftMarker.markerColor
                border.width: 1

                ColumnLayout {
                    id: detailCol
                    anchors.fill: parent
                    anchors.margins: 7
                    spacing: 3

                    Text {
                        text: aircraftMarker.ac.callsign + " (" + aircraftMarker.ac.icao24 + ")"
                        color: aircraftMarker.markerColor
                        font.pixelSize: 10
                        font.bold: true
                    }
                    Text {
                        text: qsTr("Country: %1").arg(aircraftMarker.ac.country || "--")
                        color: "#CBD5E1"
                        font.pixelSize: 9
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: qsTr("Alt: %1 m  •  Spd: %2 km/h")
                                .arg(aircraftMarker.ac.altitudeM >= 0 ? aircraftMarker.ac.altitudeM : "--")
                                .arg(aircraftMarker.ac.velocityKmh)
                        color: "#F8FAFC"
                        font.pixelSize: 9
                    }
                    Text {
                        text: qsTr("Hdg: %1°  •  Dist: %2 km")
                                .arg(Math.round(aircraftMarker.ac.headingDeg))
                                .arg(Number(aircraftMarker.ac.distanceKm || 0).toFixed(1))
                        color: "#94A3B8"
                        font.pixelSize: 9
                    }
                }
            }
        }
    }
}
