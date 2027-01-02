pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtCore
import QtQuick
import QtQuick.Layouts
import QtMultimedia
import QGroundControl
import Company.UI

Item {
    id: root

    // User-resizable card (drag the bottom-left grip); keeps the original 300x180 proportions
    readonly property real _aspect: 0.6
    readonly property real _minCardWidth: 240
    // Up to 75% of the parent width, but never taller than the parent's free height below the card's top edge
    readonly property real _maxCardWidth: Math.max(_minCardWidth, parent ? Math.min(parent.width * 0.75, (parent.height - y - CompanyTheme.spacingMd) / _aspect) : 900)
    readonly property real _cardWidth: Math.min(Math.max(pipSizeSettings.cardWidth, _minCardWidth), _maxCardWidth)
    property bool _resizing: false

    implicitWidth: collapsed ? 36 : _cardWidth
    implicitHeight: collapsed ? 36 : Math.round(_cardWidth * _aspect)

    Settings {
        id: pipSizeSettings
        category: "Company_CameraPipCard"
        property real cardWidth: 300
    }

    property bool collapsed: false
    property string activeSensor: "RGB" // "RGB" or "IR"

    // VIO mode: frames decoded for the main CameraView are mirrored into this card (no second decoder)
    property var sourceVideoSink: null
    property bool mirrorActive: false

    signal swapRequested(string targetSubView)

    readonly property bool _vioUi: typeof iziVioCameraUi !== "undefined" && iziVioCameraUi === true
    readonly property var _payload: (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface : (typeof companyPayload !== "undefined" ? companyPayload : null)
    readonly property var _mirror: (_vioUi && typeof iziPipVideoMirror !== "undefined") ? iziPipVideoMirror : null

    Binding {
        target: root._mirror
        property: "source"
        value: root.sourceVideoSink
        when: root._mirror !== null
    }
    Binding {
        target: root._mirror
        property: "target"
        value: pipVideoOutput.videoSink
        when: root._mirror !== null
    }
    Binding {
        target: root._mirror
        property: "active"
        value: root.mirrorActive
        when: root._mirror !== null
    }

    function _selectSensor(sensor) {
        if (root._vioUi && !CrewStation.cameraAllowed) {
            CrewStation.notifyCameraBlocked()
            return
        }
        root.activeSensor = sensor
        if (root._vioUi) {
            if (root._payload) {
                root._payload.setCameraView(sensor === "RGB" ? "EO" : "IR")
            }
            return
        }
        var vs = QGroundControl.settingsManager.videoSettings
        var net = (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : null
        if (net) net.selectedCameraFeed = (sensor === "RGB" ? "EO" : "IR")
        if (vs) {
            if (sensor === "RGB") {
                vs.rtspUrl.rawValue = (net ? net.eoVideoUrl : "rtsp://192.168.144.108:554/stream=0")
            } else {
                vs.rtspUrl.rawValue = (net ? net.irVideoUrl : "rtsp://192.168.144.108:555/stream=2")
            }
            if (vs.streamEnabled && vs.streamEnabled.rawValue) {
                QGroundControl.videoManager.stopVideo()
                QGroundControl.videoManager.startVideo()
            }
        }
    }

    readonly property bool _isRgbActive: QGroundControl.videoManager.decoding
    readonly property bool _hasVehicle: CompanyTelemetry.hasVehicle
    readonly property real _heading: CompanyTelemetry.heading

    Behavior on implicitWidth { enabled: !root._resizing; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    Behavior on implicitHeight { enabled: !root._resizing; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    // Collapsed Pill Tab
    Rectangle {
        id: collapsedTab
        anchors.fill: parent
        visible: root.collapsed
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgGlass
        border.color: CompanyTheme.borderGlass
        border.width: 1

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 2

            IconVector {
                name: "video"
                size: 14
                color: CompanyTheme.djiCyan
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: "CAM"
                color: CompanyTheme.textPrimary
                font.pointSize: 7
                font.bold: true
                Layout.alignment: Qt.AlignHCenter
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.collapsed = false
        }
    }

    // Expanded Floating Live Stream Card
    Rectangle {
        id: pipCard
        anchors.fill: parent
        visible: !root.collapsed
        radius: CompanyTheme.radiusMd
        color: CompanyTheme.bgGlass
        border.color: CompanyTheme.borderGlass
        border.width: 1
        clip: true

        // Top Control Ribbon (DJI Enterprise Frosted Header)
        Rectangle {
            id: cardHeader
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 28
            color: Qt.rgba(0.04, 0.06, 0.09, 0.94)
            border.color: CompanyTheme.borderGlass
            border.width: 1
            z: 10

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 6
                spacing: 6

                // Live Stream Indicator Dot
                Rectangle {
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: root._isRgbActive ? CompanyTheme.success : CompanyTheme.warning

                    SequentialAnimation on opacity {
                        running: root._isRgbActive
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 0.3; duration: 800 }
                        NumberAnimation { from: 0.3; to: 1.0; duration: 800 }
                    }
                }

                // Title
                Text {
                    text: root.activeSensor === "RGB" ? qsTr("PAYLOAD EO") : qsTr("PAYLOAD IR")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                // Sensor Selector Pill (EO / IR)
                Row {
                    spacing: 2
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        width: 28
                        height: 18
                        radius: 3
                        color: root.activeSensor === "RGB" ? CompanyTheme.primary : CompanyTheme.bgCard
                        Text {
                            anchors.centerIn: parent
                            text: "EO"
                            color: root.activeSensor === "RGB" ? CompanyTheme.textLight : CompanyTheme.textSecondary
                            font.pointSize: 7
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root._selectSensor("RGB")
                        }
                    }

                    Rectangle {
                        width: 28
                        height: 18
                        radius: 3
                        color: root.activeSensor === "IR" ? CompanyTheme.primary : CompanyTheme.bgCard
                        Text {
                            anchors.centerIn: parent
                            text: "IR"
                            color: root.activeSensor === "IR" ? CompanyTheme.textLight : CompanyTheme.textSecondary
                            font.pointSize: 7
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root._selectSensor("IR")
                        }
                    }
                }

                // Collapse Button
                Rectangle {
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    radius: 3
                    color: minMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "—"
                        color: CompanyTheme.textSecondary
                        font.pointSize: 9
                        font.bold: true
                    }

                    MouseArea {
                        id: minMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.collapsed = true
                    }
                }
            }
        }

        // Camera Video Viewport Surface
        Rectangle {
            id: videoSurface
            anchors.top: cardHeader.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            color: "#0A0D14"

            VideoOutput {
                id: pipVideoOutput
                anchors.fill: parent
                visible: root._vioUi
                fillMode: VideoOutput.PreserveAspectFit
            }

            // Crosshair overlay
            Item {
                anchors.centerIn: parent
                width: 30
                height: 30
                opacity: 0.6

                Rectangle { anchors.centerIn: parent; width: 30; height: 1; color: CompanyTheme.djiCyan }
                Rectangle { anchors.centerIn: parent; width: 1; height: 30; color: CompanyTheme.djiCyan }
                Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: "transparent"; border.color: CompanyTheme.djiCyan; border.width: 1 }
            }

            // Sensor Placeholder / Status Graphic when no stream
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                visible: !root._isRgbActive

                IconVector {
                    name: "video"
                    size: 24
                    color: CompanyTheme.textMuted
                    Layout.alignment: Qt.AlignHCenter
                }

                Text {
                    text: root.activeSensor === "RGB" ? qsTr("OPTICAL SENSOR STANDBY") : (root._vioUi ? qsTr("IR SENSOR STANDBY") : qsTr("THERMAL SENSOR STANDBY"))
                    color: CompanyTheme.textSecondary
                    font.pointSize: 7
                    font.bold: true
                    Layout.alignment: Qt.AlignHCenter
                }

                Text {
                    text: qsTr("Tap to open full workspace")
                    color: CompanyTheme.textMuted
                    font.pointSize: 6
                    Layout.alignment: Qt.AlignHCenter
                }
            }

            // Stream Telemetry HUD Chips
            RowLayout {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 6
                spacing: 4
                z: 5

                Rectangle {
                    Layout.preferredHeight: 14
                    implicitWidth: resText.implicitWidth + 8
                    radius: 2
                    color: Qt.rgba(0.0, 0.0, 0.0, 0.6)
                    Text {
                        id: resText
                        anchors.centerIn: parent
                        text: {
                            if (!root._vioUi) {
                                return "1080P"
                            }
                            var sz = QGroundControl.videoManager.videoSize
                            return (sz && sz.height > 0) ? (sz.height + "P") : "--"
                        }
                        color: CompanyTheme.textSecondary
                        font.pointSize: 6
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                    }
                }

                Rectangle {
                    visible: !root._vioUi
                    Layout.preferredHeight: 14
                    implicitWidth: fpsText.implicitWidth + 8
                    radius: 2
                    color: Qt.rgba(0.0, 0.0, 0.0, 0.6)
                    Text {
                        id: fpsText
                        anchors.centerIn: parent
                        text: "60 FPS"
                        color: CompanyTheme.textSecondary
                        font.pointSize: 6
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                    }
                }
            }

            // Live Camera FOV Badge (bottom-right of PIP video)
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 6
                height: 18
                width: pipFovTxt.implicitWidth + 10
                radius: 4
                color: Qt.rgba(0.04, 0.06, 0.09, 0.84)
                border.color: root.activeSensor === "RGB" ? CompanyTheme.djiCyan : CompanyTheme.accent
                border.width: 1
                z: 12

                Text {
                    id: pipFovTxt
                    anchors.centerIn: parent
                    text: root.activeSensor === "RGB"
                        ? qsTr("FOV %1×%2").arg(CompanyTelemetry.rgbHfovStr).arg(CompanyTelemetry.rgbVfovStr)
                        : qsTr("IR %1×%2").arg(CompanyTelemetry.thermalHfovStr).arg(CompanyTelemetry.thermalVfovStr)
                    color: root.activeSensor === "RGB" ? CompanyTheme.djiCyan : CompanyTheme.accent
                    font.pointSize: 6.5
                    font.bold: true
                    font.family: CompanyTheme.fontMono
                }
            }

            VideoTimeLabel {
                videoSink: pipVideoOutput.videoSink
                active: root.visible && !root.collapsed && root._vioUi && root._isRgbActive
                small: true
                marginBottom: 28
                z: 6
            }

            // Click anywhere on video surface to swap to full camera workspace
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.swapRequested(root.activeSensor === "RGB" ? "RGB_CAM" : "IR_CAM")
                }
            }
        }
    }
    // Resize grip: the card is anchored top-right, so it grows towards the bottom-left
    MouseArea {
        id: resizeGrip
        visible: !root.collapsed
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: 18
        height: 18
        z: 50
        hoverEnabled: true
        cursorShape: Qt.SizeBDiagCursor
        preventStealing: true

        property real _startX: 0
        property real _startY: 0
        property real _startWidth: 0

        onPressed: (mouse) => {
            var p = resizeGrip.mapToItem(null, mouse.x, mouse.y)
            resizeGrip._startX = p.x
            resizeGrip._startY = p.y
            resizeGrip._startWidth = root._cardWidth
            root._resizing = true
        }
        onPositionChanged: (mouse) => {
            if (!resizeGrip.pressed) {
                return
            }
            var p = resizeGrip.mapToItem(null, mouse.x, mouse.y)
            var grow = Math.max(resizeGrip._startX - p.x, (p.y - resizeGrip._startY) / root._aspect)
            pipSizeSettings.cardWidth = Math.min(Math.max(resizeGrip._startWidth + grow, root._minCardWidth), root._maxCardWidth)
        }
        onReleased: root._resizing = false
        onCanceled: root._resizing = false

        Canvas {
            anchors.fill: parent
            opacity: resizeGrip.containsMouse || resizeGrip.pressed ? 1.0 : 0.6
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.strokeStyle = CompanyTheme.djiCyan
                ctx.lineWidth = 1.5
                for (var i = 1; i <= 3; i++) {
                    ctx.beginPath()
                    ctx.moveTo(3, height - 3 - i * 4)
                    ctx.lineTo(3 + i * 4, height - 3)
                    ctx.stroke()
                }
            }
        }
    }
}
