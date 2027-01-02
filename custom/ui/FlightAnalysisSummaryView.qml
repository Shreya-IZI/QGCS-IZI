pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import Company.UI

Item {
    id: root
    Layout.fillWidth: true
    Layout.fillHeight: true

    signal openInLogViewerRequested(string filePath)

    property double replayTime: 0.0
    property bool replayPlaying: false
    property real replaySpeed: 2.0
    property var replaySample: ({})
    property string noticeText: ""
    property bool noticeIsError: false

    readonly property bool   _isLight:     CompanyTheme.isSunlightMode
    readonly property var    _summary:     FlightLogAnalyzer.summary
    readonly property var    _anomalies:   FlightLogAnalyzer.anomalies
    readonly property var    _trackPath:   FlightLogAnalyzer.trackPath
    readonly property bool   _hasAnalysis: FlightLogAnalyzer.hasAnalysis
    readonly property double _minTs:       FlightLogAnalyzer.minTimestamp
    readonly property double _maxTs:       FlightLogAnalyzer.maxTimestamp
    readonly property double _duration:    Math.max(0.0, _maxTs - _minTs)

    // Matching pastel/glass palette from Battery & Fleet and Flight Logs
    readonly property color _blueFg:   "#2563EB"
    readonly property color _blueHover:"#1D4ED8"
    readonly property color _blueBg:   _isLight ? "#EFF6FF" : Qt.rgba(0.145, 0.388, 0.922, 0.14)
    readonly property color _purpleFg: "#4F46E5"
    readonly property color _purpleBg: _isLight ? "#F5F3FF" : Qt.rgba(0.388, 0.400, 0.945, 0.14)
    readonly property color _mintFg:   "#10B981"
    readonly property color _mintBg:   _isLight ? "#ECFDF5" : Qt.rgba(0.063, 0.725, 0.506, 0.14)
    readonly property color _greenFg:  "#22C55E"
    readonly property color _greenBg:  _isLight ? "#F0FDF4" : Qt.rgba(0.133, 0.773, 0.369, 0.14)
    readonly property color _amberFg:  "#F59E0B"
    readonly property color _amberBg:  _isLight ? "#FFFBEB" : Qt.rgba(0.961, 0.620, 0.043, 0.14)
    readonly property color _redFg:    "#EF4444"
    readonly property color _redBg:    _isLight ? "#FEF2F2" : Qt.rgba(0.937, 0.267, 0.267, 0.14)

    function _defaultPilot() {
        return (FleetSession.user && FleetSession.user.username) ? FleetSession.user.username : "Pilot"
    }

    function _showNotice(msg, isErr) {
        root.noticeText = msg
        root.noticeIsError = isErr
        if (!isErr && msg.length > 0) {
            noticeAutoHideTimer.restart()
        } else {
            noticeAutoHideTimer.stop()
        }
    }

    function _syncReplaySample() {
        if (!root._hasAnalysis) {
            root.replaySample = ({})
            return
        }
        root.replaySample = FlightLogAnalyzer.telemetryAtTime(root.replayTime)
    }

    function fitTrackToMap() {
        if (!root._trackPath || root._trackPath.length === 0) return
        var minLat = 90.0, maxLat = -90.0, minLon = 180.0, maxLon = -180.0
        for (var i = 0; i < root._trackPath.length; ++i) {
            var pt = root._trackPath[i]
            if (pt.latitude < minLat) minLat = pt.latitude
            if (pt.latitude > maxLat) maxLat = pt.latitude
            if (pt.longitude < minLon) minLon = pt.longitude
            if (pt.longitude > maxLon) maxLon = pt.longitude
        }
        replayMap.center = QtPositioning.coordinate((minLat + maxLat) * 0.5, (minLon + maxLon) * 0.5)
        var span = Math.max(maxLat - minLat, maxLon - minLon)
        if (span > 0.05) replayMap.zoomLevel = 12
        else if (span > 0.015) replayMap.zoomLevel = 14
        else if (span > 0.005) replayMap.zoomLevel = 15.5
        else replayMap.zoomLevel = 17
    }

    function jumpToTimestamp(ts) {
        if (!root._hasAnalysis) return
        root.replayTime = Math.max(root._minTs, Math.min(root._maxTs, ts))
        root._syncReplaySample()
        if (root.replaySample && root.replaySample.hasCoord) {
            replayMap.center = QtPositioning.coordinate(root.replaySample.latitude, root.replaySample.longitude)
        }
    }

    function healthColor(score) {
        if (score >= 85) return root._greenFg
        if (score >= 60) return root._amberFg
        return root._redFg
    }

    function healthBg(score) {
        if (score >= 85) return root._greenBg
        if (score >= 60) return root._amberBg
        return root._redBg
    }

    function severityColor(sev) {
        if (sev === "critical") return root._redFg
        if (sev === "warning") return root._amberFg
        return root._blueFg
    }

    function severityBg(sev) {
        if (sev === "critical") return root._redBg
        if (sev === "warning") return root._amberBg
        return root._blueBg
    }

    Timer {
        id: noticeAutoHideTimer
        interval: 3000
        onTriggered: root.noticeText = ""
    }

    Timer {
        id: replayTimer
        interval: 100
        repeat: true
        running: root.replayPlaying && root._hasAnalysis && root._duration > 0
        onTriggered: {
            var nextTime = root.replayTime + (0.1 * root.replaySpeed)
            if (nextTime >= root._maxTs) {
                root.replayTime = root._maxTs
                root.replayPlaying = false
            } else {
                root.replayTime = nextTime
            }
            root._syncReplaySample()
        }
    }

    Connections {
        target: FlightLogAnalyzer
        function onAnalysisChanged() {
            root.replayPlaying = false
            root.replayTime = FlightLogAnalyzer.minTimestamp
            root._syncReplaySample()
            if (FlightLogAnalyzer.hasAnalysis) {
                droneTagInput.text = FlightLogAnalyzer.summary.droneId || "UAS-1"
                batteryTagInput.text = FlightLogAnalyzer.summary.batteryId || "PACK-01"
                pilotTagInput.text = FlightLogAnalyzer.summary.pilotName || root._defaultPilot()
                Qt.callLater(root.fitTrackToMap)
            }
        }
        function onAnalysisFinished(ok, message) {
            root._showNotice(message, !ok)
        }
    }

    Rectangle {
        anchors.fill: parent
        color: CompanyTheme.bgApp
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // ====================================================================
        // 1. SINGLE CLEAN HEADER BAR
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                RowLayout {
                    spacing: 10

                    Text {
                        text: qsTr("Flight Summary")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTitle + 2
                        font.bold: true
                    }

                    // Health badge pill (when analyzed)
                    Rectangle {
                        visible: root._hasAnalysis
                        Layout.preferredHeight: 24
                        implicitWidth: hlRow.implicitWidth + 16
                        radius: 12
                        color: root.healthBg(FlightLogAnalyzer.healthScore)

                        RowLayout {
                            id: hlRow
                            anchors.centerIn: parent
                            spacing: 5
                            Rectangle {
                                Layout.preferredWidth: 7
                                Layout.preferredHeight: 7
                                radius: 4
                                color: root.healthColor(FlightLogAnalyzer.healthScore)
                            }
                            Text {
                                text: "%1%  %2".arg(FlightLogAnalyzer.healthScore).arg(FlightLogAnalyzer.healthStatus)
                                color: root.healthColor(FlightLogAnalyzer.healthScore)
                                font.pointSize: CompanyTheme.fontTiny
                                font.bold: true
                            }
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root._hasAnalysis
                        ? "%1  •  %2  •  %3"
                            .arg(root._summary.vehicleType || qsTr("Drone"))
                            .arg(root._summary.startTimeStr || "")
                            .arg(FlightLogAnalyzer.currentFileName)
                        : qsTr("Open any flight log to replay the flight path and check drone health.")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontTiny
                }
            }

            // Open Log (Primary Blue)
            Rectangle {
                Layout.preferredHeight: 34
                implicitWidth: openLbl.implicitWidth + 24
                radius: 8
                color: openMouse.containsMouse ? root._blueHover : root._blueFg
                opacity: FlightLogAnalyzer.analyzing ? 0.6 : 1.0

                Text {
                    id: openLbl
                    anchors.centerIn: parent
                    text: qsTr("Open Log")
                    color: "#FFFFFF"
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: openMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !FlightLogAnalyzer.analyzing
                    cursorShape: Qt.PointingHandCursor
                    onClicked: openLogDialog.openForLoad()
                }
            }

            // Charts button
            Rectangle {
                visible: root._hasAnalysis
                Layout.preferredHeight: 34
                implicitWidth: chartsLbl.implicitWidth + 20
                radius: 8
                color: chartsMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                Text {
                    id: chartsLbl
                    anchors.centerIn: parent
                    text: qsTr("Charts")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: chartsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openInLogViewerRequested(FlightLogAnalyzer.currentFilePath)
                }
            }

            // Flight Info / Tags popup button
            Rectangle {
                id: tagsBtn
                visible: root._hasAnalysis
                Layout.preferredHeight: 34
                implicitWidth: tagsLbl.implicitWidth + 20
                radius: 8
                color: tagsMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                Text {
                    id: tagsLbl
                    anchors.centerIn: parent
                    text: qsTr("Tags ▾")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: tagsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tagsPopup.open()
                }

                Popup {
                    id: tagsPopup
                    x: parent.width - width
                    y: parent.height + 6
                    width: 240
                    padding: 14
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        radius: 10
                    }

                    contentItem: ColumnLayout {
                        spacing: 8

                        Text {
                            text: qsTr("Flight Tags")
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: true
                        }

                        Text { text: qsTr("Drone ID"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                        TextField {
                            id: droneTagInput
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            font.pointSize: CompanyTheme.fontSmall
                            color: CompanyTheme.textPrimary
                            background: Rectangle { color: CompanyTheme.bgInput; border.color: CompanyTheme.borderCard; radius: 6 }
                        }

                        Text { text: qsTr("Battery Pack"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                        TextField {
                            id: batteryTagInput
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            font.pointSize: CompanyTheme.fontSmall
                            color: CompanyTheme.textPrimary
                            background: Rectangle { color: CompanyTheme.bgInput; border.color: CompanyTheme.borderCard; radius: 6 }
                        }

                        Text { text: qsTr("Pilot Name"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                        TextField {
                            id: pilotTagInput
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            font.pointSize: CompanyTheme.fontSmall
                            color: CompanyTheme.textPrimary
                            background: Rectangle { color: CompanyTheme.bgInput; border.color: CompanyTheme.borderCard; radius: 6 }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            Layout.topMargin: 4
                            radius: 7
                            color: saveTagMouse.containsMouse ? root._blueHover : root._blueFg
                            Text {
                                anchors.centerIn: parent
                                text: qsTr("Save Tags")
                                color: "#FFFFFF"
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: true
                            }
                            MouseArea {
                                id: saveTagMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    FlightLogAnalyzer.updateCurrentFlightTags(droneTagInput.text, batteryTagInput.text, pilotTagInput.text)
                                    tagsPopup.close()
                                    root._showNotice(qsTr("Flight tags saved."), false)
                                }
                            }
                        }
                    }
                }
            }

            // Export dropdown (PDF / CSV / Clear)
            Rectangle {
                visible: root._hasAnalysis
                Layout.preferredHeight: 34
                implicitWidth: expLbl.implicitWidth + 20
                radius: 8
                color: expMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                Text {
                    id: expLbl
                    anchors.centerIn: parent
                    text: qsTr("Export ▾")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: expMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: exportPopup.open()
                }

                Popup {
                    id: exportPopup
                    x: parent.width - width
                    y: parent.height + 6
                    width: 165
                    padding: 6
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        radius: 8
                    }

                    contentItem: ColumnLayout {
                        spacing: 2

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 6
                            color: pdfM.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: qsTr("Save PDF Report"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall }
                            MouseArea { id: pdfM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { exportPopup.close(); exportPdfDialog.openForSave() } }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 6
                            color: csvM.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: qsTr("Save CSV Data"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall }
                            MouseArea { id: csvM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { exportPopup.close(); exportCsvDialog.openForSave() } }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 6
                            color: clrM.containsMouse ? root._redBg : "transparent"
                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: qsTr("Clear Summary"); color: root._redFg; font.pointSize: CompanyTheme.fontSmall; font.bold: true }
                            MouseArea { id: clrM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { exportPopup.close(); FlightLogAnalyzer.clearAnalysis() } }
                        }
                    }
                }
            }
        }

        // Transient Progress / Error / Success Toast
        Rectangle {
            Layout.fillWidth: true
            visible: FlightLogAnalyzer.analyzing || root.noticeText.length > 0 || FlightLogAnalyzer.errorMessage.length > 0
            Layout.preferredHeight: 34
            radius: 8
            color: FlightLogAnalyzer.errorMessage.length > 0 || root.noticeIsError
                ? root._redBg
                : (FlightLogAnalyzer.analyzing ? root._blueBg : root._greenBg)
            border.color: FlightLogAnalyzer.errorMessage.length > 0 || root.noticeIsError
                ? root._redFg
                : (FlightLogAnalyzer.analyzing ? root._blueFg : root._greenFg)
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                BusyIndicator {
                    visible: FlightLogAnalyzer.analyzing
                    running: visible
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                }

                Text {
                    Layout.fillWidth: true
                    text: FlightLogAnalyzer.analyzing
                        ? qsTr("Reading flight log… %1%").arg(Math.round(FlightLogAnalyzer.progress * 100))
                        : (FlightLogAnalyzer.errorMessage.length > 0 ? FlightLogAnalyzer.errorMessage : root.noticeText)
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTiny
                    elide: Text.ElideRight
                }
            }
        }

        // ====================================================================
        // 2. EMPTY STATE
        // ====================================================================
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root._hasAnalysis && !FlightLogAnalyzer.analyzing
            radius: 14
            color: CompanyTheme.bgCard
            border.color: CompanyTheme.borderCard
            border.width: 1

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 520)
                spacing: 14

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("No Flight Loaded")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTitle
                    font.bold: true
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: qsTr("Choose a .tlog, .bin, or .ulg flight log to view flight stats, replay the route on the map, and run a flight health check.")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody
                }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredHeight: 38
                    implicitWidth: chooseLbl.implicitWidth + 32
                    radius: 9
                    color: chooseMouse.containsMouse ? root._blueHover : root._blueFg
                    Text {
                        id: chooseLbl
                        anchors.centerIn: parent
                        text: qsTr("Choose Flight Log")
                        color: "#FFFFFF"
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                    }
                    MouseArea {
                        id: chooseMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: openLogDialog.openForLoad()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    visible: FlightLogAnalyzer.flightHistory.length > 0
                    spacing: 6

                    Text {
                        text: qsTr("Recent Flights")
                        color: CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }

                    Repeater {
                        model: Math.min(4, FlightLogAnalyzer.flightHistory.length)
                        delegate: Rectangle {
                            id: recentRow
                            required property int index
                            readonly property var item: FlightLogAnalyzer.flightHistory[index]
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40
                            radius: 8
                            color: recentM.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                            border.color: CompanyTheme.borderSubtle
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10
                                Text {
                                    Layout.fillWidth: true
                                    text: recentRow.item.fileName || ""
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    elide: Text.ElideMiddle
                                }
                                Text {
                                    text: "%1 • %2".arg(recentRow.item.durationStr || "--").arg(recentRow.item.distanceStr || "--")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontTiny
                                }
                            }

                            MouseArea {
                                id: recentM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: FlightLogAnalyzer.analyzeFile(
                                    recentRow.item.filePath,
                                    recentRow.item.droneId || "UAS-1",
                                    recentRow.item.batteryId || "PACK-01",
                                    recentRow.item.pilotName || root._defaultPilot())
                            }
                        }
                    }
                }
            }
        }

        // ====================================================================
        // 3. MAIN SUMMARY DASHBOARD (WHEN ANALYZED)
        // ====================================================================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root._hasAnalysis
            spacing: 12

            // 5 Clean Pastel KPI Cards (Matching Battery & Fleet)
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 82
                Layout.minimumHeight: 82
                Layout.maximumHeight: 82
                spacing: 10

                // 1. Flight Time
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: 12
                    color: root._blueBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Flight Time"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                        Text { Layout.alignment: Qt.AlignHCenter; text: root._summary.durationStr || "--"; color: CompanyTheme.textPrimary; font.pointSize: 15; font.bold: true }
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Top %1").arg(root._summary.maxSpeedStr || "0 m/s"); color: root._blueFg; font.pointSize: CompanyTheme.fontTiny }
                    }
                }

                // 2. Distance
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: 12
                    color: root._mintBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Distance"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                        Text { Layout.alignment: Qt.AlignHCenter; text: root._summary.distanceStr || "0 m"; color: CompanyTheme.textPrimary; font.pointSize: 15; font.bold: true }
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("GPS track"); color: root._mintFg; font.pointSize: CompanyTheme.fontTiny }
                    }
                }

                // 3. Max Height
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: 12
                    color: root._purpleBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Max Height"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                        Text { Layout.alignment: Qt.AlignHCenter; text: root._summary.maxAltStr || "0.0 m"; color: CompanyTheme.textPrimary; font.pointSize: 15; font.bold: true }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (root._summary.modes && root._summary.modes.length > 0) ? root._summary.modes[0] : qsTr("Standard")
                            color: root._purpleFg
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                // 4. Battery
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: 12
                    color: (root._summary.voltageSag || 0) > 2.5 ? root._amberBg : root._greenBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Battery"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (root._summary.consumedMah || 0) > 0
                                ? Math.round(root._summary.consumedMah) + " mAh"
                                : ((root._summary.minVoltage || 0) > 0 ? (root._summary.minVoltage).toFixed(1) + " V" : "--")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 15
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (root._summary.minVoltage || 0) > 0 ? qsTr("Min %1 V").arg((root._summary.minVoltage).toFixed(1)) : qsTr("No voltage")
                            color: (root._summary.voltageSag || 0) > 2.5 ? root._amberFg : root._greenFg
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }

                // 5. GPS & Vibration
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: 12
                    color: ((root._summary.maxVibration || 0) > 30 || (root._summary.minSats >= 0 && root._summary.minSats < 6))
                        ? root._amberBg : root._greenBg

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Vibration / GPS"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontTiny }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (root._summary.maxVibration || 0) > 0 ? (root._summary.maxVibration).toFixed(1) + " m/s²" : qsTr("Smooth")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 15
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: (root._summary.minSats !== undefined && root._summary.minSats >= 0)
                                ? qsTr("Min %1 sats").arg(root._summary.minSats)
                                : qsTr("No GPS")
                            color: (root._summary.maxVibration || 0) > 30 ? root._amberFg : root._greenFg
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }
                }
            }

            // Main Split: Left = Map Replay (65%), Right = Flight Check (35%)
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 140
                spacing: 12

                // LEFT: Map Track Replay
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 65
                    radius: 14
                    color: CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 80
                            clip: true

                            FlightMap {
                                id: replayMap
                                anchors.fill: parent
                                mapName: "AnalyzeTrackReplayMap"
                                allowGCSLocationCenter: true
                                allowVehicleLocationCenter: false

                                MapPolyline {
                                    line.width: 3
                                    line.color: root._blueFg
                                    path: root._trackPath
                                }

                                MapQuickItem {
                                    visible: root._trackPath && root._trackPath.length > 0
                                    coordinate: visible ? QtPositioning.coordinate(root._trackPath[0].latitude, root._trackPath[0].longitude) : QtPositioning.coordinate()
                                    anchorPoint.x: 7; anchorPoint.y: 7
                                    sourceItem: Rectangle { width: 14; height: 14; radius: 7; color: root._greenFg; border.color: "#FFFFFF"; border.width: 2 }
                                }

                                MapQuickItem {
                                    visible: root._trackPath && root._trackPath.length > 1
                                    coordinate: visible ? QtPositioning.coordinate(root._trackPath[root._trackPath.length - 1].latitude, root._trackPath[root._trackPath.length - 1].longitude) : QtPositioning.coordinate()
                                    anchorPoint.x: 7; anchorPoint.y: 7
                                    sourceItem: Rectangle { width: 14; height: 14; radius: 7; color: root._redFg; border.color: "#FFFFFF"; border.width: 2 }
                                }

                                MapQuickItem {
                                    visible: root.replaySample && root.replaySample.hasCoord === true
                                    coordinate: visible ? QtPositioning.coordinate(root.replaySample.latitude, root.replaySample.longitude) : QtPositioning.coordinate()
                                    anchorPoint.x: 10; anchorPoint.y: 10
                                    sourceItem: Rectangle { width: 20; height: 20; radius: 10; color: root._blueFg; border.color: "#FFFFFF"; border.width: 2.5 }
                                }
                            }

                            // Clean live readout pill (top-left)
                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.margins: 10
                                radius: 16
                                color: Qt.rgba(0.06, 0.09, 0.14, 0.86)
                                implicitWidth: hudRow.implicitWidth + 20
                                height: 30
                                visible: root._hasAnalysis

                                RowLayout {
                                    id: hudRow
                                    anchors.centerIn: parent
                                    spacing: 10
                                    Text { text: root.replaySample.elapsedStr || "0m 00s"; color: "#FFFFFF"; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                                    Text { text: root.replaySample.mode || "--"; color: "#60A5FA"; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                                    Text { text: "%1 m".arg((root.replaySample.altitude || 0).toFixed(1)); color: "#E2E8F0"; font.pointSize: CompanyTheme.fontTiny }
                                    Text { text: "%1 m/s".arg((root.replaySample.speed || 0).toFixed(1)); color: "#E2E8F0"; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        visible: Boolean(root.replaySample.hasGimbal)
                                        text: "GMB P:%1° R:%2° Y:%3°"
                                            .arg((root.replaySample.gimbalPitch || 0).toFixed(1))
                                            .arg((root.replaySample.gimbalRoll || 0).toFixed(1))
                                            .arg((root.replaySample.gimbalYaw || 0).toFixed(1))
                                        color: "#34D399"
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                }
                            }

                            // Center Track pill (top-right)
                            Rectangle {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 10
                                visible: root._trackPath && root._trackPath.length > 0
                                height: 30
                                width: centerTxt.implicitWidth + 20
                                radius: 15
                                color: centerM.containsMouse ? root._blueFg : Qt.rgba(0.06, 0.09, 0.14, 0.86)

                                Text {
                                    id: centerTxt
                                    anchors.centerIn: parent
                                    text: qsTr("Center")
                                    color: "#FFFFFF"
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: true
                                }

                                MouseArea {
                                    id: centerM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.fitTrackToMap()
                                }
                            }

                            // Stationary / No GPS note
                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottomMargin: 10
                                visible: root._hasAnalysis && (!root._trackPath || root._trackPath.length === 0 || (root._summary.distanceM || 0) < 2.0)
                                width: Math.min(parent.width - 24, statHint.implicitWidth + 22)
                                height: 30
                                radius: 15
                                color: Qt.rgba(0.06, 0.09, 0.14, 0.88)
                                Text {
                                    id: statHint
                                    anchors.centerIn: parent
                                    text: (!root._trackPath || root._trackPath.length === 0)
                                        ? qsTr("No GPS path recorded in this log.")
                                        : qsTr("Stationary recording (0 m moved)")
                                    color: "#E2E8F0"
                                    font.pointSize: CompanyTheme.fontTiny
                                }
                            }
                        }

                        // Clean Replay Control Bar
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 48
                            Layout.minimumHeight: 48
                            color: CompanyTheme.bgCardSecondary

                            Rectangle {
                                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                height: 1; color: CompanyTheme.borderSubtle
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                Rectangle {
                                    Layout.preferredHeight: 32
                                    Layout.preferredWidth: 78
                                    radius: 16
                                    color: playMouse.containsMouse ? root._blueHover : root._blueFg
                                    opacity: root._duration > 0 ? 1.0 : 0.45

                                    Text {
                                        anchors.centerIn: parent
                                        text: root.replayPlaying ? qsTr("❚❚ Pause") : qsTr("▶ Play")
                                        color: "#FFFFFF"
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }

                                    MouseArea {
                                        id: playMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: root._duration > 0
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!root.replayPlaying && root.replayTime >= root._maxTs) {
                                                root.replayTime = root._minTs
                                            }
                                            root.replayPlaying = !root.replayPlaying
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.preferredHeight: 30
                                    Layout.preferredWidth: 44
                                    radius: 15
                                    color: spdMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: root.replaySpeed + "x"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }

                                    MouseArea {
                                        id: spdMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.replaySpeed === 1.0) root.replaySpeed = 2.0
                                            else if (root.replaySpeed === 2.0) root.replaySpeed = 5.0
                                            else if (root.replaySpeed === 5.0) root.replaySpeed = 10.0
                                            else root.replaySpeed = 1.0
                                        }
                                    }
                                }

                                Slider {
                                    Layout.fillWidth: true
                                    from: root._minTs
                                    to: Math.max(root._minTs + 0.1, root._maxTs)
                                    value: root.replayTime
                                    onMoved: {
                                        root.replayTime = value
                                        root._syncReplaySample()
                                    }
                                }

                                Text {
                                    text: (root.replaySample.elapsedStr || "0m 00s") + " / " + (root._summary.durationStr || "0m 00s")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.family: CompanyTheme.fontMono
                                }
                            }
                        }
                    }
                }

                // RIGHT: Simplified Flight Check Panel
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 35
                    radius: 14
                    color: CompanyTheme.bgCard
                    border.color: CompanyTheme.borderCard
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Flight Check")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontH2
                                font.bold: true
                            }

                            Rectangle {
                                Layout.preferredHeight: 24
                                implicitWidth: chkBadgeTxt.implicitWidth + 16
                                radius: 12
                                color: (root._anomalies && root._anomalies.length > 0) ? root._amberBg : root._greenBg
                                Text {
                                    id: chkBadgeTxt
                                    anchors.centerIn: parent
                                    text: (root._anomalies && root._anomalies.length > 0)
                                        ? qsTr("%1 Found").arg(root._anomalies.length)
                                        : qsTr("All Clear")
                                    color: (root._anomalies && root._anomalies.length > 0) ? root._amberFg : root._greenFg
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: true
                                }
                            }
                        }

                        // Clean all-clear state
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: !root._anomalies || root._anomalies.length === 0
                            spacing: 10

                            Item { Layout.fillHeight: true }

                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                width: 48; height: 48; radius: 24
                                color: root._greenBg
                                Text { anchors.centerIn: parent; text: "✓"; color: root._greenFg; font.pixelSize: 22; font.bold: true }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Smooth Flight")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontBody
                                font.bold: true
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: qsTr("No GPS, battery, vibration, or safety warnings found.")
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontSmall
                            }

                            Item { Layout.fillHeight: true }
                        }

                        // Minimal left-accented issue cards
                        ListView {
                            id: anomalyList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: root._anomalies && root._anomalies.length > 0
                            clip: true
                            spacing: 8
                            model: root._anomalies

                            delegate: Rectangle {
                                id: issueCard
                                required property var modelData
                                width: anomalyList.width
                                height: issueInner.implicitHeight + 18
                                radius: 10
                                color: issueMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                                clip: true

                                // Clean colored left indicator stripe
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 4
                                    color: root.severityColor(issueCard.modelData.severity)
                                }

                                ColumnLayout {
                                    id: issueInner
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 10
                                    anchors.topMargin: 9
                                    anchors.bottomMargin: 9
                                    spacing: 3

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            Layout.fillWidth: true
                                            text: issueCard.modelData.title || ""
                                            color: CompanyTheme.textPrimary
                                            font.pointSize: CompanyTheme.fontSmall
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            Layout.preferredHeight: 20
                                            implicitWidth: tsTxt.implicitWidth + 10
                                            radius: 10
                                            color: root.severityBg(issueCard.modelData.severity)
                                            Text {
                                                id: tsTxt
                                                anchors.centerIn: parent
                                                text: issueCard.modelData.timeStr || "--"
                                                color: root.severityColor(issueCard.modelData.severity)
                                                font.pointSize: 7.5
                                                font.bold: true
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: issueCard.modelData.detail || ""
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: CompanyTheme.fontTiny
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                MouseArea {
                                    id: issueMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (issueCard.modelData.timestamp !== undefined) {
                                            root.jumpToTimestamp(issueCard.modelData.timestamp)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    QGCFileDialog {
        id: openLogDialog
        title: qsTr("Select Flight Log to Analyze")
        nameFilters: [ qsTr("Flight Logs (*.tlog *.TLOG *.bin *.BIN *.log *.LOG *.ulg *.ULG)"), qsTr("All files (*)") ]
        onAcceptedForLoad: (file) => {
            close()
            FlightLogAnalyzer.analyzeFile(file, "UAS-1", "PACK-01", root._defaultPilot())
        }
    }

    QGCFileDialog {
        id: exportPdfDialog
        title: qsTr("Save Flight Report (PDF)")
        nameFilters: [ qsTr("PDF Report (*.pdf)") ]
        defaultSuffix: "pdf"
        onAcceptedForSave: (file) => {
            close()
            var ok = FlightLogAnalyzer.exportPdfReport(file)
            root._showNotice(ok ? qsTr("PDF report saved.") : qsTr("Failed to save PDF report."), !ok)
        }
    }

    QGCFileDialog {
        id: exportCsvDialog
        title: qsTr("Save Flight Report (CSV)")
        nameFilters: [ qsTr("CSV Report (*.csv)") ]
        defaultSuffix: "csv"
        onAcceptedForSave: (file) => {
            close()
            var ok = FlightLogAnalyzer.exportCsvReport(file)
            root._showNotice(ok ? qsTr("CSV report saved.") : qsTr("Failed to save CSV report."), !ok)
        }
    }
}
