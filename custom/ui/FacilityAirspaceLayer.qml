pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtLocation
import QGroundControl
import Company.UI

MapItemView {
    id: root

    property var mapObject: null
    property var _visibleFeatures: []
    readonly property var _featuresChangedHandler: function() { root.scheduleUpdate() }

    model: FacilityAirspaceData.enabled ? _visibleFeatures : []

    function updateVisibleFeatures() {
        const features = FacilityAirspaceData.features
        if (!root.mapObject || root.mapObject.width <= 0 || root.mapObject.height <= 0) {
            root._visibleFeatures = features
            return
        }

        const map = root.mapObject
        const topLeft = map.toCoordinate(Qt.point(0, 0), false)
        const bottomRight = map.toCoordinate(Qt.point(map.width, map.height), false)
        if (!topLeft || !bottomRight || !topLeft.isValid || !bottomRight.isValid) {
            root._visibleFeatures = features
            return
        }

        const latitudePadding = Math.max(0.01, Math.abs(topLeft.latitude - bottomRight.latitude) * 0.1)
        const longitudePadding = Math.max(0.01, Math.abs(topLeft.longitude - bottomRight.longitude) * 0.1)
        const south = Math.min(topLeft.latitude, bottomRight.latitude) - latitudePadding
        const north = Math.max(topLeft.latitude, bottomRight.latitude) + latitudePadding
        const west = Math.min(topLeft.longitude, bottomRight.longitude) - longitudePadding
        const east = Math.max(topLeft.longitude, bottomRight.longitude) + longitudePadding
        const visibleFeatures = []

        for (const feature of features) {
            if (feature.maxLatitude >= south && feature.minLatitude <= north &&
                    feature.maxLongitude >= west && feature.minLongitude <= east) {
                visibleFeatures.push(feature)
            }
        }

        root._visibleFeatures = visibleFeatures
    }

    function scheduleUpdate() {
        updateTimer.restart()
    }

    Connections {
        target: root.mapObject
        function onCenterChanged() { root.scheduleUpdate() }
        function onZoomLevelChanged() { root.scheduleUpdate() }
        function onWidthChanged() { root.scheduleUpdate() }
        function onHeightChanged() { root.scheduleUpdate() }
    }

    Timer {
        id: updateTimer
        interval: 120
        repeat: false
        onTriggered: root.updateVisibleFeatures()
    }

    Component.onCompleted: {
        FacilityAirspaceData.featuresChanged.connect(root._featuresChangedHandler)
        scheduleUpdate()
    }

    Component.onDestruction: {
        FacilityAirspaceData.featuresChanged.disconnect(root._featuresChangedHandler)
    }

    delegate: MapPolygon {
        required property var modelData

        readonly property color zoneColor: {
            switch (modelData.zoneType) {
            case "red": return "#EF4444"
            case "innerYellow": return "#F59E0B"
            case "outerYellow": return "#FBBF24"
            case "approach": return "#FFFFFF"
            case "boundary": return "#A7B0B8"
            default: return "#8BEA68"
            }
        }

        path: modelData.path
        color: Qt.rgba(zoneColor.r, zoneColor.g, zoneColor.b, 0.45)
        border.color: Qt.rgba(zoneColor.r, zoneColor.g, zoneColor.b, 0.9)
        border.width: 1.5
        z: QGroundControl.zOrderMapItems - 10
    }
}
