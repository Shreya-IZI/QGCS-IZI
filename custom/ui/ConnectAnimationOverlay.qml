pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Company.UI

// Full-window animation shown while a link started from the Connect Vehicle card comes up.
// The connecting phase lasts at least _minConnectMs; the result (success ✓ or blocked ✕) follows,
// and a failure ends in an error popup with Close / Retry.
Item {
    id: root

    // "idle" | "connecting" | "success" | "failed" | "error"
    property string phase: "idle"
    // True once the link itself is open (drives the "Waiting for heartbeat" step)
    property bool linkOpen: false
    property string failReason: ""

    signal retryRequested()
    signal successFinished()

    readonly property int _minConnectMs: 2400
    readonly property int _vehicleStepMs: 400
    property double _startedAt: 0
    property int _elapsed: 0
    property string _pendingResult: ""
    property int _resultAt: 0

    readonly property bool _active: phase !== "idle"
    readonly property bool _connecting: phase === "connecting"
    readonly property bool _failedLook: phase === "failed" || phase === "error"
    readonly property bool _step2Lit: _connecting && linkOpen && _elapsed >= 800
    readonly property bool _step3Lit: _connecting && _pendingResult === "success" && _elapsed >= Math.max(1600, _resultAt)

    readonly property color _accent: CompanyTheme.brandRed
    readonly property bool  _light: CompanyTheme.isSunlightMode
    readonly property color _nodeFill: _light ? CompanyTheme.bgCard : Qt.rgba(0.06, 0.07, 0.08, 0.95)
    // Foreground drawn on the overlay's own surfaces (white in dark mode, near-black in light mode)
    readonly property color _ink: _light ? CompanyTheme.textPrimary : "#FFFFFF"

    anchors.fill: parent
    z: 2100
    visible: _active || backdrop.opacity > 0

    function start() {
        _pendingResult = ""
        _resultAt = 0
        _elapsed = 0
        _startedAt = Date.now()
        failReason = ""
        phase = "connecting"
        trackFill.width = 0
        fillAnim.restart()
        tickTimer.restart()
    }

    function succeed() {
        if (phase !== "connecting") {
            return
        }
        _pendingResult = "success"
        _resultAt = _elapsed
    }

    function fail(reason) {
        if (phase !== "connecting") {
            return
        }
        failReason = reason
        _pendingResult = "failed"
        _resultAt = _elapsed
    }

    function _onTick() {
        _elapsed = Date.now() - _startedAt
        if (_pendingResult === "success" && _elapsed >= Math.max(_minConnectMs, _resultAt + _vehicleStepMs)) {
            tickTimer.stop()
            fillAnim.stop()
            phase = "success"
            finishFill.restart()
            successHoldTimer.restart()
        } else if (_pendingResult === "failed" && _elapsed >= _minConnectMs) {
            tickTimer.stop()
            fillAnim.stop()
            phase = "failed"
            errorDelayTimer.restart()
        }
    }

    Timer {
        id: tickTimer
        interval: 50
        repeat: true
        onTriggered: root._onTick()
    }

    // Let the operator see "Connection established" before handing over to the map view
    Timer {
        id: successHoldTimer
        interval: 1300
        onTriggered: {
            root.phase = "idle"
            root.successFinished()
        }
    }

    Timer {
        id: errorDelayTimer
        interval: 900
        onTriggered: root.phase = "error"
    }

    // Dims whatever is underneath (landing page) and blocks input while active
    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: root._light ? Qt.rgba(0.95, 0.95, 0.96, 0.86) : Qt.rgba(0.01, 0.02, 0.03, 0.78)
        opacity: root._active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
        }
    }

    // ---- Stage: GCS node — link track — drone node ----
    ColumnLayout {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.42 - implicitHeight / 2)
        width: Math.min(760, parent.width - 48)
        spacing: 34
        opacity: root._active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 350 } }

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            // GCS node
            ColumnLayout {
                spacing: 10
                Layout.preferredWidth: 130

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 112
                    Layout.preferredHeight: 112

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: root._nodeFill
                        border.color: root._light ? CompanyTheme.borderCard : "transparent"
                        border.width: 1
                    }

                    // Spinner arc while connecting
                    Canvas {
                        id: spinner
                        anchors.fill: parent
                        anchors.margins: -6
                        visible: root._connecting
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            ctx.lineWidth = 3
                            ctx.lineCap = "round"
                            ctx.strokeStyle = root._accent
                            ctx.beginPath()
                            ctx.arc(width / 2, height / 2, width / 2 - 2, -Math.PI / 2, 0)
                            ctx.stroke()
                        }
                        RotationAnimation on rotation {
                            running: spinner.visible
                            from: 0
                            to: 360
                            duration: 1000
                            loops: Animation.Infinite
                        }
                    }

                    IziLogo {
                        anchors.centerIn: parent
                        width: 52
                        height: 39
                        color: root._ink
                        accentColor: root._accent
                    }
                }

                GcsWordmark {
                    Layout.alignment: Qt.AlignHCenter
                    letterHeight: 16
                }
            }

            // Link track
            Item {
                id: track
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                Layout.bottomMargin: 30

                // Dashed base line
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    spacing: 8
                    clip: true

                    Repeater {
                        model: Math.ceil(track.width / 18)
                        Rectangle {
                            width: 10
                            height: 4
                            radius: 2
                            color: root._light ? Qt.rgba(0, 0, 0, 0.18) : Qt.rgba(1, 1, 1, 0.22)
                        }
                    }
                }

                Rectangle {
                    id: trackFill
                    anchors.verticalCenter: parent.verticalCenter
                    height: 4
                    radius: 2
                    color: root._failedLook ? Qt.rgba(0.89, 0.07, 0.11, 0.55) : root._accent

                    // Holds at ~85 % until the real result arrives
                    NumberAnimation on width {
                        id: fillAnim
                        running: false
                        from: 0
                        to: track.width * 0.85
                        duration: root._minConnectMs
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation on width {
                        id: finishFill
                        running: false
                        to: track.width
                        duration: 250
                        easing.type: Easing.OutCubic
                    }
                }

                // Data packets travelling along the filled part
                Repeater {
                    model: 2
                    Rectangle {
                        id: packet
                        required property int index
                        width: 12
                        height: 12
                        radius: 6
                        y: track.height / 2 - 6
                        color: root._ink
                        visible: root._connecting

                        SequentialAnimation on x {
                            running: packet.visible
                            loops: Animation.Infinite
                            PauseAnimation { duration: packet.index * 400 }
                            NumberAnimation { from: -6; to: Math.max(0, trackFill.width - 6); duration: 800 }
                        }
                        SequentialAnimation on opacity {
                            running: packet.visible
                            loops: Animation.Infinite
                            PauseAnimation { duration: packet.index * 400 }
                            NumberAnimation { from: 0; to: 1; duration: 100 }
                            PauseAnimation { duration: 600 }
                            NumberAnimation { from: 1; to: 0; duration: 100 }
                        }
                    }
                }

                // Break marker where the link stalled
                Rectangle {
                    x: trackFill.width - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    height: 40
                    radius: 20
                    color: root._accent
                    visible: root._failedLook
                    scale: visible ? 1 : 0.5
                    Behavior on scale { NumberAnimation { duration: 450; easing.type: Easing.OutBack } }

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: "#FFFFFF"
                        font.pixelSize: 18
                        font.bold: true
                    }
                }
            }

            // Drone node
            ColumnLayout {
                spacing: 10
                Layout.preferredWidth: 130

                Item {
                    id: droneNode
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 112
                    Layout.preferredHeight: 112

                    // Radar rings while connecting
                    Repeater {
                        model: 2
                        Rectangle {
                            id: ring
                            required property int index
                            anchors.fill: parent
                            radius: width / 2
                            color: "transparent"
                            border.color: root._accent
                            border.width: 2
                            visible: root._connecting
                            opacity: 0

                            ParallelAnimation {
                                running: ring.visible
                                loops: Animation.Infinite
                                SequentialAnimation {
                                    PauseAnimation { duration: ring.index * 600 }
                                    NumberAnimation { target: ring; property: "scale"; from: 0.7; to: 1.9; duration: 1200; easing.type: Easing.OutQuad }
                                }
                                SequentialAnimation {
                                    PauseAnimation { duration: ring.index * 600 }
                                    NumberAnimation { target: ring; property: "opacity"; from: 0.75; to: 0; duration: 1200 }
                                }
                            }
                        }
                    }

                    // Positioned by x (not anchors) so the blocked-link shake can move it
                    Rectangle {
                        id: droneCircle
                        x: 0
                        y: 0
                        width: parent.width
                        height: parent.height
                        radius: width / 2
                        color: root.phase === "success" ? root._accent
                                                        : (root._failedLook ? (root._light ? CompanyTheme.bgCardElevated : Qt.rgba(0.16, 0.17, 0.20, 0.95))
                                                                            : root._nodeFill)
                        border.color: root._light && root.phase !== "success" ? CompanyTheme.borderCard : "transparent"
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 300 } }

                        Image {
                            id: droneIcon
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (parent.height - height) / 2
                            width: 60
                            height: 60
                            source: "qrc:/res/images/connect_drone.png"
                            sourceSize.width: 128
                            sourceSize.height: 128
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                            smooth: true
                            opacity: root._failedLook ? 0.4 : 1.0
                            Behavior on opacity { NumberAnimation { duration: 300 } }

                            // The artwork is white: darken it on the light circle (it stays white on the red success fill)
                            layer.enabled: root._light && root.phase !== "success"
                            layer.effect: MultiEffect {
                                colorization: 1.0
                                colorizationColor: CompanyTheme.textPrimary
                            }

                            SequentialAnimation on y {
                                running: root._active && !root._failedLook
                                loops: Animation.Infinite
                                NumberAnimation { from: 26; to: 21; duration: 800; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 21; to: 26; duration: 800; easing.type: Easing.InOutSine }
                            }
                        }
                    }

                    // Success badge
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: -4
                        width: 38
                        height: 38
                        radius: 19
                        color: "#FFFFFF"
                        visible: root.phase === "success"
                        scale: visible ? 1 : 0.5
                        Behavior on scale { NumberAnimation { duration: 450; easing.type: Easing.OutBack } }

                        Text {
                            anchors.centerIn: parent
                            text: "✓"
                            color: root._accent
                            font.pixelSize: 22
                            font.bold: true
                        }
                    }

                    // Shake when the link is blocked
                    SequentialAnimation {
                        id: shakeAnim
                        NumberAnimation { target: droneCircle; property: "x"; to: -7; duration: 80 }
                        NumberAnimation { target: droneCircle; property: "x"; to: 6; duration: 90 }
                        NumberAnimation { target: droneCircle; property: "x"; to: -4; duration: 90 }
                        NumberAnimation { target: droneCircle; property: "x"; to: 3; duration: 90 }
                        NumberAnimation { target: droneCircle; property: "x"; to: 0; duration: 80 }
                    }

                    Connections {
                        target: root
                        function onPhaseChanged() {
                            if (root.phase === "failed") {
                                shakeAnim.restart()
                            }
                        }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Vehicle")
                    color: CompanyTheme.textPrimary
                    font.pixelSize: 13
                    font.bold: true
                    font.letterSpacing: 0.5
                }
            }
        }

        // Progress steps while connecting
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 34
            visible: root._connecting

            Repeater {
                model: [
                    { label: qsTr("Opening link"), lit: true },
                    { label: qsTr("Waiting for heartbeat"), lit: root._step2Lit },
                    { label: qsTr("Receiving telemetry"), lit: root._step3Lit }
                ]

                RowLayout {
                    id: step
                    required property var modelData
                    spacing: 9

                    Rectangle {
                        width: 10
                        height: 10
                        radius: 5
                        color: step.modelData.lit ? root._accent : (root._light ? Qt.rgba(0, 0, 0, 0.18) : Qt.rgba(1, 1, 1, 0.25))
                        Behavior on color { ColorAnimation { duration: 300 } }
                    }

                    Text {
                        text: step.modelData.label
                        color: step.modelData.lit ? root._ink : CompanyTheme.textMuted
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        Behavior on color { ColorAnimation { duration: 300 } }
                    }
                }
            }
        }

        // Result text
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8
            visible: root.phase === "success" || root._failedLook

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: root.phase === "success" ? qsTr("Connection established") : qsTr("Connection blocked")
                // Light mode uses a deeper red so the title keeps contrast on the pale backdrop
                color: root.phase === "success" ? root._ink : (root._light ? "#C8102E" : "#FF6B70")
                font.pixelSize: 26
                font.weight: Font.ExtraBold
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                visible: root._failedLook && root.failReason !== ""
                text: root.failReason
                color: CompanyTheme.textSecondary
                font.pixelSize: 14
            }
        }
    }

    // ---- Error popup (after the blocked visual) ----
    Rectangle {
        id: errorPopup
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.phase === "error" ? 62 : 40
        width: Math.min(460, parent.width - 48)
        height: popupColumn.implicitHeight + 44
        radius: 14
        color: root._light ? CompanyTheme.bgCard : Qt.rgba(0.05, 0.06, 0.07, 0.97)
        border.color: root._light ? CompanyTheme.borderCard : "transparent"
        border.width: 1
        visible: opacity > 0
        opacity: root.phase === "error" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: popupColumn
            anchors.fill: parent
            anchors.margins: 22
            spacing: 18

            RowLayout {
                spacing: 14

                Rectangle {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    radius: 18
                    color: root._accent

                    Text {
                        anchors.centerIn: parent
                        text: "!"
                        color: "#FFFFFF"
                        font.pixelSize: 18
                        font.bold: true
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Couldn't connect to the vehicle")
                    color: CompanyTheme.textPrimary
                    font.pixelSize: 17
                    font.weight: Font.ExtraBold
                    wrapMode: Text.WordWrap
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                Repeater {
                    model: [
                        { label: qsTr("Close"), primary: false },
                        { label: qsTr("Retry"), primary: true }
                    ]

                    Rectangle {
                        id: popupButton
                        required property var modelData
                        implicitWidth: popupLabel.implicitWidth + 40
                        implicitHeight: 38
                        radius: height / 2
                        color: modelData.primary
                               ? (popupMouse.containsMouse ? CompanyTheme.brandRedHover : CompanyTheme.brandRed)
                               : (root._light ? (popupMouse.containsMouse ? CompanyTheme.tintStrong : CompanyTheme.tintSoft)
                                              : (popupMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.08)))
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Text {
                            id: popupLabel
                            anchors.centerIn: parent
                            text: popupButton.modelData.label
                            color: popupButton.modelData.primary ? CompanyTheme.textLight : root._ink
                            font.pixelSize: 13
                            font.bold: true
                        }

                        MouseArea {
                            id: popupMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (popupButton.modelData.primary) {
                                    root.start()
                                    root.retryRequested()
                                } else {
                                    root.phase = "idle"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
