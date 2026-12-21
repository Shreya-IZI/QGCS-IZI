// qmllint disable unqualified
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Company.UI

Rectangle {
    id: root

    required property var params
    property int activeTab: 0 // 0: Geometry, 1: Flight, 2: Camera, 3: Preview & Stats

    signal closeRequested()

    function _formatDuration(seconds) {
        var total = Math.max(0, Math.round(seconds))
        var mins = Math.floor(total / 60)
        var secs = total % 60
        return mins + ":" + (secs < 10 ? "0" + secs : secs)
    }

    function _formatArea(sqM) {
        if (sqM >= 10000) return (sqM / 10000.0).toFixed(2) + " ha"
        return Math.round(sqM) + " m²"
    }

    width: 320
    radius: CompanyTheme.radiusMd
    color: CompanyTheme.bgGlass
    border.color: CompanyTheme.borderGlass
    border.width: 1
    clip: true

    // Custom dark-themed reusable controls
    component DarkField: TextField {
        Layout.preferredHeight: 28
        color: enabled ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
        font.pointSize: CompanyTheme.fontTiny
        font.family: CompanyTheme.fontMono
        horizontalAlignment: Text.AlignRight
        selectByMouse: true
        background: Rectangle {
            radius: 5
            color: enabled ? CompanyTheme.bgInput : Qt.rgba(0.08, 0.11, 0.16, 0.6)
            border.color: parent.activeFocus ? CompanyTheme.djiCyan : CompanyTheme.borderCard
            border.width: 1
        }
    }

    component DarkSlider: Slider {
        id: sl
        Layout.fillWidth: true
        implicitHeight: 24
        background: Rectangle {
            x: sl.leftPadding
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            width: sl.availableWidth
            height: 4
            radius: 2
            color: CompanyTheme.bgInput
            Rectangle {
                width: sl.visualPosition * parent.width
                height: parent.height
                radius: 2
                color: CompanyTheme.djiCyan
            }
        }
        handle: Rectangle {
            x: sl.leftPadding + sl.visualPosition * (sl.availableWidth - width)
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            width: 14
            height: 14
            radius: 7
            color: sl.pressed ? CompanyTheme.djiCyan : "#FFFFFF"
            border.color: CompanyTheme.djiBlue
            border.width: 2
        }
    }

    component DarkCombo: ComboBox {
        id: cb
        Layout.fillWidth: true
        Layout.preferredHeight: 28
        font.pointSize: CompanyTheme.fontTiny
        contentItem: Text {
            leftPadding: 8
            rightPadding: 22
            text: cb.displayText
            font: cb.font
            color: CompanyTheme.textPrimary
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 5
            color: CompanyTheme.bgInput
            border.color: cb.pressed ? CompanyTheme.djiCyan : CompanyTheme.borderCard
            border.width: 1
        }
    }

    component DarkCheck: CheckBox {
        id: chk
        font.pointSize: CompanyTheme.fontTiny
        contentItem: Text {
            text: chk.text
            font: chk.font
            color: chk.enabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
            verticalAlignment: Text.AlignVCenter
            leftPadding: chk.indicator.width + chk.spacing
        }
        indicator: Rectangle {
            implicitWidth: 16
            implicitHeight: 16
            x: chk.leftPadding
            y: parent.height / 2 - height / 2
            radius: 4
            color: chk.checked ? CompanyTheme.djiBlue : CompanyTheme.bgInput
            border.color: chk.checked ? CompanyTheme.djiCyan : CompanyTheme.borderCard
            Text {
                anchors.centerIn: parent
                text: "✓"
                visible: chk.checked
                color: "#FFFFFF"
                font.pointSize: 8
                font.bold: true
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 1
                Text {
                    text: qsTr("Survey Flight Parameters")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontMedium
                    font.bold: true
                }
                Text {
                    text: root.params
                        ? qsTr("%1 m • %2 photos • %3 cm/px")
                            .arg(Math.round(root.params.totalDistanceM))
                            .arg(root.params.cameraTriggerCount)
                            .arg(root.params.gsdCmPerPx.toFixed(2))
                        : ""
                    color: CompanyTheme.djiCyan
                    font.pointSize: 7.5
                    font.family: CompanyTheme.fontMono
                }
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                width: 26; height: 26; radius: 6
                color: closeMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                Text { anchors.centerIn: parent; text: "✕"; color: CompanyTheme.textSecondary; font.pointSize: 9; font.bold: true }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        // Tab Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: [qsTr("Geometry"), qsTr("Flight"), qsTr("Camera"), qsTr("Stats & View")]
                Rectangle {
                    id: tabBtn
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    height: 28
                    radius: 6
                    color: root.activeTab === index ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                    border.color: root.activeTab === index ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                    Text {
                        anchors.centerIn: parent
                        text: tabBtn.modelData
                        color: root.activeTab === tabBtn.index ? "#FFFFFF" : CompanyTheme.textSecondary
                        font.pointSize: 7.5
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeTab = tabBtn.index
                    }
                }
            }
        }

        // Tab Content
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: tabContentCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: tabContentCol
                width: parent.width
                spacing: 12

                // TAB 0: FLIGHT GEOMETRY
                ColumnLayout {
                    visible: root.activeTab === 0
                    Layout.fillWidth: true
                    spacing: 10

                    Text { text: qsTr("Pattern Rotation (0°–359°)"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        DarkSlider {
                            from: 0; to: 359; stepSize: 1
                            value: root.params ? root.params.patternRotationDeg : 0
                            onMoved: if (root.params) root.params.patternRotationDeg = value
                        }
                        DarkField {
                            Layout.preferredWidth: 64
                            text: root.params ? Math.round(root.params.patternRotationDeg).toString() : "0"
                            onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.patternRotationDeg = Number(text)
                        }
                        Text { text: "°"; color: CompanyTheme.textSecondary; font.pointSize: 8 }
                    }

                    Text { text: qsTr("Flight Line Spacing"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            width: 72; height: 28; radius: 5
                            color: root.params && root.params.manualSpacing ? CompanyTheme.warning : CompanyTheme.djiBlue
                            Text {
                                anchors.centerIn: parent
                                text: root.params && root.params.manualSpacing ? qsTr("Manual") : qsTr("Auto")
                                color: "#FFFFFF"; font.pointSize: 7.5; font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.params) root.params.manualSpacing = !root.params.manualSpacing
                            }
                        }
                        DarkField {
                            Layout.fillWidth: true
                            enabled: root.params && root.params.manualSpacing
                            text: root.params ? root.params.lineSpacingM.toFixed(1) : "12.0"
                            onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.lineSpacingM = Number(text)
                        }
                        Text { text: "m"; color: CompanyTheme.textSecondary; font.pointSize: 8 }
                    }

                    Text { text: qsTr("Flight Direction"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    DarkCombo {
                        model: [qsTr("Auto Optimize"), qsTr("North → South"), qsTr("South → North"), qsTr("East → West"), qsTr("West → East")]
                        currentIndex: root.params ? root.params.flightDirection : 0
                        onActivated: (idx) => { if (root.params) root.params.flightDirection = idx }
                    }

                    Text { text: qsTr("Mission Start Point"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    DarkCombo {
                        model: [qsTr("Auto Optimal"), qsTr("North-West"), qsTr("North-East"), qsTr("South-West"), qsTr("South-East")]
                        currentIndex: root.params ? root.params.startPoint : 0
                        onActivated: (idx) => { if (root.params) root.params.startPoint = idx }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Text { text: qsTr("Turnaround (m)"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                            DarkField {
                                Layout.fillWidth: true
                                text: root.params ? root.params.turnaroundDistanceM.toFixed(1) : "10.0"
                                onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.turnaroundDistanceM = Number(text)
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Text { text: qsTr("Entry/Exit Ext (m)"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                            DarkField {
                                Layout.fillWidth: true
                                text: root.params ? root.params.entryExitExtensionM.toFixed(1) : "0.0"
                                onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.entryExitExtensionM = Number(text)
                            }
                        }
                    }
                }

                // TAB 1: FLIGHT PERFORMANCE
                ColumnLayout {
                    visible: root.activeTab === 1
                    Layout.fillWidth: true
                    spacing: 10

                    Text { text: qsTr("Flight Altitude (AGL)"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        DarkSlider {
                            from: 5; to: 300; stepSize: 1
                            value: root.params ? root.params.flightAltitudeM : 30
                            onMoved: if (root.params) root.params.flightAltitudeM = value
                        }
                        DarkField {
                            Layout.preferredWidth: 64
                            text: root.params ? root.params.flightAltitudeM.toFixed(1) : "30.0"
                            onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.flightAltitudeM = Number(text)
                        }
                        Text { text: "m"; color: CompanyTheme.textSecondary; font.pointSize: 8 }
                    }

                    Text { text: qsTr("Cruise Flight Speed"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        DarkSlider {
                            from: 1; to: 25; stepSize: 0.5
                            value: root.params ? root.params.flightSpeedMs : 5
                            onMoved: if (root.params) root.params.flightSpeedMs = value
                        }
                        DarkField {
                            Layout.preferredWidth: 64
                            text: root.params ? root.params.flightSpeedMs.toFixed(1) : "5.0"
                            onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.flightSpeedMs = Number(text)
                        }
                        Text { text: "m/s"; color: CompanyTheme.textSecondary; font.pointSize: 8 }
                    }

                    Text { text: qsTr("Return-to-Launch Altitude"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        DarkField {
                            Layout.fillWidth: true
                            text: root.params ? root.params.rtlAltitudeM.toFixed(1) : "50.0"
                            onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.rtlAltitudeM = Number(text)
                        }
                        Text { text: "m"; color: CompanyTheme.textSecondary; font.pointSize: 8 }
                    }

                    DarkCheck {
                        text: qsTr("Enable Terrain Following")
                        enabled: root.params && root.params.terrainAvailable
                        checked: root.params ? root.params.terrainFollowing : false
                        onToggled: if (root.params) root.params.terrainFollowing = checked
                    }

                    // Altitude & Coverage Estimation Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: altEstCol.implicitHeight + 16
                        radius: 6
                        color: Qt.rgba(0.06, 0.10, 0.16, 0.72)
                        border.color: CompanyTheme.borderCard
                        border.width: 1

                        ColumnLayout {
                            id: altEstCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            Text {
                                text: qsTr("ALTITUDE & COVERAGE ESTIMATION")
                                color: CompanyTheme.djiCyan
                                font.pointSize: 7
                                font.bold: true
                                font.letterSpacing: 0.4
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 4
                                columnSpacing: 8

                                Text {
                                    text: qsTr("GSD: %1 cm/px").arg(root.params ? root.params.gsdCmPerPx.toFixed(2) : "--")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: 7.5
                                    font.family: CompanyTheme.fontMono
                                    font.bold: true
                                }
                                Text {
                                    text: qsTr("Interval: %1 s").arg(root.params ? root.params.imageIntervalSec.toFixed(2) : "--")
                                    color: (root.params && root.params.imageIntervalSec > 0 && root.params.imageIntervalSec < 1.0)
                                        ? CompanyTheme.warning
                                        : CompanyTheme.textPrimary
                                    font.pointSize: 7.5
                                    font.family: CompanyTheme.fontMono
                                    font.bold: true
                                }
                                Text {
                                    text: qsTr("Footprint: %1×%2 m")
                                        .arg(root.params ? root.params.footprintWidthM.toFixed(1) : "--")
                                        .arg(root.params ? root.params.footprintHeightM.toFixed(1) : "--")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 7
                                    font.family: CompanyTheme.fontMono
                                }
                                Text {
                                    text: qsTr("Photo Area: %1").arg(root.params ? root._formatArea(root.params.singlePhotoAreaSqM) : "--")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 7
                                    font.family: CompanyTheme.fontMono
                                }
                                Text {
                                    text: qsTr("Swath: %1 m").arg(root.params ? root.params.lineSpacingM.toFixed(1) : "--")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 7
                                    font.family: CompanyTheme.fontMono
                                }
                                Text {
                                    text: qsTr("Rate: %1 ha/min").arg(root.params ? root.params.coverageRateHaPerMin.toFixed(2) : "--")
                                    color: CompanyTheme.djiCyan
                                    font.pointSize: 7
                                    font.family: CompanyTheme.fontMono
                                }
                            }
                        }
                    }
                }

                // TAB 2: CAMERA & OVERLAP
                ColumnLayout {
                    visible: root.activeTab === 2
                    Layout.fillWidth: true
                    spacing: 10

                    // Ground Sampling Distance (GSD) Calculator Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: gsdCalcCol.implicitHeight + 16
                        radius: 6
                        color: Qt.rgba(0.06, 0.10, 0.16, 0.72)
                        border.color: CompanyTheme.djiCyan
                        border.width: 1

                        ColumnLayout {
                            id: gsdCalcCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: qsTr("GSD CALCULATOR")
                                    color: CompanyTheme.djiCyan
                                    font.pointSize: 7
                                    font.bold: true
                                    font.letterSpacing: 0.4
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    height: 16
                                    implicitWidth: gsdQualityTxt.implicitWidth + 10
                                    radius: 3
                                    readonly property double g: root.params ? root.params.gsdCmPerPx : 0
                                    color: g <= 2.0 ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2)
                                         : (g <= 5.0 ? Qt.rgba(CompanyTheme.djiBlue.r, CompanyTheme.djiBlue.g, CompanyTheme.djiBlue.b, 0.22)
                                                     : Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.22))
                                    Text {
                                        id: gsdQualityTxt
                                        anchors.centerIn: parent
                                        readonly property double g: root.params ? root.params.gsdCmPerPx : 0
                                        text: g <= 1.5 ? qsTr("Ultra-High") : (g <= 3.0 ? qsTr("High") : (g <= 6.0 ? qsTr("Standard") : qsTr("Coarse")))
                                        color: g <= 2.0 ? CompanyTheme.success : (g <= 5.0 ? CompanyTheme.djiCyan : CompanyTheme.warning)
                                        font.pointSize: 6.5
                                        font.bold: true
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: root.params ? (root.params.gsdCmPerPx.toFixed(2) + " cm/px") : "--"
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: 10
                                    font.bold: true
                                    font.family: CompanyTheme.fontMono
                                }
                                Text {
                                    text: root.params ? qsTr("@ %1 m AGL").arg(root.params.flightAltitudeM.toFixed(1)) : ""
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 7.5
                                    font.family: CompanyTheme.fontMono
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text { text: qsTr("Target GSD:"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                                DarkField {
                                    id: targetGsdField
                                    Layout.fillWidth: true
                                    text: root.params ? root.params.gsdCmPerPx.toFixed(2) : "1.50"
                                    onAccepted: {
                                        var v = Number(text)
                                        if (root.params && !isNaN(v) && v > 0) root.params.setTargetGsdCmPerPx(v)
                                    }
                                }
                                Text { text: "cm/px"; color: CompanyTheme.textSecondary; font.pointSize: 7 }
                                Rectangle {
                                    height: 28
                                    implicitWidth: solveAltTxt.implicitWidth + 14
                                    radius: 5
                                    color: solveAltMouse.containsMouse ? CompanyTheme.djiBlueHover : CompanyTheme.djiBlue
                                    border.color: CompanyTheme.djiCyan
                                    Text { id: solveAltTxt; anchors.centerIn: parent; text: qsTr("Set Alt"); color: "#FFFFFF"; font.pointSize: 7; font.bold: true }
                                    MouseArea {
                                        id: solveAltMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            var v = Number(targetGsdField.text)
                                            if (root.params && !isNaN(v) && v > 0) root.params.setTargetGsdCmPerPx(v)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text { text: qsTr("Camera Profile"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    DarkCombo {
                        model: root.params ? root.params.cameraProfiles : []
                        currentIndex: root.params ? Math.max(0, root.params.cameraProfiles.indexOf(root.params.cameraProfile)) : 0
                        onActivated: (idx) => { if (root.params) root.params.cameraProfile = root.params.cameraProfiles[idx] }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Text { text: qsTr("Front Overlap (%)"); color: CompanyTheme.textSecondary; font.pointSize: 7; font.bold: true }
                            RowLayout {
                                DarkSlider {
                                    from: 50; to: 95; stepSize: 1
                                    value: root.params ? root.params.frontOverlapPct : 80
                                    onMoved: if (root.params) root.params.frontOverlapPct = value
                                }
                                Text { text: root.params ? Math.round(root.params.frontOverlapPct) + "%" : "80%"; color: CompanyTheme.textPrimary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Text { text: qsTr("Side Overlap (%)"); color: CompanyTheme.textSecondary; font.pointSize: 7; font.bold: true }
                            RowLayout {
                                DarkSlider {
                                    from: 50; to: 95; stepSize: 1
                                    value: root.params ? root.params.sideOverlapPct : 70
                                    onMoved: if (root.params) root.params.sideOverlapPct = value
                                }
                                Text { text: root.params ? Math.round(root.params.sideOverlapPct) + "%" : "70%"; color: CompanyTheme.textPrimary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                            }
                        }
                    }

                    Text { text: qsTr("Trigger Distance & Image Interval"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        Rectangle {
                            width: 68; height: 28; radius: 5
                            color: root.params && root.params.manualTriggerDist ? CompanyTheme.warning : CompanyTheme.djiBlue
                            Text {
                                anchors.centerIn: parent
                                text: root.params && root.params.manualTriggerDist ? qsTr("Manual") : qsTr("Auto")
                                color: "#FFFFFF"; font.pointSize: 7.5; font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.params) root.params.manualTriggerDist = !root.params.manualTriggerDist
                            }
                        }
                        DarkField {
                            Layout.preferredWidth: 74
                            enabled: root.params && root.params.manualTriggerDist
                            text: root.params ? root.params.triggerDistanceM.toFixed(1) : "8.0"
                            onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.triggerDistanceM = Number(text)
                        }
                        Text { text: "m"; color: CompanyTheme.textSecondary; font.pointSize: 8 }
                        DarkCombo {
                            model: [qsTr("Distance"), qsTr("Time"), qsTr("Manual")]
                            currentIndex: root.params ? root.params.triggerMode : 0
                            onActivated: (idx) => { if (root.params) root.params.triggerMode = idx }
                        }
                    }

                    // Live Image Interval & Max Safe Speed readout
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        readonly property bool tooFast: root.params && root.params.triggerMode !== 2 && root.params.imageIntervalSec > 0 && root.params.imageIntervalSec < 1.0
                        Rectangle {
                            Layout.fillWidth: true
                            height: 24
                            radius: 4
                            color: parent.tooFast
                                ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.18)
                                : CompanyTheme.bgCard
                            border.color: parent.tooFast ? CompanyTheme.warning : CompanyTheme.borderCard
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                Text {
                                    text: qsTr("Interval: %1 s").arg(root.params ? root.params.imageIntervalSec.toFixed(2) : "--")
                                    color: parent.parent.parent.tooFast ? CompanyTheme.warning : CompanyTheme.djiCyan
                                    font.pointSize: 7.5
                                    font.family: CompanyTheme.fontMono
                                    font.bold: true
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: qsTr("Max Spd: %1 m/s").arg(root.params ? root.params.maxSafeSpeedMs.toFixed(1) : "--")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 7
                                    font.family: CompanyTheme.fontMono
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: qsTr("Sensor W (mm)"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                            DarkField { Layout.fillWidth: true; text: root.params ? root.params.sensorWidthMm.toFixed(1) : "13.2"; onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.sensorWidthMm = Number(text) }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: qsTr("Sensor H (mm)"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                            DarkField { Layout.fillWidth: true; text: root.params ? root.params.sensorHeightMm.toFixed(1) : "8.8"; onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.sensorHeightMm = Number(text) }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: qsTr("Focal (mm)"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                            DarkField { Layout.fillWidth: true; text: root.params ? root.params.focalLengthMm.toFixed(1) : "8.8"; onEditingFinished: if (root.params && !isNaN(Number(text))) root.params.focalLengthMm = Number(text) }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: qsTr("Image W (px)"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                            DarkField { Layout.fillWidth: true; text: root.params ? root.params.imageWidthPx.toString() : "5472"; onEditingFinished: if (root.params && !isNaN(parseInt(text))) root.params.imageWidthPx = parseInt(text) }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: qsTr("Image H (px)"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                            DarkField { Layout.fillWidth: true; text: root.params ? root.params.imageHeightPx.toString() : "3648"; onEditingFinished: if (root.params && !isNaN(parseInt(text))) root.params.imageHeightPx = parseInt(text) }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: qsTr("Camera Angle"); color: CompanyTheme.textSecondary; font.pointSize: 7 }
                            DarkCombo {
                                model: [qsTr("Nadir 90°"), qsTr("Oblique"), qsTr("Custom")]
                                currentIndex: root.params ? root.params.cameraOrientation : 0
                                onActivated: (idx) => { if (root.params) root.params.cameraOrientation = idx }
                            }
                        }
                    }

                    // Sensor Orientation (Landscape / Portrait) + Gimbal Pitch Angle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: qsTr("Sensor:"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                        Rectangle {
                            Layout.fillWidth: true; height: 26; radius: 5
                            color: (root.params && root.params.cameraInLandscape) ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                            border.color: (root.params && root.params.cameraInLandscape) ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                            Text { anchors.centerIn: parent; text: qsTr("Landscape"); color: (root.params && root.params.cameraInLandscape) ? "#FFFFFF" : CompanyTheme.textSecondary; font.pointSize: 7; font.bold: true }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.params) root.params.cameraInLandscape = true }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 26; radius: 5
                            color: (root.params && !root.params.cameraInLandscape) ? CompanyTheme.djiBlue : CompanyTheme.bgCard
                            border.color: (root.params && !root.params.cameraInLandscape) ? CompanyTheme.djiCyan : CompanyTheme.borderCard
                            Text { anchors.centerIn: parent; text: qsTr("Portrait"); color: (root.params && !root.params.cameraInLandscape) ? "#FFFFFF" : CompanyTheme.textSecondary; font.pointSize: 7; font.bold: true }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.params) root.params.cameraInLandscape = false }
                        }
                    }

                    RowLayout {
                        visible: root.params && root.params.cameraOrientation !== 0
                        Layout.fillWidth: true; spacing: 8
                        Text { text: qsTr("Gimbal Pitch (°)"); color: CompanyTheme.textSecondary; font.pointSize: 7.5 }
                        DarkSlider {
                            from: 15; to: 90; stepSize: 1
                            value: root.params ? root.params.customPitchDeg : 60
                            onMoved: if (root.params) root.params.customPitchDeg = value
                        }
                        Text { text: root.params ? ("-" + Math.round(root.params.effectivePitchDeg) + "°") : "-90°"; color: CompanyTheme.textPrimary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                    }
                }

                // TAB 3: PREVIEW LAYERS & MISSION STATISTICS
                ColumnLayout {
                    visible: root.activeTab === 3
                    Layout.fillWidth: true
                    spacing: 10

                    Text { text: qsTr("Map Preview Layers"); color: CompanyTheme.djiCyan; font.pointSize: 7.5; font.bold: true }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 4
                        columnSpacing: 8
                        DarkCheck { text: qsTr("Flight Lines"); checked: root.params ? root.params.showFlightLines : true; onToggled: if (root.params) root.params.showFlightLines = checked }
                        DarkCheck { text: qsTr("Coverage Area"); checked: root.params ? root.params.showCoverageArea : true; onToggled: if (root.params) root.params.showCoverageArea = checked }
                        DarkCheck { text: qsTr("Camera Triggers"); checked: root.params ? root.params.showTriggerPoints : true; onToggled: if (root.params) root.params.showTriggerPoints = checked }
                        DarkCheck { text: qsTr("Waypoints"); checked: root.params ? root.params.showWaypoints : true; onToggled: if (root.params) root.params.showWaypoints = checked }
                        DarkCheck { text: qsTr("Survey Boundary"); checked: root.params ? root.params.showSurveyBoundary : true; onToggled: if (root.params) root.params.showSurveyBoundary = checked }
                        DarkCheck { text: qsTr("Turnaround Paths"); checked: root.params ? root.params.showTurnaroundPaths : true; onToggled: if (root.params) root.params.showTurnaroundPaths = checked }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.borderCard }

                    Text { text: qsTr("Live Mission Statistics"); color: CompanyTheme.djiCyan; font.pointSize: 7.5; font.bold: true }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 6
                        columnSpacing: 10
                        Text { text: qsTr("Total Distance: %1 m").arg(Math.round(root.params ? root.params.totalDistanceM : 0)); color: CompanyTheme.textPrimary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                        Text { text: qsTr("Est. Duration: %1").arg(root._formatDuration(root.params ? root.params.estimatedDurationS : 0)); color: CompanyTheme.textPrimary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                        Text { text: qsTr("Flight Lines: %1").arg(root.params ? root.params.flightLineCount : 0); color: CompanyTheme.textSecondary; font.pointSize: 7.5 }
                        Text { text: qsTr("Waypoints: %1").arg(root.params ? root.params.waypointCount : 0); color: CompanyTheme.textSecondary; font.pointSize: 7.5 }
                        Text { text: qsTr("Est. Shots: %1").arg(root.params ? root.params.cameraTriggerCount : 0); color: CompanyTheme.textSecondary; font.pointSize: 7.5 }
                        Text { text: qsTr("Survey Area: %1").arg(root._formatArea(root.params ? root.params.surveyAreaSqM : 0)); color: CompanyTheme.textSecondary; font.pointSize: 7.5 }
                        Text { text: qsTr("GSD: %1 cm/px").arg(root.params ? root.params.gsdCmPerPx.toFixed(2) : "--"); color: CompanyTheme.djiCyan; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                        Text { text: qsTr("Interval: %1 s").arg(root.params ? root.params.imageIntervalSec.toFixed(2) : "--"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                        Text {
                            text: qsTr("Footprint: %1×%2 m")
                                .arg(root.params ? root.params.footprintWidthM.toFixed(1) : "--")
                                .arg(root.params ? root.params.footprintHeightM.toFixed(1) : "--")
                            color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono
                        }
                        Text { text: qsTr("Coverage: %1 ha/min").arg(root.params ? root.params.coverageRateHaPerMin.toFixed(2) : "--"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.family: CompanyTheme.fontMono }
                        Text {
                            Layout.columnSpan: 2
                            text: qsTr("Camera: -%1° (%2) • Trigger: %3 m")
                                .arg(root.params ? Math.round(root.params.effectivePitchDeg) : 90)
                                .arg(root.params && root.params.cameraInLandscape ? qsTr("Landscape") : qsTr("Portrait"))
                                .arg(root.params ? root.params.triggerDistanceM.toFixed(1) : "--")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 7.5
                            font.family: CompanyTheme.fontMono
                        }
                        Text {
                            Layout.columnSpan: 2
                            text: (root.params && root.params.estimatedBatteryPct >= 0)
                                ? qsTr("Estimated Battery Usage: %1%").arg(Math.round(root.params.estimatedBatteryPct))
                                : qsTr("Estimated Battery Usage: Connect vehicle for battery telemetry")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 7.5
                        }
                        Text {
                            Layout.columnSpan: 2
                            visible: root.params && root.params.doubleGrid
                            text: qsTr("Pass 1: %1 m   |   Pass 2 (90°): %2 m")
                                .arg(Math.round(root.params ? root.params.pass1DistanceM : 0))
                                .arg(Math.round(root.params ? root.params.pass2DistanceM : 0))
                            color: CompanyTheme.djiCyan
                            font.pointSize: 7.5
                            font.family: CompanyTheme.fontMono
                        }
                    }
                }
            }
        }

        // Validation Status
        Text {
            Layout.fillWidth: true
            visible: root.params && (root.params.validationErrors.length > 0 || root.params.validationWarnings.length > 0)
            text: root.params
                ? (root.params.validationErrors.length > 0
                    ? ("⚠ " + root.params.validationErrors[0])
                    : ("• " + root.params.validationWarnings[0]))
                : ""
            color: root.params && root.params.validationErrors.length > 0 ? CompanyTheme.danger : CompanyTheme.warning
            font.pointSize: 7
            wrapMode: Text.WordWrap
        }

        // Footer Actions
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true; height: 30; radius: 6
                color: resetMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                Text { anchors.centerIn: parent; text: qsTr("Reset"); color: CompanyTheme.textSecondary; font.pointSize: 7.5; font.bold: true }
                MouseArea {
                    id: resetMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        applyBtn.forceActiveFocus()
                        if (root.params) root.params.resetToDefaults()
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true; height: 30; radius: 6
                color: cancelMouse.containsMouse ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2) : CompanyTheme.bgCard
                border.color: CompanyTheme.danger
                Text { anchors.centerIn: parent; text: qsTr("Cancel"); color: CompanyTheme.danger; font.pointSize: 7.5; font.bold: true }
                MouseArea {
                    id: cancelMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        applyBtn.forceActiveFocus()
                        if (root.params) root.params.restoreSnapshot()
                        root.closeRequested()
                    }
                }
            }
            Rectangle {
                id: applyBtn
                property bool showApplied: false
                Layout.fillWidth: true; height: 30; radius: 6
                color: applyBtn.showApplied
                    ? CompanyTheme.success
                    : (applyMouse.containsMouse ? CompanyTheme.djiBlueHover : CompanyTheme.djiBlue)
                border.color: applyBtn.showApplied ? CompanyTheme.success : CompanyTheme.djiCyan
                Text {
                    anchors.centerIn: parent
                    text: applyBtn.showApplied ? qsTr("Applied ✓") : qsTr("Apply")
                    color: "#FFFFFF"
                    font.pointSize: 7.5
                    font.bold: true
                }
                Timer {
                    id: appliedFeedbackTimer
                    interval: 1400
                    onTriggered: applyBtn.showApplied = false
                }
                MouseArea {
                    id: applyMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        // Commit any currently focused DarkField before applying to the survey
                        applyBtn.forceActiveFocus()
                        if (root.params) {
                            root.params.applyToSurvey()
                            root.params.snapshotParameters()
                            applyBtn.showApplied = true
                            appliedFeedbackTimer.restart()
                        }
                    }
                }
            }
        }
    }
}
