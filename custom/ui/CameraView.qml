// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia
import QtPositioning
import QGroundControl
import QGroundControl.Controls
import Company.UI

Item {
    id: root

    // Supported Modes: "RGB_ONLY", "THERMAL_ONLY", "SIDE_BY_SIDE", "PIP"
    property string currentMode: "RGB_ONLY"
    property bool showGimbalPad: false
    property bool hasMapPip: false
    property real mapPipClearance: 292
    property bool showHudOverlay: true

    focus: true
    Component.onCompleted: root.forceActiveFocus()
    onVisibleChanged: {
        if (visible) {
            root.forceActiveFocus()
        } else {
            root.releaseGimbalKeys()
        }
    }
    // A key released while focus is elsewhere never reaches this view, and the gimbal keeps slewing until told to stop
    onActiveFocusChanged: if (!activeFocus) root.releaseGimbalKeys()

    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive) {
                root.releaseGimbalKeys()
            }
        }
    }

    // ------------------------------------------------------------------------
    // Operator Keyboard Hotkeys for Tactical Gimbal & Camera
    // ------------------------------------------------------------------------
    property bool _keyUp: false
    property bool _keyDown: false
    property bool _keyLeft: false
    property bool _keyRight: false

    function _sendKeyGimbalRate() {
        var pitch = ((_keyUp ? 1 : 0) - (_keyDown ? 1 : 0)) * gimbalControlPanel.pitchSpeed
        var yaw = ((_keyRight ? 1 : 0) - (_keyLeft ? 1 : 0)) * gimbalControlPanel.panSpeed
        gimbalControlPanel.sendGimbalMove(pitch, yaw, true)
    }

    function _setGimbalKey(key, held) {
        if (key === Qt.Key_Up || key === Qt.Key_W) {
            _keyUp = held
        } else if (key === Qt.Key_Down || key === Qt.Key_S) {
            _keyDown = held
        } else if (key === Qt.Key_Left || key === Qt.Key_A) {
            _keyLeft = held
        } else if (key === Qt.Key_Right || key === Qt.Key_D) {
            _keyRight = held
        } else {
            return false
        }
        _sendKeyGimbalRate()
        return true
    }

    function releaseGimbalKeys() {
        if (!(_keyUp || _keyDown || _keyLeft || _keyRight)) {
            return
        }
        _keyUp = false
        _keyDown = false
        _keyLeft = false
        _keyRight = false
        _sendKeyGimbalRate()
    }

    Keys.onPressed: function(event) {
        if (event.isAutoRepeat) return
        if (root._setGimbalKey(event.key, true)) {
            event.accepted = true
        } else if (event.key === Qt.Key_X) {
            root.releaseGimbalKeys()
            CompanyTelemetry.resetGimbal()
            toastText.text = qsTr("GIMBAL RESET")
            toastAnim.restart()
            event.accepted = true
        } else if (event.key === Qt.Key_C) {
            gimbalControlPanel.centerGimbalPos()
            toastText.text = qsTr("GIMBAL CENTERED")
            toastAnim.restart()
            event.accepted = true
        } else if (event.key === Qt.Key_N) {
            gimbalControlPanel.sendGimbalMove(-90, 0, false)
            toastText.text = qsTr("GIMBAL NADIR (-90°)")
            toastAnim.restart()
            event.accepted = true
        } else if (event.key === Qt.Key_Space) {
            root.triggerSnapshot()
            event.accepted = true
        } else if (event.key === Qt.Key_R) {
            root.toggleRecording()
            event.accepted = true
        } else if (event.key === Qt.Key_G) {
            root.showGimbalPad = !root.showGimbalPad
            event.accepted = true
        } else if (event.key === Qt.Key_H) {
            root.showHudOverlay = !root.showHudOverlay
            toastText.text = root.showHudOverlay ? qsTr("HUD OVERLAY ENABLED") : qsTr("HUD OVERLAY HIDDEN")
            toastAnim.restart()
            event.accepted = true
        }
    }

    Keys.onReleased: function(event) {
        if (event.isAutoRepeat) return
        if (root._setGimbalKey(event.key, false)) {
            event.accepted = true
        }
    }

    // ------------------------------------------------------------------------
    // Stream Health & Auto-Reconnect Watchdog
    // ------------------------------------------------------------------------
    property int streamStallCounter: 0
    property bool isStreamStalled: false

    function reconnectStream() {
        toastText.text = qsTr("RECONNECTING VIDEO STREAM...")
        toastAnim.restart()
        QGroundControl.videoManager.stopVideo()
        streamStallCounter = 0
        isStreamStalled = false
        reconnectDelayTimer.start()
    }

    Timer {
        id: reconnectDelayTimer
        interval: 100
        repeat: false
        onTriggered: QGroundControl.videoManager.startVideo()
    }

    Timer {
        id: streamWatchdogTimer
        interval: 1000
        running: root.visible
        repeat: true
        onTriggered: {
            var vs = QGroundControl.settingsManager.videoSettings
            if (vs && vs.streamEnabled && vs.streamEnabled.rawValue) {
                if (QGroundControl.videoManager.decoding) {
                    root.streamStallCounter = 0
                    root.isStreamStalled = false
                } else if (QGroundControl.videoManager.hasVideo) {
                    root.streamStallCounter++
                    if (root.streamStallCounter >= 5) {
                        root.isStreamStalled = true
                    }
                }
            }
        }
    }

    readonly property bool _isNarrow: width < 1024 || ScreenTools.isMobile
    readonly property var _netSettings: (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : (typeof companyNetworkSettings !== "undefined" ? companyNetworkSettings : null)

    // Chandipur VIO G1 camera UI: view/palette switch on the camera, one RTSP stream (undefined in Tethered)
    readonly property bool _vioUi: typeof iziVioCameraUi !== "undefined" && iziVioCameraUi === true
    readonly property var _payload: (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface : (typeof companyPayload !== "undefined" ? companyPayload : null)
    readonly property bool _vioCameraConnected: _vioUi && _payload !== null && _payload.cameraConnected
    readonly property var rgbVideoSink: rgbVideoOutput.videoSink

    readonly property bool _isRgbActive: QGroundControl.videoManager.decoding
    readonly property bool _isThermalActive: QGroundControl.videoManager.hasThermal || QGroundControl.videoManager.thermalDecoding

    // ------------------------------------------------------------------------
    // Authoritative Millisecond Video Timestamp (Synced to Drone GPS Epoch)
    // ------------------------------------------------------------------------
    property string utcTimestampStr: ""
    property string hmsMsTimestampStr: ""
    property string utcDateStr: ""

    function _padNumber(n, len) {
        var s = String(n);
        while (s.length < len) s = "0" + s;
        return s;
    }

    Timer {
        id: utcTimer
        interval: 100 // 10 Hz refresh to prevent GC pressure and event-loop lag
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            var nowMs = CompanyTelemetry.getCurrentDroneTimeMs();
            var d = new Date(nowMs);
            var y = d.getUTCFullYear();
            var mo = _padNumber(d.getUTCMonth() + 1, 2);
            var day = _padNumber(d.getUTCDate(), 2);
            var h = _padNumber(d.getUTCHours(), 2);
            var m = _padNumber(d.getUTCMinutes(), 2);
            var s = _padNumber(d.getUTCSeconds(), 2);
            var ms = _padNumber(d.getUTCMilliseconds(), 3);

            root.hmsMsTimestampStr = h + ":" + m + ":" + s + ":" + ms;
            root.utcDateStr = y + "-" + mo + "-" + day;
            root.utcTimestampStr = y + "-" + mo + "-" + day + " " + h + ":" + m + ":" + s + "." + ms + " Z";
        }
    }

    // ------------------------------------------------------------------------
    // Video Recording Timer State
    // ------------------------------------------------------------------------
    property int recordingElapsedSec: 0
    readonly property string recordingElapsedStr: {
        var h = Math.floor(recordingElapsedSec / 3600);
        var m = Math.floor((recordingElapsedSec % 3600) / 60);
        var s = recordingElapsedSec % 60;
        function pad(n) { return (n < 10 ? "0" : "") + n; }
        return (h > 0 ? pad(h) + ":" : "") + pad(m) + ":" + pad(s);
    }

    Timer {
        id: recTimer
        interval: 1000
        running: QGroundControl.videoManager.recording
        repeat: true
        onTriggered: root.recordingElapsedSec++
    }

    // ------------------------------------------------------------------------
    // Video Stream Telemetry Helpers
    // ------------------------------------------------------------------------
    readonly property string videoResolutionStr: {
        var sz = QGroundControl.videoManager.videoSize;
        if (sz && sz.width > 0 && sz.height > 0) {
            return sz.width + "x" + sz.height;
        }
        var cam = CompanyTelemetry._activeCamera;
        if (cam && cam.currentStreamInstance && cam.currentStreamInstance.resolution && cam.currentStreamInstance.resolution.width > 0) {
            return cam.currentStreamInstance.resolution.width + "x" + cam.currentStreamInstance.resolution.height;
        }
        if (root._vioUi) {
            return "--";
        }
        return (root._isRgbActive || root._isThermalActive) ? "1920x1080" : "--";
    }

    readonly property string streamFpsStr: {
        var cam = CompanyTelemetry._activeCamera;
        if (cam && cam.currentStreamInstance && cam.currentStreamInstance.framerate > 0) {
            return Math.round(cam.currentStreamInstance.framerate) + " FPS";
        }
        if (root._vioUi) {
            return "-- FPS";
        }
        return (root._isRgbActive || root._isThermalActive) ? "30 FPS" : "-- FPS";
    }

    // ------------------------------------------------------------------------
    // Action Handlers
    // ------------------------------------------------------------------------
    function triggerSnapshot() {
        // Taken first so the photo names and log entries of this press share one timestamp
        var captureMs = CompanyCsvLogger.snapshotTimeMs();
        var fileName = "IZI_SNAP_" + CompanyCsvLogger.snapshotFileStamp() + ".jpg";
        var captureCoord = QtPositioning.coordinate();
        if (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle.coordinate.isValid) {
            var droneCoord = CompanyTelemetry.activeVehicle.coordinate;
            captureCoord = QtPositioning.coordinate(droneCoord.latitude, droneCoord.longitude, CompanyTelemetry.altitudeAMSL);
        }
        // A connected camera logs the photo itself; otherwise the PC copy is the only one
        var logPcCopy = root._vioUi && !root._vioCameraConnected;
        shutterFlashAnim.restart();
        toastText.text = qsTr("CAPTURING SNAPSHOT...");
        toastAnim.restart();

        // 1. Send drone hardware trigger if active
        // In VIO mode the payload adapter triggers the camera SD photo itself
        var cam = CompanyTelemetry._activeCamera;
        if (!root._vioUi && cam && cam.capturesPhotos) {
            cam.takePhoto();
        }

        // 2. Trigger payload interface (which also saves high-res tactical snapshot to phone storage)
        if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) {
            CompanyPayloadInterface.triggerSnapshot();
        } else if (typeof companyPayload !== "undefined" && companyPayload) {
            companyPayload.triggerSnapshot();
        }

        // 3. Perform visual grab of videoCanvas to save directly to phone storage
        var targetDir = "";
        if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.photoSaveDirectory) {
            targetDir = CompanyPayloadInterface.photoSaveDirectory();
        } else if (QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings) {
            targetDir = QGroundControl.settingsManager.appSettings.photoSavePath;
        }

        if (targetDir && targetDir !== "") {
            var fullPath = targetDir + "/" + fileName;

            videoCanvas.grabToImage(function(result) {
                var success = result.saveToFile(fullPath);
                if (success) {
                    if (captureCoord.isValid && (captureCoord.latitude !== 0 || captureCoord.longitude !== 0)) {
                        ImageAcquisitionManager.geotagImage(fullPath, captureCoord, captureMs);
                    }
                    if (logPcCopy) {
                        CompanyCsvLogger.logVehicleSnapshot(fileName, captureMs);
                    }
                    toastText.text = qsTr("SAVED TO STORAGE: ") + fileName;
                    toastAnim.restart();
                    if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.notifyMediaScan) {
                        CompanyPayloadInterface.notifyMediaScan(fullPath);
                    }
                }
            });
        }
    }

    function toggleRecording() {
        if (root._vioUi) {
            // PC recording (VideoManager) and camera SD recording are started/stopped together
            if (QGroundControl.videoManager.recording) {
                QGroundControl.videoManager.stopRecording();
                if (root._payload && root._payload.isRecording) {
                    root._payload.stopRecording();
                }
            } else {
                QGroundControl.videoManager.startRecording();
                if (root._payload && !root._payload.isRecording) {
                    root._payload.startRecording();
                }
            }
            return;
        }
        var cam = CompanyTelemetry._activeCamera;
        if (QGroundControl.videoManager.recording) {
            QGroundControl.videoManager.stopRecording();
            if (cam && cam.capturesVideo) {
                cam.stopVideoRecording();
            }
        } else {
            QGroundControl.videoManager.startRecording();
            if (cam && cam.capturesVideo) {
                cam.startVideoRecording();
            }
        }
        if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) {
            CompanyPayloadInterface.toggleRecording();
        } else if (typeof companyPayload !== "undefined" && companyPayload) {
            companyPayload.toggleRecording();
        }
    }

    property real digitalZoom: 1.0

    function _isVioViewSelected(viewId) {
        if (!root._payload) {
            return false;
        }
        var view = root._payload.cameraView;
        return view === viewId || (viewId === "PIP" && view === "PIP_IR");
    }

    // The VIO composes EO / IR / split / PiP itself, so the GCS keeps one full-screen stream
    function selectVioView(viewId) {
        if (!root._payload) {
            return;
        }
        root._payload.setCameraView(viewId);
        var labels = { "EO": qsTr("NORMAL / EO VIEW"), "IR": qsTr("IR VIEW"), "DUAL": qsTr("DUAL SPLIT VIEW"),
                       "PIP": qsTr("PICTURE-IN-PICTURE (EO MAIN)"), "PIP_IR": qsTr("PICTURE-IN-PICTURE (IR MAIN)") };
        toastText.text = (labels[viewId] || viewId) + (root._vioCameraConnected ? "" : qsTr(" - CAMERA NOT CONNECTED"));
        toastAnim.restart();
    }

    function selectVioPalette(paletteId, label) {
        if (!root._payload) {
            return;
        }
        root._payload.setThermalPalette(paletteId);
        toastText.text = qsTr("IR PALETTE: ") + label;
        toastAnim.restart();
    }

    // Where a point on videoCanvas lies relative to the camera axis, as tangents (distance off-axis per unit ahead).
    // Null outside the picture.
    function viewOffsetAt(canvasX, canvasY) {
        var inThermal = thermalFrame.visible && thermalFrame.contains(thermalFrame.mapFromItem(videoCanvas, canvasX, canvasY));
        var output = inThermal ? thermalVideoOutput : rgbVideoOutput;
        if (output.sourceRect.width <= 0 || output.contentRect.width <= 0 || (!inThermal && !rgbFrame.visible)) {
            return null;
        }
        // mapFromItem removes the digital zoom, so this is a position on the unzoomed picture
        var point = output.mapFromItem(videoCanvas, canvasX, canvasY);
        var picture = output.contentRect;
        var halfWidth = picture.width / 2;
        var dx = point.x - (picture.x + halfWidth);
        var dy = point.y - (picture.y + picture.height / 2);
        if (Math.abs(dx) > halfWidth || Math.abs(dy) > picture.height / 2) {
            return null;
        }
        if (root._vioUi && root._payload && root._payload.cameraView === "DUAL") {
            // Two full pictures share the stream, each half as wide
            halfWidth /= 2;
            dx += dx < 0 ? halfWidth : -halfWidth;
        }
        var vioFov = root._vioCameraConnected && root._payload.fov > 0.1;
        var hfov = vioFov ? root._payload.fov
                          : (inThermal ? CompanyTelemetry.effectiveThermalHfov : CompanyTelemetry.effectiveRgbHfov);
        if (!inThermal) {
            var offset = LensCalibration.offsetAt(0.5 + dx / (2 * halfWidth), 0.5 + dy / picture.height,
                                                  picture.height / (2 * halfWidth), hfov,
                                                  vioFov || CompanyTelemetry.hasRgbHfov);
            return { right: offset.x, down: offset.y };
        }
        var scale = Math.tan(hfov * Math.PI / 360) / halfWidth;
        return { right: dx * scale, down: dy * scale };
    }

    // Pitch and nose-relative yaw the gimbal has now, or null when it should report them but does not
    function currentGimbalAngles() {
        var gimbal = CompanyTelemetry._activeGimbal;
        var pitch = NaN;
        var yaw = NaN;
        if (gimbal) {
            pitch = gimbal.absolutePitch.rawValue;
            yaw = gimbal.bodyYaw.rawValue;
        } else if (CompanyCsvLogger.hasLiveGimbalAttitude()) {
            pitch = CompanyCsvLogger.lastGimbalPitch();
            yaw = CompanyCsvLogger.lastGimbalBodyYaw();
        } else if (!CompanyTelemetry.payloadGimbalAvailable) {
            // Simple mounts never report their angle; the last commanded one is the best estimate
            pitch = gimbalControlPanel.targetPitchDeg;
            yaw = gimbalControlPanel.targetYawDeg;
        }
        return isNaN(pitch) || isNaN(yaw) ? null : { pitch: pitch, yaw: yaw };
    }

    // Gimbal angles that centre a point seen off-axis. Adding the offsets directly would be wrong once the camera
    // looks down, where a small sideways offset needs a large yaw.
    function anglesToward(pitchDeg, yawDeg, right, down) {
        var pitch = pitchDeg * Math.PI / 180;
        var forward = Math.cos(pitch) + down * Math.sin(pitch);
        var up = Math.sin(pitch) - down * Math.cos(pitch);
        var yaw = yawDeg + Math.atan2(right, forward) * 180 / Math.PI;
        return {
            pitch: Math.atan2(up, Math.sqrt(right * right + forward * forward)) * 180 / Math.PI,
            yaw: yaw - 360 * Math.round(yaw / 360)
        };
    }

    function stepZoom(direction) {
        if (direction > 0) {
            digitalZoom = Math.min(8.0, Math.round((digitalZoom + 0.5) * 10) / 10)
        } else {
            digitalZoom = Math.max(1.0, Math.round((digitalZoom - 0.5) * 10) / 10)
        }
        var cam = CompanyTelemetry._activeCamera;
        if (cam && cam.hasZoom) {
            cam.stepZoom(direction);
        } else if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) {
            CompanyPayloadInterface.stepZoom(direction);
        } else if (typeof companyPayload !== "undefined" && companyPayload) {
            companyPayload.stepZoom(direction);
        }
    }

    // React to video manager updates
    Connections {
        target: QGroundControl.videoManager
        function onImageFileChanged() {
            var fullPath = QGroundControl.videoManager.imageFile;
            if (fullPath && fullPath !== "") {
                var fileName = fullPath.substring(fullPath.lastIndexOf("/") + 1);
                toastText.text = qsTr("SAVED: ") + fileName;
            }
        }
        function onRecordingChanged() {
            if (QGroundControl.videoManager.recording) {
                root.recordingElapsedSec = 0;
            }
        }
    }

    // React to payload interface snapshot signals
    Connections {
        target: (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface : ((typeof companyPayload !== "undefined" && companyPayload) ? companyPayload : null)
        function onSnapshotCaptured(filePath) {
            if (filePath && filePath !== "") {
                var fName = filePath.substring(filePath.lastIndexOf("/") + 1);
                toastText.text = qsTr("SAVED: ") + fName;
                toastAnim.restart();
            }
        }
    }

    // Surface VIO command failures (no ACK, rejected parameter) to the operator
    Connections {
        target: (typeof gremsyVio !== "undefined" && gremsyVio) ? gremsyVio : null
        function onLastErrorChanged() {
            if (gremsyVio.lastError !== "") {
                toastText.text = gremsyVio.lastError;
                toastAnim.restart();
            }
        }
    }

    // ------------------------------------------------------------------------
    // Deep Tactical Background
    // ------------------------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        color: CompanyTheme.bgApp
    }

    // ------------------------------------------------------------------------
    // Primary Video Canvas Container
    // ------------------------------------------------------------------------
    Item {
        id: videoCanvas
        anchors.fill: parent

        // --------------------------------------------------------------------
        // Attitude / Compass HUD Overlay (Bottom-Right, out of center video, collapsible)
        // --------------------------------------------------------------------
        AttitudeHorizonHUD {
            id: videoHudOverlay
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.bottomMargin: 60
            anchors.rightMargin: 78
            width: collapsed ? 48 : (root._isNarrow ? 220 : 256)
            height: collapsed ? 36 : (root._isNarrow ? 148 : 176)
            z: 22
            visible: root.showHudOverlay && (root.currentMode !== "STANDBY") && CompanyTelemetry.hasVehicle
            opacity: 0.92
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        }

        // --------------------------------------------------------------------
        // Tap-to-Point / POI Target Acquisition Handler
        // Double-click on live video centers the gimbal on the targeted point
        // --------------------------------------------------------------------
        MouseArea {
            id: roiMouseArea
            anchors.fill: parent
            z: 8
            onClicked: root.forceActiveFocus()
            onDoubleClicked: (mouse) => {
                if (!CompanyTelemetry.hasVehicle && !CompanyTelemetry.payloadGimbalAvailable) return
                var offset = root.viewOffsetAt(mouse.x, mouse.y)
                if (!offset) {
                    toastText.text = qsTr("NO VIDEO AT THIS POINT")
                    toastAnim.restart()
                    return
                }
                var gimbal = root.currentGimbalAngles()
                if (!gimbal) {
                    toastText.text = qsTr("GIMBAL ANGLE UNKNOWN - CANNOT AIM")
                    toastAnim.restart()
                    return
                }
                var target = root.anglesToward(gimbal.pitch, gimbal.yaw, offset.right, offset.down)

                gimbalControlPanel.sendGimbalMove(Math.max(-90, Math.min(25, target.pitch)), target.yaw, false)

                roiLockReticle.x = mouse.x - roiLockReticle.width / 2
                roiLockReticle.y = mouse.y - roiLockReticle.height / 2
                roiLockReticle.visible = true
                roiAnim.restart()

                toastText.text = qsTr("TARGET ACQUIRED: POINTING GIMBAL")
                toastAnim.restart()
            }
        }

        // Target Lock Reticle (ROI Marker)
        Item {
            id: roiLockReticle
            width: 44
            height: 44
            visible: false
            z: 25

            // Corner brackets
            Rectangle { x: 0; y: 0; width: 10; height: 2; color: CompanyTheme.djiCyan }
            Rectangle { x: 0; y: 0; width: 2; height: 10; color: CompanyTheme.djiCyan }
            Rectangle { x: 34; y: 0; width: 10; height: 2; color: CompanyTheme.djiCyan }
            Rectangle { x: 42; y: 0; width: 2; height: 10; color: CompanyTheme.djiCyan }
            Rectangle { x: 0; y: 42; width: 10; height: 2; color: CompanyTheme.djiCyan }
            Rectangle { x: 0; y: 34; width: 2; height: 10; color: CompanyTheme.djiCyan }
            Rectangle { x: 34; y: 42; width: 10; height: 2; color: CompanyTheme.djiCyan }
            Rectangle { x: 42; y: 34; width: 2; height: 10; color: CompanyTheme.djiCyan }
            Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: CompanyTheme.djiCyan }

            SequentialAnimation {
                id: roiAnim
                ScaleAnimator { target: roiLockReticle; from: 1.6; to: 1.0; duration: 250; easing.type: Easing.OutBack }
                PauseAnimation { duration: 1500 }
                OpacityAnimator { target: roiLockReticle; from: 1.0; to: 0.0; duration: 350 }
                ScriptAction { script: roiLockReticle.visible = false; }
            }
        }

        // --------------------------------------------------------------------
        // Divider for SIDE_BY_SIDE mode
        // --------------------------------------------------------------------
        Rectangle {
            id: splitDivider
            width: 1
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            color: CompanyTheme.borderCard
            visible: root.currentMode === "SIDE_BY_SIDE"
            z: 5
        }

        // --------------------------------------------------------------------
        // RGB Frame Container
        // --------------------------------------------------------------------
        Rectangle {
            id: rgbFrame
            color: CompanyTheme.bgApp
            clip: true

            x: 0
            y: 0
            width: {
                if (root.currentMode === "SIDE_BY_SIDE") {
                    return Math.floor((videoCanvas.width - 1) / 2)
                }
                return videoCanvas.width
            }
            height: videoCanvas.height
            visible: root.currentMode !== "THERMAL_ONLY" && root.currentMode !== "THERMAL_CAMERA"
            z: 1

            // Persistent VideoOutput for RGB Primary Stream
            VideoOutput {
                id: rgbVideoOutput
                objectName: "videoContent"
                anchors.fill: parent
                scale: root.digitalZoom
                transformOrigin: Item.Center
                fillMode: QGroundControl.settingsManager.videoSettings.videoFit.rawValue === 2
                          ? VideoOutput.PreserveAspectCrop
                          : VideoOutput.PreserveAspectFit
                visible: true // Keep VideoOutput mounted in scene graph so QVideoSink receives frames
                Component.onCompleted: {
                    if (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) {
                        SeaSplashDetector.videoSink = rgbVideoOutput.videoSink
                    }
                }
            }

            // Live Sea Splash Bounding Box & Crosshair Overlay
            Rectangle {
                visible: typeof SeaSplashDetector !== "undefined" && SeaSplashDetector && SeaSplashDetector.splashActive && SeaSplashDetector.activeBoxNorm.width > 0
                x: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.activeBoxNorm.x * rgbVideoOutput.width : 0
                y: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.activeBoxNorm.y * rgbVideoOutput.height : 0
                width: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.activeBoxNorm.width * rgbVideoOutput.width : 0
                height: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.activeBoxNorm.height * rgbVideoOutput.height : 0
                color: Qt.rgba(0.94, 0.27, 0.27, 0.16)
                border.color: "#EF4444"
                border.width: 2.5
                radius: 4
                z: 12

                Rectangle {
                    anchors.bottom: parent.top
                    anchors.bottomMargin: 4
                    anchors.left: parent.left
                    height: 20
                    width: splashBoxLbl.implicitWidth + 12
                    radius: 4
                    color: Qt.rgba(0.75, 0.12, 0.12, 0.92)
                    Text {
                        id: splashBoxLbl
                        anchors.centerIn: parent
                        text: {
                            if (typeof SeaSplashDetector === "undefined" || !SeaSplashDetector || !SeaSplashDetector.latestSplash) return "SPLASH"
                            var s = SeaSplashDetector.latestSplash
                            var name = s.simulated ? qsTr("TEST SPLASH") : qsTr("SPLASH (%1)").arg(s.size || "")
                            return name + " • " + (s.hasGeo
                                ? qsTr("%1, %2 (%3m)").arg((s.approximate ? "~" : "") + Number(s.latitude).toFixed(5)).arg(Number(s.longitude).toFixed(5)).arg(Math.round(s.distanceM || 0))
                                : qsTr("LOCATION UNKNOWN"))
                        }
                        color: "#FFFFFF"
                        font.pointSize: 7.5
                        font.bold: true
                        font.family: "Monospace"
                    }
                }
            }

            // Optical Center Reticle (RGB)
            Item {
                id: rgbReticle
                anchors.centerIn: parent
                width: 28
                height: 28
                visible: root._isRgbActive
                z: 15

                // Top tick
                Rectangle { x: 13; y: 0; width: 2; height: 8; color: "#000000" }
                Rectangle { x: 13.5; y: 0.5; width: 1; height: 7; color: CompanyTheme.primary }
                // Bottom tick
                Rectangle { x: 13; y: 20; width: 2; height: 8; color: "#000000" }
                Rectangle { x: 13.5; y: 20.5; width: 1; height: 7; color: CompanyTheme.primary }
                // Left tick
                Rectangle { x: 0; y: 13; width: 8; height: 2; color: "#000000" }
                Rectangle { x: 0.5; y: 13.5; width: 7; height: 1; color: CompanyTheme.primary }
                // Right tick
                Rectangle { x: 20; y: 13; width: 8; height: 2; color: "#000000" }
                Rectangle { x: 20.5; y: 13.5; width: 7; height: 1; color: CompanyTheme.primary }
                // Center subtle circle
                Rectangle {
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: 5
                    color: "transparent"
                    border.color: CompanyTheme.primary
                    border.width: 1
                    opacity: 0.65
                }
            }

            // Fallback display when no stream is actively decoding
            Item {
                id: rgbWaitingCard
                anchors.centerIn: parent
                visible: !root._isRgbActive
                width: 280
                height: 180

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: CompanyTheme.spacingSm

                    IconVector {
                        Layout.alignment: Qt.AlignHCenter
                        name: "video"
                        size: 36
                        color: CompanyTheme.textMuted
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("RGB STREAM")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontH2
                        font.bold: true
                        font.letterSpacing: 0.8
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("WAITING FOR STREAM")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall
                        font.letterSpacing: 0.5
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: {
                            var vs = QGroundControl.settingsManager.videoSettings
                            if (!vs) return ""
                            return (vs.videoSource.rawValue === "RTSP Video Stream")
                                ? ("RTSP: " + vs.rtspUrl.rawValue)
                                : ("UDP Port: " + vs.udpUrl.rawValue)
                        }
                        color: CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                    }

                    Item { Layout.preferredHeight: 4 }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 170
                        Layout.preferredHeight: 36
                        radius: height / 2
                        color: connectStreamMouse.containsMouse ? CompanyTheme.primaryHover : CompanyTheme.primary

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            IconVector { name: "refresh"; size: 12; color: CompanyTheme.textLight }
                            Text {
                                text: qsTr("CONNECT STREAM")
                                color: CompanyTheme.textLight
                                font.pointSize: CompanyTheme.fontTiny
                                font.bold: true
                            }
                        }

                        MouseArea {
                            id: connectStreamMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                if (vs) {
                                    if (!vs.streamEnabled.rawValue) vs.streamEnabled.rawValue = true
                                    if (vs.videoSource.rawValue === "Video Stream Disabled" || vs.videoSource.rawValue === "") {
                                        vs.videoSource.rawValue = "RTSP Video Stream"
                                    }
                                    QGroundControl.videoManager.stopVideo()
                                    QGroundControl.videoManager.startVideo()
                                }
                                streamPopup.open()
                            }
                        }
                    }
                }
            }

            // HUD Badge (Bottom-left overlay above telemetry strip)
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.bottomMargin: 62 + osdBottomLeft.height + 6
                anchors.leftMargin: CompanyTheme.spacingMd
                z: 10
                height: 22
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgOverlayDark
                border.color: CompanyTheme.borderCard
                border.width: 1
                implicitWidth: rgbBadgeLayout.implicitWidth + CompanyTheme.spacingSm * 2

                RowLayout {
                    id: rgbBadgeLayout
                    anchors.centerIn: parent
                    spacing: 6

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: root._isRgbActive ? CompanyTheme.success : CompanyTheme.warning
                    }

                    Text {
                        text: qsTr("RGB PRIMARY")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.letterSpacing: 0.5
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // Thermal Frame Container
        // --------------------------------------------------------------------
        Rectangle {
            id: thermalFrame
            color: CompanyTheme.bgApp
            clip: true

            radius: root.currentMode === "PIP" ? CompanyTheme.radiusMd : 0
            border.color: root.currentMode === "PIP" ? CompanyTheme.primary : (root.currentMode === "SIDE_BY_SIDE" ? CompanyTheme.borderCard : "transparent")
            border.width: root.currentMode === "PIP" ? 2 : (root.currentMode === "SIDE_BY_SIDE" ? 0 : 0)

            x: {
                if (root.currentMode === "SIDE_BY_SIDE") {
                    return Math.floor((videoCanvas.width - 1) / 2) + 1
                } else if (root.currentMode === "PIP") {
                    return videoCanvas.width - width - CompanyTheme.spacingLg
                }
                return 0
            }
            y: {
                if (root.currentMode === "PIP") {
                    return videoCanvas.height - height - 62
                }
                return 0
            }
            width: {
                if (root.currentMode === "SIDE_BY_SIDE") {
                    return videoCanvas.width - rgbFrame.width - 1
                } else if (root.currentMode === "PIP") {
                    return 280
                }
                return videoCanvas.width
            }
            height: {
                if (root.currentMode === "PIP") {
                    return 160
                }
                return videoCanvas.height
            }
            visible: root.currentMode === "THERMAL_ONLY" || root.currentMode === "THERMAL_CAMERA" || root.currentMode === "SIDE_BY_SIDE" || root.currentMode === "PIP"
            z: root.currentMode === "PIP" ? 20 : 1

            // Persistent VideoOutput for Thermal Video Stream
            VideoOutput {
                id: thermalVideoOutput
                objectName: "thermalVideo"
                anchors.fill: parent
                scale: root.digitalZoom
                transformOrigin: Item.Center
                fillMode: QGroundControl.settingsManager.videoSettings.videoFit.rawValue === 2
                          ? VideoOutput.PreserveAspectCrop
                          : VideoOutput.PreserveAspectFit
                visible: true // Keep VideoOutput mounted in scene graph
            }

            // Optical Center Reticle (Thermal)
            Item {
                id: thermalReticle
                anchors.centerIn: parent
                width: root.currentMode === "PIP" ? 18 : 28
                height: root.currentMode === "PIP" ? 18 : 28
                visible: root._isThermalActive && root.currentMode !== "PIP"
                z: 15

                // Top tick
                Rectangle { x: 13; y: 0; width: 2; height: 8; color: "#000000" }
                Rectangle { x: 13.5; y: 0.5; width: 1; height: 7; color: CompanyTheme.accent }
                // Bottom tick
                Rectangle { x: 13; y: 20; width: 2; height: 8; color: "#000000" }
                Rectangle { x: 13.5; y: 20.5; width: 1; height: 7; color: CompanyTheme.accent }
                // Left tick
                Rectangle { x: 0; y: 13; width: 8; height: 2; color: "#000000" }
                Rectangle { x: 0.5; y: 13.5; width: 7; height: 1; color: CompanyTheme.accent }
                // Right tick
                Rectangle { x: 20; y: 13; width: 8; height: 2; color: "#000000" }
                Rectangle { x: 20.5; y: 13.5; width: 7; height: 1; color: CompanyTheme.accent }
                // Center subtle circle
                Rectangle {
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: 5
                    color: "transparent"
                    border.color: CompanyTheme.accent
                    border.width: 1
                    opacity: 0.65
                }
            }

            // Fallback display when no thermal stream is actively decoding
            Item {
                id: thermalWaitingCard
                anchors.centerIn: parent
                visible: !root._isThermalActive
                width: parent.width - 20
                height: parent.height - 20

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: root.currentMode === "PIP" ? 4 : CompanyTheme.spacingSm
                    width: Math.min(parent.width - 20, 340)

                    IconVector {
                        Layout.alignment: Qt.AlignHCenter
                        name: "video"
                        size: root.currentMode === "PIP" ? 22 : 36
                        color: CompanyTheme.textMuted
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("THERMAL IR FEED")
                        color: CompanyTheme.textPrimary
                        font.pointSize: root.currentMode === "PIP" ? CompanyTheme.fontSmall : CompanyTheme.fontH2
                        font.bold: true
                        font.letterSpacing: 0.8
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("NO SECONDARY STREAM DETECTED")
                        color: CompanyTheme.textSecondary
                        font.pointSize: root.currentMode === "PIP" ? CompanyTheme.fontTiny : CompanyTheme.fontSmall
                        font.letterSpacing: 0.5
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("Primary camera feed is active. Dual-sensor split requires an active secondary stream or URL swap.")
                        color: CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        visible: root.currentMode !== "PIP"
                    }

                    Item {
                        Layout.preferredHeight: 4
                        visible: root.currentMode !== "PIP"
                    }

                    // Direct Thermal / IR Stream URL Input & Connect
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: root.currentMode !== "PIP"

                        Rectangle {
                            Layout.fillWidth: true
                            height: 28
                            radius: CompanyTheme.radiusSm
                            color: CompanyTheme.bgInput
                            border.color: thermalUrlInput.activeFocus ? CompanyTheme.primary : CompanyTheme.borderCard
                            border.width: 1

                            TextInput {
                                id: thermalUrlInput
                                anchors.fill: parent
                                anchors.margins: 6
                                verticalAlignment: TextInput.AlignVCenter
                                color: CompanyTheme.textPrimary
                                font.family: CompanyTheme.fontMono
                                font.pointSize: CompanyTheme.fontTiny
                                selectByMouse: true
                                text: root._netSettings ? root._netSettings.thermalVideoUrl : "rtsp://192.168.144.240:554/stream=1"
                            }
                        }

                        Rectangle {
                            height: 28
                            implicitWidth: connectThermalTxt.implicitWidth + 16
                            radius: CompanyTheme.radiusSm
                            color: connectThermalMouse.containsMouse ? CompanyTheme.primaryHover : CompanyTheme.primary

                            Text {
                                id: connectThermalTxt
                                anchors.centerIn: parent
                                text: qsTr("CONNECT IR")
                                color: CompanyTheme.textLight
                                font.bold: true
                                font.pointSize: CompanyTheme.fontTiny
                            }

                            MouseArea {
                                id: connectThermalMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    var url = thermalUrlInput.text.trim()
                                    if (url === "") return
                                    if (root._netSettings) {
                                        root._netSettings.thermalVideoUrl = url
                                    }
                                    QGroundControl.videoManager.thermalVideoUrl = url
                                    QGroundControl.videoManager.startVideo()
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 8
                        visible: root.currentMode !== "PIP"

                        Rectangle {
                            id: fullRgbBtn
                            height: 28
                            implicitWidth: fullRgbBtnText.implicitWidth + 20
                            radius: CompanyTheme.radiusSm
                            color: fullRgbMouse.containsMouse ? CompanyTheme.djiBlueHover : CompanyTheme.djiBlue
                            border.color: CompanyTheme.djiCyan
                            border.width: 1
                            Text {
                                id: fullRgbBtnText
                                anchors.centerIn: parent
                                text: qsTr("FULL SCREEN RGB")
                                color: "#FFFFFF"
                                font.bold: true
                                font.pointSize: CompanyTheme.fontTiny
                            }
                            MouseArea {
                                id: fullRgbMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.currentMode = "RGB_ONLY"
                            }
                        }

                        Rectangle {
                            height: 28
                            implicitWidth: cfgStreamBtnText.implicitWidth + 20
                            radius: CompanyTheme.radiusSm
                            color: cfgStreamMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                            border.color: cfgStreamMouse.containsMouse ? CompanyTheme.borderActive : CompanyTheme.borderCard
                            border.width: 1
                            Text {
                                id: cfgStreamBtnText
                                anchors.centerIn: parent
                                text: qsTr("STREAM SETTINGS")
                                color: cfgStreamMouse.containsMouse ? CompanyTheme.textLight : CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontTiny
                            }
                            MouseArea {
                                id: cfgStreamMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: streamPopup.open()
                            }
                        }
                    }
                }
            }

            // HUD Badge (Bottom-left in full/split modes, top-left inside PiP box)
            Rectangle {
                anchors.bottom: root.currentMode === "PIP" ? undefined : parent.bottom
                anchors.top: root.currentMode === "PIP" ? parent.top : undefined
                anchors.left: parent.left
                anchors.bottomMargin: root.currentMode === "PIP" ? 0 : (62 + (osdBottomLeft.visible ? (osdBottomLeft.height + 6) : 0))
                anchors.topMargin: root.currentMode === "PIP" ? 6 : 0
                anchors.leftMargin: root.currentMode === "PIP" ? 6 : CompanyTheme.spacingMd
                z: 10
                height: root.currentMode === "PIP" ? 20 : 22
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgOverlayDark
                border.color: CompanyTheme.borderCard
                border.width: 1
                implicitWidth: thermalBadgeLayout.implicitWidth + (root.currentMode === "PIP" ? 8 : CompanyTheme.spacingSm * 2)

                RowLayout {
                    id: thermalBadgeLayout
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: root.currentMode === "PIP" ? 5 : 6
                        height: root.currentMode === "PIP" ? 5 : 6
                        radius: 3
                        color: root._isThermalActive ? CompanyTheme.success : CompanyTheme.warning
                    }

                    Text {
                        text: qsTr("THERMAL IR")
                        color: CompanyTheme.accent
                        font.pointSize: root.currentMode === "PIP" ? 7.5 : CompanyTheme.fontTiny
                        font.bold: true
                        font.letterSpacing: 0.5
                    }
                }
            }
        }
    }

    // ========================================================================
    // TACTICAL VIDEO OSD OVERLAYS (z: 25)
    // ========================================================================
    Item {
        id: osdLayer
        anchors.fill: parent
        z: 25

        // --------------------------------------------------------------------
        // TOP-LEFT OSD: Vehicle & Positioning Telemetry
        // Offset below DashboardView sub-navigation switcher (topMargin: 52)
        // --------------------------------------------------------------------
        Rectangle {
            id: osdTopLeft
            visible: CompanyTelemetry.hasVehicle
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.topMargin: vioPaletteBar.visible
                ? (vioPaletteBar.y + vioPaletteBar.height + 8)
                : (root._isNarrow ? 82 : 60)
            anchors.leftMargin: CompanyTheme.spacingMd
            radius: CompanyTheme.radiusSm
            color: CompanyTheme.bgOverlayDark
            border.color: CompanyTheme.borderCard
            border.width: 1
            implicitWidth: osdTopLeftLayout.implicitWidth + 16
            implicitHeight: osdTopLeftLayout.implicitHeight + 12
            width: implicitWidth
            height: implicitHeight

            ColumnLayout {
                id: osdTopLeftLayout
                anchors.centerIn: parent
                spacing: 4

                // Row 1: UAS ID + Mode + Armed Status
                RowLayout {
                    spacing: 6
                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: CompanyTelemetry.hasVehicle ? (CompanyTelemetry.armed ? CompanyTheme.error : CompanyTheme.warning) : CompanyTheme.textMuted
                    }
                    Text {
                        text: CompanyTelemetry.hasVehicle ? ("UAS #" + String(CompanyTelemetry.vehicleId).padStart(2, "0")) : "UAS --"
                        color: CompanyTheme.primary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                    Text {
                        text: "•"
                        color: CompanyTheme.borderCard
                        font.pointSize: CompanyTheme.fontTiny
                    }
                    Text {
                        text: CompanyTelemetry.flightMode !== "" ? CompanyTelemetry.flightMode : (CompanyTelemetry.hasVehicle ? "STANDBY" : "DISCONNECTED")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                    Text {
                        text: CompanyTelemetry.armed ? qsTr("[ARMED]") : qsTr("[DISARMED]")
                        color: CompanyTelemetry.armed ? CompanyTheme.error : CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }
                }

                // Row 2: Lat / Lon Coordinates
                RowLayout {
                    spacing: 8
                    Text {
                        text: "LAT: " + (CompanyTelemetry.hasValidCoord ? CompanyTelemetry.latitude.toFixed(6) + "°" : "--")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }
                    Text {
                        text: "LON: " + (CompanyTelemetry.hasValidCoord ? CompanyTelemetry.longitude.toFixed(6) + "°" : "--")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }
                }

                // Row 3: AGL / AMSL Altitudes
                RowLayout {
                    spacing: 8
                    Text {
                        text: "AGL: " + CompanyTelemetry.altitudeRelativeStr
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                    Text {
                        text: "AMSL: " + CompanyTelemetry.altitudeAMSLStr
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }
                }

                // Row 4: Power & GPS Telemetry (Field Testing Requirements)
                RowLayout {
                    spacing: 8
                    Text {
                        text: {
                            if (!CompanyTelemetry.hasBattery) return "BAT: --"
                            var s = "BAT: " + CompanyTelemetry.batteryVoltageStr + " • " + CompanyTelemetry.batteryPercentStr
                            if (CompanyTelemetry.hasBatteryConsumed) {
                                s += " • " + CompanyTelemetry.batteryConsumedMahStr
                            }
                            if (CompanyTelemetry.hasBatteryTimeRemaining) {
                                s += " (" + CompanyTelemetry.batteryEnduranceShortStr + ")"
                            }
                            return s
                        }
                        color: {
                            if (!CompanyTelemetry.hasBattery) return CompanyTheme.textMuted
                            if (CompanyTelemetry.isCriticalEndurance || CompanyTelemetry.batteryPercent <= 15) return CompanyTheme.danger
                            if (CompanyTelemetry.isLowEndurance || CompanyTelemetry.batteryPercent <= 25) return CompanyTheme.warning
                            return CompanyTheme.textPrimary
                        }
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                    Text {
                        text: "•"
                        color: CompanyTheme.borderCard
                        font.pointSize: CompanyTheme.fontTiny
                    }
                    Text {
                        text: "GPS: " + (CompanyTelemetry.hasVehicle ? (CompanyTelemetry.gpsSatellites + " Sats • " + (CompanyTelemetry.gpsLockString !== "" && CompanyTelemetry.gpsLockString !== "--" ? CompanyTelemetry.gpsLockString : "No Fix")) : "--")
                        color: CompanyTelemetry.gpsLock >= 3 ? CompanyTheme.textPrimary : CompanyTheme.warning
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }
                }
            }
        }


        // --------------------------------------------------------------------
        // TOP-RIGHT OSD: Time, Resolution, FPS & REC Status
        // --------------------------------------------------------------------
        Rectangle {
            id: osdTopRight
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: CompanyTheme.spacingMd
            anchors.rightMargin: CompanyTheme.spacingMd
            radius: CompanyTheme.radiusSm
            color: CompanyTheme.bgOverlayDark
            border.color: CompanyTheme.borderCard
            border.width: 1
            implicitWidth: osdTopRightLayout.implicitWidth + 16
            implicitHeight: osdTopRightLayout.implicitHeight + 12
            width: implicitWidth
            height: implicitHeight

            ColumnLayout {
                id: osdTopRightLayout
                anchors.centerIn: parent
                spacing: 4

                // Row 1: Authoritative Video Millisecond Timestamp with Source Tag
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 6

                    Rectangle {
                        height: 18
                        radius: CompanyTheme.radiusSm - 1
                        color: CompanyTelemetry.hasDroneGpsTime ? CompanyTheme.successDim : CompanyTheme.primaryDim
                        border.color: CompanyTelemetry.hasDroneGpsTime ? CompanyTheme.success : CompanyTheme.primary
                        border.width: 1
                        implicitWidth: tagLayout.implicitWidth + 8

                        RowLayout {
                            id: tagLayout
                            anchors.centerIn: parent
                            spacing: 4

                            Rectangle {
                                width: 5
                                height: 5
                                radius: 2.5
                                color: CompanyTelemetry.hasDroneGpsTime ? CompanyTheme.success : CompanyTheme.primary
                            }

                            Text {
                                text: CompanyTelemetry.timeSourceLabel
                                color: CompanyTelemetry.hasDroneGpsTime ? CompanyTheme.success : CompanyTheme.primary
                                font.pointSize: 7
                                font.bold: true
                                font.family: "Monospace"
                            }
                        }
                    }

                    // Milliseconds Video Timestamp badge (hh:mm:ss:ms)
                    Rectangle {
                        height: 18
                        radius: CompanyTheme.radiusSm - 1
                        color: CompanyTheme.bgApp
                        border.color: CompanyTelemetry.hasDroneGpsTime ? CompanyTheme.success : CompanyTheme.accent
                        border.width: 1
                        implicitWidth: hmsMsText.implicitWidth + 8

                        Text {
                            id: hmsMsText
                            anchors.centerIn: parent
                            text: root.hmsMsTimestampStr
                            color: CompanyTheme.accent
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }

                    Text {
                        text: root.utcDateStr
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }
                }

                // Row 2: Video Resolution & Stream FPS / Status
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 8

                    Text {
                        text: root.videoResolutionStr
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }

                    Text {
                        text: root.streamFpsStr
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: "Monospace"
                    }

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: (root._isRgbActive || root._isThermalActive) ? CompanyTheme.success : CompanyTheme.warning
                    }

                    Text {
                        text: (root._isRgbActive || root._isThermalActive) ? "DECODING" : "STANDBY"
                        color: (root._isRgbActive || root._isThermalActive) ? CompanyTheme.success : CompanyTheme.warning
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                }

                // Row 3: Live Active Camera FOV (Horizontal / Vertical / Diagonal)
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 8

                    readonly property bool _isIrMode: root.currentMode === "THERMAL_ONLY" || root.currentMode === "THERMAL_CAMERA"
                    readonly property real _zoomDiv: Math.max(1.0, root.digitalZoom)
                    readonly property real _hFov: (_isIrMode ? CompanyTelemetry.effectiveThermalHfov : CompanyTelemetry.effectiveRgbHfov) / _zoomDiv
                    readonly property real _vFov: (_isIrMode ? CompanyTelemetry.effectiveThermalVfov : CompanyTelemetry.effectiveRgbVfov) / _zoomDiv
                    readonly property real _dFov: {
                        var th = Math.tan((_hFov * 0.5) * Math.PI / 180.0)
                        var tv = Math.tan((_vFov * 0.5) * Math.PI / 180.0)
                        return 2.0 * Math.atan(Math.sqrt(th * th + tv * tv)) * 180.0 / Math.PI
                    }

                    Text {
                        text: parent._isIrMode
                            ? qsTr("IR FOV  H:%1° • V:%2° • D:%3°")
                                .arg(parent._hFov.toFixed(1))
                                .arg(parent._vFov.toFixed(1))
                                .arg(parent._dFov.toFixed(1))
                            : qsTr("FOV  H:%1° • V:%2° • D:%3°")
                                .arg(parent._hFov.toFixed(1))
                                .arg(parent._vFov.toFixed(1))
                                .arg(parent._dFov.toFixed(1))
                        color: parent._isIrMode ? CompanyTheme.accent : CompanyTheme.djiCyan
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                }

                // Row 3: Recording Status Badge (Active when recording)
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 6
                    visible: QGroundControl.videoManager.recording

                    Rectangle {
                        id: recPulseDot
                        width: 8
                        height: 8
                        radius: 4
                        color: CompanyTheme.error

                        SequentialAnimation on opacity {
                            running: QGroundControl.videoManager.recording
                            loops: Animation.Infinite
                            NumberAnimation { from: 1.0; to: 0.2; duration: 500 }
                            NumberAnimation { from: 0.2; to: 1.0; duration: 500 }
                        }
                    }

                    Text {
                        text: root._vioUi ? "PC REC" : "REC"
                        color: CompanyTheme.error
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }

                    Text {
                        text: root.recordingElapsedStr
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                }

                // Camera SD-card recording state reported by the VIO G1
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 6
                    visible: root._vioUi && root._payload !== null && root._payload.isRecording

                    Rectangle {
                        width: 8
                        height: 8
                        radius: 4
                        color: CompanyTheme.error
                    }

                    Text {
                        text: "CAM REC"
                        color: CompanyTheme.error
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // BOTTOM-LEFT OSD: Gimbal Telemetry & Sensor HFOV
        // Offset above DashboardView bottom telemetry strip (bottomMargin: 62)
        // --------------------------------------------------------------------
        Rectangle {
            id: osdBottomLeft
            property bool collapsed: false
            visible: CompanyTelemetry.hasVehicle || root.showGimbalPad || (CompanyTelemetry._activeGimbal !== null)
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.bottomMargin: 60
            anchors.leftMargin: root.hasMapPip ? (CompanyTheme.spacingMd + root.mapPipClearance) : CompanyTheme.spacingMd
            Behavior on anchors.leftMargin { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            radius: CompanyTheme.radiusSm
            color: CompanyTheme.bgOverlayDark
            border.color: CompanyTheme.borderCard
            border.width: 1
            implicitWidth: collapsed ? (gmbCollapsedRow.implicitWidth + 18) : (osdBottomLeftLayout.implicitWidth + 16)
            implicitHeight: collapsed ? 34 : (osdBottomLeftLayout.implicitHeight + 12)
            width: implicitWidth
            height: implicitHeight
            clip: true

            // Minimized Pill for Gimbal & Payload
            RowLayout {
                id: gmbCollapsedRow
                anchors.centerIn: parent
                visible: osdBottomLeft.collapsed
                spacing: 8
                Text {
                    text: qsTr("GIMBAL & PAYLOAD")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                }
                Text {
                    text: CompanyTelemetry.gimbalPitchStr + " • " + CompanyTelemetry.rgbHfovStr
                    color: CompanyTheme.djiCyan
                    font.pointSize: 7.5
                    font.family: "Monospace"
                }
                Text {
                    text: "+"
                    color: CompanyTheme.textSecondary
                    font.pointSize: 10
                    font.bold: true
                }
            }

            MouseArea {
                anchors.fill: parent
                visible: osdBottomLeft.collapsed
                cursorShape: Qt.PointingHandCursor
                onClicked: osdBottomLeft.collapsed = false
            }

            ColumnLayout {
                id: osdBottomLeftLayout
                anchors.centerIn: parent
                visible: !osdBottomLeft.collapsed
                spacing: 5

                // Row 1: Gimbal Movement Header, Status Pill & Presets
                RowLayout {
                    spacing: 8
                    Layout.fillWidth: true

                    // Mini Direction Indicator Dial (Drone nose up, gimbal body yaw needle)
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

                    Text {
                        text: qsTr("GIMBAL & PAYLOAD")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.letterSpacing: 0.5
                    }

                    // Motion State Pill (STABILIZED, SLEWING, YAW LOCK, OFFLINE)
                    Rectangle {
                        radius: CompanyTheme.radiusSm - 1
                        height: 18
                        implicitWidth: gmbStateText.implicitWidth + 10
                        color: {
                            var st = CompanyTelemetry.gimbalMotionState
                            if (st === "SLEWING") return CompanyTheme.warningDim
                            if (st === "STABILIZED") return CompanyTheme.successDim
                            if (st === "YAW LOCK") return CompanyTheme.primaryDim
                            return CompanyTheme.bgCard
                        }
                        border.color: {
                            var st = CompanyTelemetry.gimbalMotionState
                            if (st === "SLEWING") return CompanyTheme.warning
                            if (st === "STABILIZED") return CompanyTheme.success
                            if (st === "YAW LOCK") return CompanyTheme.primary
                            return CompanyTheme.borderCard
                        }
                        border.width: 1

                        Text {
                            id: gmbStateText
                            anchors.centerIn: parent
                            text: CompanyTelemetry.gimbalMotionState
                            color: {
                                var st = CompanyTelemetry.gimbalMotionState
                                if (st === "SLEWING") return CompanyTheme.warning
                                if (st === "STABILIZED") return CompanyTheme.success
                                if (st === "YAW LOCK") return CompanyTheme.primary
                                return CompanyTheme.textMuted
                            }
                            font.pointSize: 7
                            font.bold: true
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Gimbal Center Preset Action (0°)
                    Rectangle {
                        height: 18
                        implicitWidth: gmbCenterText.implicitWidth + 10
                        radius: CompanyTheme.radiusSm - 1
                        color: gmbCenterMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        border.color: gmbCenterMouse.containsMouse ? CompanyTheme.borderActive : CompanyTheme.borderCard
                        border.width: 1

                        Text {
                            id: gmbCenterText
                            anchors.centerIn: parent
                            text: qsTr("CENTER")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 7
                            font.bold: true
                        }

                        MouseArea {
                            id: gmbCenterMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: CompanyTelemetry.centerGimbal()
                        }
                    }

                    // Oblique (-45°) Sea Search Preset Action
                    Rectangle {
                        height: 18
                        implicitWidth: gmbObliqueText.implicitWidth + 10
                        radius: CompanyTheme.radiusSm - 1
                        color: gmbObliqueMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        border.color: gmbObliqueMouse.containsMouse ? CompanyTheme.borderActive : CompanyTheme.borderCard
                        border.width: 1

                        Text {
                            id: gmbObliqueText
                            anchors.centerIn: parent
                            text: qsTr("-45°")
                            color: CompanyTheme.djiCyan
                            font.pointSize: 7
                            font.bold: true
                        }

                        MouseArea {
                            id: gmbObliqueMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: CompanyTelemetry.pointGimbalOblique()
                        }
                    }

                    // Nadir (-90°) Preset Action
                    Rectangle {
                        height: 18
                        implicitWidth: gmbNadirText.implicitWidth + 10
                        radius: CompanyTheme.radiusSm - 1
                        color: gmbNadirMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        border.color: gmbNadirMouse.containsMouse ? CompanyTheme.borderActive : CompanyTheme.borderCard
                        border.width: 1

                        Text {
                            id: gmbNadirText
                            anchors.centerIn: parent
                            text: qsTr("NADIR -90°")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 7
                            font.bold: true
                        }

                        MouseArea {
                            id: gmbNadirMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: CompanyTelemetry.pointGimbalNadir()
                        }
                    }

                    // Minimize Gimbal & Payload Card button
                    Rectangle {
                        height: 18
                        width: 20
                        radius: CompanyTheme.radiusSm - 1
                        color: gmbMinMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "—"
                            color: CompanyTheme.textSecondary
                            font.pointSize: 8
                            font.bold: true
                        }

                        MouseArea {
                            id: gmbMinMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: osdBottomLeft.collapsed = true
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.borderCard; opacity: 0.45 }

                // Aligned 4-Column Telemetry Grid (Gimbal Angles, All FOVs, Optics, Swath & GSD)
                GridLayout {
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: 14
                    rowSpacing: 4

                    // Row A: Gimbal Angles
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("PITCH"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.gimbalPitchStr + (!isNaN(CompanyTelemetry.gimbalPitch) && CompanyTelemetry.gimbalPitch <= -85 ? " NADIR" : (!isNaN(CompanyTelemetry.gimbalPitch) && Math.abs(CompanyTelemetry.gimbalPitch) <= 5 ? " LVL" : ""))
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("REL YAW"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.gimbalBodyYawStr
                            color: CompanyTheme.primary
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("WORLD YAW"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.gimbalYawStr
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("ROLL / RATE"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.gimbalRollStr + " • " + CompanyTelemetry.gimbalPitchRate.toFixed(0) + "°/s"
                            color: Math.abs(CompanyTelemetry.gimbalPitchRate) > 0.5 ? CompanyTheme.warning : CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                            font.family: "Monospace"
                        }
                    }

                    // Row B: All Fields of View (HFOV, VFOV, DFOV, IR FOV)
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("EO HFOV"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.rgbHfovStr + (CompanyTelemetry.hasRgbHfov ? "" : " est")
                            color: CompanyTheme.djiCyan
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("EO VFOV"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.rgbVfovStr
                            color: CompanyTheme.djiCyan
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("EO DFOV"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.rgbDfovStr
                            color: CompanyTheme.djiCyan
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("IR H×V FOV"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.thermalHfovStr + "×" + CompanyTelemetry.thermalVfovStr
                            color: CompanyTheme.accent
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }

                    // Row C: Optics, Zoom, Ground Swath & Live GSD
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("OPTICS / ZOOM"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.focalLengthStr + " • " + (CompanyTelemetry.zoomLevelStr !== "--" ? CompanyTelemetry.zoomLevelStr : (root.digitalZoom.toFixed(1) + "x"))
                            color: CompanyTheme.textPrimary
                            font.pointSize: 7.5
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("SWATH (W×H)"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.liveSwathWidthM.toFixed(0) + "×" + CompanyTelemetry.liveSwathHeightM.toFixed(0) + " m"
                            color: CompanyTheme.textPrimary
                            font.pointSize: 7.5
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("LIVE GSD"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.liveGsdCmPerPx.toFixed(2) + " cm/px"
                            color: CompanyTheme.success
                            font.pointSize: 7.5
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: qsTr("MAG / LRF"); color: CompanyTheme.textMuted; font.pointSize: 6; font.bold: true }
                        Text {
                            text: CompanyTelemetry.hasLrfDistance ? ("LRF " + CompanyTelemetry.lrfDistanceStr) : CompanyTelemetry.magStr
                            color: CompanyTelemetry.hasLrfDistance ? CompanyTheme.success : (CompanyTelemetry.hasMag ? CompanyTheme.textPrimary : CompanyTheme.textMuted)
                            font.pointSize: 7.5
                            font.family: "Monospace"
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.borderCard; opacity: 0.45 }

                // Row 5: Laser Rangefinder (LRF) & Payload Status
                RowLayout {
                    spacing: 10
                    visible: CompanyTelemetry.hasLrfDistance || (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.isSimulation)
                    Text {
                        text: "LRF: " + CompanyTelemetry.lrfDistanceStr
                        color: CompanyTheme.success
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }
                    Text {
                        visible: CompanyTelemetry.isMavlinkLrf
                        text: "[REAL-TIME MAVLINK]"
                        color: CompanyTheme.success
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }
                    Text {
                        visible: !CompanyTelemetry.isMavlinkLrf && (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.isSimulation)
                        text: "[SIMULATION]"
                        color: CompanyTheme.warning
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }
                }

                // Row 6: Live VIO Target Geolocation (LRF / AGL Ray Projection) + Pin Button
                RowLayout {
                    spacing: 8
                    visible: CompanyTelemetry.targetGeoValid

                    Rectangle {
                        height: 16
                        implicitWidth: tgtSrcTxt.implicitWidth + 8
                        radius: 3
                        color: CompanyTelemetry.targetGeoSource === "LRF" ? CompanyTheme.successDim : CompanyTheme.primaryDim
                        border.color: CompanyTelemetry.targetGeoSource === "LRF" ? CompanyTheme.success : CompanyTheme.primary
                        Text {
                            id: tgtSrcTxt
                            anchors.centerIn: parent
                            text: "TGT " + CompanyTelemetry.targetGeoSource
                            color: CompanyTelemetry.targetGeoSource === "LRF" ? CompanyTheme.success : CompanyTheme.primary
                            font.pointSize: 6.5
                            font.bold: true
                            font.family: "Monospace"
                        }
                    }

                    Text {
                        text: "%1, %2  ALT %3  (%4 m)"
                            .arg(CompanyTelemetry.targetLatStr)
                            .arg(CompanyTelemetry.targetLonStr)
                            .arg(CompanyTelemetry.targetAltStr)
                            .arg(isNaN(CompanyTelemetry.targetGroundDistM) ? "--" : CompanyTelemetry.targetGroundDistM.toFixed(0))
                        color: CompanyTheme.accent
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.family: "Monospace"
                    }

                    Rectangle {
                        height: 18
                        implicitWidth: pinBtnTxt.implicitWidth + 10
                        radius: 4
                        color: pinBtnMouse.containsMouse ? CompanyTheme.primaryHover : CompanyTheme.primary
                        Text {
                            id: pinBtnTxt
                            anchors.centerIn: parent
                            text: qsTr("Pin Target")
                            color: "#FFFFFF"
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            id: pinBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: CompanyTelemetry.pinCurrentTarget()
                        }
                    }

                    Rectangle {
                        visible: CompanyTelemetry.pinnedTargetCoord && CompanyTelemetry.pinnedTargetCoord.isValid
                        height: 18
                        implicitWidth: clrPinTxt.implicitWidth + 8
                        radius: 4
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        Text {
                            id: clrPinTxt
                            anchors.centerIn: parent
                            text: qsTr("Clear")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: CompanyTelemetry.clearPinnedTarget()
                        }
                    }
                }

                // Row 7: Sea Splash Watch (Auto-detects 2-3s sea splash & computes Lat/Lon)
                RowLayout {
                    spacing: 6

                    Rectangle {
                        height: 20
                        implicitWidth: splashToggleTxt.implicitWidth + 14
                        radius: 4
                        readonly property bool isOn: typeof SeaSplashDetector !== "undefined" && SeaSplashDetector && SeaSplashDetector.enabled
                        color: isOn ? Qt.rgba(0.05, 0.58, 0.53, 0.9) : CompanyTheme.bgCard
                        border.color: isOn ? "#2DD4BF" : CompanyTheme.borderCard
                        Text {
                            id: splashToggleTxt
                            anchors.centerIn: parent
                            text: parent.isOn ? qsTr("● Sea Splash Watch: ON") : qsTr("Sea Splash Watch: OFF")
                            color: parent.isOn ? "#FFFFFF" : CompanyTheme.textSecondary
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) {
                                    SeaSplashDetector.enabled = !SeaSplashDetector.enabled
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: typeof SeaSplashDetector !== "undefined" && SeaSplashDetector && SeaSplashDetector.enabled
                        height: 20
                        implicitWidth: sensTxt.implicitWidth + 10
                        radius: 4
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        Text {
                            id: sensTxt
                            anchors.centerIn: parent
                            readonly property int lvl: (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) ? SeaSplashDetector.sensitivity : 1
                            text: lvl === 2 ? qsTr("Sens: High") : (lvl === 1 ? qsTr("Sens: Med") : qsTr("Sens: Low"))
                            color: CompanyTheme.textPrimary
                            font.pointSize: 6.5
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) {
                                    SeaSplashDetector.sensitivity = (SeaSplashDetector.sensitivity + 1) % 3
                                }
                            }
                        }
                    }

                    Rectangle {
                        // The camera's dual split view shows two pictures; splashes are located in the daylight one
                        visible: SeaSplashDetector.enabled && root._vioUi && root._payload !== null
                                 && root._payload.cameraView === "DUAL"
                        height: 20
                        implicitWidth: daylightTxt.implicitWidth + 10
                        radius: 4
                        color: CompanyTheme.bgCard
                        border.color: daylightTxt.side === SeaSplashDetector.Unknown ? CompanyTheme.primary : CompanyTheme.borderCard
                        Text {
                            id: daylightTxt
                            anchors.centerIn: parent
                            readonly property int side: SeaSplashDetector.daylightSide
                            text: side === SeaSplashDetector.Left ? qsTr("Daylight: Left")
                                  : (side === SeaSplashDetector.Right ? qsTr("Daylight: Right") : qsTr("Daylight side?"))
                            color: CompanyTheme.textPrimary
                            font.pointSize: 6.5
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: SeaSplashDetector.daylightSide = (daylightTxt.side === SeaSplashDetector.Left)
                                       ? SeaSplashDetector.Right : SeaSplashDetector.Left
                        }
                    }

                    Rectangle {
                        height: 20
                        implicitWidth: testSpTxt.implicitWidth + 10
                        radius: 4
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        Text {
                            id: testSpTxt
                            anchors.centerIn: parent
                            text: qsTr("Test Splash")
                            color: CompanyTheme.djiCyan
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (typeof SeaSplashDetector !== "undefined" && SeaSplashDetector) {
                                    SeaSplashDetector.simulateSplashEvent()
                                }
                            }
                        }
                    }

                    Text {
                        visible: typeof SeaSplashDetector !== "undefined" && SeaSplashDetector && SeaSplashDetector.splashEvents.length > 0
                        text: {
                            var s = SeaSplashDetector.latestSplash
                            if (!s) return ""
                            var name = s.simulated ? qsTr("LAST TEST SPLASH") : qsTr("LAST SPLASH")
                            return s.hasGeo
                                ? qsTr("%1: %2, %3 (%4m)").arg(name).arg((s.approximate ? "~" : "") + Number(s.latitude).toFixed(5)).arg(Number(s.longitude).toFixed(5)).arg(Math.round(s.distanceM || 0))
                                : qsTr("%1: %2 • location unknown").arg(name).arg(s.timestampUtc || "")
                        }
                        color: "#F87171"
                        font.pointSize: 6.5
                        font.bold: true
                        font.family: "Monospace"
                    }

                    Rectangle {
                        visible: typeof SeaSplashDetector !== "undefined" && SeaSplashDetector && SeaSplashDetector.splashEvents.length > 0
                        height: 18
                        implicitWidth: clrSpTxt.implicitWidth + 8
                        radius: 4
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        Text { id: clrSpTxt; anchors.centerIn: parent; text: qsTr("Clear"); color: CompanyTheme.textSecondary; font.pointSize: 6.5 }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: SeaSplashDetector.clearSplashEvents()
                        }
                    }
                }

                Text {
                    visible: SeaSplashDetector.enabled
                    text: SeaSplashDetector.statusText
                    color: CompanyTheme.textSecondary
                    font.pointSize: 6.5
                }
            }
        }

        // --------------------------------------------------------------------
        // BOTTOM-RIGHT OSD: Tether Live Pilot HUD (Tethered GCS Mode Only)
        // Offset above DashboardView bottom telemetry strip (bottomMargin: 62)
        // --------------------------------------------------------------------
        Rectangle {
            id: osdTetherBottomRight
            readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager : (typeof safeTManager !== "undefined" ? safeTManager : null)
            visible: _tether !== null && _tether.isConnected
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.bottomMargin: 62
            anchors.rightMargin: CompanyTheme.spacingMd + (cameraControlToolbar.visible ? 48 : 0)
            radius: CompanyTheme.radiusSm
            color: CompanyTheme.bgOverlayDark
            border.color: {
                if (!_tether) return CompanyTheme.borderCard
                if (_tether.highTensionAlarm) return CompanyTheme.danger
                if (_tether.powerCutoffAlarm) return CompanyTheme.danger
                if (_tether.lengthLimitAlarm) return CompanyTheme.warning
                return CompanyTheme.borderCard
            }
            border.width: (_tether && (_tether.highTensionAlarm || _tether.powerCutoffAlarm || _tether.lengthLimitAlarm)) ? 1.5 : 1
            implicitWidth: tetherOsdLayout.implicitWidth + 16
            implicitHeight: tetherOsdLayout.implicitHeight + 12
            z: 25

            ColumnLayout {
                id: tetherOsdLayout
                anchors.centerIn: parent
                spacing: 4

                // Row 1: Tether Title, Winch Status & Tension Value
                RowLayout {
                    spacing: 8
                    Layout.fillWidth: true

                    IconVector {
                        name: "activity"
                        size: 13
                        color: {
                            if (!osdTetherBottomRight._tether) return CompanyTheme.textMuted
                            if (osdTetherBottomRight._tether.highTensionAlarm) return CompanyTheme.danger
                            if (osdTetherBottomRight._tether.lengthLimitAlarm) return CompanyTheme.warning
                            return CompanyTheme.success
                        }
                    }

                    Text {
                        text: qsTr("SAFE-T TETHER")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.letterSpacing: 0.5
                    }

                    Rectangle {
                        height: 16
                        implicitWidth: tetherOsdModeText.implicitWidth + 8
                        radius: 2
                        color: {
                            if (!osdTetherBottomRight._tether) return CompanyTheme.bgCardSecondary
                            if (osdTetherBottomRight._tether.highTensionAlarm) return Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.3)
                            return CompanyTheme.primaryDim
                        }
                        border.color: osdTetherBottomRight._tether && osdTetherBottomRight._tether.highTensionAlarm ? CompanyTheme.danger : CompanyTheme.primary
                        border.width: 1

                        Text {
                            id: tetherOsdModeText
                            anchors.centerIn: parent
                            text: osdTetherBottomRight._tether ? osdTetherBottomRight._tether.winchStatus : "IDLE"
                            color: osdTetherBottomRight._tether && osdTetherBottomRight._tether.highTensionAlarm ? CompanyTheme.danger : CompanyTheme.primary
                            font.pointSize: 6.5
                            font.bold: true
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Big Tension Display
                    Text {
                        text: osdTetherBottomRight._tether ? (osdTetherBottomRight._tether.tensionN.toFixed(1) + " N") : "-- N"
                        color: {
                            if (!osdTetherBottomRight._tether) return CompanyTheme.textPrimary
                            if (osdTetherBottomRight._tether.highTensionAlarm) return CompanyTheme.danger
                            if (osdTetherBottomRight._tether.tensionN < 25.0) return CompanyTheme.info
                            return CompanyTheme.success
                        }
                        font.pointSize: 11
                        font.bold: true
                        font.family: CompanyTheme.fontMono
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
                            if (!osdTetherBottomRight._tether) return 0
                            var ratio = Math.min(1.0, Math.max(0.0, osdTetherBottomRight._tether.tensionN / 150.0))
                            return parent.width * ratio
                        }
                        color: {
                            if (!osdTetherBottomRight._tether) return CompanyTheme.primary
                            if (osdTetherBottomRight._tether.highTensionAlarm) return CompanyTheme.danger
                            if (osdTetherBottomRight._tether.tensionN > 80.0) return CompanyTheme.warning
                            if (osdTetherBottomRight._tether.tensionN < 25.0) return CompanyTheme.info
                            return CompanyTheme.success
                        }
                    }
                }

                // Row 3: Payout vs Altitude & Station Bus Power
                RowLayout {
                    spacing: 10
                    Layout.fillWidth: true

                    Text {
                        text: "PAYOUT: " + (osdTetherBottomRight._tether ? (osdTetherBottomRight._tether.tetherLengthM.toFixed(1) + "m") : "--m")
                        color: CompanyTheme.primary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                    }

                    Text {
                        readonly property var _veh: QGroundControl.multiVehicleManager.activeVehicle
                        text: "ALT: " + (_veh && _veh.altitudeRelative && !isNaN(Number(_veh.altitudeRelative.value)) ? (Number(_veh.altitudeRelative.value).toFixed(1) + "m") : "--m")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                    }

                    Text {
                        text: "BUS: " + (osdTetherBottomRight._tether ? (osdTetherBottomRight._tether.stationVoltageV.toFixed(0) + "V • " + osdTetherBottomRight._tether.stationCurrentA.toFixed(1) + "A") : "--V")
                        color: osdTetherBottomRight._tether && osdTetherBottomRight._tether.powerCutoffAlarm ? CompanyTheme.danger : CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                        font.bold: osdTetherBottomRight._tether && osdTetherBottomRight._tether.powerCutoffAlarm
                    }
                }

                // Row 3.5: Cable Speed, Station Power (kW), Hover Duration & Blackbox Log State
                RowLayout {
                    spacing: 10
                    Layout.fillWidth: true

                    Text {
                        text: "SPD: " + (osdTetherBottomRight._tether ? ((osdTetherBottomRight._tether.cableSpeedMps >= 0 ? "+" : "") + osdTetherBottomRight._tether.cableSpeedMps.toFixed(1) + " m/s") : "0.0 m/s")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                    }

                    Text {
                        text: "PWR: " + (osdTetherBottomRight._tether ? (osdTetherBottomRight._tether.stationPowerKW.toFixed(2) + " kW") : "-- kW")
                        color: CompanyTheme.primary
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                    }

                    Text {
                        text: "HOVER: " + (osdTetherBottomRight._tether ? osdTetherBottomRight._tether.hoverDurationStr : "00:00:00")
                        color: CompanyTheme.warning
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                    }

                    Item { Layout.fillWidth: true }

                    // Blackbox REC indicator
                    RowLayout {
                        spacing: 4
                        visible: osdTetherBottomRight._tether && osdTetherBottomRight._tether.isLogging
                        Rectangle {
                            width: 6
                            height: 6
                            radius: 3
                            color: CompanyTheme.danger
                            SequentialAnimation on opacity {
                                loops: Animation.Infinite
                                PropertyAnimation { to: 0.2; duration: 600 }
                                PropertyAnimation { to: 1.0; duration: 600 }
                            }
                        }
                        Text {
                            text: "LOG"
                            color: CompanyTheme.danger
                            font.pointSize: 6.5
                            font.bold: true
                        }
                    }
                }

                // Row 4: Pilot Quick Tactical Action Buttons
                RowLayout {
                    spacing: 6
                    Layout.fillWidth: true

                    Rectangle {
                        Layout.fillWidth: true
                        height: 20
                        radius: 2
                        color: autoHover.containsMouse ? CompanyTheme.primaryDim : CompanyTheme.bgCardSecondary
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: qsTr("AUTO TENSION")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            id: autoHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (osdTetherBottomRight._tether) osdTetherBottomRight._tether.setWinchMode("AUTO")
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 20
                        radius: 2
                        color: holdHover.containsMouse ? CompanyTheme.primaryDim : CompanyTheme.bgCardSecondary
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: qsTr("HOLD")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            id: holdHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (osdTetherBottomRight._tether) osdTetherBottomRight._tether.setWinchMode("HOLD")
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 20
                        radius: 2
                        color: zeroHover.containsMouse ? CompanyTheme.primaryDim : CompanyTheme.bgCardSecondary
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: qsTr("ZERO")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 6.5
                            font.bold: true
                        }
                        MouseArea {
                            id: zeroHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (osdTetherBottomRight._tether) osdTetherBottomRight._tether.zeroCableLength()
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // TACTICAL CAMERA CONTROLS TOOLBAR (Floating Right Edge, z: 35)
    // ========================================================================
    Rectangle {
        id: cameraControlToolbar
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: CompanyTheme.spacingMd
        z: 35
        width: 44
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.borderCard
        border.width: 1
        height: camControlsLayout.implicitHeight + 16

        ColumnLayout {
            id: camControlsLayout
            anchors.top: parent.top
            anchors.topMargin: 8
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6

            // 1. Snapshot Button
            Rectangle {
                id: snapBtn
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: CompanyTheme.radiusSm - 1
                color: snapMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                border.color: snapMouse.containsMouse ? CompanyTheme.borderActive : "transparent"
                border.width: 1

                IconVector {
                    anchors.centerIn: parent
                    name: "camera"
                    size: 18
                    color: CompanyTheme.textPrimary
                }

                MouseArea {
                    id: snapMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.triggerSnapshot()
                }

                ToolTip.visible: snapMouse.containsMouse
                ToolTip.text: qsTr("Take Snapshot")
                ToolTip.delay: 400
            }

            // 2. Record / Stop Button
            Rectangle {
                id: recBtn
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: CompanyTheme.radiusSm - 1
                color: {
                    if (QGroundControl.videoManager.recording) return CompanyTheme.errorDim
                    if (recMouse.containsMouse) return CompanyTheme.bgCardHover
                    return "transparent"
                }
                border.color: QGroundControl.videoManager.recording ? CompanyTheme.error : (recMouse.containsMouse ? CompanyTheme.borderActive : "transparent")
                border.width: 1

                IconVector {
                    anchors.centerIn: parent
                    name: QGroundControl.videoManager.recording ? "stop" : "record"
                    size: 18
                    color: CompanyTheme.error
                }

                MouseArea {
                    id: recMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleRecording()
                }

                ToolTip.visible: recMouse.containsMouse
                ToolTip.text: QGroundControl.videoManager.recording ? qsTr("Stop Recording") : qsTr("Start Video Recording")
                ToolTip.delay: 400
            }

            // Divider
            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 1
                Layout.alignment: Qt.AlignHCenter
                color: CompanyTheme.borderCard
            }

            // 3. Zoom In Button
            Rectangle {
                id: zoomInBtn
                readonly property bool _zoomEnabled: CompanyTelemetry.canZoom || root._isRgbActive || root._isThermalActive
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: CompanyTheme.radiusSm - 1
                opacity: _zoomEnabled ? 1.0 : 0.4
                color: (_zoomEnabled && zoomInMouse.containsMouse) ? CompanyTheme.bgCardHover : "transparent"
                border.color: (_zoomEnabled && zoomInMouse.containsMouse) ? CompanyTheme.borderActive : "transparent"
                border.width: 1

                IconVector {
                    anchors.centerIn: parent
                    name: "plus"
                    size: 16
                    color: zoomInBtn._zoomEnabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                }

                MouseArea {
                    id: zoomInMouse
                    anchors.fill: parent
                    enabled: zoomInBtn._zoomEnabled
                    hoverEnabled: true
                    cursorShape: zoomInBtn._zoomEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.stepZoom(1)
                }

                ToolTip.visible: zoomInMouse.containsMouse
                ToolTip.text: zoomInBtn._zoomEnabled ? qsTr("Zoom In (%1x)").arg(root.digitalZoom.toFixed(1)) : qsTr("Zoom Unavailable")
                ToolTip.delay: 400
            }

            // Zoom Level Label (if zoom supported)
            Text {
                visible: zoomInBtn._zoomEnabled
                Layout.alignment: Qt.AlignHCenter
                text: (root.digitalZoom > 1.01 || !CompanyTelemetry.canZoom) ? (root.digitalZoom.toFixed(1) + "x") : CompanyTelemetry.zoomLevelStr
                color: CompanyTheme.primary
                font.pointSize: 7.5
                font.bold: true
                font.family: "Monospace"
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.digitalZoom = 1.0
                }
            }

            // 4. Zoom Out Button
            Rectangle {
                id: zoomOutBtn
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: CompanyTheme.radiusSm - 1
                opacity: zoomInBtn._zoomEnabled ? 1.0 : 0.4
                color: (zoomInBtn._zoomEnabled && zoomOutMouse.containsMouse) ? CompanyTheme.bgCardHover : "transparent"
                border.color: (zoomInBtn._zoomEnabled && zoomOutMouse.containsMouse) ? CompanyTheme.borderActive : "transparent"
                border.width: 1

                IconVector {
                    anchors.centerIn: parent
                    name: "minus"
                    size: 16
                    color: zoomInBtn._zoomEnabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                }

                MouseArea {
                    id: zoomOutMouse
                    anchors.fill: parent
                    enabled: zoomInBtn._zoomEnabled
                    hoverEnabled: true
                    cursorShape: zoomInBtn._zoomEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.stepZoom(-1)
                }

                ToolTip.visible: zoomOutMouse.containsMouse
                ToolTip.text: zoomInBtn._zoomEnabled ? qsTr("Zoom Out (%1x)").arg(root.digitalZoom.toFixed(1)) : qsTr("Zoom Unavailable")
                ToolTip.delay: 400
            }

            // Divider
            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 1
                Layout.alignment: Qt.AlignHCenter
                color: CompanyTheme.borderCard
            }

            // 5. Tactical Gimbal Controller Toggle
            Rectangle {
                id: gimbalToggleBtn
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: CompanyTheme.radiusSm - 1
                color: root.showGimbalPad ? CompanyTheme.primaryDim : (gimbalToggleMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent")
                border.color: root.showGimbalPad ? CompanyTheme.primary : (gimbalToggleMouse.containsMouse ? CompanyTheme.borderActive : "transparent")
                border.width: 1

                IconVector {
                    anchors.centerIn: parent
                    name: "sliders"
                    size: 16
                    color: root.showGimbalPad ? CompanyTheme.primary : CompanyTheme.textPrimary
                }

                MouseArea {
                    id: gimbalToggleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.showGimbalPad = !root.showGimbalPad
                }

                ToolTip.visible: gimbalToggleMouse.containsMouse
                ToolTip.text: qsTr("Gimbal Tactical Pad (G)")
                ToolTip.delay: 400
            }

            // 6. Superimposed Tactical HUD Overlay Toggle
            Rectangle {
                id: hudToggleBtn
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: CompanyTheme.radiusSm - 1
                color: root.showHudOverlay ? CompanyTheme.primaryDim : (hudToggleMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent")
                border.color: root.showHudOverlay ? CompanyTheme.primary : (hudToggleMouse.containsMouse ? CompanyTheme.borderActive : "transparent")
                border.width: 1

                IconVector {
                    anchors.centerIn: parent
                    name: "eye"
                    size: 16
                    color: root.showHudOverlay ? CompanyTheme.primary : CompanyTheme.textPrimary
                }

                MouseArea {
                    id: hudToggleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.showHudOverlay = !root.showHudOverlay
                        toastText.text = root.showHudOverlay ? qsTr("HUD OVERLAY ENABLED") : qsTr("HUD OVERLAY HIDDEN")
                        toastAnim.restart()
                    }
                }

                ToolTip.visible: hudToggleMouse.containsMouse
                ToolTip.text: qsTr("Toggle Superimposed HUD Overlay (H)")
                ToolTip.delay: 400
            }

            // Divider
            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 1
                Layout.alignment: Qt.AlignHCenter
                color: CompanyTheme.borderCard
            }

            // 7. Storage & Media Ready Indicator
            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 28
                radius: CompanyTheme.radiusSm - 1
                color: CompanyTheme.bgCardSecondary
                border.color: CompanyTheme.borderCard
                border.width: 1

                Column {
                    anchors.centerIn: parent
                    spacing: 1
                    IconVector {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: "folder"
                        size: 11
                        color: QGroundControl.videoManager.recording ? CompanyTheme.error : CompanyTheme.djiCyan
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: QGroundControl.videoManager.recording ? "REC" : "READY"
                        color: QGroundControl.videoManager.recording ? CompanyTheme.error : CompanyTheme.textSecondary
                        font.pointSize: 5.5
                        font.bold: true
                    }
                }

                MouseArea {
                    id: storageTipM
                    anchors.fill: parent
                    hoverEnabled: true
                }

                ToolTip.visible: storageTipM.containsMouse
                ToolTip.text: QGroundControl.videoManager.recording ? qsTr("Recording in progress...") : qsTr("Storage Ready: Photos & Video saved to local drive")
                ToolTip.delay: 300
            }
        }
    }

    // ========================================================================
    // TACTICAL GIMBAL CONTROLLER OVERLAY (Pan, Tilt, Angle Adjustment & Positioning)
    // ========================================================================
    Rectangle {
        id: gimbalControlPanel
        visible: root.showGimbalPad
        anchors.right: cameraControlToolbar.left
        anchors.rightMargin: 12
        anchors.verticalCenter: cameraControlToolbar.verticalCenter
        z: 36
        width: 236
        radius: 10
        color: CompanyTheme.bgCardSecondary
        border.color: CompanyTheme.borderActive
        border.width: 1
        implicitHeight: gimbalPanelCol.implicitHeight + 20

        readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
        readonly property var _gimbalController: _activeVehicle ? _activeVehicle.gimbalController : null
        readonly property var _activeGimbal: _gimbalController ? _gimbalController.activeGimbal : null

        property string slewMode: "NORM" // "FINE", "NORM", "FAST"
        readonly property real pitchSpeed: slewMode === "FINE" ? 5.0 : (slewMode === "FAST" ? 25.0 : 15.0)
        readonly property real panSpeed:   slewMode === "FINE" ? 7.0 : (slewMode === "FAST" ? 35.0 : 20.0)
        property real targetPitchDeg: 0.0
        property real targetYawDeg: 0.0
        property real activePitchRate: 0.0
        property real activeYawRate: 0.0

        Timer {
            id: gimbalSlewTimer
            interval: 60
            repeat: true
            running: false
            onTriggered: {
                gimbalControlPanel.targetPitchDeg = Math.max(-90.0, Math.min(45.0, gimbalControlPanel.targetPitchDeg + gimbalControlPanel.activePitchRate * 0.06))
                gimbalControlPanel.targetYawDeg   = Math.max(-180.0, Math.min(180.0, gimbalControlPanel.targetYawDeg + gimbalControlPanel.activeYawRate * 0.06))
                if (gimbalControlPanel._activeVehicle && gimbalControlPanel._activeVehicle.sendGimbalControl) {
                    gimbalControlPanel._activeVehicle.sendGimbalControl(gimbalControlPanel.targetPitchDeg, gimbalControlPanel.targetYawDeg, false)
                }
            }
        }

        function sendGimbalMove(pitch, yaw, isRate) {
            if (CompanyTelemetry.payloadGimbalAvailable) {
                gimbalSlewTimer.stop()
                if (isRate) {
                    CompanyTelemetry.sendPayloadGimbalRate(pitch, yaw)
                } else {
                    CompanyTelemetry.sendPayloadGimbalAngles(pitch, yaw)
                }
                return
            }

            if (isRate) {
                activePitchRate = pitch
                activeYawRate = yaw
                if (pitch !== 0 || yaw !== 0) {
                    if (!_activeGimbal) {
                        // Fallback for ArduPilot / MAV_CMD_DO_MOUNT_CONTROL mounts without Gimbal v2 activeGimbal
                        targetPitchDeg = Math.max(-90.0, Math.min(45.0, targetPitchDeg + pitch * 0.12))
                        targetYawDeg   = Math.max(-180.0, Math.min(180.0, targetYawDeg + yaw * 0.12))
                        if (_activeVehicle && _activeVehicle.sendGimbalControl) {
                            _activeVehicle.sendGimbalControl(targetPitchDeg, targetYawDeg, false)
                        }
                        gimbalSlewTimer.start()
                    }
                } else {
                    gimbalSlewTimer.stop()
                }
            } else {
                gimbalSlewTimer.stop()
                targetPitchDeg = pitch
                targetYawDeg = yaw
            }

            if (_activeVehicle && _activeVehicle.sendGimbalControl) {
                _activeVehicle.sendGimbalControl(pitch, yaw, isRate)
            } else if (_gimbalController) {
                if (isRate) {
                    _gimbalController.sendGimbalRate(pitch, yaw)
                } else {
                    _gimbalController.sendPitchBodyYaw(pitch, yaw, false)
                }
            }
        }

        function centerGimbalPos() {
            gimbalSlewTimer.stop()
            targetPitchDeg = 0.0
            targetYawDeg = 0.0
            if (CompanyTelemetry.payloadGimbalAvailable) {
                CompanyTelemetry.centerGimbal()
            } else if (_activeVehicle && _activeVehicle.centerGimbal) {
                _activeVehicle.centerGimbal()
            } else if (_gimbalController) {
                _gimbalController.centerGimbal()
            }
        }

        // Outline (hollow) block arrow pointing up; rotate for the other directions
        component HollowArrow: Canvas {
            width: 18
            height: 18
            property color strokeColor: CompanyTheme.textPrimary
            onStrokeColorChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.strokeStyle = strokeColor
                ctx.lineWidth = 1.6
                ctx.lineJoin = "round"
                const w = width
                const h = height
                ctx.beginPath()
                ctx.moveTo(w * 0.5, h * 0.1)
                ctx.lineTo(w * 0.9, h * 0.5)
                ctx.lineTo(w * 0.64, h * 0.5)
                ctx.lineTo(w * 0.64, h * 0.9)
                ctx.lineTo(w * 0.36, h * 0.9)
                ctx.lineTo(w * 0.36, h * 0.5)
                ctx.lineTo(w * 0.1, h * 0.5)
                ctx.closePath()
                ctx.stroke()
            }
        }

        // Press-and-hold slew button of the direction pad
        component PadArrowButton: Rectangle {
            id: padBtn
            property real arrowRotation: 0
            signal slewStarted()
            signal slewStopped()
            width: 42
            height: 38
            radius: 8
            color: padMouse.pressed ? CompanyTheme.primary : (padMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.bgCardElevated)

            HollowArrow {
                anchors.centerIn: parent
                rotation: padBtn.arrowRotation
            }

            MouseArea {
                id: padMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: padBtn.slewStarted()
                onReleased: padBtn.slewStopped()
                onCanceled: padBtn.slewStopped()
            }
        }

        component AxisTile: Rectangle {
            id: axisTile
            property string label
            property string value
            Layout.fillWidth: true
            implicitHeight: 40
            radius: 8
            color: CompanyTheme.bgCardElevated

            Column {
                anchors.centerIn: parent
                spacing: 1
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: axisTile.label
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                    font.letterSpacing: 1
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: axisTile.value
                    color: CompanyTheme.textPrimary
                    font.pointSize: 11
                    font.bold: true
                }
            }
        }

        component PresetButton: Rectangle {
            id: presetBtn
            property string label
            property bool warning: false
            readonly property bool hovered: presetMouse.containsMouse
            signal clicked()
            Layout.fillWidth: true
            implicitHeight: 24
            radius: 6
            color: presetMouse.containsMouse ? (warning ? CompanyTheme.warningDim : CompanyTheme.hoverRed)
                                             : (warning ? "transparent" : CompanyTheme.bgCardElevated)
            border.color: warning ? CompanyTheme.warning : "transparent"
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: presetBtn.label
                color: presetBtn.warning ? CompanyTheme.warning : CompanyTheme.textPrimary
                font.pointSize: CompanyTheme.fontSmall
                font.bold: true
            }

            MouseArea {
                id: presetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: presetBtn.clicked()
            }
        }

        ColumnLayout {
            id: gimbalPanelCol
            anchors.centerIn: parent
            width: parent.width - 20
            spacing: 8

            // Header: Title & Close
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                IconVector { name: "sliders"; size: 13; color: CompanyTheme.primary }
                Text {
                    text: qsTr("GIMBAL CONTROL")
                    color: CompanyTheme.textPrimary
                    font.bold: true
                    font.pointSize: CompanyTheme.fontSmall
                    font.letterSpacing: 1
                    Layout.fillWidth: true
                }
                // Connection status: green when a gimbal is available, amber when not
                Rectangle {
                    readonly property bool connected: !!gimbalControlPanel._activeGimbal || CompanyTelemetry.payloadGimbalAvailable
                    Layout.preferredWidth: 10
                    Layout.preferredHeight: 10
                    radius: 5
                    color: connected ? CompanyTheme.success : CompanyTheme.warning

                    MouseArea {
                        id: gimbalStatusMouse
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                    }

                    ToolTip.visible: gimbalStatusMouse.containsMouse
                    ToolTip.text: connected ? qsTr("Gimbal connected") : qsTr("Gimbal not connected")
                }
                Rectangle {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    radius: 6
                    color: closeGimbalMouse.containsMouse ? CompanyTheme.tintSoft : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: CompanyTheme.textSecondary
                        font.pointSize: 11
                    }
                    MouseArea {
                        id: closeGimbalMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.showGimbalPad = false
                    }
                }
            }

            // Live readout: PAN (relative to the nose), TILT, YAW (absolute heading)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                AxisTile { label: qsTr("PAN");  value: CompanyTelemetry.gimbalBodyYawStr }
                AxisTile { label: qsTr("TILT"); value: CompanyTelemetry.gimbalPitchStr }
                AxisTile { label: qsTr("YAW");  value: CompanyTelemetry.gimbalYawStr }
            }

            // Direction pad: tilt up/down, pan left/right, center
            GridLayout {
                Layout.alignment: Qt.AlignHCenter
                columns: 3
                rowSpacing: 4
                columnSpacing: 4

                Item { width: 42; height: 38 }
                PadArrowButton {
                    arrowRotation: 0
                    onSlewStarted: gimbalControlPanel.sendGimbalMove(gimbalControlPanel.pitchSpeed, 0, true)
                    onSlewStopped: gimbalControlPanel.sendGimbalMove(0, 0, true)
                }
                Item { width: 42; height: 38 }

                PadArrowButton {
                    arrowRotation: 270
                    onSlewStarted: gimbalControlPanel.sendGimbalMove(0, -gimbalControlPanel.panSpeed, true)
                    onSlewStopped: gimbalControlPanel.sendGimbalMove(0, 0, true)
                }
                Rectangle {
                    width: 42
                    height: 38
                    radius: 8
                    color: centerM.pressed ? Qt.darker(CompanyTheme.primary, 1.3) : (centerM.containsMouse ? CompanyTheme.primaryHover : CompanyTheme.primary)
                    Column {
                        anchors.centerIn: parent
                        spacing: 3
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 10; height: 10; radius: 5
                            color: "transparent"
                            border.color: CompanyTheme.textLight
                            border.width: 2
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: qsTr("CENTER")
                            color: CompanyTheme.textLight
                            font.pointSize: 6
                            font.bold: true
                        }
                    }
                    MouseArea {
                        id: centerM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: gimbalControlPanel.centerGimbalPos()
                    }
                }
                PadArrowButton {
                    arrowRotation: 90
                    onSlewStarted: gimbalControlPanel.sendGimbalMove(0, gimbalControlPanel.panSpeed, true)
                    onSlewStopped: gimbalControlPanel.sendGimbalMove(0, 0, true)
                }

                Item { width: 42; height: 38 }
                PadArrowButton {
                    arrowRotation: 180
                    onSlewStarted: gimbalControlPanel.sendGimbalMove(-gimbalControlPanel.pitchSpeed, 0, true)
                    onSlewStopped: gimbalControlPanel.sendGimbalMove(0, 0, true)
                }
                Item { width: 42; height: 38 }
            }

            // Slew speed
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: qsTr("SLEW SPEED")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                    font.letterSpacing: 1
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 26
                    radius: height / 2
                    color: CompanyTheme.bgInput

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 3
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "FINE", label: qsTr("5°/s") },
                                { id: "NORM", label: qsTr("15°/s") },
                                { id: "FAST", label: qsTr("25°/s") }
                            ]
                            delegate: Rectangle {
                                id: slewPill
                                required property var modelData
                                readonly property bool isCur: gimbalControlPanel.slewMode === modelData.id
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: height / 2
                                color: isCur ? CompanyTheme.primary : (slewM.containsMouse ? CompanyTheme.tintSoft : "transparent")

                                Text {
                                    anchors.centerIn: parent
                                    text: slewPill.modelData.label
                                    color: slewPill.isCur ? CompanyTheme.textLight : CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.weight: slewPill.isCur ? Font.Bold : Font.DemiBold
                                }

                                MouseArea {
                                    id: slewM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: gimbalControlPanel.slewMode = slewPill.modelData.id
                                }
                            }
                        }
                    }
                }
            }

            // Tilt presets
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: qsTr("TILT PRESETS")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                    font.letterSpacing: 1
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 4
                    columnSpacing: 4

                    PresetButton { label: qsTr("0° Level");      onClicked: gimbalControlPanel.sendGimbalMove(0, 0, false) }
                    PresetButton { label: qsTr("−45° Tactical"); onClicked: gimbalControlPanel.sendGimbalMove(-45, 0, false) }
                    PresetButton { label: qsTr("−90° Nadir");    onClicked: gimbalControlPanel.sendGimbalMove(-90, 0, false) }
                    PresetButton {
                        id: resetPreset
                        label: qsTr("Reset")
                        warning: true
                        onClicked: CompanyTelemetry.resetGimbal()
                        ToolTip.visible: resetPreset.hovered
                        ToolTip.delay: 300
                        ToolTip.text: qsTr("Stop movement and return the gimbal to 0° pitch / 0° yaw (forward)")
                    }
                }
            }

            // Hotkey hint
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: CompanyTheme.borderCard
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("Keys: ↑↓←→ / WASD · C center · N nadir · X reset")
                color: CompanyTheme.textSecondary
                font.pointSize: 7
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    // ========================================================================
    // CAMERA LAYOUT CONTROL TOOLBAR (Floating Top Center / Left-stacked on mobile, z: 30)
    // ========================================================================
    Rectangle {
        id: modeToolbar
        anchors.top: parent.top
        anchors.topMargin: root._isNarrow ? 48 : CompanyTheme.spacingMd
        anchors.left: root._isNarrow ? parent.left : undefined
        anchors.leftMargin: root._isNarrow ? CompanyTheme.spacingMd : 0
        anchors.horizontalCenter: root._isNarrow ? undefined : parent.horizontalCenter
        z: 30
        height: 34
        radius: height / 2
        color: CompanyTheme.bgGlass
        implicitWidth: toolbarLayout.implicitWidth + 8

        RowLayout {
            id: toolbarLayout
            anchors.fill: parent
            anchors.margins: 4
            spacing: 2

            Repeater {
                model: root._vioUi ? [
                    { id: "EO",   label: qsTr("NORMAL / EO") },
                    { id: "IR",   label: qsTr("IR CAMERA") },
                    { id: "DUAL", label: qsTr("DUAL SPLIT") },
                    { id: "PIP",  label: qsTr("PIP") }
                ] : [
                    { id: "EO_CAMERA",      label: qsTr("NORMAL / EO") },
                    { id: "IR_CAMERA",      label: qsTr("IR CAMERA") },
                    { id: "THERMAL_CAMERA", label: qsTr("THERMAL") },
                    { id: "SIDE_BY_SIDE",   label: qsTr("DUAL SPLIT") },
                    { id: "PIP",            label: qsTr("PIP") }
                ]

                delegate: Rectangle {
                    id: modeBtn
                    required property var modelData

                    readonly property bool isSelected: root._vioUi ? root._isVioViewSelected(modeBtn.modelData.id) : root.currentMode === modeBtn.modelData.id || (modeBtn.modelData.id === "EO_CAMERA" && root.currentMode === "RGB_ONLY") || (modeBtn.modelData.id === "THERMAL_CAMERA" && root.currentMode === "THERMAL_ONLY")
                    readonly property bool isHovered: modeMouseArea.containsMouse

                    Layout.preferredWidth: root._isNarrow ? 76 : 94
                    Layout.fillHeight: true
                    radius: height / 2
                    color: {
                        if (modeBtn.isSelected) return CompanyTheme.djiBlue
                        if (modeBtn.isHovered) return CompanyTheme.bgCardHover
                        return "transparent"
                    }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 5

                        Rectangle {
                            width: 6
                            height: 6
                            radius: 3
                            color: modeBtn.isSelected ? "#FFFFFF" : CompanyTheme.textMuted
                        }

                        Text {
                            text: modeBtn.modelData.label
                            color: modeBtn.isSelected ? "#FFFFFF" : (modeBtn.isHovered ? CompanyTheme.textPrimary : CompanyTheme.textSecondary)
                            font.pointSize: 7.5
                            font.weight: modeBtn.isSelected ? Font.Bold : Font.DemiBold
                            font.letterSpacing: 0.5
                        }
                    }

                    MouseArea {
                        id: modeMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root._vioUi) {
                                root.selectVioView(modeBtn.modelData.id)
                                return
                            }
                            root.currentMode = modeBtn.modelData.id
                            var vs = QGroundControl.settingsManager.videoSettings
                            if (modeBtn.modelData.id === "EO_CAMERA" || modeBtn.modelData.id === "RGB_ONLY") {
                                if (root._netSettings) root._netSettings.selectedCameraFeed = "EO"
                                if (vs) vs.rtspUrl.rawValue = (root._netSettings ? root._netSettings.eoVideoUrl : "rtsp://192.168.168.119:554/live/ch0")
                                toastText.text = qsTr("NORMAL / EO CAMERA SELECTED")
                                toastAnim.restart()
                            } else if (modeBtn.modelData.id === "IR_CAMERA") {
                                if (root._netSettings) root._netSettings.selectedCameraFeed = "IR"
                                if (vs) vs.rtspUrl.rawValue = (root._netSettings ? root._netSettings.irVideoUrl : "rtsp://192.168.168.119:554/live/ch1")
                                toastText.text = qsTr("IR CAMERA (NIGHT VISION) SELECTED")
                                toastAnim.restart()
                            } else if (modeBtn.modelData.id === "THERMAL_CAMERA" || modeBtn.modelData.id === "THERMAL_ONLY") {
                                if (root._netSettings) root._netSettings.selectedCameraFeed = "THERMAL"
                                if (vs) vs.rtspUrl.rawValue = (root._netSettings ? root._netSettings.thermalVideoUrl : "rtsp://192.168.168.119:8554/thermal")
                                toastText.text = qsTr("THERMAL CAMERA SELECTED")
                                toastAnim.restart()
                            } else if (modeBtn.modelData.id === "SIDE_BY_SIDE") {
                                toastText.text = qsTr("DUAL SPLIT VIEW ACTIVE")
                                toastAnim.restart()
                            } else if (modeBtn.modelData.id === "PIP") {
                                toastText.text = qsTr("PICTURE-IN-PICTURE (PIP) ACTIVE")
                                toastAnim.restart()
                            }
                            if (vs && vs.streamEnabled && vs.streamEnabled.rawValue) {
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }
                }
            }

            Rectangle {
                width: 1
                Layout.fillHeight: true
                color: CompanyTheme.borderCard
            }

            Rectangle {
                id: streamBtn
                Layout.preferredWidth: root._isNarrow ? 70 : 84
                Layout.fillHeight: true
                radius: CompanyTheme.radiusSm - 1
                color: streamPopup.visible ? CompanyTheme.primaryDim : (streamMouseArea.containsMouse ? CompanyTheme.bgCardHover : "transparent")
                border.color: root.isStreamStalled ? CompanyTheme.warning : (streamPopup.visible ? CompanyTheme.borderActive : "transparent")
                border.width: 1

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: root._isRgbActive ? (root.isStreamStalled ? CompanyTheme.warning : CompanyTheme.success) : (QGroundControl.videoManager.hasVideo ? CompanyTheme.warning : CompanyTheme.danger)
                    }

                    Text {
                        text: root.isStreamStalled ? qsTr("STALL") : qsTr("STREAM")
                        color: root.isStreamStalled ? CompanyTheme.warning : (streamPopup.visible ? CompanyTheme.primary : CompanyTheme.textSecondary)
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }
                }

                MouseArea {
                    id: streamMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.isStreamStalled) {
                            root.reconnectStream()
                        } else if (streamPopup.visible) {
                            streamPopup.close()
                        } else {
                            streamPopup.open()
                        }
                    }
                }

                ToolTip.visible: streamMouseArea.containsMouse
                ToolTip.text: root.isStreamStalled ? qsTr("Stream Stalled - Click to Reconnect") : (root._isRgbActive ? qsTr("Stream Active") : qsTr("Stream Offline"))
                ToolTip.delay: 300
            }
        }
    }

    // ========================================================================
    // VIO IR PALETTE BAR (camera-side palette; shown when the view contains IR)
    // ========================================================================
    Rectangle {
        id: vioPaletteBar
        readonly property string _view: root._payload ? root._payload.cameraView : ""
        visible: root._vioUi && (_view === "IR" || _view === "DUAL" || _view === "PIP" || _view === "PIP_IR")
        // Top-left, just below DashboardView's MAP / CAMERA switcher (narrow: below the left-stacked mode bar)
        anchors.top: root._isNarrow ? modeToolbar.bottom : parent.top
        anchors.topMargin: root._isNarrow ? 6 : 60
        anchors.left: parent.left
        anchors.leftMargin: CompanyTheme.spacingMd
        z: 30
        height: 30
        radius: height / 2
        color: CompanyTheme.bgGlass
        implicitWidth: paletteLayout.implicitWidth + 8

        RowLayout {
            id: paletteLayout
            anchors.fill: parent
            anchors.margins: 4
            spacing: 2

            Repeater {
                model: [
                    { id: "WHITE_HOT", label: qsTr("WHITE HOT") },
                    { id: "BLACK_HOT", label: qsTr("BLACK HOT") },
                    { id: "THERMAL",   label: qsTr("THERMAL") }
                ]

                delegate: Rectangle {
                    id: paletteBtn
                    required property var modelData
                    readonly property bool isSelected: root._payload !== null && root._payload.thermalPalette === paletteBtn.modelData.id

                    Layout.preferredWidth: 80
                    Layout.fillHeight: true
                    radius: height / 2
                    color: paletteBtn.isSelected ? CompanyTheme.djiBlue : (paletteMouseArea.containsMouse ? CompanyTheme.bgCardHover : "transparent")

                    Text {
                        anchors.centerIn: parent
                        text: paletteBtn.modelData.label
                        color: paletteBtn.isSelected ? "#FFFFFF" : CompanyTheme.textSecondary
                        font.pointSize: 6.5
                        font.weight: paletteBtn.isSelected ? Font.Bold : Font.DemiBold
                    }

                    MouseArea {
                        id: paletteMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectVioPalette(paletteBtn.modelData.id, paletteBtn.modelData.label)
                    }
                }
            }

            Rectangle {
                id: pipSwapBtn
                visible: vioPaletteBar._view === "PIP" || vioPaletteBar._view === "PIP_IR"
                Layout.preferredWidth: 60
                Layout.fillHeight: true
                radius: height / 2
                color: pipSwapMouseArea.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.tintSoft

                Text {
                    anchors.centerIn: parent
                    text: qsTr("SWAP")
                    color: CompanyTheme.textPrimary
                    font.pointSize: 6.5
                    font.bold: true
                }

                MouseArea {
                    id: pipSwapMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectVioView(vioPaletteBar._view === "PIP" ? "PIP_IR" : "PIP")
                }
            }
        }
    }

    // VIO payload link status (MAVLink heartbeat from the camera over the IP radio)
    Rectangle {
        id: vioLinkLostBanner
        visible: root._vioUi && root._payload !== null && !root._payload.cameraConnected
        anchors.top: modeToolbar.bottom
        anchors.topMargin: 8
        anchors.horizontalCenter: modeToolbar.horizontalCenter
        z: 30
        height: 26
        width: linkLostText.implicitWidth + 28
        radius: height / 2
        color: Qt.rgba(0.89, 0.075, 0.106, 0.85)

        Text {
            id: linkLostText
            anchors.centerIn: parent
            text: (vioPaletteBar._view === "DUAL" || vioPaletteBar._view === "PIP" || vioPaletteBar._view === "PIP_IR")
                  ? qsTr("CAMERA LINK LOST - SPLIT / PIP ARE MADE BY THE CAMERA, WAITING FOR CAMERA")
                  : qsTr("CAMERA LINK LOST - VIEW / PALETTE / CAM REC UNAVAILABLE")
            color: "#FFFFFF"
            font.pointSize: CompanyTheme.fontTiny
            font.bold: true
        }
    }

    // Quick Video Stream Configuration Popup
    Popup {
        id: streamPopup
        x: modeToolbar.x + modeToolbar.width - width
        y: modeToolbar.y + modeToolbar.height + 6
        width: 320
        padding: CompanyTheme.spacingMd
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            color: CompanyTheme.bgSidebar
            radius: 14
            border.color: CompanyTheme.borderCard
            border.width: 0
        }

        contentItem: ColumnLayout {
            spacing: CompanyTheme.spacingSm

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: qsTr("VIDEO STREAM CONFIG")
                    color: CompanyTheme.textPrimary
                    font.bold: true
                    font.pointSize: CompanyTheme.fontSmall
                    font.letterSpacing: 0.5
                }
                Item { Layout.fillWidth: true }
                StatusBadge {
                    text: root._isRgbActive ? qsTr("LIVE") : (QGroundControl.videoManager.hasVideo ? qsTr("CONNECTING") : qsTr("OFFLINE"))
                    badgeColor: root._isRgbActive ? CompanyTheme.success : (QGroundControl.videoManager.hasVideo ? CompanyTheme.warning : CompanyTheme.danger)
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.tintSoft }

            Text {
                text: qsTr("Protocol / Source")
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontTiny
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        { label: "RTSP", val: "RTSP Video Stream" },
                        { label: "UDP 264", val: "UDP h.264 Video Stream" },
                        { label: "UDP 265", val: "UDP h.265 Video Stream" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isCur: QGroundControl.settingsManager.videoSettings.videoSource.rawValue === modelData.val
                        Layout.fillWidth: true
                        height: 26
                        radius: height / 2
                        color: isCur ? CompanyTheme.primary : CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: isCur ? CompanyTheme.textLight : CompanyTheme.textSecondary
                            font.weight: isCur ? Font.Bold : Font.DemiBold
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                vs.videoSource.rawValue = modelData.val
                                if (!vs.streamEnabled.rawValue) vs.streamEnabled.rawValue = true
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                visible: QGroundControl.settingsManager.videoSettings.videoSource.rawValue === "RTSP Video Stream"

                Text { text: qsTr("RTSP Stream URL"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: 10
                    color: CompanyTheme.bgInput
                    border.color: CompanyTheme.borderCard
                    border.width: 1
                    TextInput {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono
                        font.pointSize: CompanyTheme.fontTiny
                        text: QGroundControl.settingsManager.videoSettings.rtspUrl.rawValue
                        onEditingFinished: {
                            QGroundControl.settingsManager.videoSettings.rtspUrl.rawValue = text
                        }
                    }
                }

                RowLayout {
                    visible: !root._vioUi
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        radius: height / 2
                        color: CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Swap to Main (RGB)")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                var cur = vs.rtspUrl.rawValue
                                if (cur.indexOf("sub") !== -1) {
                                    vs.rtspUrl.rawValue = cur.replace(/sub/g, "main")
                                } else if (cur.indexOf("ch1") !== -1) {
                                    vs.rtspUrl.rawValue = cur.replace(/ch1/g, "ch0")
                                }
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        radius: height / 2
                        color: CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Swap to Sub (IR)")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                var cur = vs.rtspUrl.rawValue
                                if (cur.indexOf("main") !== -1) {
                                    vs.rtspUrl.rawValue = cur.replace(/main/g, "sub")
                                } else if (cur.indexOf("ch0") !== -1) {
                                    vs.rtspUrl.rawValue = cur.replace(/ch0/g, "ch1")
                                } else if (root._netSettings && root._netSettings.thermalVideoUrl && root._netSettings.thermalVideoUrl !== "") {
                                    vs.rtspUrl.rawValue = root._netSettings.thermalVideoUrl
                                }
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }
                }

                RowLayout {
                    visible: !root._vioUi
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        radius: height / 2
                        color: CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Gremsy RTSP (192.168.144.240)")
                            color: CompanyTheme.primary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                vs.rtspUrl.rawValue = "rtsp://192.168.144.240:554/stream=0"
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        radius: height / 2
                        color: CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Ethernet RTSP (127.0.0.1)")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                vs.rtspUrl.rawValue = "rtsp://127.0.0.1:8554/live"
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                visible: QGroundControl.settingsManager.videoSettings.videoSource.rawValue !== "RTSP Video Stream"

                Text { text: qsTr("UDP Port (Wireless Video)"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: 10
                    color: CompanyTheme.bgInput
                    border.color: CompanyTheme.borderCard
                    border.width: 1
                    TextInput {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono
                        font.pointSize: CompanyTheme.fontTiny
                        text: QGroundControl.settingsManager.videoSettings.udpUrl.rawValue
                        onEditingFinished: {
                            QGroundControl.settingsManager.videoSettings.udpUrl.rawValue = text
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        radius: height / 2
                        color: CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("UDP Stream (Port 5600)")
                            color: CompanyTheme.primary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                vs.udpUrl.rawValue = "5600"
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        radius: height / 2
                        color: CompanyTheme.tintSoft

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Aux Port (5601)")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var vs = QGroundControl.settingsManager.videoSettings
                                vs.udpUrl.rawValue = "5601"
                                QGroundControl.videoManager.stopVideo()
                                QGroundControl.videoManager.startVideo()
                            }
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 4 }

            Rectangle {
                Layout.fillWidth: true
                height: 32
                radius: CompanyTheme.radiusSm
                color: reconnectMouse.containsMouse ? CompanyTheme.djiBlueHover : CompanyTheme.djiBlue
                border.color: CompanyTheme.djiCyan
                border.width: 1
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 6
                    IconVector { name: "refresh"; size: 14; color: "#FFFFFF" }
                    Text {
                        text: qsTr("RECONNECT VIDEO STREAM")
                        color: "#FFFFFF"
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                    }
                }
                MouseArea {
                    id: reconnectMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var vs = QGroundControl.settingsManager.videoSettings
                        if (!vs.streamEnabled.rawValue) vs.streamEnabled.rawValue = true
                        QGroundControl.videoManager.stopVideo()
                        QGroundControl.videoManager.startVideo()
                        toastText.text = qsTr("RECONNECTING VIDEO STREAM...")
                        toastAnim.restart()
                        streamPopup.close()
                    }
                }
            }
        }
    }

    // ========================================================================
    // SHUTTER FLASH & TOAST FEEDBACK
    // ========================================================================

    // Visual Shutter Flash
    Rectangle {
        id: shutterFlash
        anchors.fill: parent
        color: "#ffffff"
        opacity: 0.0
        z: 90

        NumberAnimation on opacity {
            id: shutterFlashAnim
            from: 0.75
            to: 0.0
            duration: 180
            running: false
        }
    }

    // Operational Feedback Toast Banner
    Rectangle {
        id: toastBanner
        anchors.top: vioLinkLostBanner.visible ? vioLinkLostBanner.bottom : modeToolbar.bottom
        anchors.topMargin: CompanyTheme.spacingSm
        anchors.horizontalCenter: parent.horizontalCenter
        z: 95
        height: 26
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        border.color: CompanyTheme.success
        border.width: 1
        opacity: 0.0
        visible: opacity > 0
        implicitWidth: toastLayout.implicitWidth + 16

        RowLayout {
            id: toastLayout
            anchors.centerIn: parent
            spacing: 6

            Rectangle {
                width: 6
                height: 6
                radius: 3
                color: CompanyTheme.success
            }

            Text {
                id: toastText
                text: qsTr("SNAPSHOT SAVED")
                color: CompanyTheme.textPrimary
                font.pointSize: CompanyTheme.fontTiny
                font.bold: true
                font.family: "Monospace"
            }
        }

        SequentialAnimation {
            id: toastAnim
            NumberAnimation { target: toastBanner; property: "opacity"; to: 1.0; duration: 150 }
            PauseAnimation { duration: 2500 }
            NumberAnimation { target: toastBanner; property: "opacity"; to: 0.0; duration: 300 }
        }
    }
}
