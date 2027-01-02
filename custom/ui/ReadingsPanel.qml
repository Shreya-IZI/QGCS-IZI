pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

/// All live readings in one column beside the map or camera, so that none of them cover the picture.
Rectangle {
    id: root

    required property var mapView
    required property var cameraView
    property bool showHorizon: true

    signal closeRequested()

    /// The operator is choosing what to show
    property bool customizing: false
    readonly property string _zoomText: cameraView._zoomText + (cameraView._digitalZoomed ? qsTr(" digital") : "")

    function _shown(key) {
        return ReadingsLayout.hidden.indexOf(key) < 0
    }

    /// Neither hidden, folded away nor covered by the edit view
    function _listed(section, item) {
        return !customizing && _shown(section) && _shown(item) && ReadingsLayout.collapsed.indexOf(section) < 0
    }

    onVisibleChanged: if (!visible) customizing = false

    readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager : (typeof safeTManager !== "undefined" ? safeTManager : null)
    readonly property var _gimbal: CompanyTelemetry._hasRealPayload ? CompanyTelemetry._payloadIface : null
    readonly property bool _decoding: cameraView._isRgbActive || cameraView._isThermalActive
    readonly property real _digitalZoom: Math.max(1.0, cameraView.digitalZoom)

    function _distanceText(meters) {
        return meters >= 1000 ? (meters / 1000).toFixed(2) + " km" : Math.round(meters) + " m"
    }

    function _fovText(hfov, vfov) {
        return hfov.toFixed(1) + "° × " + vfov.toFixed(1) + "°"
    }

    function _diagonalFov(hfov, vfov) {
        var th = Math.tan(hfov * Math.PI / 360)
        var tv = Math.tan(vfov * Math.PI / 360)
        return Math.atan(Math.sqrt(th * th + tv * tv)) * 360 / Math.PI
    }

    implicitWidth: 320
    color: CompanyTheme.bgSidebar

    function _gimbalStateText(state) {
        switch (state) {
        case "SLEWING": return qsTr("Moving")
        case "STABILIZED": return qsTr("Stabilized")
        case "YAW LOCK": return qsTr("Yaw lock")
        case "ONLINE": return qsTr("Online")
        case "OFFLINE": return qsTr("Offline")
        default: return state
        }
    }

    function _gimbalStateColor(state) {
        switch (state) {
        case "SLEWING": return CompanyTheme.warning
        case "STABILIZED":
        case "ONLINE": return CompanyTheme.success
        case "YAW LOCK": return CompanyTheme.textPrimary
        default: return CompanyTheme.textMuted
        }
    }

    component PanelText: Text {
        color: CompanyTheme.textPrimary
        font.family: ScreenTools.normalFontFamily
        font.pointSize: CompanyTheme.fontSmall
    }

    component KeyTile: Rectangle {
        id: tile
        required property string label
        required property string value
        property color valueColor: CompanyTheme.textPrimary

        Layout.fillWidth: true
        implicitHeight: 58
        radius: CompanyTheme.radiusLg
        color: CompanyTheme.bgCard

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 6
            anchors.topMargin: 6
            anchors.bottomMargin: 6
            spacing: 0

            PanelText {
                Layout.fillWidth: true
                text: tile.label
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontTiny
                elide: Text.ElideRight
            }

            PanelText {
                Layout.fillWidth: true
                text: tile.value
                color: tile.valueColor
                font.pointSize: CompanyTheme.fontTitle
                font.weight: Font.DemiBold
                fontSizeMode: Text.HorizontalFit
                minimumPointSize: CompanyTheme.fontTiny
                elide: Text.ElideRight
            }
        }
    }

    component Section: Rectangle {
        id: section
        required property string key
        required property string title
        required property string icon
        readonly property bool expanded: ReadingsLayout.collapsed.indexOf(key) < 0
        property bool available: true
        /// Keeps the section open while something in it needs attention
        property bool alert: false
        default property alias content: sectionBody.data

        visible: available && (root._shown(key) || alert)
        // Row 0 is the horizon
        Layout.row: ReadingsLayout.sectionOrder.indexOf(key) + 1
        Layout.column: 0
        Layout.fillWidth: true
        implicitHeight: sectionLayout.implicitHeight + 20
        radius: CompanyTheme.radiusLg
        color: CompanyTheme.bgCard

        ColumnLayout {
            id: sectionLayout
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 10
            spacing: 8

            Item {
                Layout.fillWidth: true
                implicitHeight: 22

                RowLayout {
                    anchors.fill: parent
                    spacing: 8

                    IconVector {
                        name: section.icon
                        size: 16
                        color: CompanyTheme.primary
                    }

                    PanelText {
                        Layout.fillWidth: true
                        text: section.title
                        font.pointSize: CompanyTheme.fontBody
                        font.weight: Font.DemiBold
                    }

                    PanelText {
                        text: sectionBody.visible ? "▾" : "▸"
                        color: CompanyTheme.textSecondary
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ReadingsLayout.setCollapsed(section.key, section.expanded)
                }
            }

            ColumnLayout {
                id: sectionBody
                Layout.fillWidth: true
                visible: section.expanded || section.alert
                spacing: 8
            }
        }
    }

    component ReadingList: ColumnLayout {
        Layout.fillWidth: true
        spacing: 5
    }

    component Reading: RowLayout {
        id: reading
        required property string key
        /// There is something to show
        property bool available: true
        /// The last value received from the drone is not the present one
        readonly property bool stale: CompanyTelemetry.communicationLost
                                      && (/^(drone|power|mag)\./.test(key) || ["camera.detail", "camera.area", "location.cameraAmsl", "location.targetAmsl", "location.distance"].indexOf(key) >= 0)
                                      && key !== "power.link"
        required property string label
        required property string value
        property color valueColor: CompanyTheme.textPrimary

        visible: available && root._shown(key)
        Layout.fillWidth: true
        spacing: 10

        PanelText {
            text: reading.label
            color: CompanyTheme.textSecondary
        }

        PanelText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            text: reading.stale ? "--" : reading.value
            color: reading.stale ? CompanyTheme.textMuted : reading.valueColor
            font.weight: Font.DemiBold
            fontSizeMode: Text.HorizontalFit
            minimumPointSize: 8
            elide: Text.ElideRight
        }
    }

    component HealthReading: Reading {
        /// Empty when the gimbal does not send this
        required property string status
        property bool fault: false

        value: status !== "" ? status : qsTr("Not reported")
        valueColor: fault ? CompanyTheme.danger : (status !== "" ? CompanyTheme.textPrimary : CompanyTheme.textMuted)
    }

    component LocationReading: Reading {
        required property string position
        /// Why there is no position
        required property string problem
        property bool outdated: false

        value: position !== "" ? position : problem
        valueColor: (position === "" || outdated) ? CompanyTheme.warning : CompanyTheme.textPrimary
    }

    // Stops clicks and drags from reaching the map
    MouseArea {
        anchors.fill: parent
    }

    RowLayout {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: CompanyTheme.spacingMd
        spacing: 6

        Rectangle {
            Layout.preferredWidth: 8
            Layout.preferredHeight: 8
            radius: 4
            color: !CompanyTelemetry.hasVehicle ? CompanyTheme.textMuted : (CompanyTelemetry.armed ? CompanyTheme.danger : CompanyTheme.success)
        }

        PanelText {
            text: CompanyTelemetry.hasVehicle ? qsTr("Drone %1").arg(CompanyTelemetry.vehicleId) : qsTr("No drone")
            color: CompanyTheme.textPrimary
            font.pointSize: CompanyTheme.fontH2
            font.weight: Font.DemiBold
        }

        PanelText {
            Layout.fillWidth: true
            visible: CompanyTelemetry.hasVehicle
            text: CompanyTelemetry.armed ? qsTr("Armed") : qsTr("Disarmed")
            color: CompanyTelemetry.armed ? CompanyTheme.danger : CompanyTheme.warning
            font.pointSize: CompanyTheme.fontSmall
            font.weight: Font.DemiBold
        }

        Item {
            Layout.fillWidth: true
            visible: !CompanyTelemetry.hasVehicle
        }

        ReadingsButton {
            label: root.customizing ? qsTr("Done") : qsTr("Customize")
            selected: root.customizing
            onClicked: root.customizing = !root.customizing
        }

        ReadingsButton {
            visible: !root.customizing
            label: qsTr("Hide")
            onClicked: root.closeRequested()
        }
    }

    ReadingsWarnings {
        id: warnings
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        anchors.topMargin: 8
        batteryShown: ReadingsLayout.tiles.indexOf("battery") >= 0
        gpsShown: ReadingsLayout.tiles.indexOf("gps") >= 0 || root._listed("power", "power.gps")
        linkShown: ReadingsLayout.tiles.indexOf("link") >= 0 || root._listed("power", "power.link")
    }

    GridLayout {
        id: keyTiles
        anchors.top: warnings.visible ? warnings.bottom : header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: CompanyTheme.spacingMd
        columns: 2
        columnSpacing: 8
        rowSpacing: 8
        uniformCellWidths: true

        Repeater {
            model: ReadingsLayout.tiles
            delegate: KeyTile {
                id: keyTile
                required property string modelData
                readonly property var _source: ReadingSource { key: keyTile.modelData; zoomText: root._zoomText }
                label: ReadingsCatalog.value(modelData).label
                value: _source.text
                valueColor: _source.color
            }
        }
    }

    ReadingsEditor {
        anchors.top: keyTiles.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: root.customizing
    }

    Flickable {
        id: scroller
        visible: !root.customizing
        anchors.top: keyTiles.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: sections.implicitHeight + CompanyTheme.spacingMd
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ScrollBar.vertical: ScrollBar {
            policy: scroller.contentHeight > scroller.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
            width: 6
        }

        GridLayout {
            id: sections
            x: CompanyTheme.spacingMd
            width: scroller.width - CompanyTheme.spacingMd * 2
            columns: 1
            rowSpacing: 8

            AttitudeHorizonHUD {
                Layout.row: 0
                Layout.column: 0
                Layout.fillWidth: !collapsed
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: collapsed ? 36 : 170
                visible: root.showHorizon && CompanyTelemetry.hasVehicle
            }

            Section {
                key: "tether"
                title: qsTr("Safe-T tether")
                icon: "link"
                available: root._tether !== null && root._tether.isConnected
                alert: root._tether !== null && (root._tether.highTensionAlarm || root._tether.lengthLimitAlarm || root._tether.powerCutoffAlarm)

                // Row 1: Winch Status & Tension Value
                RowLayout {
                    spacing: 8
                    Layout.fillWidth: true

                    Rectangle {
                        implicitHeight: 22
                        implicitWidth: tetherOsdModeText.implicitWidth + 8
                        radius: 2
                        color: {
                            if (!root._tether) return CompanyTheme.bgCardSecondary
                            if (root._tether.highTensionAlarm) return Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.3)
                            return CompanyTheme.primaryDim
                        }
                        border.color: root._tether && root._tether.highTensionAlarm ? CompanyTheme.danger : CompanyTheme.primary
                        border.width: 1

                        PanelText {
                            id: tetherOsdModeText
                            anchors.centerIn: parent
                            text: root._tether ? root._tether.winchStatus : "IDLE"
                            color: root._tether && root._tether.highTensionAlarm ? CompanyTheme.danger : CompanyTheme.primary
                            font.pointSize: CompanyTheme.fontTiny
                            font.weight: Font.DemiBold
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Big Tension Display
                    PanelText {
                        text: root._tether ? (root._tether.tensionN.toFixed(1) + " N") : "-- N"
                        color: {
                            if (!root._tether) return CompanyTheme.textPrimary
                            if (root._tether.highTensionAlarm) return CompanyTheme.danger
                            if (root._tether.tensionN < 25.0) return CompanyTheme.info
                            return CompanyTheme.success
                        }
                        font.pointSize: CompanyTheme.fontH1
                        font.weight: Font.DemiBold
                    }
                }

                // Row 2: Graphical Tension Bar (0 - 150 N)
                Rectangle {
                    Layout.fillWidth: true
                    height: 5
                    radius: 2.5
                    color: CompanyTheme.bgInput

                    Rectangle {
                        height: parent.height
                        radius: 2.5
                        width: {
                            if (!root._tether) return 0
                            var ratio = Math.min(1.0, Math.max(0.0, root._tether.tensionN / 150.0))
                            return parent.width * ratio
                        }
                        color: {
                            if (!root._tether) return CompanyTheme.primary
                            if (root._tether.highTensionAlarm) return CompanyTheme.danger
                            if (root._tether.tensionN > 80.0) return CompanyTheme.warning
                            if (root._tether.tensionN < 25.0) return CompanyTheme.info
                            return CompanyTheme.success
                        }
                    }
                }

                ReadingList {
                    Reading {
                        key: "tether.length"; label: qsTr("Cable out")
                        value: root._tether ? root._tether.tetherLengthM.toFixed(1) + " m" : "--"
                        valueColor: root._tether && root._tether.lengthLimitAlarm ? CompanyTheme.warning : CompanyTheme.textPrimary
                    }
                    Reading {
                        key: "tether.speed"; label: qsTr("Cable speed")
                        value: root._tether ? (root._tether.cableSpeedMps >= 0 ? "+" : "") + root._tether.cableSpeedMps.toFixed(1) + " m/s" : "--"
                    }
                    Reading {
                        key: "tether.supply"; label: qsTr("Station supply")
                        value: root._tether ? root._tether.stationVoltageV.toFixed(0) + " V, " + root._tether.stationCurrentA.toFixed(1) + " A" : "--"
                        valueColor: root._tether && root._tether.powerCutoffAlarm ? CompanyTheme.danger : CompanyTheme.textPrimary
                    }
                    Reading { key: "tether.power"; label: qsTr("Station power"); value: root._tether ? root._tether.stationPowerKW.toFixed(2) + " kW" : "--" }
                    Reading { key: "tether.hover"; label: qsTr("Hover time"); value: root._tether ? root._tether.hoverDurationStr : "--" }
                    Reading {
                        available: root._tether !== null && root._tether.isLogging
                        key: "tether.log"; label: qsTr("Tether log")
                        value: qsTr("● Recording")
                        valueColor: CompanyTheme.danger
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    ReadingsButton { Layout.fillWidth: true; label: qsTr("Auto tension"); onClicked: root._tether.setWinchMode("AUTO") }
                    ReadingsButton { Layout.fillWidth: true; label: qsTr("Hold"); onClicked: root._tether.setWinchMode("HOLD") }
                    ReadingsButton { Layout.fillWidth: true; label: qsTr("Zero"); onClicked: root._tether.zeroCableLength() }
                }
            }

            Section {
                key: "drone"
                title: qsTr("Drone")
                icon: "drone"

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: CompanyTheme.radiusMd
                    color: modeMouse.containsMouse && CompanyTelemetry.hasVehicle ? CompanyTheme.bgCardElevated : CompanyTheme.bgCardSecondary
                    border.color: CompanyTelemetry.hasVehicle ? CompanyTheme.primary : CompanyTheme.borderCard

                    PanelText {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Mode: %1").arg(CompanyTelemetry.flightMode !== "" ? CompanyTelemetry.flightMode : qsTr("Standby"))
                              + (CompanyTelemetry.hasVehicle ? "  ▾" : "")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: modeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: CompanyTelemetry.hasVehicle ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (CompanyTelemetry.activeVehicle && CompanyTelemetry.activeVehicle.flightModes.length > 0) {
                                modePopup.open()
                            }
                        }
                    }

                    FlightModePopup {
                        id: modePopup
                        y: parent.height + 4
                    }
                }

                ReadingList {
                    id: droneList
                    readonly property var _grid: CompanyTelemetry.gridPosition(CompanyTelemetry.latitude, CompanyTelemetry.longitude)
                    readonly property bool _hasGrid: _grid.name !== undefined

                    Reading { key: "drone.amsl"; label: qsTr("Above sea level"); value: CompanyTelemetry.altitudeAMSLStr }
                    Reading {
                        available: !isNaN(CompanyTelemetry.heightSensorM)
                        key: "drone.sensor"; label: qsTr("Height sensor")
                        value: CompanyTelemetry.heightSensorM.toFixed(1) + " m"
                    }
                    Reading { key: "drone.climb"; label: qsTr("Climb rate"); value: CompanyTelemetry.climbRateStr }
                    Reading { key: "drone.heading"; label: qsTr("Heading"); value: CompanyTelemetry.headingStr }
                    Reading { key: "drone.latitude"; label: droneList._hasGrid ? qsTr("Easting (%1)").arg(droneList._grid.name) : qsTr("Latitude"); value: droneList._hasGrid ? droneList._grid.easting.toFixed(0) + " m" : (CompanyTelemetry.hasValidCoord ? CompanyTelemetry.latitude.toFixed(6) + "°" : "--") }
                    Reading { key: "drone.longitude"; label: droneList._hasGrid ? qsTr("Northing (%1)").arg(droneList._grid.name) : qsTr("Longitude"); value: droneList._hasGrid ? droneList._grid.northing.toFixed(0) + " m" : (CompanyTelemetry.hasValidCoord ? CompanyTelemetry.longitude.toFixed(6) + "°" : "--") }
                    Reading {
                        available: root.mapView.rthRadiusM > 0
                        key: "drone.range"; label: qsTr("Safe return range")
                        value: root._distanceText(root.mapView.rthRadiusM)
                        valueColor: root.mapView.beyondRthRadius ? CompanyTheme.danger : (CompanyTelemetry.isLowEndurance ? CompanyTheme.warning : CompanyTheme.textPrimary)
                    }
                }
            }

            Section {
                key: "power"
                title: qsTr("Battery, GPS and link")
                icon: "battery"
                alert: CompanyTelemetry.communicationLost

                ReadingList {
                    Reading { key: "power.voltage"; label: qsTr("Battery voltage"); value: CompanyTelemetry.batteryVoltageStr }
                    Reading {
                        key: "power.used"; label: qsTr("Battery used / left")
                        value: CompanyTelemetry.batteryConsumedMahStr + (CompanyTelemetry.hasBatteryTimeRemaining ? " / " + CompanyTelemetry.batteryEnduranceShortStr : "")
                    }
                    Reading {
                        key: "power.gps"; label: qsTr("GPS")
                        value: CompanyTelemetry.gpsFixType
                        valueColor: CompanyTelemetry.is3DFix ? CompanyTheme.success : CompanyTheme.warning
                    }
                    Reading { key: "power.satellites"; label: qsTr("Satellites"); value: CompanyTelemetry.gpsCountStr }
                    Reading {
                        key: "power.link"; label: qsTr("Link quality")
                        value: {
                            if (!CompanyTelemetry.hasVehicle) return "--"
                            if (CompanyTelemetry.communicationLost) return qsTr("Lost")
                            var quality = CompanyTelemetry.linkQualityPercent + "%"
                            return CompanyTelemetry.hasRadioStatus ? CompanyTelemetry.radioLrssiStr + " (" + quality + ")" : quality
                        }
                        valueColor: CompanyTelemetry.communicationLost ? CompanyTheme.danger : (CompanyTelemetry.isSignalWeak ? CompanyTheme.warning : CompanyTheme.textPrimary)
                    }
                }
            }

            Section {
                key: "mag"
                title: qsTr("Magnetometer (mG)")
                icon: "calibrate"

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 10
                    uniformCellWidths: true

                    Reading { key: "mag.x"; label: "X"; value: CompanyTelemetry.hasMag ? CompanyTelemetry.magX.toFixed(0) : "--" }
                    Reading { key: "mag.y"; label: "Y"; value: CompanyTelemetry.hasMag ? CompanyTelemetry.magY.toFixed(0) : "--" }
                    Reading { key: "mag.z"; label: "Z"; value: CompanyTelemetry.hasMag ? CompanyTelemetry.magZ.toFixed(0) : "--" }
                }
            }

            Section {
                key: "camera"
                title: qsTr("Camera")
                icon: "camera"

                ReadingList {
                    Reading {
                        key: "camera.video"; label: qsTr("Video")
                        value: root._decoding ? qsTr("Live") : qsTr("Waiting")
                        valueColor: root._decoding ? CompanyTheme.success : CompanyTheme.warning
                    }
                    Reading { key: "camera.picture"; label: qsTr("Picture"); value: root.cameraView.videoResolutionStr + " " + root.cameraView.streamFpsStr }
                    Reading {
                        key: "camera.zoom"; label: qsTr("Zoom")
                        value: root.cameraView._zoomText + (root.cameraView._digitalZoomed ? qsTr(" digital") : "")
                        valueColor: root.cameraView._digitalZoomed ? CompanyTheme.warning : CompanyTheme.textPrimary
                    }
                    Reading { key: "camera.focal"; label: qsTr("Focal length"); value: CompanyTelemetry.focalLengthStr }
                    Reading {
                        key: "camera.daylight"; label: CompanyTelemetry.hasRgbHfov ? qsTr("Daylight view") : qsTr("Daylight view (est.)")
                        value: root._fovText(CompanyTelemetry.effectiveRgbHfov / root._digitalZoom, CompanyTelemetry.effectiveRgbVfov / root._digitalZoom)
                    }
                    Reading {
                        key: "camera.thermal"; label: CompanyTelemetry.hasThermalHfov ? qsTr("Thermal view") : qsTr("Thermal view (est.)")
                        value: root._fovText(CompanyTelemetry.effectiveThermalHfov / root._digitalZoom, CompanyTelemetry.effectiveThermalVfov / root._digitalZoom)
                    }
                    Reading {
                        key: "camera.diagonal"; label: qsTr("Diagonal view")
                        value: (CompanyTelemetry.irShown
                                ? root._diagonalFov(CompanyTelemetry.effectiveThermalHfov / root._digitalZoom, CompanyTelemetry.effectiveThermalVfov / root._digitalZoom)
                                : root._diagonalFov(CompanyTelemetry.effectiveRgbHfov / root._digitalZoom, CompanyTelemetry.effectiveRgbVfov / root._digitalZoom)).toFixed(1) + "°"
                    }
                    Reading { key: "camera.detail"; label: qsTr("Detail on ground"); value: CompanyTelemetry.liveGsdCmPerPx.toFixed(2) + " cm/px" }
                    Reading {
                        key: "camera.area"; label: qsTr("Area seen (W × H)")
                        value: CompanyTelemetry.liveSwathWidthM.toFixed(0) + " × " + CompanyTelemetry.liveSwathHeightM.toFixed(0) + " m"
                    }
                    Reading {
                        key: "camera.time"; label: CompanyTelemetry.timeSource === "PC" ? qsTr("PC time") : (CompanyTelemetry.hasDroneGpsTime ? qsTr("Drone time") : qsTr("Drone time (held)"))
                        value: root.cameraView.utcDateStr + " " + root.cameraView.hmsMsTimestampStr
                    }
                    Reading {
                        available: QGroundControl.videoManager.recording
                        key: "camera.recording"; label: root.cameraView._vioUi ? qsTr("Recording on PC") : qsTr("Recording")
                        value: "● " + root.cameraView.recordingElapsedStr
                        valueColor: CompanyTheme.danger
                    }
                    Reading {
                        available: root.cameraView._vioUi && root.cameraView._payload !== null && root.cameraView._payload.isRecording
                        key: "camera.recording"; label: qsTr("Recording on camera")
                        value: qsTr("● On")
                        valueColor: CompanyTheme.danger
                    }
                }
            }

            Section {
                key: "location"
                title: qsTr("Camera and target location")
                icon: "gps"

                ReadingList {
                    LocationReading {
                        // The camera hangs on the drone, so it is where the drone is
                        key: "location.camera"; label: !outdated || position === "" ? qsTr("Camera") : qsTr("Camera (last known)")
                        position: CompanyTelemetry.hasValidCoord ? CompanyTelemetry.coordString : ""
                        problem: CompanyTelemetry.locationProblem
                        outdated: !CompanyTelemetry.is3DFix || CompanyTelemetry.communicationLost
                    }
                    Reading { key: "location.cameraAmsl"; label: qsTr("Camera above sea level"); value: CompanyTelemetry.hasValidCoord ? CompanyTelemetry.altitudeAMSLStr : "--" }
                    LocationReading {
                        key: "location.target"; label: !outdated || position === "" ? qsTr("Target") : qsTr("Target (last known)")
                        position: CompanyTelemetry.targetGeoValid ? CompanyTelemetry.positionText(CompanyTelemetry.targetGeoCoord.latitude, CompanyTelemetry.targetGeoCoord.longitude, 6) : ""
                        problem: CompanyTelemetry.targetLocationProblem
                        outdated: !CompanyTelemetry.is3DFix || CompanyTelemetry.communicationLost
                    }
                    Reading { key: "location.targetAmsl"; label: qsTr("Target above sea level"); value: CompanyTelemetry.targetAltStr }
                    Reading {
                        key: "location.distance"; label: qsTr("Target distance")
                        value: CompanyTelemetry.targetGeoValid ? root._distanceText(CompanyTelemetry.targetGroundDistM) : "--"
                    }
                    Reading {
                        key: "location.source"; label: qsTr("Measured by")
                        value: CompanyTelemetry.targetGeoValid ? (CompanyTelemetry.hasLrfDistance ? qsTr("Laser") : qsTr("Height and camera angle")) : "--"
                    }
                }

                RowLayout {
                    readonly property bool _pinned: CompanyTelemetry.pinnedTargetCoord && CompanyTelemetry.pinnedTargetCoord.isValid
                    visible: CompanyTelemetry.targetGeoValid || _pinned
                    spacing: 6

                    ReadingsButton {
                        visible: CompanyTelemetry.targetGeoValid
                        label: qsTr("Pin target")
                        selected: true
                        onClicked: CompanyTelemetry.pinCurrentTarget()
                    }
                    ReadingsButton {
                        visible: parent._pinned
                        label: qsTr("Clear pin")
                        onClicked: CompanyTelemetry.clearPinnedTarget()
                    }
                }
            }

            Section {
                key: "gimbal"
                title: qsTr("Gimbal and payload")
                icon: "crosshair"
                alert: root._gimbal !== null && root._gimbal.gimbalFault

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        width: 24
                        height: 24
                        radius: 12
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        border.width: 1

                        // Drone nose reference tick (top)
                        Rectangle {
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 2
                            height: 4
                            color: CompanyTheme.textSecondary
                        }

                        // Gimbal relative azimuth pointer needle
                        Item {
                            anchors.centerIn: parent
                            width: 20
                            height: 20
                            rotation: CompanyTelemetry.gimbalBodyYaw

                            Rectangle {
                                anchors.top: parent.top
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 2.5
                                height: 8
                                radius: 1
                                color: CompanyTheme.primary
                            }
                        }
                    }

                    PanelText {
                        Layout.fillWidth: true
                        text: root._gimbalStateText(CompanyTelemetry.gimbalMotionState)
                        color: root._gimbalStateColor(CompanyTelemetry.gimbalMotionState)
                        font.weight: Font.DemiBold
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    ReadingsButton { Layout.fillWidth: true; label: qsTr("Center"); onClicked: CompanyTelemetry.centerGimbal() }
                    ReadingsButton { Layout.fillWidth: true; label: qsTr("45° down"); onClicked: CompanyTelemetry.pointGimbalOblique() }
                    ReadingsButton { Layout.fillWidth: true; label: qsTr("Straight down"); onClicked: CompanyTelemetry.pointGimbalNadir() }
                }

                ReadingList {
                    Reading { key: "gimbal.roll"; label: qsTr("Roll"); value: CompanyTelemetry.gimbalRollStr }
                    Reading {
                        key: "gimbal.pitch"; label: qsTr("Pitch")
                        value: CompanyTelemetry.gimbalPitchStr + (CompanyTelemetry.gimbalPitch <= -85 ? qsTr(" (straight down)") : (Math.abs(CompanyTelemetry.gimbalPitch) <= 5 ? qsTr(" (level)") : ""))
                    }
                    Reading { key: "gimbal.yaw"; label: qsTr("Yaw"); value: CompanyTelemetry.gimbalBodyYawStr }
                    HealthReading { key: "gimbal.mode"; label: qsTr("Mode"); status: root._gimbal ? root._gimbal.gimbalMode : "" }
                    HealthReading { key: "gimbal.status"; label: qsTr("Status"); status: root._gimbal ? root._gimbal.gimbalActivity : "" }
                    HealthReading { key: "gimbal.stabilization"; label: qsTr("Stabilization"); status: root._gimbal ? root._gimbal.gimbalStabilization : "" }
                    HealthReading { key: "gimbal.error"; label: qsTr("Error"); status: root._gimbal ? root._gimbal.gimbalError : ""; fault: root._gimbal !== null && root._gimbal.gimbalFault }
                    HealthReading { key: "gimbal.temperature"; label: qsTr("Temperature"); status: root._gimbal ? root._gimbal.gimbalTemperature : "" }
                    HealthReading { key: "gimbal.motors"; label: qsTr("Motors"); status: root._gimbal ? root._gimbal.gimbalMotorStatus : "" }
                    HealthReading { key: "gimbal.tracking"; label: qsTr("Tracking"); status: root._gimbal ? root._gimbal.gimbalTracking : "" }
                    HealthReading { key: "gimbal.calibration"; label: qsTr("Calibration"); status: root._gimbal ? root._gimbal.gimbalCalibration : "" }
                    Reading { key: "gimbal.compass"; label: qsTr("Compass yaw"); value: CompanyTelemetry.gimbalYawStr }
                    Reading {
                        key: "gimbal.laser"; label: qsTr("Laser distance")
                        value: CompanyTelemetry.lrfDistanceStr
                               + (!CompanyTelemetry.isMavlinkLrf && CompanyTelemetry._payloadIface !== null && CompanyTelemetry._payloadIface.isSimulation ? qsTr(" (simulated)") : "")
                        valueColor: CompanyTelemetry.hasLrfDistance ? CompanyTheme.success : CompanyTheme.textMuted
                    }
                }

                GimbalFovLog { }
            }

            Section {
                key: "change"
                title: qsTr("Change detection")
                icon: "analyze"

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    ReadingsButton {
                        label: ChangeDetector.enabled ? qsTr("Watch: On") : qsTr("Watch: Off")
                        selected: ChangeDetector.enabled
                        onClicked: ChangeDetector.enabled = !ChangeDetector.enabled
                    }

                    ReadingsButton {
                        visible: ChangeDetector.enabled
                        label: ChangeDetector.sensitivity === 2 ? qsTr("Sensitivity: High")
                               : (ChangeDetector.sensitivity === 1 ? qsTr("Sensitivity: Medium") : qsTr("Sensitivity: Low"))
                        onClicked: ChangeDetector.sensitivity = (ChangeDetector.sensitivity + 1) % 3
                    }
                }

                PanelText {
                    readonly property var change: ChangeDetector.latestChange
                    Layout.fillWidth: true
                    visible: change.timestampUtc !== undefined
                    text: change.hasGeo
                          ? qsTr("Last change: %1, ~%2 (%3 m)").arg(change.timestampUtc).arg(CompanyTelemetry.positionText(change.latitude, change.longitude, 5)).arg(Math.round(change.distanceM))
                          : qsTr("Last change: %1, location unknown").arg(change.timestampUtc || "")
                    color: CompanyTheme.warning
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }

                PanelText {
                    Layout.fillWidth: true
                    visible: ChangeDetector.enabled
                    text: ChangeDetector.statusText
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    wrapMode: Text.WordWrap
                }
            }

            Section {
                key: "splash"
                title: qsTr("Sea splash")
                icon: "analyze"

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    ReadingsButton {
                        label: SeaSplashDetector.enabled ? qsTr("Watch: On") : qsTr("Watch: Off")
                        selected: SeaSplashDetector.enabled
                        onClicked: SeaSplashDetector.enabled = !SeaSplashDetector.enabled
                    }

                    ReadingsButton {
                        visible: SeaSplashDetector.enabled
                        label: SeaSplashDetector.sensitivity === 2 ? qsTr("Sensitivity: High")
                               : (SeaSplashDetector.sensitivity === 1 ? qsTr("Sensitivity: Medium") : qsTr("Sensitivity: Low"))
                        onClicked: SeaSplashDetector.sensitivity = (SeaSplashDetector.sensitivity + 1) % 3
                    }

                    ReadingsButton {
                        readonly property int side: SeaSplashDetector.daylightSide
                        // The camera's dual split view shows two pictures; splashes are located in the daylight one
                        visible: SeaSplashDetector.enabled && CompanyTelemetry._payloadIface !== null
                                 && CompanyTelemetry._payloadIface.cameraView === "DUAL"
                        label: side === SeaSplashDetector.Left ? qsTr("Daylight: Left")
                               : (side === SeaSplashDetector.Right ? qsTr("Daylight: Right") : qsTr("Daylight side?"))
                        border.color: CompanyTheme.primary
                        border.width: side === SeaSplashDetector.Unknown ? 1 : 0
                        onClicked: SeaSplashDetector.daylightSide = (side === SeaSplashDetector.Left)
                                   ? SeaSplashDetector.Right : SeaSplashDetector.Left
                    }

                    ReadingsButton { label: qsTr("Test splash"); onClicked: SeaSplashDetector.simulateSplashEvent() }

                    ReadingsButton {
                        visible: SeaSplashDetector.splashEvents.length > 0
                        label: qsTr("Clear")
                        onClicked: SeaSplashDetector.clearSplashEvents()
                    }
                }

                PanelText {
                    Layout.fillWidth: true
                    visible: SeaSplashDetector.splashEvents.length > 0
                    text: {
                        var s = SeaSplashDetector.latestSplash
                        if (!s) return ""
                        var name = s.simulated ? qsTr("Last test splash") : qsTr("Last splash")
                        return s.hasGeo
                            ? qsTr("%1: %2 (%3 m)").arg(name).arg((s.approximate ? "~" : "") + CompanyTelemetry.positionText(s.latitude, s.longitude, 5)).arg(Math.round(s.distanceM || 0))
                            : qsTr("%1: %2, location unknown").arg(name).arg(s.timestampUtc || "")
                    }
                    color: CompanyTheme.danger
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }

                PanelText {
                    Layout.fillWidth: true
                    visible: SeaSplashDetector.enabled
                    text: SeaSplashDetector.statusText
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
