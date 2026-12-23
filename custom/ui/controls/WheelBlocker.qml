import QtQuick

// Swallows mouse-wheel, trackpad scroll, and pinch-to-zoom events over a floating panel
// so they do not fall through and zoom the map underneath. Clicks, hover, and drags still
// reach the panel's own controls.
Item {
    anchors.fill: parent
    z: 999

    WheelHandler {
        acceptedDevices: PointerDevice.AllDevices
        onWheel: (event) => { event.accepted = true }
    }

    PinchHandler {
        target: null
        acceptedDevices: PointerDevice.AllDevices
    }
}
