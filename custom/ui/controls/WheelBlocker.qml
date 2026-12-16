import QtQuick

// Swallows mouse-wheel events over a floating panel so they do not fall through and zoom
// the map underneath. Clicks and hover still reach the panel's own controls.
MouseArea {
    anchors.fill: parent
    z: -1
    acceptedButtons: Qt.NoButton
    onWheel: (wheel) => wheel.accepted = true
}
