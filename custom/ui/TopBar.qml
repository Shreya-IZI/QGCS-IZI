pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

Rectangle {
    id: root

    height: CompanyTheme.topBarHeight
    color: CompanyTheme.bgTopBar

    readonly property bool _hasVehicle:      CompanyTelemetry.hasVehicle
    readonly property bool _isArmed:         CompanyTelemetry.armed
    readonly property string _flightMode:    CompanyTelemetry.flightMode
    readonly property bool _isNarrow:        width < 1024 || ScreenTools.isMobile

    // Battery charge 0..1 and its colour band: green above 50 %, amber 21-50 %, red at 20 % or below
    readonly property real _batteryLevel:    CompanyTelemetry.hasBattery ? Math.max(0, Math.min(1, CompanyTelemetry.batteryPercent / 100)) : 0
    readonly property color _batteryColor: {
        if (!CompanyTelemetry.hasBattery) return CompanyTheme.textMuted
        var pct = CompanyTelemetry.batteryPercent
        if (pct > 50) return CompanyTheme.success
        if (pct > 20) return CompanyTheme.warning
        return CompanyTheme.danger
    }

    signal tabRequested(int tabIndex)
    signal toggleDrawerRequested()
    signal showUserGuideRequested()
    signal flightActionRequested(string actionType)
    signal safetyModalRequested()
    signal preFlightModalRequested()
    signal openJoystickSettingsRequested()
    signal openCommLinksRequested()
    signal homeRequested()
    signal connectVehicleRequested()

    property bool drawerOpen: false

    // Round glass icon button used across the header; `tint` carries a status colour.
    component GlassIconButton: Rectangle {
        id: glassBtn

        property string iconName: ""
        property string glyph: ""
        property color iconColor: CompanyTheme.textSecondary
        property color tint: "transparent"
        property bool flat: false
        property real glyphSize: 16
        property real iconLevel: 0
        property bool selected: false
        property string tip: ""
        readonly property bool hovered: glassMouse.containsMouse

        signal clicked()

        Layout.preferredWidth: 34
        Layout.preferredHeight: 34
        radius: 9
        color: {
            if (glassBtn.selected) return CompanyTheme.primary
            if (glassBtn.tint.a > 0) return glassBtn.tint
            if (glassMouse.containsMouse) return CompanyTheme.hoverRed
            return glassBtn.flat ? "transparent" : CompanyTheme.tintFaint
        }

        Behavior on color { ColorAnimation { duration: 120 } }

        IconVector {
            anchors.centerIn: parent
            visible: glassBtn.glyph === ""
            name: glassBtn.iconName
            level: glassBtn.iconLevel
            size: 16
            color: glassBtn.selected ? CompanyTheme.textLight : (glassBtn.hovered ? CompanyTheme.textPrimary : glassBtn.iconColor)
        }

        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -1
            visible: glassBtn.glyph !== ""
            text: glassBtn.glyph
            color: glassBtn.selected ? CompanyTheme.textLight : (glassBtn.hovered ? CompanyTheme.textPrimary : glassBtn.iconColor)
            font.pointSize: glassBtn.glyphSize
            font.bold: true
        }

        MouseArea {
            id: glassMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: glassBtn.clicked()
        }

        ToolTip.visible: glassMouse.containsMouse && glassBtn.tip !== ""
        ToolTip.delay: 300
        ToolTip.text: glassBtn.tip
    }

    // Detail card opened from a header status icon (same look as the transmitter popup).
    // `rows` is a list of { label, value, color? }; `level` >= 0 draws a proportional bar.
    component StatusPopup: Popup {
        id: statusPopup

        property Item anchorItem: null
        property string title: ""
        property string iconName: ""
        property color iconColor: CompanyTheme.textSecondary
        property real iconLevel: 0
        property string statusText: ""
        property color statusColor: CompanyTheme.textSecondary
        property real level: -1
        property color levelColor: CompanyTheme.primary
        property var rows: []
        property string footnote: ""

        x: (anchorItem && parent) ? Math.max(10, Math.min(parent.width - width - 10, anchorItem.mapToItem(parent, 0, 0).x + anchorItem.width / 2 - width / 2)) : 10
        y: parent ? parent.height + 6 : 0
        width: 300
        padding: 16
        modal: true
        dim: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            color: CompanyTheme.bgSidebar
            radius: 14
        }

        contentItem: ColumnLayout {
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                IconVector {
                    name: statusPopup.iconName
                    level: statusPopup.iconLevel
                    size: 16
                    color: statusPopup.iconColor
                }

                Text {
                    Layout.fillWidth: true
                    text: statusPopup.title
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                    font.letterSpacing: 0.6
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: statusPopup.statusText !== ""
                    Layout.preferredHeight: 20
                    implicitWidth: statusLabel.implicitWidth + 16
                    radius: 10
                    color: Qt.rgba(statusPopup.statusColor.r, statusPopup.statusColor.g, statusPopup.statusColor.b, 0.18)

                    Text {
                        id: statusLabel
                        anchors.centerIn: parent
                        text: statusPopup.statusText
                        color: statusPopup.statusColor
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                    radius: 11
                    color: popupCloseMouse.containsMouse ? CompanyTheme.primary : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: popupCloseMouse.containsMouse ? CompanyTheme.textLight : CompanyTheme.textMuted
                        font.pointSize: 8
                        font.bold: true
                    }

                    MouseArea {
                        id: popupCloseMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: statusPopup.close()
                    }
                }
            }

            // Proportional level bar (battery)
            Rectangle {
                visible: statusPopup.level >= 0
                Layout.fillWidth: true
                Layout.preferredHeight: 8
                radius: 4
                color: CompanyTheme.tintSoft

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0, Math.min(1, statusPopup.level))
                    radius: 4
                    color: statusPopup.levelColor

                    Behavior on width { NumberAnimation { duration: 250 } }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: CompanyTheme.tintSoft
            }

            Repeater {
                model: statusPopup.rows

                delegate: RowLayout {
                    id: statusRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 12

                    Text {
                        Layout.fillWidth: true
                        text: statusRow.modelData.label
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall
                    }

                    Text {
                        text: statusRow.modelData.value
                        color: statusRow.modelData.color !== undefined ? statusRow.modelData.color : CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.family: CompanyTheme.fontMono
                        font.bold: true
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }

            Text {
                visible: statusPopup.footnote !== ""
                Layout.fillWidth: true
                text: statusPopup.footnote
                color: CompanyTheme.textMuted
                font.pointSize: CompanyTheme.fontTiny
                wrapMode: Text.WordWrap
            }
        }
    }

    // Window drag and double-click maximize area (Desktop Frameless Mode)
    MouseArea {
        anchors.fill: parent
        z: -1
        onPressed: {
            if (typeof mainWindow !== "undefined" && mainWindow.startSystemMove) {
                mainWindow.startSystemMove()
            }
        }
        onDoubleClicked: {
            if (typeof mainWindow !== "undefined") {
                if (mainWindow.visibility === Window.Maximized) {
                    mainWindow.showNormal()
                } else {
                    mainWindow.showMaximized()
                }
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root._isNarrow ? CompanyTheme.spacingSm : CompanyTheme.spacingMd
        anchors.rightMargin: root._isNarrow ? CompanyTheme.spacingSm : 0
        spacing: root._isNarrow ? CompanyTheme.spacingSm : CompanyTheme.spacingMd

        // Return to the IZI home (landing) screen
        GlassIconButton {
            id: homeNavBtn
            glyph: "‹"
            tip: qsTr("Return to IZI Home Screen")
            onClicked: root.homeRequested()
        }

        // Navigation drawer toggle (the drawer is hidden until opened here)
        Rectangle {
            id: drawerToggleBtn
            Layout.preferredWidth: 34
            Layout.preferredHeight: 34
            radius: 9
            color: root.drawerOpen ? CompanyTheme.primary : (drawerToggleMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.tintFaint)

            Column {
                anchors.centerIn: parent
                spacing: 3
                Repeater {
                    model: 3
                    delegate: Rectangle { width: 15; height: 2; radius: 1; color: root.drawerOpen ? CompanyTheme.textLight : CompanyTheme.textPrimary }
                }
            }

            MouseArea {
                id: drawerToggleMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleDrawerRequested()
            }

            ToolTip.visible: drawerToggleMouse.containsMouse
            ToolTip.delay: 300
            ToolTip.text: root.drawerOpen ? qsTr("Close navigation") : qsTr("Open navigation")
        }

        // --------------------------------------------------------------------
        // 1. Brand & Logo Area (IZI app icon + "GCS")
        // --------------------------------------------------------------------
        Rectangle {
            id: brandBtn
            Layout.preferredHeight: 36
            implicitWidth: brandRow.implicitWidth + 12
            radius: CompanyTheme.radiusSm
            color: brandMouseArea.containsMouse ? CompanyTheme.tintSoft : "transparent"

            RowLayout {
                id: brandRow
                anchors.centerIn: parent
                spacing: CompanyTheme.spacingSm

                // Original black-and-white IZI app icon
                Image {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    source: "qrc:/res/icons/qgroundcontrol.png"
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: 60
                    sourceSize.height: 60
                    mipmap: true
                    smooth: true
                }

                ColumnLayout {
                    spacing: 0
                    RowLayout {
                        spacing: 4
                        GcsWordmark {
                            Layout.alignment: Qt.AlignVCenter
                            color: CompanyTheme.textPrimary
                        }
                        Rectangle {
                            readonly property bool isTether: (typeof SafeTManager !== "undefined" && SafeTManager) || (typeof safeTManager !== "undefined" && safeTManager)
                            visible: isTether
                            height: 16
                            implicitWidth: tetherBadgeText.implicitWidth + 8
                            radius: 3
                            color: CompanyTheme.primaryDim
                            border.color: CompanyTheme.primary
                            border.width: 1
                            Text {
                                id: tetherBadgeText
                                anchors.centerIn: parent
                                text: "TETHERED"
                                color: CompanyTheme.primary
                                font.pointSize: 7
                                font.bold: true
                            }
                        }
                        IconVector {
                            name: "chevron_down"
                            size: 8
                            color: brandMouseArea.containsMouse ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                        }
                    }
                    Text {
                        visible: !root._isNarrow && ((typeof SafeTManager !== "undefined" && SafeTManager) || (typeof safeTManager !== "undefined" && safeTManager))
                        text: "TETHERED v0.1.0-alpha"
                        color: CompanyTheme.primary
                        font.pointSize: 7
                        font.bold: true
                        font.letterSpacing: 1.2
                    }
                }
            }

            MouseArea {
                id: brandMouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: iziMenuPopup.open()
            }

            ToolTip.visible: brandMouseArea.containsMouse && !iziMenuPopup.visible
            ToolTip.delay: 300
            ToolTip.text: qsTr("Click to open IZI Application Menu")
        }

        Popup {
            id: iziMenuPopup
            y: root.height + 4
            x: Math.max(8, Math.min(0, root.width - width - 8))
            width: Math.min(380, root.width - 16)
            padding: 0
            modal: true
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

            // Desired natural height based on items + header (48px)
            readonly property real naturalHeight: 48 + scrollItemsCol.implicitHeight
            readonly property real maxHeight: root.parent ? Math.max(200, root.parent.height - root.height - 16) : 520
            height: Math.min(naturalHeight > 100 ? naturalHeight : 500, maxHeight)

            background: Rectangle {
                color: CompanyTheme.bgSidebar
                radius: 14
                border.color: CompanyTheme.borderCard
                border.width: 0
                clip: true
            }

            contentItem: Item {
                implicitHeight: iziMenuPopup.height
                clip: true

                ColumnLayout {
                    id: popupContentCol
                    anchors.fill: parent
                    spacing: 0

                    // Pinned Header
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 46
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: CompanyTheme.spacingMd
                            anchors.rightMargin: CompanyTheme.spacingMd
                            spacing: CompanyTheme.spacingSm

                            IziLogo {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 21
                                color: CompanyTheme.textLight
                            }

                            ColumnLayout {
                                spacing: 1
                                Text {
                                    text: qsTr("IZI Enterprise GCS")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontH2
                                    font.bold: true
                                }
                                Text {
                                    text: root._hasVehicle ? qsTr("Connected: UAS #1 • Cube Orange") : qsTr("Standby • No Vehicle Link")
                                    color: root._hasVehicle ? CompanyTheme.success : CompanyTheme.textMuted
                                    font.pointSize: 8
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                Layout.preferredHeight: 20
                                implicitWidth: verText.implicitWidth + 10
                                radius: 3
                                color: CompanyTheme.primaryDim
                                Text {
                                    id: verText
                                    anchors.centerIn: parent
                                    text: ((typeof SafeTManager !== "undefined" && SafeTManager) || (typeof safeTManager !== "undefined" && safeTManager)) ? "v0.1.0-alpha" : "v5.0.3"
                                    color: CompanyTheme.primary
                                    font.pointSize: 8
                                    font.bold: true
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: CompanyTheme.borderCard
                    }

                    // Vertically Scrollable Content (Flickable + ScrollBar)
                    Flickable {
                        id: menuScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: scrollItemsCol.implicitHeight
                        implicitHeight: scrollItemsCol.implicitHeight
                        contentWidth: width
                        contentHeight: scrollItemsCol.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            id: menuScrollBar
                            policy: menuScroll.contentHeight > menuScroll.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                            active: menuScroll.moving || menuScroll.flicking
                        }

                        ColumnLayout {
                            id: scrollItemsCol
                            width: menuScroll.width
                            spacing: 0

                            // Navigation Items
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.margins: 8
                                spacing: 4

                                Repeater {
                                    model: [
                                        { id: 1, title: qsTr("Flight Operations"), desc: qsTr("Tactical map, PFD HUD & camera feeds"), icon: "flight" },
                                        { id: 2, title: qsTr("Mission Planner"), desc: qsTr("Autonomous waypoints, surveys & geofences"), icon: "missions" },
                                        { id: 6, title: qsTr("Vehicle Parameters"), desc: qsTr("Cube Orange MAVLink parameter database & tuning"), icon: "params" },
                                        { id: 7, title: qsTr("Vehicle Setup"), desc: qsTr("Sensors, Radio, Flight Modes & Calibration"), icon: "setup" },
                                        { id: 3, title: qsTr("Fleet & Swarm"), desc: qsTr("Multi-UAS tracking & asset management"), icon: "fleet" },
                                        { id: 4, title: qsTr("Analyze & Logs"), desc: qsTr("Flight summary, track replay, log viewer, vibration & MAVLink"), icon: "logs" },
                                        { id: 5, title: qsTr("System Settings"), desc: qsTr("Comm links, units & application config"), icon: "settings" }
                                    ]

                                    delegate: Rectangle {
                                        id: menuItem
                                        required property var modelData

                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 40
                                        radius: CompanyTheme.radiusSm
                                        color: menuMouseArea.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                                        border.color: menuMouseArea.containsMouse ? CompanyTheme.borderActive : "transparent"
                                        border.width: 1

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: CompanyTheme.spacingSm

                                            Rectangle {
                                                Layout.preferredWidth: 26
                                                Layout.preferredHeight: 26
                                                radius: 4
                                                color: menuItem.modelData.id === 6 ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.15) : CompanyTheme.bgCard

                                                IconVector {
                                                    anchors.centerIn: parent
                                                    name: menuItem.modelData.icon
                                                    size: 14
                                                    color: menuItem.modelData.id === 6 ? CompanyTheme.warning : CompanyTheme.primary
                                                }
                                            }

                                            ColumnLayout {
                                                spacing: 0
                                                Layout.fillWidth: true

                                                Text {
                                                    text: menuItem.modelData.title
                                                    color: CompanyTheme.textPrimary
                                                    font.pointSize: CompanyTheme.fontSmall
                                                    font.bold: true
                                                }
                                                Text {
                                                    text: menuItem.modelData.desc
                                                    color: CompanyTheme.textSecondary
                                                    font.pointSize: 7
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: menuMouseArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                iziMenuPopup.close()
                                                root.tabRequested(menuItem.modelData.id)
                                            }
                                        }
                                    }
                                }

                                // Field User Guide & Walkthrough
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 38
                                    radius: CompanyTheme.radiusSm
                                    color: guideMouseArea.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                                    border.color: guideMouseArea.containsMouse ? CompanyTheme.borderActive : "transparent"
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: CompanyTheme.spacingSm

                                        Rectangle {
                                            Layout.preferredWidth: 26
                                            Layout.preferredHeight: 26
                                            radius: 4
                                            color: CompanyTheme.bgCard

                                            IconVector {
                                                anchors.centerIn: parent
                                                name: "dashboard"
                                                size: 14
                                                color: CompanyTheme.primary
                                            }
                                        }

                                        ColumnLayout {
                                            spacing: 0
                                            Layout.fillWidth: true

                                            Text {
                                                text: qsTr("User Guide & Walkthrough")
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontSmall
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTr("Step-by-step interactive field operator guide")
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: 7
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: guideMouseArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            iziMenuPopup.close()
                                            root.showUserGuideRequested()
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: CompanyTheme.borderCard
                            }

                            // Quick Actions Footer (Reboot vehicle, dismiss)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 36
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                spacing: 8

                                Text {
                                    text: root._hasVehicle ? qsTr("MAVLink v2.0 • Online") : qsTr("Autopilot: Disconnected")
                                    color: CompanyTheme.textMuted
                                    font.pointSize: 8
                                    Layout.fillWidth: true
                                }

                                Button {
                                    visible: root._hasVehicle
                                    text: qsTr("Reboot FC")
                                    contentItem: Text {
                                        text: parent.text
                                        color: CompanyTheme.danger
                                        font.pointSize: 8
                                        font.bold: true
                                    }
                                    background: Rectangle {
                                        radius: 3
                                        color: parent.hovered ? CompanyTheme.bgCardHover : "transparent"
                                    }
                                    onClicked: {
                                        iziMenuPopup.close()
                                        if (typeof mainWindow !== "undefined" && mainWindow._showRebootVehicleDialog) {
                                            mainWindow._showRebootVehicleDialog(qsTr("Reboot Autopilot"), qsTr("Are you sure you want to reboot the Cube Orange flight controller?"))
                                        }
                                    }
                                }

                                Button {
                                    text: qsTr("Close")
                                    contentItem: Text {
                                        text: "✕  " + qsTr("Close")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                        font.bold: true
                                    }
                                    background: Rectangle {
                                        radius: 3
                                        color: parent.hovered ? CompanyTheme.bgCardHover : "transparent"
                                    }
                                    onClicked: iziMenuPopup.close()
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.preferredWidth: 1
            Layout.preferredHeight: 22
            color: CompanyTheme.tintStrong
        }

        // --------------------------------------------------------------------
        // 2. Flight mode chip: shows the current mode, click to pick another
        // --------------------------------------------------------------------
        Rectangle {
            id: modeChip

            readonly property var _vehicle: CompanyTelemetry.hasVehicle ? CompanyTelemetry.activeVehicle : null
            readonly property var _modes: _vehicle && _vehicle.flightModes ? _vehicle.flightModes : []

            Layout.preferredHeight: 34
            implicitWidth: modeChipRow.implicitWidth + 28
            radius: 17
            color: modePopup.visible ? CompanyTheme.primary : (modeChipMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.tintSoft)

            RowLayout {
                id: modeChipRow
                anchors.centerIn: parent
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    radius: 4
                    color: {
                        if (!root._hasVehicle) return CompanyTheme.warning
                        if (root._isArmed) return CompanyTheme.danger
                        return CompanyTheme.success
                    }
                }

                Text {
                    text: (root._hasVehicle && root._flightMode !== "") ? root._flightMode.toUpperCase() : qsTr("STANDBY")
                    color: CompanyTheme.textPrimary
                    font.pointSize: 10.5
                    font.bold: true
                    font.letterSpacing: 0.6
                }

                IconVector {
                    name: "chevron_down"
                    size: 9
                    color: CompanyTheme.textSecondary
                }
            }

            MouseArea {
                id: modeChipMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: modePopup.visible ? modePopup.close() : modePopup.open()
            }

            Popup {
                id: modePopup
                y: parent.height + 8
                width: 230
                padding: 8
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                background: Rectangle {
                    color: CompanyTheme.bgSidebar
                    radius: 14
                }

                contentItem: ColumnLayout {
                    spacing: 2

                    Text {
                        Layout.leftMargin: 10
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        text: qsTr("SELECT MODE")
                        color: CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: true
                        font.letterSpacing: 1.2
                    }

                    // Flight Mode Selector (Backend: Vehicle::flightModes / Vehicle::flightMode)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        visible: root._hasVehicle && CompanyTelemetry.activeVehicle && CompanyTelemetry.activeVehicle.flightModes.length > 0

                        Text {
                            text: qsTr("FLIGHT MODE")
                            color: CompanyTheme.textMuted
                            font.pointSize: 8
                            font.bold: true
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: (root._hasVehicle && CompanyTelemetry.activeVehicle) ? CompanyTelemetry.activeVehicle.flightModes : []
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool isCurrent: modelData === CompanyTelemetry.flightMode
                                    implicitWidth: modeChipText.implicitWidth + 12
                                    implicitHeight: 24
                                    radius: CompanyTheme.radiusSm
                                    color: isCurrent ? CompanyTheme.primary : CompanyTheme.bgCard
                                    border.color: isCurrent ? CompanyTheme.primary : CompanyTheme.borderCard
                                    border.width: 1

                                    Text {
                                        id: modeChipText
                                        anchors.centerIn: parent
                                        text: modelData
                                        color: isCurrent ? CompanyTheme.textLight : CompanyTheme.textPrimary
                                        font.pointSize: 8
                                        font.bold: isCurrent
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (CompanyTelemetry.activeVehicle) {
                                                CompanyTelemetry.activeVehicle.flightMode = modelData
                                            }
                                            topBarConnPopup.close()
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        visible: modeList.count === 0
                        Layout.fillWidth: true
                        Layout.margins: 10
                        text: qsTr("Connect a vehicle to change its flight mode.")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall
                        wrapMode: Text.WordWrap
                    }

                    ListView {
                        id: modeList
                        visible: count > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(contentHeight, 360)
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: modeChip._modes

                        delegate: Rectangle {
                            id: modeItem
                            required property string modelData
                            readonly property bool isCurrent: modeItem.modelData === root._flightMode

                            width: ListView.view.width
                            height: 34
                            radius: 9
                            color: modeItem.isCurrent ? CompanyTheme.primary : (modeItemMouse.containsMouse ? CompanyTheme.hoverRed : "transparent")

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                text: modeItem.modelData.toUpperCase()
                                color: modeItem.isCurrent ? CompanyTheme.textLight : (modeItemMouse.containsMouse ? CompanyTheme.textPrimary : CompanyTheme.textSecondary)
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: true
                            }

                            MouseArea {
                                id: modeItemMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modeChip._vehicle && !modeItem.isCurrent) {
                                        modeChip._vehicle.flightMode = modeItem.modelData
                                    }
                                    modePopup.close()
                                }
                            }
                        }
                    }
                }
            }
        }

        // Emergency Motor Kill (E-STOP) Button — Only visible when Armed on the ground (!flying)
        Rectangle {
            id: topBarEstopBtn
            visible: root._hasVehicle && root._isArmed && !CompanyTelemetry.flying
            Layout.preferredHeight: 34
            implicitWidth: estopRow.implicitWidth + 24
            radius: 17
            color: topBarEstopMouse.containsMouse ? CompanyTheme.danger : Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.25)

            RowLayout {
                id: estopRow
                anchors.centerIn: parent
                spacing: 6

                IconVector {
                    name: "alert-triangle"
                    size: 13
                    color: CompanyTheme.textLight
                }

                Text {
                    text: qsTr("E-STOP")
                    color: CompanyTheme.textLight
                    font.pointSize: 10
                    font.bold: true
                    font.letterSpacing: 0.8
                }
            }

            MouseArea {
                id: topBarEstopMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.flightActionRequested("EMERGENCY_STOP")
            }

            ToolTip.visible: topBarEstopMouse.containsMouse
            ToolTip.delay: 200
            ToolTip.text: qsTr("CRITICAL SAFETY: Click to trigger Emergency Motor Kill for UAS #%1 (Requires confirmation)").arg(CompanyTelemetry.vehicleId)
        }

        // Spacer: pushes the status icons and actions to the right (also the window-drag area)
        Item {
            Layout.fillWidth: true
        }

        // --------------------------------------------------------------------
        // 3. Status icons (click one for its detail card; live values are also in the bottom strip)
        // --------------------------------------------------------------------
        RowLayout {
            id: indicatorsRow
            spacing: 6

            GlassIconButton {
                id: gpsChip
                iconName: "satellite"
                iconColor: {
                    if (!root._hasVehicle) return CompanyTheme.textMuted
                    if (CompanyTelemetry.isRtkFixed) return CompanyTheme.info
                    if (CompanyTelemetry.isRtkFloat) return CompanyTheme.primary
                    if (CompanyTelemetry.gpsLock >= 3) return CompanyTheme.success
                    if (CompanyTelemetry.gpsLock >= 2) return CompanyTheme.warning
                    return CompanyTheme.danger
                }
                selected: gpsPopup.visible
                onClicked: gpsPopup.visible ? gpsPopup.close() : gpsPopup.open()
            }

            GlassIconButton {
                id: batChip
                iconName: "battery_level"
                iconLevel: root._batteryLevel
                iconColor: root._batteryColor
                selected: batteryPopup.visible
                onClicked: batteryPopup.visible ? batteryPopup.close() : batteryPopup.open()
            }

            // SAFE-T tether station (tethered GCS mode only)
            GlassIconButton {
                id: tetherChip
                readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager : (typeof safeTManager !== "undefined" ? safeTManager : null)
                visible: _tether !== null && _tether.isConnected
                iconName: "activity"
                iconColor: {
                    if (!tetherChip._tether) return CompanyTheme.textMuted
                    if (tetherChip._tether.highTensionAlarm || tetherChip._tether.powerCutoffAlarm) return CompanyTheme.danger
                    if (tetherChip._tether.isStale || tetherChip._tether.lengthLimitAlarm) return CompanyTheme.warning
                    return CompanyTheme.textPrimary
                }
                selected: tetherPopup.visible
                onClicked: tetherPopup.visible ? tetherPopup.close() : tetherPopup.open()
            }

            GlassIconButton {
                id: rssiChip
                iconName: "signal"
                tint: CompanyTelemetry.communicationLost ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.25) : "transparent"
                iconColor: {
                    if (!root._hasVehicle) return CompanyTheme.textMuted
                    if (CompanyTelemetry.isSignalCritical) return CompanyTheme.danger
                    if (CompanyTelemetry.isSignalWeak) return CompanyTheme.warning
                    return CompanyTheme.success
                }
                selected: linkPopup.visible
                onClicked: linkPopup.visible ? linkPopup.close() : linkPopup.open()
            }

            // Joystick / RC transmitter: click opens the quick control popup
            GlassIconButton {
                id: joystickChip
                readonly property var _activeJoystick: (typeof joystickManager !== "undefined" && joystickManager) ? joystickManager.activeJoystick : null
                readonly property bool _hasJoystick: _activeJoystick !== null
                readonly property bool _isEnabled: _hasJoystick && (typeof joystickManager !== "undefined") && joystickManager.activeJoystickEnabledForActiveVehicle
                readonly property bool _isCalibrated: _hasJoystick && _activeJoystick.settings && _activeJoystick.settings.calibrated ? _activeJoystick.settings.calibrated.rawValue : false

                iconName: "joystick"
                iconColor: {
                    if (!joystickChip._hasJoystick) return CompanyTheme.textMuted
                    if (joystickChip._isEnabled) return CompanyTheme.success
                    return CompanyTheme.warning
                }
                tip: {
                    if (joystickQuickPopup.visible) return ""
                    if (!joystickChip._hasJoystick) {
                        return qsTr("No Joystick / Gamepad Detected\nConnect a USB joystick or gamepad.")
                    }
                    var lines = [
                        qsTr("Controller: %1").arg(joystickChip._activeJoystick.name),
                        qsTr("Status: %1").arg(joystickChip._isEnabled ? qsTr("ENABLED for vehicle") : qsTr("DISABLED (Click to enable)")),
                        qsTr("Calibration: %1").arg(joystickChip._isCalibrated ? qsTr("Calibrated") : qsTr("Requires Calibration")),
                        qsTr("Axes: %1 • Buttons: %2").arg(joystickChip._activeJoystick.axisCount).arg(joystickChip._activeJoystick.buttonCount),
                        qsTr("Click to open quick control & live monitor")
                    ]
                    return lines.join("\n")
                }
                onClicked: joystickQuickPopup.visible ? joystickQuickPopup.close() : joystickQuickPopup.open()
            }

            GlassIconButton {
                id: audioMuteBtn
                iconName: CompanyTelemetry.voiceMuted ? "volume-x" : "volume-2"
                iconColor: CompanyTelemetry.voiceMuted ? CompanyTheme.warning : CompanyTheme.textSecondary
                tip: CompanyTelemetry.voiceMuted ? qsTr("Voice Annunciator: MUTED\nClick to unmute spoken alerts") : qsTr("Voice Annunciator: ACTIVE\nClick to mute spoken alerts")
                onClicked: CompanyTelemetry.toggleVoiceMute()
            }

            GlassIconButton {
                id: safetyDashboardBtn
                iconName: "shield"
                tip: qsTr("Flight Safety & Failsafes Dashboard\nClick to inspect RC, Telemetry, Battery, and Geofence failsafes")
                onClicked: root.safetyModalRequested()
            }

            // Vehicle alerts & MAVLink messages, with a count badge when there are alerts
            GlassIconButton {
                id: warningMsgBtn
                readonly property bool _hasTetherCritical: tetherChip._tether && (tetherChip._tether.highTensionAlarm || tetherChip._tether.powerCutoffAlarm)
                readonly property bool _hasTetherWarning: tetherChip._tether && tetherChip._tether.lengthLimitAlarm
                readonly property bool _isError: _hasTetherCritical || CompanyTelemetry.errorCount > 0 || (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle.messageTypeError)
                readonly property bool _isWarning: _hasTetherWarning || CompanyTelemetry.warningCount > 0 || (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle.messageTypeWarning)
                readonly property int _alertCount: CompanyTelemetry.errorCount + CompanyTelemetry.warningCount + ((_hasTetherCritical || _hasTetherWarning) ? 1 : 0)

                iconName: "alert-triangle"
                iconColor: _isError ? CompanyTheme.danger : (_isWarning ? CompanyTheme.warning : CompanyTheme.textSecondary)
                tip: messagesPopup.visible ? "" : qsTr("Vehicle Alerts & MAVLink Warning Messages\nClick to inspect message history")
                onClicked: messagesPopup.visible ? messagesPopup.close() : messagesPopup.open()

                Rectangle {
                    visible: warningMsgBtn._alertCount > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -4
                    anchors.rightMargin: -4
                    height: 16
                    width: Math.max(16, alertCountText.implicitWidth + 8)
                    radius: 8
                    color: warningMsgBtn._isError ? CompanyTheme.danger : CompanyTheme.warning

                    Text {
                        id: alertCountText
                        anchors.centerIn: parent
                        text: warningMsgBtn._alertCount > 99 ? "99+" : String(warningMsgBtn._alertCount)
                        color: CompanyTheme.textLight
                        font.pointSize: 7.5
                        font.bold: true
                    }
                }
            }

            // Synchronized UTC clock (uses Drone GPS UTC when available, matching CameraView OSD)
            RowLayout {
                spacing: 5
                Layout.leftMargin: 6
                Layout.rightMargin: 4
                visible: !root._isNarrow

                Text {
                    id: clockText
                    color: CompanyTheme.textPrimary
                    font.pointSize: 10.5
                    font.bold: true
                    font.family: CompanyTheme.fontMono

                    Timer {
                        interval: 250
                        running: true
                        repeat: true
                        triggeredOnStart: true
                        onTriggered: {
                            var d = new Date(CompanyTelemetry.getCurrentDroneTimeMs())
                            var hh = String(d.getUTCHours()).padStart(2, "0")
                            var mm = String(d.getUTCMinutes()).padStart(2, "0")
                            var ss = String(d.getUTCSeconds()).padStart(2, "0")
                            clockText.text = hh + ":" + mm + ":" + ss
                        }
                    }
                }

                Text {
                    text: CompanyTelemetry.timeSource + " UTC"
                    color: CompanyTelemetry.hasDroneGpsTime ? CompanyTheme.success : CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                }
            }

            // Internet lock
            Rectangle {
                id: internetPill
                readonly property bool _locked: CompanyNetworkSettings.offlineOnlyMode
                readonly property bool _wide: root.width >= 1500
                Layout.preferredHeight: 28
                implicitWidth: internetText.implicitWidth + 14
                visible: !root._isNarrow
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgCardSecondary
                border.color: _locked ? CompanyTheme.success : CompanyTheme.warning
                border.width: 1
                Text {
                    id: internetText
                    anchors.centerIn: parent
                    text: internetPill._locked ? (internetPill._wide ? qsTr("NO INTERNET") : qsTr("NO NET"))
                                               : (internetPill._wide ? qsTr("INTERNET ALLOWED") : qsTr("NET ON"))
                    color: internetPill._locked ? CompanyTheme.success : CompanyTheme.warning
                    font.pointSize: 8
                    font.bold: true
                    font.family: CompanyTheme.fontMono
                }
                MouseArea {
                    id: internetMouse
                    anchors.fill: parent
                    hoverEnabled: true
                }
                ToolTip.visible: internetMouse.containsMouse
                ToolTip.text: internetPill._locked ? qsTr("This app does not connect to the internet. The local network works.")
                                                   : qsTr("This app may use the internet. Change this in Settings > Offline Maps.")
            }
            // Quick CSV Telemetry Logging Toggle Pill
            Rectangle {
                id: topLogPill
                readonly property bool _isLogging: (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) ? CompanyCsvLogger.loggingActive : ((typeof companyCsvLogger !== "undefined" && companyCsvLogger) ? companyCsvLogger.loggingActive : false)
                Layout.preferredHeight: 28
                implicitWidth: topLogRow.implicitWidth + 14
                radius: CompanyTheme.radiusSm
                color: _isLogging ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.14) : CompanyTheme.bgCardSecondary
                border.color: _isLogging ? CompanyTheme.success : CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    id: topLogRow
                    anchors.centerIn: parent
                    spacing: 5
                    Rectangle {
                        width: 7; height: 7; radius: 3.5
                        color: topLogPill._isLogging ? CompanyTheme.success : CompanyTheme.textMuted
                    }
                    Text {
                        text: topLogPill._isLogging ? qsTr("LOG: ON") : qsTr("LOG: OFF")
                        color: topLogPill._isLogging ? CompanyTheme.success : CompanyTheme.textSecondary
                        font.pointSize: 8
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                    }
                }

                MouseArea {
                    id: topLogMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) {
                            CompanyCsvLogger.setLoggingActive(!topLogPill._isLogging)
                        } else if (typeof companyCsvLogger !== "undefined" && companyCsvLogger) {
                            companyCsvLogger.setLoggingActive(!topLogPill._isLogging)
                        }
                    }
                }

                ToolTip.visible: topLogMouse.containsMouse
                ToolTip.text: topLogPill._isLogging ? qsTr("Telemetry CSV Logging Active (Click to Stop)") : qsTr("Telemetry CSV Logging Paused (Click to Start)")
            }

            // Connect Vehicle (red) / Disconnect (dark) pill
            Rectangle {
                id: connectBtn
                property string _feedback: ""

                function _showFeedback(text) {
                    connectBtn._feedback = text
                    connectFeedbackTimer.restart()
                }

                Timer {
                    id: connectFeedbackTimer
                    interval: 5000
                }

                Layout.preferredHeight: 34
                implicitWidth: connRow.implicitWidth + 32
                radius: 17
                color: {
                    if (root._hasVehicle) {
                        return connectMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.tintSoft
                    }
                    if (CompanyTheme.isSunlightMode) {
                        if (connectMouse.pressed) return CompanyTheme.bgCardElevated
                        return connectMouse.containsMouse ? CompanyTheme.bgCardSecondary : CompanyTheme.bgCard
                    }
                    if (connectMouse.pressed) return Qt.darker(CompanyTheme.brandRed, 1.15)
                    return connectMouse.containsMouse ? CompanyTheme.brandRedHover : CompanyTheme.brandRed
                }

                Behavior on color { ColorAnimation { duration: 120 } }

                RowLayout {
                    id: connRow
                    anchors.centerIn: parent
                    spacing: 8

                    IconVector {
                        visible: !root._hasVehicle
                        name: "chain_link"
                        size: 14
                        color: CompanyTheme.isSunlightMode ? CompanyTheme.brandRed : CompanyTheme.textLight
                    }

                    Text {
                        text: root._hasVehicle ? qsTr("Disconnect") : qsTr("Connect Vehicle")
                        color: root._hasVehicle ? CompanyTheme.textPrimary
                                                : (CompanyTheme.isSunlightMode ? CompanyTheme.brandRed : CompanyTheme.textLight)
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                    }
                }

                MouseArea {
                    id: connectMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle) {
                            CompanyTelemetry.activeVehicle.closeVehicle()
                            if (QGroundControl.linkManager && QGroundControl.linkManager.linkConfigurations) {
                                for (var i = 0; i < QGroundControl.linkManager.linkConfigurations.count; i++) {
                                    var cfg = QGroundControl.linkManager.linkConfigurations.get(i)
                                    if (cfg && cfg.linkActive) {
                                        QGroundControl.linkManager.disconnectLinkConfiguration(cfg)
                                    }
                                }
                            }
                            connectBtn._showFeedback(qsTr("Vehicle disconnected"))
                        } else {
                            root.connectVehicleRequested()
                        }
                    }
                }

                ToolTip.visible: connectFeedbackTimer.running
                ToolTip.text: connectBtn._feedback
            }

            // Automated pre-flight safety audit
            Rectangle {
                id: preFlightBtn
                Layout.preferredHeight: 34
                implicitWidth: preFlightText.implicitWidth + 32
                radius: 17
                color: preFlightMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.tintSoft

                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    id: preFlightText
                    anchors.centerIn: parent
                    text: qsTr("Pre-Flight")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: preFlightMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.preFlightModalRequested()
                }

                ToolTip.visible: preFlightMouse.containsMouse
                ToolTip.delay: 300
                ToolTip.text: qsTr("Automated Pre-Flight Readiness Audit\nVerify IMU, GNSS fix, Battery/Tether, Failsafes, and Motors before takeoff")
            }

            // High-contrast sunlight mode toggle
            GlassIconButton {
                id: sunlightBtn
                glyph: CompanyTheme.isSunlightMode ? "☀" : "☾"
                glyphSize: 13
                iconColor: CompanyTheme.isSunlightMode ? CompanyTheme.warning : CompanyTheme.textSecondary
                tint: CompanyTheme.isSunlightMode ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.20) : "transparent"
                tip: CompanyTheme.isSunlightMode ? qsTr("Sunlight Mode: ACTIVE (High-Contrast Outdoor)\nClick for Tactical Night Mode") : qsTr("Sunlight Mode: OFF (Tactical Dark)\nClick for High-Contrast Outdoor Sunlight Mode")
                onClicked: CompanyTheme.isSunlightMode = !CompanyTheme.isSunlightMode
            }
        }

        // --------------------------------------------------------------------
        // 4. Window controls
        // --------------------------------------------------------------------
        RowLayout {
            spacing: 2
            Layout.leftMargin: 4

            GlassIconButton {
                glyph: "—"
                glyphSize: 10
                flat: true
                onClicked: mainWindow.showMinimized()
            }

            GlassIconButton {
                glyph: mainWindow.visibility === Window.Maximized ? "❐" : "□"
                glyphSize: 11
                flat: true
                onClicked: mainWindow.visibility === Window.Maximized ? mainWindow.showNormal() : mainWindow.showMaximized()
            }

            GlassIconButton {
                id: closeWindowBtn
                glyph: "✕"
                glyphSize: 10
                flat: true
                tint: closeWindowBtn.hovered ? CompanyTheme.danger : "transparent"
                onClicked: {
                    if (typeof mainWindow !== "undefined" && mainWindow.attemptWindowClose) {
                        mainWindow.attemptWindowClose()
                    } else if (typeof mainWindow !== "undefined") {
                        mainWindow.close()
                    } else {
                        Qt.quit()
                    }
                }
            }
        }
    }

    // ========================================================================
    // Header status detail cards (GPS, battery, tether, link)
    // ========================================================================
    StatusPopup {
        id: gpsPopup
        anchorItem: gpsChip
        title: qsTr("GPS / GNSS")
        iconName: "satellite"
        iconColor: gpsChip.iconColor
        statusText: {
            if (!root._hasVehicle) return qsTr("NO VEHICLE")
            if (CompanyTelemetry.isRtkFixed) return qsTr("RTK FIX")
            if (CompanyTelemetry.isRtkFloat) return qsTr("RTK FLOAT")
            return CompanyTelemetry.gpsFixType
        }
        statusColor: gpsChip.iconColor
        rows: {
            if (!root._hasVehicle) return []
            var r = [
                { label: qsTr("GPS 1 Fix"), value: CompanyTelemetry.gpsFixType + " (" + CompanyTelemetry.gpsSatellites + "s)" },
                { label: qsTr("GPS 2 Fix"), value: CompanyTelemetry.hasGps2 ? (CompanyTelemetry.gps2FixType + " (" + CompanyTelemetry.gps2Satellites + "s)") : "--" },
                { label: qsTr("HDOP"), value: CompanyTelemetry.gpsHdopStr },
                { label: qsTr("VDOP"), value: CompanyTelemetry.gpsVdopStr }
            ]
            if (CompanyTelemetry.hasRtkBase) {
                var base = CompanyTelemetry.isRtkBaseSurveying
                        ? qsTr("Surveying %1s").arg(CompanyTelemetry.rtkBaseDuration)
                        : (CompanyTelemetry.isRtkBaseValid ? qsTr("Valid") : qsTr("Connected"))
                r.push({ label: qsTr("RTK base"), value: base })
                r.push({ label: qsTr("Base accuracy"), value: CompanyTelemetry.rtkBaseAccuracyStr })
            }
            r.push({ label: qsTr("Position"), value: CompanyTelemetry.coordString })
            return r
        }
        footnote: root._hasVehicle ? "" : qsTr("Connect a vehicle to see GNSS status.")
    }

    StatusPopup {
        id: batteryPopup
        anchorItem: batChip
        title: qsTr("BATTERY")
        iconName: "battery_level"
        iconLevel: root._batteryLevel
        iconColor: root._batteryColor
        statusText: CompanyTelemetry.hasBattery ? CompanyTelemetry.batteryPercentStr : qsTr("NO DATA")
        statusColor: root._batteryColor
        level: CompanyTelemetry.hasBattery ? root._batteryLevel : -1
        levelColor: root._batteryColor
        rows: {
            if (!CompanyTelemetry.hasBattery) return []
            return [
                { label: qsTr("Remaining"), value: CompanyTelemetry.batteryPercentStr, color: root._batteryColor },
                { label: qsTr("Voltage"), value: CompanyTelemetry.batteryVoltageStr },
                { label: qsTr("Current draw"), value: !isNaN(CompanyTelemetry.batteryCurrent) ? CompanyTelemetry.batteryCurrentStr : "N/A" },
                { label: qsTr("Consumed"), value: CompanyTelemetry.hasBatteryConsumed ? CompanyTelemetry.batteryConsumedMahStr : "N/A" },
                { label: qsTr("Endurance"), value: CompanyTelemetry.hasBatteryTimeRemaining ? CompanyTelemetry.batteryTimeRemainingStr : qsTr("Calculating...") },
                { label: qsTr("Temperature"), value: CompanyTelemetry.hasBatteryTemperature ? CompanyTelemetry.batteryTemperatureStr : "N/A" }
            ]
        }
        footnote: CompanyTelemetry.hasBattery ? qsTr("Green above 50 %, amber 21-50 %, red at 20 % or below.") : qsTr("No battery telemetry from the vehicle.")
    }

    StatusPopup {
        id: tetherPopup
        anchorItem: tetherChip
        title: qsTr("TETHER STATION")
        iconName: "activity"
        iconColor: tetherChip.iconColor
        statusText: tetherChip._tether ? tetherChip._tether.connectionStatus : qsTr("OFFLINE")
        statusColor: tetherChip.iconColor
        rows: {
            var t = tetherChip._tether
            if (!t) return []
            return [
                { label: qsTr("Line tension"), value: t.tensionN.toFixed(1) + " N", color: t.highTensionAlarm ? CompanyTheme.danger : CompanyTheme.textPrimary },
                { label: qsTr("Deployed length"), value: t.tetherLengthM.toFixed(1) + " m" },
                { label: qsTr("Station bus"), value: t.stationVoltageV.toFixed(1) + " V • " + t.stationCurrentA.toFixed(1) + " A", color: t.powerCutoffAlarm ? CompanyTheme.danger : CompanyTheme.textPrimary },
                { label: qsTr("Drum temperature"), value: t.drumTempC.toFixed(1) + " °C" },
                { label: qsTr("Winch state"), value: t.winchStatus }
            ]
        }
    }

    StatusPopup {
        id: linkPopup
        anchorItem: rssiChip
        title: qsTr("COMMUNICATION LINK")
        iconName: "signal"
        iconColor: rssiChip.iconColor
        statusText: {
            if (!root._hasVehicle) return qsTr("DISCONNECTED")
            if (CompanyTelemetry.communicationLost) return qsTr("LINK LOST")
            return qsTr("CONNECTED")
        }
        statusColor: (!root._hasVehicle || CompanyTelemetry.communicationLost) ? CompanyTheme.danger : rssiChip.iconColor
        rows: {
            if (!root._hasVehicle) return []
            var r = [
                { label: qsTr("Link quality"), value: CompanyTelemetry.linkQualityPercent + "%" },
                { label: qsTr("Loss rate"), value: Math.round(CompanyTelemetry.mavlinkLossPercent) + "%" }
            ]
            if (CompanyTelemetry.hasRadioStatus) {
                r.push({ label: qsTr("Local radio RSSI"), value: CompanyTelemetry.radioLrssiStr })
                if (!isNaN(CompanyTelemetry.radioRrssi)) {
                    r.push({ label: qsTr("Remote radio RSSI"), value: CompanyTelemetry.radioRrssiStr })
                }
            }
            if (CompanyTelemetry.hasRcRSSI) {
                r.push({ label: qsTr("RC controller RSSI"), value: CompanyTelemetry.rcRSSIStr })
            }
            if (CompanyTelemetry._linkMgr && CompanyTelemetry._linkMgr.primaryLinkName) {
                r.push({ label: qsTr("Primary link"), value: CompanyTelemetry._linkMgr.primaryLinkName })
            }
            return r
        }
        footnote: root._hasVehicle ? "" : qsTr("No vehicle connected.")
    }

    // ========================================================================
    // Quick Joystick / RC Transmitter Control & Diagnostics Popup
    // ========================================================================
    Popup {
        id: joystickQuickPopup
        x: Math.max(10, Math.min(root.width - width - 10, joystickChip.mapToItem(root, 0, 0).x - width/2 + joystickChip.width/2))
        y: root.height + 4
        width: 360
        implicitHeight: quickCol.implicitHeight + 24
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property real liveRoll: 0
        property real livePitch: 0
        property real liveYaw: 0
        property real liveThrottle: 0
        property bool isPolling: false

        onOpened: {
            if (joystickChip._activeJoystick && !isPolling) {
                try {
                    joystickChip._activeJoystick.startConfiguration()
                    isPolling = true
                } catch(e) {}
            }
        }

        onClosed: {
            if (joystickChip._activeJoystick && isPolling) {
                try {
                    joystickChip._activeJoystick.stopConfiguration()
                    isPolling = false
                } catch(e) {}
            }
        }

        Connections {
            target: joystickChip._activeJoystick
            ignoreUnknownSignals: true
            function onAxisValues(roll, pitch, yaw, throttle) {
                joystickQuickPopup.liveRoll = roll
                joystickQuickPopup.livePitch = pitch
                joystickQuickPopup.liveYaw = yaw
                joystickQuickPopup.liveThrottle = throttle
            }
            function onRawChannelValuesChanged(values) {
                if (!values || values.length === 0) return
                if (values.length > 0) joystickQuickPopup.liveRoll = Math.max(-1.0, Math.min(1.0, values[0] / 32768.0))
                if (values.length > 1) joystickQuickPopup.livePitch = Math.max(-1.0, Math.min(1.0, values[1] / 32768.0))
                if (values.length > 2) joystickQuickPopup.liveYaw = Math.max(-1.0, Math.min(1.0, values[2] / 32768.0))
                if (values.length > 3) joystickQuickPopup.liveThrottle = Math.max(0.0, Math.min(1.0, (values[3] + 32768.0) / 65536.0))
            }
        }

        background: Rectangle {
            color: CompanyTheme.bgSidebar
            radius: 14
            border.color: CompanyTheme.borderCard
            border.width: 0
        }

        contentItem: ColumnLayout {
            id: quickCol
            spacing: 10

            // Header Row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                IconVector {
                    name: "joystick"
                    size: 16
                    color: joystickChip._isEnabled ? CompanyTheme.success : (joystickChip._hasJoystick ? CompanyTheme.warning : CompanyTheme.textSecondary)
                }

                Text {
                    text: qsTr("TRANSMITTER & JOYSTICK CONTROL")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                    Layout.fillWidth: true
                }

                Button {
                    text: "✕"
                    contentItem: Text {
                        text: parent.text
                        color: CompanyTheme.textMuted
                        font.pointSize: 9
                    }
                    background: Rectangle { color: "transparent" }
                    onClicked: joystickQuickPopup.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: CompanyTheme.borderCard
            }

            // Device Status Card
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: joystickChip._activeJoystick ? joystickChip._activeJoystick.name : qsTr("No Controller Detected")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 10
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            height: 18
                            implicitWidth: calBadgeText.implicitWidth + 8
                            radius: 3
                            color: joystickChip._isCalibrated ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2) : Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.2)
                            Text {
                                id: calBadgeText
                                anchors.centerIn: parent
                                text: joystickChip._isCalibrated ? qsTr("CALIBRATED") : qsTr("UNCALIBRATED")
                                color: joystickChip._isCalibrated ? CompanyTheme.success : CompanyTheme.warning
                                font.pointSize: 7
                                font.bold: true
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: joystickChip._hasJoystick ? qsTr("Axes: %1 • Buttons: %2").arg(joystickChip._activeJoystick.axisCount).arg(joystickChip._activeJoystick.buttonCount) : qsTr("Check USB controller connection")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 8
                            Layout.fillWidth: true
                        }
                        Text {
                            visible: joystickChip._hasJoystick && joystickChip._activeJoystick && joystickChip._activeJoystick.batteryPercent >= 0
                            text: (joystickChip._hasJoystick && joystickChip._activeJoystick && joystickChip._activeJoystick.batteryPercent >= 0) ? qsTr("Batt: %1%").arg(joystickChip._activeJoystick.batteryPercent) : ""
                            color: CompanyTheme.info
                            font.pointSize: 8
                            font.bold: true
                        }
                    }
                }
            }

            // Master Enable / Disable Flight Control Action Button
            Button {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                enabled: joystickChip._hasJoystick
                contentItem: RowLayout {
                    spacing: 6
                    anchors.centerIn: parent
                    IconVector {
                        name: joystickChip._isEnabled ? "lock" : "arm"
                        size: 13
                        color: joystickChip._isEnabled ? CompanyTheme.danger : CompanyTheme.textLight
                    }
                    Text {
                        text: {
                            if (!root._hasVehicle) return qsTr("CONNECT VEHICLE TO ENABLE JOYSTICK")
                            return joystickChip._isEnabled ? qsTr("DISABLE JOYSTICK CONTROL") : qsTr("ENABLE JOYSTICK FOR FLIGHT CONTROL")
                        }
                        color: !root._hasVehicle ? CompanyTheme.textMuted : (joystickChip._isEnabled ? CompanyTheme.danger : CompanyTheme.textLight)
                        font.pointSize: 8
                        font.bold: true
                    }
                }
                background: Rectangle {
                    radius: CompanyTheme.radiusSm
                    color: {
                        if (!joystickChip._hasJoystick || !root._hasVehicle) return CompanyTheme.bgCard
                        if (joystickChip._isEnabled) return parent.hovered ? CompanyTheme.dangerDim : CompanyTheme.bgCardSecondary
                        return parent.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary
                    }
                    border.color: !root._hasVehicle ? CompanyTheme.borderCard : (joystickChip._isEnabled ? CompanyTheme.danger : CompanyTheme.primary)
                    border.width: 1
                }
                onClicked: {
                    if (!root._hasVehicle) {
                        joystickQuickPopup.close()
                        root.openJoystickSettingsRequested()
                        return
                    }
                    if (typeof joystickManager !== "undefined" && joystickManager) {
                        if (!joystickChip._isCalibrated && !joystickChip._isEnabled) {
                            if (joystickChip._activeJoystick && joystickChip._activeJoystick.settings && joystickChip._activeJoystick.settings.calibrated) {
                                joystickChip._activeJoystick.settings.calibrated.rawValue = true
                            }
                        }
                        joystickManager.activeJoystickEnabledForActiveVehicle = !joystickManager.activeJoystickEnabledForActiveVehicle
                    }
                }
            }

            // Live Axis Deflection Meters
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 116
                radius: CompanyTheme.radiusSm
                color: CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 4

                    Text {
                        text: qsTr("LIVE STICK DEFLECTION")
                        color: CompanyTheme.textMuted
                        font.pointSize: 7
                        font.bold: true
                    }

                    // Roll
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "ROLL"; color: CompanyTheme.textSecondary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 42 }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 7; radius: 3.5; color: CompanyTheme.bgCardSecondary
                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.abs(joystickQuickPopup.liveRoll) * (parent.width / 2)
                                height: parent.height; radius: 3.5
                                color: CompanyTheme.primary
                                x: joystickQuickPopup.liveRoll >= 0 ? parent.width / 2 : (parent.width / 2) - width
                            }
                            Rectangle { anchors.centerIn: parent; width: 2; height: parent.height + 4; color: CompanyTheme.borderCard }
                        }
                        Text { text: (joystickQuickPopup.liveRoll >= 0 ? "+" : "") + joystickQuickPopup.liveRoll.toFixed(2); color: CompanyTheme.textPrimary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight }
                    }

                    // Pitch
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "PITCH"; color: CompanyTheme.textSecondary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 42 }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 7; radius: 3.5; color: CompanyTheme.bgCardSecondary
                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.abs(joystickQuickPopup.livePitch) * (parent.width / 2)
                                height: parent.height; radius: 3.5
                                color: CompanyTheme.primary
                                x: joystickQuickPopup.livePitch >= 0 ? parent.width / 2 : (parent.width / 2) - width
                            }
                            Rectangle { anchors.centerIn: parent; width: 2; height: parent.height + 4; color: CompanyTheme.borderCard }
                        }
                        Text { text: (joystickQuickPopup.livePitch >= 0 ? "+" : "") + joystickQuickPopup.livePitch.toFixed(2); color: CompanyTheme.textPrimary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight }
                    }

                    // Yaw
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "YAW"; color: CompanyTheme.textSecondary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 42 }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 7; radius: 3.5; color: CompanyTheme.bgCardSecondary
                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.abs(joystickQuickPopup.liveYaw) * (parent.width / 2)
                                height: parent.height; radius: 3.5
                                color: CompanyTheme.primary
                                x: joystickQuickPopup.liveYaw >= 0 ? parent.width / 2 : (parent.width / 2) - width
                            }
                            Rectangle { anchors.centerIn: parent; width: 2; height: parent.height + 4; color: CompanyTheme.borderCard }
                        }
                        Text { text: (joystickQuickPopup.liveYaw >= 0 ? "+" : "") + joystickQuickPopup.liveYaw.toFixed(2); color: CompanyTheme.textPrimary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight }
                    }

                    // Throttle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "THR"; color: CompanyTheme.textSecondary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 42 }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 7; radius: 3.5; color: CompanyTheme.bgCardSecondary
                            Rectangle {
                                anchors.left: parent.left
                                width: Math.max(0, Math.min(parent.width, joystickQuickPopup.liveThrottle * parent.width))
                                height: parent.height; radius: 3.5
                                color: CompanyTheme.success
                            }
                        }
                        Text { text: Math.round(joystickQuickPopup.liveThrottle * 100) + "%"; color: CompanyTheme.textPrimary; font.pointSize: 8; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight }
                    }
                }
            }

            // Bottom Navigation Link to Full Settings
            Button {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                contentItem: RowLayout {
                    anchors.centerIn: parent
                    spacing: 6
                    IconVector { name: "settings"; size: 12; color: CompanyTheme.primary }
                    Text {
                        text: qsTr("OPEN FULL JOYSTICK & RC SETTINGS ➔")
                        color: CompanyTheme.primary
                        font.pointSize: 8
                        font.bold: true
                    }
                }
                background: Rectangle {
                    radius: CompanyTheme.radiusSm
                    color: parent.hovered ? CompanyTheme.primaryDim : "transparent"
                    border.color: CompanyTheme.borderCard
                }
                onClicked: {
                    joystickQuickPopup.close()
                    root.openJoystickSettingsRequested()
                }
            }
        }
    }

    // ========================================================================
    // Autopilot Message History & Warning Popup
    // ========================================================================
    Popup {
        id: messagesPopup
        x: Math.max(10, Math.min(root.width - width - 10, warningMsgBtn.mapToItem(root, 0, 0).x - width + warningMsgBtn.width))
        y: root.height + 4
        width: 460
        height: 340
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
            spacing: 8

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                IconVector {
                    name: "alert-triangle"
                    size: 15
                    color: CompanyTelemetry.errorCount > 0 ? CompanyTheme.danger : (CompanyTelemetry.warningCount > 0 ? CompanyTheme.warning : CompanyTheme.info)
                }

                Text {
                    text: qsTr("VEHICLE MESSAGES & WARNINGS")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                    Layout.fillWidth: true
                }

                Button {
                    text: qsTr("Clear")
                    contentItem: Text {
                        text: parent.text
                        color: CompanyTheme.textSecondary
                        font.pointSize: 8
                        font.bold: true
                    }
                    background: Rectangle {
                        radius: 3
                        color: parent.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                    }
                    onClicked: CompanyTelemetry.resetMessages()
                }

                Button {
                    text: "✕"
                    contentItem: Text {
                        text: parent.text
                        color: CompanyTheme.textMuted
                        font.pointSize: 9
                    }
                    background: Rectangle {
                        color: "transparent"
                    }
                    onClicked: messagesPopup.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: CompanyTheme.borderCard
            }

            // Active Tether Alert Banner (Tethered Drone GCS)
            Rectangle {
                id: tetherAlertBanner
                readonly property var _tether: tetherChip._tether
                visible: _tether !== null && (_tether.highTensionAlarm || _tether.powerCutoffAlarm || _tether.lengthLimitAlarm)
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? 34 : 0
                radius: CompanyTheme.radiusSm
                color: (_tether && (_tether.highTensionAlarm || _tether.powerCutoffAlarm)) ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.25) : Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.25)
                border.color: (_tether && (_tether.highTensionAlarm || _tether.powerCutoffAlarm)) ? CompanyTheme.danger : CompanyTheme.warning
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 8

                    IconVector {
                        name: "alert-triangle"
                        size: 14
                        color: tetherAlertBanner.border.color
                    }

                    Text {
                        text: tetherAlertBanner._tether ? tetherAlertBanner._tether.activeAlertMessage : ""
                        color: CompanyTheme.textPrimary
                        font.pointSize: 9
                        font.bold: true
                        font.family: CompanyTheme.fontMono
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }
            }

            // Custom Operator Message / Warning Input Bar
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    height: 28
                    radius: CompanyTheme.radiusSm
                    color: CompanyTheme.bgInput
                    border.color: customMsgInput.activeFocus ? CompanyTheme.primary : CompanyTheme.borderCard
                    border.width: 1

                    TextInput {
                        id: customMsgInput
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        selectByMouse: true
                        onAccepted: {
                            if (text.trim() !== "") {
                                CompanyTelemetry.addCustomMessage(text.trim(), customMsgSevCombo.currentText)
                                text = ""
                            }
                        }

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("Add custom message or warning...")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                            visible: customMsgInput.text === "" && !customMsgInput.activeFocus
                        }
                    }
                }

                ComboBox {
                    id: customMsgSevCombo
                    Layout.preferredWidth: 86
                    Layout.preferredHeight: 28
                    model: ["INFO", "WARNING", "ERROR"]
                    currentIndex: 1
                    contentItem: Text {
                        leftPadding: 6
                        text: customMsgSevCombo.displayText
                        color: CompanyTheme.textPrimary
                        font.pointSize: 8
                        font.bold: true
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: CompanyTheme.radiusSm
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }
                }

                Button {
                    text: qsTr("SEND")
                    Layout.preferredHeight: 28
                    contentItem: Text {
                        text: parent.text
                        color: CompanyTheme.textLight
                        font.pointSize: 8
                        font.bold: true
                    }
                    background: Rectangle {
                        radius: CompanyTheme.radiusSm
                        color: parent.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary
                    }
                    onClicked: {
                        if (customMsgInput.text.trim() !== "") {
                            CompanyTelemetry.addCustomMessage(customMsgInput.text.trim(), customMsgSevCombo.currentText)
                            customMsgInput.text = ""
                        }
                    }
                }
            }

            // Messages ListView
            ListView {
                id: msgListView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: CompanyTelemetry.messageHistory

                delegate: Rectangle {
                    id: msgDelegate
                    required property var modelData
                    width: msgListView.width
                    implicitHeight: msgCol.implicitHeight + 12
                    radius: CompanyTheme.radiusSm
                    color: {
                        if (msgDelegate.modelData.severity === "ERROR") return Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.15)
                        if (msgDelegate.modelData.severity === "WARNING") return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.12)
                        return CompanyTheme.bgCard
                    }
                    border.color: {
                        if (msgDelegate.modelData.severity === "ERROR") return CompanyTheme.danger
                        if (msgDelegate.modelData.severity === "WARNING") return CompanyTheme.warning
                        return CompanyTheme.borderCard
                    }
                    border.width: 1

                    ColumnLayout {
                        id: msgCol
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                radius: 2
                                height: 14
                                implicitWidth: sevText.implicitWidth + 6
                                color: msgDelegate.modelData.severity === "ERROR" ? CompanyTheme.danger : (msgDelegate.modelData.severity === "WARNING" ? CompanyTheme.warning : CompanyTheme.info)

                                Text {
                                    id: sevText
                                    anchors.centerIn: parent
                                    text: msgDelegate.modelData.severity
                                    color: CompanyTheme.textLight
                                    font.pointSize: 6.5
                                    font.bold: true
                                }
                            }

                            Text {
                                text: msgDelegate.modelData.timestamp
                                color: CompanyTheme.textMuted
                                font.pointSize: 7.5
                                font.family: CompanyTheme.fontMono
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: msgDelegate.modelData.text
                            color: CompanyTheme.textPrimary
                            font.pointSize: 8.5
                            wrapMode: Text.Wrap
                        }
                    }
                }

                // Empty State
                Text {
                    anchors.centerIn: parent
                    visible: CompanyTelemetry.messageHistory.length === 0
                    text: qsTr("No alerts or warning messages received.")
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontSmall
                }
            }
        }
    }

    // ========================================================================
    // Slide-Down Warning & Alert Toast Banner
    // ========================================================================
    Rectangle {
        id: toastBanner
        anchors.top: root.bottom
        anchors.topMargin: 4
        anchors.horizontalCenter: parent.horizontalCenter
        z: 9999
        visible: false
        opacity: visible ? 1.0 : 0.0
        implicitWidth: toastRow.implicitWidth + 24
        implicitHeight: 34
        radius: CompanyTheme.radiusSm
        color: {
            if (CompanyTelemetry.latestWarningSeverity === "ERROR") return Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.95)
            if (CompanyTelemetry.latestWarningSeverity === "WARNING") return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.95)
            return Qt.rgba(CompanyTheme.bgSidebar.r, CompanyTheme.bgSidebar.g, CompanyTheme.bgSidebar.b, 0.95)
        }
        border.color: CompanyTelemetry.latestWarningSeverity === "ERROR" ? CompanyTheme.danger : CompanyTheme.warning
        border.width: 1

        Behavior on opacity {
            NumberAnimation { duration: 180 }
        }

        Connections {
            target: CompanyTelemetry
            function onCustomMessageAdded(text, severity) {
                toastBanner.visible = true
                toastTimer.restart()
            }
        }

        RowLayout {
            id: toastRow
            anchors.centerIn: parent
            spacing: 8

            IconVector {
                name: "alert-triangle"
                size: 14
                color: CompanyTelemetry.latestWarningSeverity === "ERROR" ? CompanyTheme.textLight : (CompanyTelemetry.latestWarningSeverity === "WARNING" ? CompanyTheme.bgSidebar : CompanyTheme.textPrimary)
            }

            Text {
                text: "[" + CompanyTelemetry.latestWarningSeverity + "] " + CompanyTelemetry.latestWarningText
                color: CompanyTelemetry.latestWarningSeverity === "ERROR" ? CompanyTheme.textLight : (CompanyTelemetry.latestWarningSeverity === "WARNING" ? CompanyTheme.bgSidebar : CompanyTheme.textPrimary)
                font.pointSize: 8.5
                font.bold: true
                elide: Text.ElideRight
                Layout.maximumWidth: 500
            }

            Text {
                text: qsTr("(Click to view)")
                color: CompanyTelemetry.latestWarningSeverity === "ERROR" ? Qt.rgba(1, 1, 1, 0.7) : Qt.rgba(0, 0, 0, 0.6)
                font.pointSize: 7.5
            }

            Rectangle {
                width: 16
                height: 16
                radius: 8
                color: Qt.rgba(0, 0, 0, 0.2)

                Text {
                    anchors.centerIn: parent
                    text: "✕"
                    color: CompanyTelemetry.latestWarningSeverity === "ERROR" ? CompanyTheme.textLight : (CompanyTelemetry.latestWarningSeverity === "WARNING" ? CompanyTheme.bgSidebar : CompanyTheme.textPrimary)
                    font.pointSize: 7.5
                    font.bold: true
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        toastTimer.stop()
                        toastBanner.visible = false
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                toastTimer.stop()
                toastBanner.visible = false
                messagesPopup.open()
            }
        }

        Timer {
            id: toastTimer
            interval: 6000
            repeat: false
            onTriggered: toastBanner.visible = false
        }
    }

    Connections {
        target: CompanyTelemetry
        function onLatestWarningTextChanged() {
            if (CompanyTelemetry.latestWarningText !== "") {
                toastBanner.visible = true
                toastTimer.restart()
            }
        }
    }
}
