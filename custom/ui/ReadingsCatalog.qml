pragma Singleton

import QtQuick

/// Names of everything the operator can choose to see. The keys belong to ReadingsLayout.
QtObject {
    id: root

    /// For tiles, the bottom strip and colour limits. The tag is the short name in the strip.
    readonly property var values: [
        { key: "altitude", label: qsTr("Height"), tag: "ALT" },
        { key: "altitudeAmsl", label: qsTr("Above sea level"), tag: "AMSL" },
        { key: "speed", label: qsTr("Speed"), tag: "GS" },
        { key: "airSpeed", label: qsTr("Air speed"), tag: "AS" },
        { key: "climb", label: qsTr("Climb rate"), tag: "VS" },
        { key: "heading", label: qsTr("Heading"), tag: "HDG" },
        { key: "homeDistance", label: qsTr("Distance to home"), tag: "HOME" },
        { key: "homeDirection", label: qsTr("Direction to home"), tag: "TO HOME" },
        { key: "battery", label: qsTr("Battery"), tag: "BAT", icon: "battery" },
        { key: "batteryVoltage", label: qsTr("Battery voltage"), tag: "VOLT" },
        { key: "batteryCurrent", label: qsTr("Battery current"), tag: "AMP" },
        { key: "batteryUsed", label: qsTr("Battery used"), tag: "USED" },
        { key: "batteryTime", label: qsTr("Battery time left"), tag: "LEFT" },
        { key: "gps", label: qsTr("GPS"), tag: "GPS" },
        { key: "satellites", label: qsTr("Satellites"), tag: "SATS", icon: "satellite" },
        { key: "link", label: qsTr("Link quality"), tag: "LINK", icon: "signal" },
        { key: "gimbalPan", label: qsTr("Gimbal pan"), tag: "PAN" },
        { key: "gimbalTilt", label: qsTr("Gimbal tilt"), tag: "TILT" },
        { key: "gimbalHeading", label: qsTr("Camera direction"), tag: "CAM" },
        { key: "targetDistance", label: qsTr("Target distance"), tag: "TGT" },
        { key: "laser", label: qsTr("Laser distance"), tag: "LRF" },
        { key: "zoom", label: qsTr("Zoom"), tag: "ZOOM" }
    ]

    /// Panel sections and the values in them that can be hidden one by one
    readonly property var sections: [
        { key: "tether", label: qsTr("Safe-T tether"), items: [
            { key: "tether.length", label: qsTr("Cable out") },
            { key: "tether.speed", label: qsTr("Cable speed") },
            { key: "tether.supply", label: qsTr("Station supply") },
            { key: "tether.power", label: qsTr("Station power") },
            { key: "tether.hover", label: qsTr("Hover time") },
            { key: "tether.log", label: qsTr("Tether log") }] },
        { key: "drone", label: qsTr("Drone"), items: [
            { key: "drone.amsl", label: qsTr("Above sea level") },
            { key: "drone.sensor", label: qsTr("Height sensor") },
            { key: "drone.climb", label: qsTr("Climb rate") },
            { key: "drone.heading", label: qsTr("Heading") },
            { key: "drone.latitude", label: qsTr("Latitude / easting") },
            { key: "drone.longitude", label: qsTr("Longitude / northing") },
            { key: "drone.range", label: qsTr("Safe return range") }] },
        { key: "power", label: qsTr("Battery, GPS and link"), items: [
            { key: "power.voltage", label: qsTr("Battery voltage") },
            { key: "power.used", label: qsTr("Battery used / left") },
            { key: "power.gps", label: qsTr("GPS") },
            { key: "power.satellites", label: qsTr("Satellites") },
            { key: "power.link", label: qsTr("Link quality") }] },
        { key: "mag", label: qsTr("Magnetometer"), items: [] },
        { key: "camera", label: qsTr("Camera"), items: [
            { key: "camera.video", label: qsTr("Video") },
            { key: "camera.picture", label: qsTr("Picture") },
            { key: "camera.zoom", label: qsTr("Zoom") },
            { key: "camera.focal", label: qsTr("Focal length") },
            { key: "camera.daylight", label: qsTr("Daylight view") },
            { key: "camera.thermal", label: qsTr("Thermal view") },
            { key: "camera.diagonal", label: qsTr("Diagonal view") },
            { key: "camera.detail", label: qsTr("Detail on ground") },
            { key: "camera.area", label: qsTr("Area seen") },
            { key: "camera.time", label: qsTr("Time") },
            { key: "camera.recording", label: qsTr("Recording") }] },
        { key: "location", label: qsTr("Camera and target location"), items: [
            { key: "location.camera", label: qsTr("Camera") },
            { key: "location.cameraAmsl", label: qsTr("Camera above sea level") },
            { key: "location.target", label: qsTr("Target") },
            { key: "location.targetAmsl", label: qsTr("Target above sea level") },
            { key: "location.distance", label: qsTr("Target distance") },
            { key: "location.source", label: qsTr("Measured by") }] },
        { key: "gimbal", label: qsTr("Gimbal and payload"), items: [
            { key: "gimbal.roll", label: qsTr("Roll") },
            { key: "gimbal.pitch", label: qsTr("Pitch") },
            { key: "gimbal.yaw", label: qsTr("Yaw") },
            { key: "gimbal.mode", label: qsTr("Mode") },
            { key: "gimbal.status", label: qsTr("Status") },
            { key: "gimbal.stabilization", label: qsTr("Stabilization") },
            { key: "gimbal.error", label: qsTr("Error") },
            { key: "gimbal.temperature", label: qsTr("Temperature") },
            { key: "gimbal.motors", label: qsTr("Motors") },
            { key: "gimbal.tracking", label: qsTr("Tracking") },
            { key: "gimbal.calibration", label: qsTr("Calibration") },
            { key: "gimbal.compass", label: qsTr("Compass yaw") },
            { key: "gimbal.laser", label: qsTr("Laser distance") }] },
        { key: "change", label: qsTr("Change detection"), items: [] },
        { key: "splash", label: qsTr("Sea splash"), items: [] }
    ]

    function _find(list, key) {
        for (var i = 0; i < list.length; ++i) {
            if (list[i].key === key) return list[i]
        }
        return { key: key, label: key, tag: key, items: [] }
    }
    function value(key) { return _find(values, key) }
    function section(key) { return _find(sections, key) }

    /// 0: within the limits, 1: amber, 2: red
    function levelFor(limits, number) {
        if (!limits || limits.outdated || isNaN(number)) return 0
        if (limits.red !== undefined && (limits.below ? number <= limits.red : number >= limits.red)) return 2
        if (limits.amber !== undefined && (limits.below ? number <= limits.amber : number >= limits.amber)) return 1
        return 0
    }
}
