// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import QGroundControl
import QGroundControl.Controls
import Company.UI

Rectangle {
    id: root

    color: CompanyTheme.bgApp

    signal navigateToWorkspace(int tabIndex, string subView)
    signal openCommLinksRequested()
    signal connectVehicleRequested()
    signal openPreFlightChecklistRequested()

    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _hasVehicle: _activeVehicle !== null && CompanyTelemetry.hasVehicle
    readonly property bool _compactHeader: width < 900

    // Page scale: 1.0 at 1536x864 logical px (1920x1080 at 125 % display scaling)
    readonly property real _s: Math.max(0.6, Math.min(1.15, Math.min(width / 1536, height / 864)))
    readonly property real _margin: Math.round(20 * _s)

    // Landing-page accent (brand red); the rest of the app keeps the green theme
    readonly property color _accent: CompanyTheme.brandRed
    readonly property color _accentHover: CompanyTheme.brandRedHover
    readonly property color _panel: CompanyTheme.glassPanel
    readonly property color _panelBorder: CompanyTheme.glassBorder
    readonly property color _chrome: CompanyTheme.isSunlightMode ? Qt.rgba(1, 1, 1, 0.94) : Qt.rgba(0.05, 0.06, 0.07, 0.94)

    readonly property var _modules: [
        { key: "fly",       label: qsTr("Fly"),       icon: "drone",    tab: 1, sub: "CAM", image: "qrc:/res/images/connect_drone.png" },
        { key: "plan",      label: qsTr("Plan"),      icon: "plan",     tab: 2, sub: "" },
        { key: "analyze",   label: qsTr("Analyze"),   icon: "chart",    tab: 4, sub: "" },
        { key: "configure", label: qsTr("Configure"), icon: "sliders",  tab: 7, sub: "" },
        { key: "fleet",     label: qsTr("Fleet"),     icon: "layers",   tab: 3, sub: "" },
        { key: "settings",  label: qsTr("Settings"),  icon: "settings", tab: 5, sub: "" }
    ]

    readonly property real _tileGap: Math.round(12 * _s)
    readonly property real _tileMax: 160 * _s
    readonly property real _rowWidth: width - 2 * _margin
    // The pill sits beside the tiles only while the tiles can stay at >= 80 % of full size
    readonly property bool _pillInline: _rowWidth - linkPill.width - _margin - 5 * _tileGap >= 6 * _tileMax * 0.8
    readonly property real _tileWidth: {
        var avail = _rowWidth - 5 * _tileGap - (_pillInline ? linkPill.width + _margin : 0)
        return Math.floor(Math.max(72, Math.min(_tileMax, avail / 6)))
    }
    readonly property real _tileHeight: Math.round(_tileWidth * 0.69)

    // Hero (logo + title) shrinks further when needed to fit above the tiles / pill
    readonly property real _heroBaseHeight: 94 + 24 + heroTitleMetrics.lineSpacing * 0.95 + heroTitleMetrics.height
    readonly property real _heroSpace: (_pillInline ? modulesColumn.y : linkPill.y) - headerBar.height - 2 * _margin
    readonly property real _heroK: Math.max(0.3, Math.min(_s, _heroSpace / _heroBaseHeight))

    FontMetrics {
        id: heroTitleMetrics
        font.pixelSize: 76
        font.bold: true
    }

    property int currentTabIndex: 1
    property string activeCard: "fly"

    onCurrentTabIndexChanged: {
        switch (currentTabIndex) {
        case 0:
        case 1:
            activeCard = "fly"
            break
        case 2:
            activeCard = "plan"
            break
        case 3:
            activeCard = "fleet"
            break
        case 4:
            activeCard = "analyze"
            break
        case 5:
            activeCard = "settings"
            break
        case 7:
            activeCard = "configure"
            break
        }
    }

    function _openModule(module) {
        activeCard = module.key
        navigateToWorkspace(module.tab, module.sub)
    }

    // closeVehicle() drops every link of the vehicle, including auto-connect links
    // that are not in linkConfigurations; saved links are closed as well.
    function _disconnectAllLinks() {
        if (_activeVehicle) {
            _activeVehicle.closeVehicle()
        }
        if (!QGroundControl.linkManager) {
            return
        }
        var configs = QGroundControl.linkManager.linkConfigurations
        if (!configs) {
            return
        }
        for (var i = 0; i < configs.count; i++) {
            var c = configs.get(i)
            if (c && c.linkActive) {
                QGroundControl.linkManager.disconnectLinkConfiguration(c)
            }
        }
    }

    // ------------------------------------------------------------------------
    // 1. BACKGROUND
    // ------------------------------------------------------------------------
    Image {
        id: bgHero
        anchors.fill: parent
        source: "qrc:/res/images/home_hero_drone.png"
        fillMode: Image.PreserveAspectCrop
        horizontalAlignment: Image.AlignRight
        asynchronous: true
        smooth: true
        mipmap: true
    }

    // Overall dusk tint
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.02, 0.03, 0.04, 0.38)
    }

    // Left-side shade for the hero text and module tiles
    Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: parent.width * 0.6
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.03, 0.04, 0.70) }
            GradientStop { position: 0.55; color: Qt.rgba(0.02, 0.03, 0.04, 0.35) }
            GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.03, 0.04, 0.0) }
        }
    }

    // Bottom shade behind the module tiles
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height * 0.35
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.03, 0.04, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.03, 0.04, 0.85) }
        }
    }

    // ------------------------------------------------------------------------
    // 2. HEADER BAR
    // ------------------------------------------------------------------------
    Rectangle {
        id: headerBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 52
        color: root._chrome
        z: 20

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: root._panelBorder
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
            anchors.leftMargin: CompanyTheme.spacingLg
            anchors.rightMargin: CompanyTheme.spacingMd
            spacing: CompanyTheme.spacingMd

            // Branding
            RowLayout {
                spacing: 10
                Layout.alignment: Qt.AlignVCenter

                // Original black-and-white IZI app icon
                Image {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    source: "qrc:/res/icons/qgroundcontrol.png"
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: 64
                    sourceSize.height: 64
                    mipmap: true
                    smooth: true
                }

                GcsWordmark {
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    width: 1
                    height: 16
                    color: root._panelBorder
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                }

                Text {
                    text: qsTr("Ground Control Station v1.0.0")
                    color: CompanyTheme.textSecondary
                    font.pointSize: 8.5
                    font.family: CompanyTheme.fontMono
                    visible: !root._compactHeader
                }
            }

            Item { Layout.fillWidth: true }

            // Status chip: drone / battery / RC / GPS
            Rectangle {
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: statusRow.implicitWidth + 24
                radius: 14
                color: CompanyTheme.tintFaint
                border.color: root._panelBorder
                border.width: 1

                RowLayout {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: 14

                    IconVector {
                        name: "drone"
                        size: 14
                        color: root._hasVehicle ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
                    }

                    RowLayout {
                        spacing: 4
                        IconVector {
                            name: "battery"
                            size: 13
                            color: {
                                if (!root._hasVehicle || !CompanyTelemetry.hasBattery) return CompanyTheme.textSecondary
                                if (CompanyTelemetry.batteryPercent > 25) return CompanyTheme.success
                                if (CompanyTelemetry.batteryPercent > 15) return CompanyTheme.warning
                                return CompanyTheme.danger
                            }
                        }
                        Text {
                            text: (root._hasVehicle && CompanyTelemetry.hasBattery) ? CompanyTelemetry.batteryPercentStr : "--%"
                            color: CompanyTheme.textSecondary
                            font.pointSize: 8.5
                            font.family: CompanyTheme.fontMono
                        }
                    }

                    RowLayout {
                        spacing: 4
                        IconVector {
                            name: "rc"
                            size: 13
                            color: (root._hasVehicle && CompanyTelemetry.hasRcRSSI) ? CompanyTheme.success : CompanyTheme.textSecondary
                        }
                        Text {
                            text: "RC"
                            color: CompanyTheme.textSecondary
                            font.pointSize: 8.5
                        }
                    }

                    RowLayout {
                        spacing: 4
                        IconVector {
                            name: "gps"
                            size: 13
                            color: (root._hasVehicle && CompanyTelemetry.is3DFix) ? CompanyTheme.success : CompanyTheme.textSecondary
                        }
                        Text {
                            text: "GPS " + ((root._hasVehicle && CompanyTelemetry.gpsSatellites >= 0) ? String(CompanyTelemetry.gpsSatellites) : "--")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 8.5
                            font.family: CompanyTheme.fontMono
                        }
                    }
                }
            }

            // Light / dark theme toggle (same control as the workspace header)
            Rectangle {
                id: themeToggleBtn
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter
                radius: 9
                color: {
                    if (CompanyTheme.isSunlightMode) {
                        return Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.20)
                    }
                    return themeToggleMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.tintFaint
                }

                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    text: CompanyTheme.isSunlightMode ? "☀" : "☾"
                    color: themeToggleMouse.containsMouse ? CompanyTheme.textPrimary
                                                          : (CompanyTheme.isSunlightMode ? CompanyTheme.warning : CompanyTheme.textSecondary)
                    font.pointSize: 13
                    font.bold: true
                }

                MouseArea {
                    id: themeToggleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: CompanyTheme.isSunlightMode = !CompanyTheme.isSunlightMode
                }

                ToolTip.visible: themeToggleMouse.containsMouse
                ToolTip.delay: 300
                ToolTip.text: CompanyTheme.isSunlightMode ? qsTr("Sunlight Mode: ACTIVE (High-Contrast Outdoor)\nClick for Tactical Night Mode")
                                                          : qsTr("Sunlight Mode: OFF (Tactical Dark)\nClick for High-Contrast Outdoor Sunlight Mode")
            }

            // Frameless window controls
            RowLayout {
                spacing: 2
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 8

                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 30
                    radius: CompanyTheme.radiusSm
                    color: minMouse.containsMouse ? CompanyTheme.tintStrong : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "—"
                        color: minMouse.containsMouse ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
                        font.pointSize: 9
                    }

                    MouseArea {
                        id: minMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (typeof mainWindow !== "undefined") {
                                mainWindow.showMinimized()
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 30
                    radius: CompanyTheme.radiusSm
                    color: maxMouse.containsMouse ? CompanyTheme.tintStrong : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: (typeof mainWindow !== "undefined" && mainWindow.visibility === Window.Maximized) ? "❐" : "□"
                        color: maxMouse.containsMouse ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
                        font.pointSize: 10
                    }

                    MouseArea {
                        id: maxMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (typeof mainWindow !== "undefined") {
                                if (mainWindow.visibility === Window.Maximized) {
                                    mainWindow.showNormal()
                                } else {
                                    mainWindow.showMaximized()
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 30
                    radius: CompanyTheme.radiusSm
                    color: closeMouse.containsMouse ? root._accent : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: closeMouse.containsMouse ? CompanyTheme.textLight : CompanyTheme.textSecondary
                        font.pointSize: 10
                    }

                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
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
        }
    }

    // ------------------------------------------------------------------------
    // 3. HERO: LOGO AND TITLE
    // ------------------------------------------------------------------------
    ColumnLayout {
        id: heroColumn
        anchors.top: headerBar.bottom
        anchors.left: parent.left
        // Sit about a third of the way into the free space above the tiles
        anchors.topMargin: root._margin + Math.max(0, (root._heroSpace - root._heroBaseHeight * root._heroK) / 3)
        anchors.leftMargin: root._margin
        spacing: 0

        IziLogo {
            Layout.preferredWidth: Math.round(170 * root._heroK)
            Layout.preferredHeight: Math.round(94 * root._heroK)
            color: "#FFFFFF"
            accentColor: root._accent
        }

        Text {
            Layout.topMargin: Math.round(24 * root._heroK)
            text: qsTr("IZI Ground\nControl Station")
            // Sits on the aerial photo in both themes, so it stays white
            color: CompanyTheme.textLight
            font.pixelSize: Math.round(76 * root._heroK)
            font.bold: true
            lineHeight: 0.95
        }
    }

    // ------------------------------------------------------------------------
    // 4. COMMAND MODULES
    // ------------------------------------------------------------------------

    ColumnLayout {
        id: modulesColumn
        anchors.left: parent.left
        anchors.bottom: bottomTelemetryStrip.top
        anchors.leftMargin: root._margin
        anchors.bottomMargin: root._margin
        // +1 keeps a full row from wrapping on sub-pixel rounding
        width: Math.min(root._tileWidth * 6 + root._tileGap * 5 + 1, root._rowWidth)
        spacing: Math.round(12 * root._s)

        Text {
            text: qsTr("COMMAND MODULES")
            color: CompanyTheme.textPrimary
            font.pixelSize: Math.max(11, Math.round(14 * root._s))
            font.bold: true
            font.letterSpacing: 0.5
        }

        Flow {
            id: modulesFlow
            Layout.fillWidth: true
            spacing: root._tileGap

            Repeater {
                model: root._modules

                delegate: Rectangle {
                    id: moduleTile

                    required property var modelData

                    width: root._tileWidth
                    height: root._tileHeight
                    radius: Math.round(8 * root._s)
                    color: {
                        if (tileMouse.pressed) return root._accent
                        if (tileMouse.containsMouse) return CompanyTheme.hoverRed
                        return root._panel
                    }

                    Behavior on color { ColorAnimation { duration: 120 } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Math.round(root._tileWidth * 0.06)

                        IconVector {
                            Layout.alignment: Qt.AlignHCenter
                            visible: !moduleTile.modelData.image
                            name: moduleTile.modelData.icon
                            size: Math.round(root._tileWidth * 0.19)
                            color: CompanyTheme.textPrimary
                        }

                        Image {
                            Layout.alignment: Qt.AlignHCenter
                            visible: !!moduleTile.modelData.image
                            Layout.preferredWidth: Math.round(root._tileWidth * 0.24)
                            Layout.preferredHeight: Math.round(root._tileWidth * 0.24)
                            source: moduleTile.modelData.image || ""
                            sourceSize.width: 128
                            sourceSize.height: 128
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                            smooth: true

                            // The artwork is white: recolour it to the text colour so it shows on light tiles
                            layer.enabled: CompanyTheme.isSunlightMode
                            layer.effect: MultiEffect {
                                colorization: 1.0
                                colorizationColor: CompanyTheme.textPrimary
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: moduleTile.modelData.label
                            color: CompanyTheme.textPrimary
                            font.pixelSize: Math.max(11, Math.round(root._tileWidth * 0.1))
                            font.bold: true
                        }
                    }

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root._openModule(moduleTile.modelData)
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------------
    // 5. CONNECT ACTION (bottom-right, level with the tile row)
    // ------------------------------------------------------------------------
    Rectangle {
        id: linkPill
        anchors.right: parent.right
        anchors.rightMargin: root._margin
        anchors.bottom: root._pillInline ? bottomTelemetryStrip.top : modulesColumn.top
        anchors.bottomMargin: root._pillInline ? root._margin + (root._tileHeight - height) / 2
                                               : Math.round(12 * root._s)
        height: Math.round(60 * root._s)
        width: linkRow.implicitWidth + Math.round(12 * root._s)
        radius: height / 2
        color: root._panel
        border.color: CompanyTheme.isSunlightMode ? "transparent" : root._panelBorder
        border.width: 1

        RowLayout {
            id: linkRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Math.round(6 * root._s)
            spacing: Math.round(8 * root._s)

            Rectangle {
                Layout.preferredHeight: Math.round(48 * root._s)
                implicitWidth: connectBtnRow.implicitWidth + Math.round(44 * root._s)
                radius: height / 2
                // Light mode: white button with red label, darkening on hover / press
                color: CompanyTheme.isSunlightMode
                       ? (connectMouse.pressed ? CompanyTheme.bgCardElevated
                                               : (connectMouse.containsMouse ? CompanyTheme.bgCardSecondary : CompanyTheme.bgCard))
                       : (connectMouse.pressed ? Qt.darker(root._accent, 1.15)
                                               : (connectMouse.containsMouse ? root._accentHover : root._accent))

                RowLayout {
                    id: connectBtnRow
                    anchors.centerIn: parent
                    spacing: Math.round(9 * root._s)

                    IconVector {
                        name: "chain_link"
                        size: Math.round(20 * root._s)
                        color: CompanyTheme.isSunlightMode ? root._accent : "#FFFFFF"
                    }

                    Text {
                        text: root._hasVehicle ? qsTr("Vehicle Connected") : qsTr("Connect Vehicle")
                        color: CompanyTheme.isSunlightMode ? root._accent : "#FFFFFF"
                        font.pixelSize: Math.max(11, Math.round(17 * root._s))
                        font.bold: true
                    }
                }

                MouseArea {
                    id: connectMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root._hasVehicle) {
                            connMenuPopup.open()
                        } else {
                            root.connectVehicleRequested()
                        }
                    }
                }

                Popup {
                    id: connMenuPopup
                    y: -height - 10
                    x: parent.width - width
                    width: 280
                    padding: 16
                    modal: true
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: root._panel
                        radius: 14
                    }

                    contentItem: ColumnLayout {
                        spacing: 12

                        RowLayout {
                            spacing: 8

                            Rectangle {
                                width: 8
                                height: 8
                                radius: 4
                                color: root._accent
                            }

                            Text {
                                text: qsTr("Vehicle Connected")
                                color: CompanyTheme.textPrimary
                                font.pixelSize: 15
                                font.bold: true
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("UAS #%1 · MAVLink telemetry").arg(CompanyTelemetry.vehicleId)
                            color: CompanyTheme.textSecondary
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: height / 2
                                color: disconnectMouse.pressed ? Qt.darker(root._accent, 1.15)
                                                               : (disconnectMouse.containsMouse ? root._accentHover : root._accent)
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: qsTr("Disconnect")
                                    color: "#FFFFFF"
                                    font.pixelSize: 13
                                    font.bold: true
                                }

                                MouseArea {
                                    id: disconnectMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        connMenuPopup.close()
                                        root._disconnectAllLinks()
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: height / 2
                                color: manageMouse.pressed ? CompanyTheme.primary
                                                           : (manageMouse.containsMouse ? CompanyTheme.hoverRed : CompanyTheme.tintSoft)
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: qsTr("Manage")
                                    color: CompanyTheme.textPrimary
                                    font.pixelSize: 13
                                    font.bold: true
                                }

                                MouseArea {
                                    id: manageMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        connMenuPopup.close()
                                        root.openCommLinksRequested()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }


    // Right Side: Clean Aerospace Brand Hero Display
    Item {
        id: heroContainer
        anchors.top: headerBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: bottomTelemetryStrip.top
        z: 15

        property var notificationsList: []
        property int unreadCount: 0
        property string feedbackStatus: ""
        property bool feedbackError: false
        property bool feedbackSending: false
        property bool weatherLoading: false
        property string weatherError: ""
        property string weatherLocation: ""
        property string weatherCondition: ""
        property string weatherTemp: "--"
        property string weatherFeelsLike: "--"
        property string weatherWind: "--"
        property string weatherHumidity: "--"
        property string weatherCloudCover: "--"

        property var chatMessages: [
            {
                sender: "ai",
                text: qsTr("Hello! I'm the IZI GCS AI Assistant. Ask me about drone status, weather, nearby aircraft, flight history, battery drain, mission reports, flight-controller errors, or mission readiness.")
            }
        ]

        function _appendAiMessage(text) {
            var updated = chatMessages.slice()
            updated.push({ sender: "ai", text: text })
            chatMessages = updated
        }

        function _fetchFlightHistoryForChat() {
            if (!FleetSession.authenticated || !FleetSession.apiBaseUrl) {
                _appendAiMessage(qsTr("Please sign in to your Fleet account to retrieve your cloud flight history."))
                return
            }
            var req = new XMLHttpRequest()
            req.open("GET", ApiConfig.fleetBaseUrl + ApiConfig.fleetLogsPath + "?limit=5")
            req.setRequestHeader("Authorization", "Bearer " + FleetSession.accessToken)
            req.timeout = 10000
            req.onreadystatechange = function() {
                if (req.readyState !== XMLHttpRequest.DONE) return
                if (req.status < 200 || req.status >= 300) {
                    heroContainer._appendAiMessage(qsTr("Could not retrieve flight history (HTTP %1).").arg(req.status))
                    return
                }
                try {
                    var data = JSON.parse(req.responseText)
                    var logs = data.logs || data.items || (Array.isArray(data) ? data : [])
                    if (logs.length === 0) {
                        heroContainer._appendAiMessage(qsTr("No recorded flight logs found for your account yet."))
                        return
                    }
                    var lines = [qsTr("Recent Flight History (%1 shown):").arg(Math.min(5, logs.length))]
                    for (var i = 0; i < Math.min(5, logs.length); i++) {
                        var item = logs[i]
                        var dt = item.recorded_at || item.createdAt || ""
                        var dateLabel = dt ? dt.slice(0, 16).replace("T", " ") : "--"
                        var sizeKb = item.file_size ? (Math.round(Number(item.file_size) / 1024) + " KB") : "--"
                        lines.push("• " + (item.filename || item.id || "Flight Log") + " (" + (item.log_type || "log") + ", " + sizeKb + ") — " + dateLabel)
                    }
                    heroContainer._appendAiMessage(lines.join("\n"))
                } catch (e) {
                    heroContainer._appendAiMessage(qsTr("Unable to parse flight history response."))
                }
            }
            req.onerror = function() {
                heroContainer._appendAiMessage(qsTr("Cannot reach the Fleet backend to load flight history."))
            }
            req.send()
        }

        function _generateAiReply(query) {
            var q = (query || "").toLowerCase().trim()

            // 1. Flight History (async fetch)
            if (q.indexOf("history") >= 0 || q.indexOf("previous flight") >= 0 || q.indexOf("flight log") >= 0 || q.indexOf("records") >= 0) {
                _fetchFlightHistoryForChat()
                return qsTr("Retrieving your recent flight records…")
            }

            // 2. Battery Drain Analysis
            if (q.indexOf("drain") >= 0 || q.indexOf("draining") >= 0 || (q.indexOf("battery") >= 0 && (q.indexOf("why") >= 0 || q.indexOf("fast") >= 0 || q.indexOf("quick") >= 0))) {
                var diag = [qsTr("Battery Drain & Telemetry Analysis:")]
                if (CompanyTelemetry.hasVehicle) {
                    diag.push(qsTr("• Current Draw: %1  |  Voltage: %2  |  Remaining: %3")
                        .arg(CompanyTelemetry.batteryCurrentStr)
                        .arg(CompanyTelemetry.batteryVoltageStr)
                        .arg(CompanyTelemetry.batteryPercentStr))
                    if (CompanyTelemetry.hasBatteryConsumed) {
                        diag.push(qsTr("• Consumed: %1  |  Est. Endurance: %2")
                            .arg(CompanyTelemetry.batteryConsumedMahStr)
                            .arg(CompanyTelemetry.batteryTimeRemainingStr))
                    }
                    if (!isNaN(CompanyTelemetry.batteryCurrent) && CompanyTelemetry.batteryCurrent > 25) {
                        diag.push(qsTr("• High current draw detected (>25A): check payload weight, aggressive climb/throttle, or motor drag."))
                    }
                    if (!isNaN(CompanyTelemetry.batteryVoltage) && CompanyTelemetry.batteryVoltage > 0 && CompanyTelemetry.batteryVoltage < 21.0) {
                        diag.push(qsTr("• Low voltage trend observed: check battery cell health/internal resistance and avoid high-power maneuvers."))
                    }
                } else {
                    diag.push(qsTr("• No vehicle connected for live current/voltage readings. Connect your drone to inspect real-time amp draw."))
                }
                if (WeatherData.hasData && WeatherData.windSpeedKmh >= 20) {
                    diag.push(qsTr("• Environmental factor: Wind is %1 (%2), requiring extra motor thrust to hold position.").arg(WeatherData.wind).arg(WeatherData.condition))
                } else {
                    diag.push(qsTr("• Common causes: headwind compensation, heavy payload, cold battery temperature, or aged LiPo cells."))
                }
                var logBatInsight = FlightLogAnalyzer.aiBatteryDrainInsight()
                if (logBatInsight && logBatInsight.length > 0) {
                    diag.push(logBatInsight)
                }
                return diag.join("\n")
            }

            // 3. Generate Mission Report
            if (q.indexOf("report") >= 0 || q.indexOf("summary") >= 0) {
                var nowStr = new Date().toLocaleString()
                var rep = [qsTr("=== IZI GCS MISSION REPORT ==="), qsTr("Generated: %1").arg(nowStr)]
                if (CompanyTelemetry.hasVehicle) {
                    rep.push(qsTr("Vehicle: UAS #%1  |  Mode: %2  |  Armed: %3")
                        .arg(CompanyTelemetry.vehicleId)
                        .arg(CompanyTelemetry.flightMode || "--")
                        .arg(CompanyTelemetry.armed ? qsTr("YES") : qsTr("NO")))
                    rep.push(qsTr("Power: %1 (%2, %3)  |  Alt (Rel): %4  |  Speed: %5")
                        .arg(CompanyTelemetry.batteryPercentStr)
                        .arg(CompanyTelemetry.batteryVoltageStr)
                        .arg(CompanyTelemetry.batteryCurrentStr)
                        .arg(CompanyTelemetry.altitudeRelativeStr)
                        .arg(CompanyTelemetry.groundSpeedStr))
                    rep.push(qsTr("GNSS: %1 (%2, HDOP %3)  |  Pos: %4")
                        .arg(CompanyTelemetry.gpsCountStr)
                        .arg(CompanyTelemetry.gpsFixType)
                        .arg(CompanyTelemetry.gpsHdopStr)
                        .arg(CompanyTelemetry.coordString))
                } else {
                    rep.push(qsTr("Vehicle: Disconnected"))
                }
                if (WeatherData.hasData) {
                    rep.push(qsTr("Weather: %1 (%2, %3, Wind %4)").arg(WeatherData.location || "--").arg(WeatherData.condition).arg(WeatherData.temperature).arg(WeatherData.wind))
                }
                if (OpenSkyData.enabled && OpenSkyData.hasData) {
                    rep.push(qsTr("Air Traffic: %1 nearby (%2 within 10 km)").arg(OpenSkyData.aircraftCount).arg(OpenSkyData.nearby10KmCount))
                }
                var latestLogRep = FlightLogAnalyzer.aiLatestFlightSummary()
                if (latestLogRep && latestLogRep.length > 0) {
                    rep.push(latestLogRep)
                }
                return rep.join("\n")
            }

            // 4. Flight-Controller Error Explanation & Troubleshooting
            if (q.indexOf("error") >= 0 || q.indexOf("prearm") >= 0 || q.indexOf("ekf") >= 0 || q.indexOf("compass") >= 0 || q.indexOf("failsafe") >= 0 || q.indexOf("troubleshoot") >= 0) {
                if (q.indexOf("ekf") >= 0) {
                    return qsTr("EKF (Extended Kalman Filter) Error:\n• Cause: Sensor fusion mismatch between IMU, barometer, compass, and GPS.\n• Fix: Place drone on a flat, vibration-free surface for 15s, verify GPS lock (≥10 sats), and recalibrate accelerometer/compass if it persists.")
                }
                if (q.indexOf("compass") >= 0 || q.indexOf("mag") >= 0) {
                    return qsTr("Compass / Magnetometer Error:\n• Cause: Magnetic interference (rebar, vehicles, power lines) or uncalibrated mag.\n• Fix: Move away from metal structures, run Compass Calibration in Configure, and check motor power cable routing.")
                }
                if (q.indexOf("failsafe") >= 0) {
                    return qsTr("Failsafe Triggered:\n• Cause: RC link loss, GCS telemetry timeout, low battery threshold, or geofence breach.\n• Fix: Verify RC transmitter & telemetry link RSSI, check battery voltage, and inspect Failsafe settings in Settings.")
                }
                if (q.indexOf("gps") >= 0 || q.indexOf("gnss") >= 0) {
                    return qsTr("GNSS / GPS Error:\n• Cause: Insufficient satellites or high HDOP due to indoor/obstructed sky view.\n• Fix: Move to an open-sky area, wait for 3D Fix (≥10 sats, HDOP < 1.5), and verify GPS antenna connection.")
                }
                var fcLines = [qsTr("Flight-Controller Diagnostics & Troubleshooting:")]
                if (CompanyTelemetry.hasVehicle) {
                    if (!CompanyTelemetry.is3DFix || CompanyTelemetry.gpsSatellites < 10) {
                        fcLines.push(qsTr("• GNSS Warning: %1 (%2). Move to open sky for ≥10 satellites.").arg(CompanyTelemetry.gpsFixType).arg(CompanyTelemetry.gpsCountStr))
                    }
                    if (CompanyTelemetry.hasBattery && CompanyTelemetry.batteryPercent < 25) {
                        fcLines.push(qsTr("• Battery Low (%1): Recharge or swap battery before arming.").arg(CompanyTelemetry.batteryPercentStr))
                    }
                    if (fcLines.length === 1) {
                        fcLines.push(qsTr("• No active critical telemetry faults detected on UAS #%1.").arg(CompanyTelemetry.vehicleId))
                    }
                } else {
                    fcLines.push(qsTr("• Common PreArm checks: GPS 3D Fix, Compass calibration, Accelerometer level, RC calibrated, Battery above minimum."))
                }
                var anomalyText = FlightLogAnalyzer.aiAnomalyInsight()
                if (anomalyText && anomalyText.length > 0) {
                    fcLines.push(anomalyText)
                }
                fcLines.push(qsTr("Tip: Mention a specific error (e.g. \"EKF error\", \"Compass error\", \"GPS error\", \"Failsafe\") for exact steps."))
                return fcLines.join("\n")
            }

            // 5. Maintenance & Fleet Health
            if (q.indexOf("maintenance") >= 0 || q.indexOf("service") >= 0 || q.indexOf("prop") >= 0 || q.indexOf("motor") >= 0 || q.indexOf("logbook") >= 0) {
                return FlightLogAnalyzer.aiMaintenanceInsight()
            }

            // 5. Weather & Forecast
            if (q.indexOf("weather") >= 0 || q.indexOf("rain") >= 0 || q.indexOf("wind") >= 0 || q.indexOf("temp") >= 0 || q.indexOf("forecast") >= 0) {
                if (!WeatherData.hasData) {
                    return qsTr("Weather data is currently loading or unavailable. Try clicking Refresh in the Weather popup.")
                }
                var wxLine = qsTr("Current weather in %1: %2, %3, Wind %4, Humidity %5, Clouds %6.")
                    .arg(WeatherData.location || qsTr("your area"))
                    .arg(WeatherData.condition)
                    .arg(WeatherData.temperature)
                    .arg(WeatherData.wind)
                    .arg(WeatherData.humidity)
                    .arg(WeatherData.cloudCover)
                if (WeatherData.advisorySeverity !== "none" && WeatherData.advisoryMessage.length > 0) {
                    wxLine += "\n\n⚠ " + WeatherData.advisoryMessage
                } else {
                    wxLine += "\n\n✓ " + qsTr("Weather conditions look favorable for flight.")
                }
                return wxLine
            }

            // 6. Nearby Aircraft (OpenSky)
            if (q.indexOf("aircraft") >= 0 || q.indexOf("traffic") >= 0 || q.indexOf("plane") >= 0 || q.indexOf("opensky") >= 0) {
                if (!OpenSkyData.enabled) {
                    return qsTr("OpenSky aircraft monitoring is currently disabled. You can enable it in Settings → Map Overlays.")
                }
                if (!OpenSkyData.hasData) {
                    return qsTr("Scanning OpenSky Network for nearby aircraft…")
                }
                var trLine = qsTr("Detected %1 aircraft nearby (%2 within 10 km, %3 within 5 km).")
                    .arg(OpenSkyData.aircraftCount)
                    .arg(OpenSkyData.nearby10KmCount)
                    .arg(OpenSkyData.nearbyWarningCount)
                if (OpenSkyData.nearestAirborneDistanceKm >= 0) {
                    trLine += "\n• " + qsTr("Nearest airborne: %1 at %2 (Alt %3 m).")
                        .arg(OpenSkyData.nearestAirborneCallsign)
                        .arg(OpenSkyData.formatDistance(OpenSkyData.nearestAirborneDistanceKm))
                        .arg(OpenSkyData.nearestAirborneAltitudeM >= 0 ? OpenSkyData.nearestAirborneAltitudeM : "--")
                }
                return trLine
            }

            // 7. Airspace Zone
            if (q.indexOf("airspace") >= 0 || q.indexOf("zone") >= 0 || q.indexOf("red") >= 0 || q.indexOf("nfz") >= 0) {
                var v = root._activeVehicle
                if (CompanyTelemetry.hasVehicle && v && v.coordinate && v.coordinate.isValid) {
                    var z = FacilityAirspaceData.zoneAtCoordinate(v.coordinate.latitude, v.coordinate.longitude)
                    if (z.zoneType === "red") {
                        return qsTr("CRITICAL: Vehicle is inside a RED NO-FLY ZONE (%1). Flight is prohibited.").arg(z.facilityName || qsTr("Restricted Facility"))
                    }
                    if (z.zoneType === "innerYellow" || z.zoneType === "outerYellow") {
                        return qsTr("CAUTION: Vehicle is in a %1 zone (%2). Verify authorization before takeoff.").arg(z.zoneType).arg(z.facilityName || qsTr("Facility"))
                    }
                    if (z.zoneType === "green") {
                        return qsTr("Vehicle GPS is in a GREEN (clear) airspace zone. (%1 total zones loaded from %2 facilities.)")
                            .arg(FacilityAirspaceData.features.length).arg(FacilityAirspaceData.facilityCount)
                    }
                }
                return qsTr("Airspace overlay has %1 zones loaded across %2 facilities. Connect a vehicle with GPS fix to check its exact zone.")
                    .arg(FacilityAirspaceData.features.length)
                    .arg(FacilityAirspaceData.facilityCount)
            }

            // 8. Drone Current Status & Mission Readiness
            if (q.indexOf("status") >= 0 || q.indexOf("ready") >= 0 || q.indexOf("mission") >= 0 || q.indexOf("pre-flight") >= 0 || q.indexOf("preflight") >= 0 || q.indexOf("battery") >= 0 || q.indexOf("gps") >= 0 || q.indexOf("altitude") >= 0 || q.indexOf("mode") >= 0 || q.indexOf("drone") >= 0) {
                var parts = []
                var blockers = []
                if (!CompanyTelemetry.hasVehicle) {
                    parts.push(qsTr("• Vehicle: Disconnected (connect a vehicle to read live telemetry)."))
                    blockers.push(qsTr("Vehicle disconnected"))
                } else {
                    parts.push(qsTr("• Vehicle: UAS #%1  |  Mode: %2  |  Armed: %3")
                        .arg(CompanyTelemetry.vehicleId)
                        .arg(CompanyTelemetry.flightMode || "--")
                        .arg(CompanyTelemetry.armed ? qsTr("YES") : qsTr("NO")))
                    parts.push(qsTr("• Battery: %1 (%2, %3)  |  Alt: %4  |  Speed: %5")
                        .arg(CompanyTelemetry.batteryPercentStr)
                        .arg(CompanyTelemetry.batteryVoltageStr)
                        .arg(CompanyTelemetry.batteryCurrentStr)
                        .arg(CompanyTelemetry.altitudeRelativeStr)
                        .arg(CompanyTelemetry.groundSpeedStr))
                    parts.push(qsTr("• GPS: %1 (%2, HDOP %3)")
                        .arg(CompanyTelemetry.gpsCountStr)
                        .arg(CompanyTelemetry.gpsFixType)
                        .arg(CompanyTelemetry.gpsHdopStr))
                    if (!CompanyTelemetry.is3DFix || CompanyTelemetry.gpsSatellites < 10) blockers.push(qsTr("GNSS fix < 10 sats"))
                    if (CompanyTelemetry.hasBattery && CompanyTelemetry.batteryPercent < 25) blockers.push(qsTr("Low battery"))

                    var veh = root._activeVehicle
                    if (veh && veh.coordinate && veh.coordinate.isValid && FacilityAirspaceData.features.length > 0) {
                        var az = FacilityAirspaceData.zoneAtCoordinate(veh.coordinate.latitude, veh.coordinate.longitude)
                        parts.push(qsTr("• Airspace: %1 zone%2").arg(az.zoneType.toUpperCase()).arg(az.facilityName ? " (" + az.facilityName + ")" : ""))
                        if (az.zoneType === "red" || az.zoneType === "innerYellow") blockers.push(qsTr("Restricted airspace (%1)").arg(az.zoneType))
                    }
                }
                if (WeatherData.hasData) {
                    parts.push(qsTr("• Weather: %1").arg(WeatherData.advisorySeverity !== "none" ? WeatherData.advisoryMessage : WeatherData.flightSummary))
                    if (WeatherData.advisorySeverity === "critical") blockers.push(qsTr("Unsafe weather"))
                }
                if (OpenSkyData.enabled && OpenSkyData.hasData) {
                    parts.push(qsTr("• Air Traffic: %1 within 10 km (%2 within 5 km)").arg(OpenSkyData.nearby10KmCount).arg(OpenSkyData.nearbyWarningCount))
                    if (OpenSkyData.nearbyWarningCount > 0) blockers.push(qsTr("Aircraft within 5 km"))
                }
                if (q.indexOf("ready") >= 0 || q.indexOf("mission") >= 0) {
                    parts.push(blockers.length === 0
                        ? qsTr("✓ Mission Readiness: GO — All checked systems nominal.")
                        : qsTr("⚠ Mission Readiness: HOLD — %1").arg(blockers.join(", ")))
                }
                return parts.join("\n")
            }

            return qsTr("I can help with:\n• \"What is my drone's current status?\"\n• \"How is the weather?\"\n• \"Are there aircraft nearby?\"\n• \"Show my flight history.\"\n• \"Why is my battery draining quickly?\"\n• \"Generate a mission report.\"\n• \"Explain this flight-controller error.\"\n• \"Is my mission ready?\"")
        }

        function sendChatMessage(text) {
            var trimmed = (text || "").trim()
            if (trimmed.length === 0) return
            var updated = chatMessages.slice()
            updated.push({ sender: "user", text: trimmed })
            updated.push({ sender: "ai", text: _generateAiReply(trimmed) })
            chatMessages = updated
        }

        readonly property string _openWeatherApiKey: ApiConfig.openWeatherApiKey

        function formatWeatherDescription(desc) {
            if (!desc || desc.length === 0) return qsTr("Unknown")
            return desc.replace(/\b\w/g, function(ch) { return ch.toUpperCase() })
        }

        function windCompass(deg) {
            var dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
            return dirs[Math.round(((deg % 360) + 360) % 360 / 45) % 8]
        }

        function fetchWeatherForCoords(lat, lon, label) {
            var url = ApiConfig.openWeatherCurrentUrl + "?lat=" + encodeURIComponent(lat) +
                      "&lon=" + encodeURIComponent(lon) +
                      "&appid=" + encodeURIComponent(_openWeatherApiKey) +
                      "&units=metric"
            var req = new XMLHttpRequest()
            req.open("GET", url)
            req.timeout = 15000
            req.onreadystatechange = function() {
                if (req.readyState !== XMLHttpRequest.DONE) {
                    return
                }
                weatherLoading = false
                if (req.status < 200 || req.status >= 300) {
                    weatherError = qsTr("Unable to load weather data.")
                    return
                }
                try {
                    var data = JSON.parse(req.responseText)
                    var main = data.main || {}
                    var wind = data.wind || {}
                    var clouds = data.clouds || {}
                    var wx = (data.weather && data.weather.length > 0) ? data.weather[0] : {}
                    var stationName = data.name ? (data.sys && data.sys.country ? data.name + ", " + data.sys.country : data.name) : ""
                    weatherError = ""
                    weatherLocation = stationName || label
                    weatherCondition = formatWeatherDescription(wx.description || wx.main || "")
                    weatherTemp = main.temp !== undefined ? Number(main.temp).toFixed(1) + " °C" : "--"
                    weatherFeelsLike = main.feels_like !== undefined ? Number(main.feels_like).toFixed(1) + " °C" : "--"
                    var spd = wind.speed !== undefined ? (Number(wind.speed) * 3.6).toFixed(1) + " km/h" : "--"
                    var dir = wind.deg !== undefined ? " " + windCompass(Number(wind.deg)) : ""
                    weatherWind = spd + dir
                    weatherHumidity = main.humidity !== undefined ? Math.round(Number(main.humidity)) + "%" : "--"
                    weatherCloudCover = clouds.all !== undefined ? Math.round(Number(clouds.all)) + "%" : "--"
                } catch (e) {
                    weatherError = qsTr("Invalid weather response.")
                }
            }
            req.onerror = function() {
                weatherLoading = false
                weatherError = qsTr("Cannot reach weather service.")
            }
            req.ontimeout = function() {
                weatherLoading = false
                weatherError = qsTr("Weather request timed out.")
            }
            req.send()
        }

        function fetchWeather() {
            if (CompanyNetworkSettings.offlineOnlyMode) {
                weatherError = qsTr("No internet connection allowed")
                return
            }
            if (weatherLoading) {
                return
            }
            weatherLoading = true
            weatherError = ""

            var vehicle = QGroundControl.multiVehicleManager.activeVehicle
            if (vehicle && vehicle.coordinate && vehicle.coordinate.isValid) {
                fetchWeatherForCoords(vehicle.coordinate.latitude, vehicle.coordinate.longitude, qsTr("Vehicle GPS"))
                return
            }

            var geoReq = new XMLHttpRequest()
            geoReq.open("GET", ApiConfig.ipGeolocationUrl)
            geoReq.timeout = 8000
            geoReq.onreadystatechange = function() {
                if (geoReq.readyState !== XMLHttpRequest.DONE) {
                    return
                }
                if (geoReq.status >= 200 && geoReq.status < 300) {
                    try {
                        var geo = JSON.parse(geoReq.responseText)
                        if (geo.success && geo.latitude !== undefined && geo.longitude !== undefined) {
                            var label = [geo.city, geo.region].filter(function(s) { return s && s.length > 0 }).join(", ")
                            fetchWeatherForCoords(geo.latitude, geo.longitude, label || qsTr("Current Location"))
                            return
                        }
                    } catch (e) {}
                }
                fetchWeatherForCoords(12.9716, 77.5946, qsTr("Bengaluru, India"))
            }
            geoReq.onerror = function() {
                fetchWeatherForCoords(12.9716, 77.5946, qsTr("Bengaluru, India"))
            }
            geoReq.ontimeout = function() {
                fetchWeatherForCoords(12.9716, 77.5946, qsTr("Bengaluru, India"))
            }
            geoReq.send()
        }

        function fetchNotifications() {
            if (!FleetSession.authenticated || !FleetSession.accessToken || !FleetSession.apiBaseUrl) {
                return
            }
            var req = new XMLHttpRequest()
            req.open("GET", ApiConfig.fleetBaseUrl + ApiConfig.fleetNotificationsPath)
            req.setRequestHeader("Authorization", "Bearer " + FleetSession.accessToken)
            req.onreadystatechange = function() {
                if (req.readyState !== XMLHttpRequest.DONE || req.status < 200 || req.status >= 300) {
                    return
                }
                try {
                    var data = JSON.parse(req.responseText)
                    notificationsList = data.notifications || []
                    unreadCount = data.unreadCount || 0
                } catch (e) {}
            }
            req.send()
        }

        function markNotificationsRead() {
            if (!FleetSession.authenticated || !FleetSession.accessToken || !FleetSession.apiBaseUrl) {
                return
            }
            var req = new XMLHttpRequest()
            req.open("POST", ApiConfig.fleetBaseUrl + ApiConfig.fleetNotificationsMarkReadPath)
            req.setRequestHeader("Authorization", "Bearer " + FleetSession.accessToken)
            req.onreadystatechange = function() {
                if (req.readyState === XMLHttpRequest.DONE && req.status >= 200 && req.status < 300) {
                    fetchNotifications()
                }
            }
            req.send()
        }

        function sendFeedback(category, subject, message) {
            if (feedbackSending || !FleetSession.authenticated || !FleetSession.accessToken || !FleetSession.apiBaseUrl) {
                return
            }
            feedbackSending = true
            feedbackStatus = ""
            feedbackError = false
            var req = new XMLHttpRequest()
            req.open("POST", ApiConfig.fleetBaseUrl + ApiConfig.fleetFeedbackPath)
            req.setRequestHeader("Authorization", "Bearer " + FleetSession.accessToken)
            req.setRequestHeader("Content-Type", "application/json")
            req.onreadystatechange = function() {
                if (req.readyState !== XMLHttpRequest.DONE) {
                    return
                }
                feedbackSending = false
                if (req.status >= 200 && req.status < 300) {
                    feedbackError = false
                    feedbackStatus = qsTr("Feedback sent to administrator.")
                    fbSubjectField.clear()
                    fbMessageField.clear()
                } else {
                    feedbackError = true
                    try {
                        var err = JSON.parse(req.responseText)
                        feedbackStatus = err.message || qsTr("Could not send feedback.")
                    } catch (e) {
                        feedbackStatus = qsTr("Could not send feedback.")
                    }
                }
            }
            req.send(JSON.stringify({ category: category, subject: subject, message: message }))
        }


        Timer {
            interval: 5000
            repeat: true
            running: FleetSession.authenticated && FleetSession.accessToken.length > 0
            triggeredOnStart: true
            onTriggered: heroContainer.fetchNotifications()
        }

        Connections {
            target: FleetSession
            function onAuthenticatedChanged() {
                if (FleetSession.authenticated) {
                    heroContainer.fetchNotifications()
                } else {
                    heroContainer.notificationsList = []
                    heroContainer.unreadCount = 0
                }
            }
        }

        Timer {
            interval: 600000
            repeat: true
            running: true
            triggeredOnStart: true
            onTriggered: heroContainer.fetchWeather()
        }

        // Top-right action icons (below toolbar): AI Chatbot, Weather, Feedback, Notifications, Profile
        Row {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 16
            anchors.rightMargin: 20
            spacing: 10
            z: 10

            // -2. Gallery Icon
            Rectangle {
                id: homeGalleryBtn
                width: 40
                height: 40
                radius: 20
                color: homeGalleryPopup.opened || homeGalleryMouse.containsMouse
                    ? Qt.rgba(0.14, 0.16, 0.20, 0.94)
                    : Qt.rgba(0.08, 0.09, 0.11, 0.78)
                border.color: homeGalleryPopup.opened || homeGalleryMouse.containsMouse
                    ? root._accent
                    : Qt.rgba(1, 1, 1, 0.18)
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#FFFFFF"
                        ctx.fillStyle = "#FFFFFF"
                        ctx.lineWidth = 1.6
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        // Rounded image frame
                        ctx.beginPath()
                        ctx.roundedRect(2.5, 3.5, 15, 13, 2.5, 2.5)
                        ctx.stroke()
                        // Sun dot
                        ctx.beginPath()
                        ctx.arc(7, 8, 1.4, 0, Math.PI * 2)
                        ctx.fill()
                        // Mountain silhouette
                        ctx.beginPath()
                        ctx.moveTo(4, 15)
                        ctx.lineTo(8.5, 10.5)
                        ctx.lineTo(11.5, 13.2)
                        ctx.lineTo(14, 11)
                        ctx.lineTo(16.5, 15)
                        ctx.stroke()
                    }
                }

                MouseArea {
                    id: homeGalleryMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (homeGalleryPopup.opened) {
                            homeGalleryPopup.close()
                        } else {
                            homeGalleryPopup.open()
                        }
                    }
                }

                Popup {
                    id: homeGalleryPopup
                    x: parent.width - width
                    y: parent.height + 8
                    width: 450
                    padding: 16
                    modal: false
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    property string mediaFilter: "all" // "all", "photos", "videos"
                    property var mergedMediaItems: []

                    readonly property string payloadPhotoDir: {
                        if (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface && CompanyPayloadInterface.photoSaveDirectory) {
                            return CompanyPayloadInterface.photoSaveDirectory()
                        }
                        if (typeof companyPayload !== "undefined" && companyPayload && companyPayload.photoSaveDirectory) {
                            return companyPayload.photoSaveDirectory()
                        }
                        return ""
                    }
                    readonly property string appPhotoDir: (QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings)
                        ? QGroundControl.settingsManager.appSettings.photoSavePath : ""
                    readonly property string videoDir: (QGroundControl.settingsManager && QGroundControl.settingsManager.appSettings)
                        ? QGroundControl.settingsManager.appSettings.videoSavePath : ""
                    readonly property string activeDir: {
                        if (mediaFilter === "videos") return videoDir
                        return payloadPhotoDir.length > 0 ? payloadPhotoDir : appPhotoDir
                    }

                    function rebuildMediaList() {
                        var items = []
                        var seen = {}

                        function collect(model, isVideo, sourceLabel) {
                            if (!model) return
                            for (var i = 0; i < model.count; i++) {
                                var fUrl = String(model.get(i, "fileUrl") || "")
                                if (!fUrl || seen[fUrl]) continue
                                seen[fUrl] = true
                                var fName = String(model.get(i, "fileName") || "")
                                var fMod = model.get(i, "fileModified")
                                var ts = fMod ? new Date(fMod).getTime() : 0
                                items.push({
                                    fileName: fName,
                                    fileUrl: fUrl,
                                    isVideo: isVideo,
                                    sourceLabel: sourceLabel,
                                    timestamp: isFinite(ts) ? ts : 0
                                })
                            }
                        }

                        if (mediaFilter === "all" || mediaFilter === "photos") {
                            collect(payloadPhotoModel, false, qsTr("Payload/Cam"))
                            collect(appPhotoModel, false, qsTr("Camera"))
                        }
                        if (mediaFilter === "all" || mediaFilter === "videos") {
                            collect(appVideoModel, true, qsTr("Video"))
                        }

                        items.sort(function(a, b) { return b.timestamp - a.timestamp })
                        mergedMediaItems = items.slice(0, 30)
                    }

                    onOpened: rebuildMediaList()
                    onMediaFilterChanged: rebuildMediaList()

                    FolderListModel {
                        id: payloadPhotoModel
                        folder: homeGalleryPopup.payloadPhotoDir.length > 0 ? ("file://" + homeGalleryPopup.payloadPhotoDir) : ""
                        showDirs: false
                        sortField: FolderListModel.Time
                        sortReversed: true
                        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.bmp", "*.webp", "*.tif", "*.tiff"]
                        onCountChanged: homeGalleryPopup.rebuildMediaList()
                    }

                    FolderListModel {
                        id: appPhotoModel
                        folder: (homeGalleryPopup.appPhotoDir.length > 0 && homeGalleryPopup.appPhotoDir !== homeGalleryPopup.payloadPhotoDir)
                            ? ("file://" + homeGalleryPopup.appPhotoDir) : ""
                        showDirs: false
                        sortField: FolderListModel.Time
                        sortReversed: true
                        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.bmp", "*.webp", "*.tif", "*.tiff"]
                        onCountChanged: homeGalleryPopup.rebuildMediaList()
                    }

                    FolderListModel {
                        id: appVideoModel
                        folder: homeGalleryPopup.videoDir.length > 0 ? ("file://" + homeGalleryPopup.videoDir) : ""
                        showDirs: false
                        sortField: FolderListModel.Time
                        sortReversed: true
                        nameFilters: ["*.mp4", "*.mkv", "*.avi", "*.mov", "*.ts"]
                        onCountChanged: homeGalleryPopup.rebuildMediaList()
                    }

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: qsTr("Media Gallery")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 12
                                font.bold: true
                                Layout.fillWidth: true
                            }

                            Text {
                                text: qsTr("Open Folder")
                                color: CompanyTheme.primary
                                font.pointSize: 8.5
                                font.bold: true
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (homeGalleryPopup.activeDir.length > 0) {
                                            Qt.openUrlExternally("file://" + homeGalleryPopup.activeDir)
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    { key: "all", label: qsTr("Recent") },
                                    { key: "photos", label: qsTr("Photos") },
                                    { key: "videos", label: qsTr("Videos") }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool active: homeGalleryPopup.mediaFilter === modelData.key
                                    Layout.fillWidth: true
                                    height: 28
                                    radius: 6
                                    color: active ? root._accent : CompanyTheme.bgInput
                                    border.color: active ? root._accent : CompanyTheme.borderCard
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.active ? "#FFFFFF" : CompanyTheme.textSecondary
                                        font.pointSize: 8.5
                                        font.bold: true
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: homeGalleryPopup.mediaFilter = modelData.key
                                    }
                                }
                            }
                        }

                        GridView {
                            id: galleryGrid
                            Layout.fillWidth: true
                            Layout.preferredHeight: homeGalleryPopup.mergedMediaItems.length > 0 ? 250 : 0
                            visible: homeGalleryPopup.mergedMediaItems.length > 0
                            clip: true
                            cellWidth: 136
                            cellHeight: 112
                            model: homeGalleryPopup.mergedMediaItems

                            delegate: Item {
                                required property var modelData
                                width: galleryGrid.cellWidth
                                height: galleryGrid.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: 6
                                    color: CompanyTheme.bgCardSecondary
                                    border.color: mediaItemMouse.containsMouse ? root._accent : CompanyTheme.borderCard
                                    border.width: 1
                                    clip: true

                                    Image {
                                        visible: !modelData.isVideo
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: mediaCaption.top
                                        source: !modelData.isVideo ? modelData.fileUrl : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }

                                    Text {
                                        visible: modelData.isVideo
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: -10
                                        text: "▶"
                                        color: "#FFFFFF"
                                        font.pointSize: 18
                                    }

                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 4
                                        radius: 4
                                        width: badgeTxt.implicitWidth + 8
                                        height: 15
                                        color: Qt.rgba(0.05, 0.08, 0.14, 0.85)
                                        Text {
                                            id: badgeTxt
                                            anchors.centerIn: parent
                                            text: modelData.sourceLabel
                                            color: modelData.isVideo ? "#38BDF8" : "#4ADE80"
                                            font.pointSize: 6.5
                                            font.bold: true
                                        }
                                    }

                                    Rectangle {
                                        id: mediaCaption
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 22
                                        color: Qt.rgba(0.05, 0.08, 0.12, 0.9)

                                        Text {
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            text: modelData.fileName
                                            color: "#E2E8F0"
                                            font.pointSize: 7.5
                                            elide: Text.ElideMiddle
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }

                                    MouseArea {
                                        id: mediaItemMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Qt.openUrlExternally(modelData.fileUrl)
                                    }
                                }
                            }
                        }

                        Text {
                            visible: homeGalleryPopup.mergedMediaItems.length === 0
                            text: homeGalleryPopup.mediaFilter === "videos"
                                ? qsTr("No recorded videos found in %1").arg(homeGalleryPopup.videoDir || "--")
                                : qsTr("No recent photos or videos captured yet.")
                            color: CompanyTheme.textMuted
                            font.pointSize: 9
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            Layout.bottomMargin: 8
                        }
                    }
                }
            }

            // -1. AI Chatbot Icon
            Rectangle {
                id: homeAiChatBtn
                width: 40
                height: 40
                radius: 20
                color: homeAiChatPopup.opened || homeAiChatMouse.containsMouse
                    ? Qt.rgba(0.14, 0.16, 0.20, 0.94)
                    : Qt.rgba(0.08, 0.09, 0.11, 0.78)
                border.color: homeAiChatPopup.opened || homeAiChatMouse.containsMouse
                    ? root._accent
                    : Qt.rgba(1, 1, 1, 0.18)
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#FFFFFF"
                        ctx.fillStyle = "#FFFFFF"
                        ctx.lineWidth = 1.6
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        // Main 4-point AI sparkle
                        ctx.beginPath()
                        ctx.moveTo(9, 2.5)
                        ctx.quadraticCurveTo(9.4, 8.6, 15.5, 9)
                        ctx.quadraticCurveTo(9.4, 9.4, 9, 15.5)
                        ctx.quadraticCurveTo(8.6, 9.4, 2.5, 9)
                        ctx.quadraticCurveTo(8.6, 8.6, 9, 2.5)
                        ctx.closePath()
                        ctx.stroke()
                        // Small secondary sparkle
                        ctx.beginPath()
                        ctx.moveTo(16, 12.5)
                        ctx.quadraticCurveTo(16.2, 15.2, 18.8, 15.5)
                        ctx.quadraticCurveTo(16.2, 15.8, 16, 18.5)
                        ctx.quadraticCurveTo(15.8, 15.8, 13.2, 15.5)
                        ctx.quadraticCurveTo(15.8, 15.2, 16, 12.5)
                        ctx.closePath()
                        ctx.fill()
                    }
                }

                MouseArea {
                    id: homeAiChatMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (homeAiChatPopup.opened) {
                            homeAiChatPopup.close()
                        } else {
                            homeAiChatPopup.open()
                        }
                    }
                }

                Popup {
                    id: homeAiChatPopup
                    x: parent.width - width
                    y: parent.height + 8
                    width: 400
                    padding: 16
                    modal: false
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("IZI AI Assistant")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 11.5
                                font.bold: true
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("Clear")
                                color: CompanyTheme.textMuted
                                font.pointSize: 8.5
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        heroContainer.chatMessages = [
                                            {
                                                sender: "ai",
                                                text: qsTr("Chat cleared. Ask me about weather, airspace zones, nearby aircraft, or pre-flight readiness.")
                                            }
                                        ]
                                    }
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    qsTr("Drone status"),
                                    qsTr("How is the weather?"),
                                    qsTr("Aircraft nearby?"),
                                    qsTr("Flight history"),
                                    qsTr("Battery drain?"),
                                    qsTr("Mission report"),
                                    qsTr("FC error help"),
                                    qsTr("Is my mission ready?")
                                ]
                                delegate: Rectangle {
                                    required property string modelData
                                    implicitWidth: chipTxt.implicitWidth + 14
                                    implicitHeight: 24
                                    radius: 12
                                    color: chipMouse.containsMouse ? CompanyTheme.bgCardElevated : CompanyTheme.bgInput
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1

                                    Text {
                                        id: chipTxt
                                        anchors.centerIn: parent
                                        text: modelData
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }

                                    MouseArea {
                                        id: chipMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: heroContainer.sendChatMessage(modelData)
                                    }
                                }
                            }
                        }

                        ScrollView {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 220
                            clip: true
                            contentWidth: availableWidth

                            ColumnLayout {
                                width: parent.width
                                spacing: 8

                                Repeater {
                                    model: heroContainer.chatMessages
                                    delegate: Item {
                                        required property var modelData
                                        readonly property bool isUser: modelData.sender === "user"
                                        Layout.fillWidth: true
                                        implicitHeight: msgBubble.implicitHeight

                                        Rectangle {
                                            id: msgBubble
                                            anchors.right: parent.isUser ? parent.right : undefined
                                            anchors.left: parent.isUser ? undefined : parent.left
                                            width: Math.min(parent.width * 0.86, msgTxt.implicitWidth + 18)
                                            implicitHeight: msgTxt.implicitHeight + 14
                                            radius: 8
                                            color: parent.isUser ? root._accent : CompanyTheme.bgCardSecondary
                                            border.color: parent.isUser ? root._accent : CompanyTheme.borderCard
                                            border.width: 1

                                            Text {
                                                id: msgTxt
                                                anchors.fill: parent
                                                anchors.margins: 7
                                                text: modelData.text
                                                color: parent.parent.isUser ? "#FFFFFF" : CompanyTheme.textPrimary
                                                font.pointSize: 8.5
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            TextField {
                                id: aiChatInput
                                Layout.fillWidth: true
                                placeholderText: qsTr("Ask about weather, traffic, airspace…")
                                placeholderTextColor: CompanyTheme.textMuted
                                color: CompanyTheme.textPrimary
                                font.pointSize: 9
                                background: Rectangle {
                                    color: CompanyTheme.bgInput
                                    radius: CompanyTheme.radiusSm
                                    border.color: aiChatInput.activeFocus ? root._accent : CompanyTheme.borderCard
                                    border.width: 1
                                }
                                onAccepted: {
                                    if (text.trim().length > 0) {
                                        heroContainer.sendChatMessage(text)
                                        text = ""
                                    }
                                }
                            }

                            CompanyButton {
                                text: qsTr("Send")
                                isPrimary: true
                                onClicked: {
                                    if (aiChatInput.text.trim().length > 0) {
                                        heroContainer.sendChatMessage(aiChatInput.text)
                                        aiChatInput.text = ""
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 0. Weather Icon
            Rectangle {
                id: homeWeatherBtn
                width: 40
                height: 40
                radius: 20
                color: homeWeatherPopup.opened || homeWeatherMouse.containsMouse
                    ? Qt.rgba(0.14, 0.16, 0.20, 0.94)
                    : Qt.rgba(0.08, 0.09, 0.11, 0.78)
                border.color: homeWeatherPopup.opened || homeWeatherMouse.containsMouse
                    ? root._accent
                    : Qt.rgba(1, 1, 1, 0.18)
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#FFFFFF"
                        ctx.lineWidth = 1.7
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        // Sun rays & arc
                        ctx.beginPath()
                        ctx.arc(8, 7.5, 3, Math.PI * 0.75, Math.PI * 2.0)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(8, 2.2); ctx.lineTo(8, 3.2)
                        ctx.moveTo(3.2, 7.5); ctx.lineTo(4.2, 7.5)
                        ctx.moveTo(4.5, 4.0); ctx.lineTo(5.3, 4.8)
                        ctx.moveTo(11.5, 4.0); ctx.lineTo(10.7, 4.8)
                        ctx.stroke()
                        // Cloud
                        ctx.beginPath()
                        ctx.moveTo(7, 16)
                        ctx.lineTo(15.2, 16)
                        ctx.arc(15.2, 13.4, 2.6, Math.PI * 0.5, -Math.PI * 0.5, true)
                        ctx.arc(11.8, 11.2, 3.4, 0, Math.PI, true)
                        ctx.arc(7, 13.4, 2.6, -Math.PI * 0.5, Math.PI * 0.5, true)
                        ctx.closePath()
                        ctx.stroke()
                    }
                }

                Rectangle {
                    visible: WeatherData.advisorySeverity !== "none"
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -1
                    anchors.rightMargin: -1
                    width: 11
                    height: 11
                    radius: 5.5
                    color: WeatherData.advisorySeverity === "critical" ? "#EF4444" : "#F59E0B"
                    border.color: "#0F172A"
                    border.width: 1.5
                }

                MouseArea {
                    id: homeWeatherMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (homeWeatherPopup.opened) {
                            homeWeatherPopup.close()
                        } else {
                            if (!WeatherData.hasData && !WeatherData.loading) {
                                WeatherData.refresh()
                            }
                            homeWeatherPopup.open()
                        }
                    }
                }

                Popup {
                    id: homeWeatherPopup
                    x: parent.width - width
                    y: parent.height + 8
                    width: 300
                    padding: 16
                    modal: false
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Current Weather")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 12
                                font.bold: true
                                Layout.fillWidth: true
                            }
                            Text {
                                text: WeatherData.loading ? qsTr("Updating…") : qsTr("Refresh")
                                color: CompanyTheme.primary
                                font.pointSize: 9
                                font.bold: true
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: !WeatherData.loading
                                    onClicked: WeatherData.refresh()
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: CompanyTheme.borderCard
                        }

                        Rectangle {
                            visible: WeatherData.advisorySeverity !== "none"
                            Layout.fillWidth: true
                            implicitHeight: wxAdvisoryText.implicitHeight + 14
                            radius: 6
                            color: WeatherData.advisorySeverity === "critical"
                                ? Qt.rgba(0.937, 0.267, 0.267, 0.16)
                                : Qt.rgba(0.961, 0.620, 0.043, 0.16)
                            border.color: WeatherData.advisorySeverity === "critical" ? "#EF4444" : "#F59E0B"
                            border.width: 1

                            Text {
                                id: wxAdvisoryText
                                anchors.fill: parent
                                anchors.margins: 7
                                text: WeatherData.advisoryMessage
                                color: WeatherData.advisorySeverity === "critical" ? "#FCA5A5" : "#FDE68A"
                                font.pointSize: 8.5
                                font.bold: true
                                wrapMode: Text.WordWrap
                            }
                        }

                        Text {
                            visible: WeatherData.errorMessage.length > 0
                            text: WeatherData.errorMessage
                            color: CompanyTheme.danger
                            font.pointSize: 9
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: WeatherData.location || qsTr("Detecting location…")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 9
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: WeatherData.condition || (WeatherData.loading ? qsTr("Loading…") : "--")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: 11
                                    font.bold: true
                                }
                            }

                            Text {
                                text: WeatherData.temperature
                                color: CompanyTheme.primary
                                font.pointSize: 20
                                font.bold: true
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 12
                            rowSpacing: 8

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: qsTr("Wind"); color: CompanyTheme.textMuted; font.pointSize: 8 }
                                Text { text: WeatherData.wind; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: qsTr("Feels Like"); color: CompanyTheme.textMuted; font.pointSize: 8 }
                                Text { text: WeatherData.feelsLike; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: qsTr("Humidity"); color: CompanyTheme.textMuted; font.pointSize: 8 }
                                Text { text: WeatherData.humidity; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: qsTr("Cloud Cover"); color: CompanyTheme.textMuted; font.pointSize: 8 }
                                Text { text: WeatherData.cloudCover; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true }
                            }
                        }
                    }
                }
            }

            // 1. Feedback Icon
            Rectangle {
                id: homeFeedbackBtn
                width: 40
                height: 40
                radius: 20
                color: homeFeedbackPopup.opened || homeFeedbackMouse.containsMouse
                    ? Qt.rgba(0.14, 0.16, 0.20, 0.94)
                    : Qt.rgba(0.08, 0.09, 0.11, 0.78)
                border.color: homeFeedbackPopup.opened || homeFeedbackMouse.containsMouse
                    ? root._accent
                    : Qt.rgba(1, 1, 1, 0.18)
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#FFFFFF"
                        ctx.lineWidth = 1.8
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        ctx.moveTo(17, 13)
                        ctx.lineTo(7, 13)
                        ctx.lineTo(3, 17)
                        ctx.lineTo(3, 5)
                        ctx.arcTo(3, 3, 5, 3, 2)
                        ctx.lineTo(17, 3)
                        ctx.arcTo(19, 3, 19, 5, 2)
                        ctx.lineTo(19, 11)
                        ctx.arcTo(19, 13, 17, 13, 2)
                        ctx.stroke()
                    }
                }

                MouseArea {
                    id: homeFeedbackMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (homeFeedbackPopup.opened) {
                            homeFeedbackPopup.close()
                        } else {
                            heroContainer.feedbackStatus = ""
                            homeFeedbackPopup.open()
                        }
                    }
                }

                Popup {
                    id: homeFeedbackPopup
                    x: parent.width - width
                    y: parent.height + 8
                    width: 330
                    padding: 16
                    modal: false
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 10

                        Text {
                            text: qsTr("Send Feedback")
                            color: CompanyTheme.textPrimary
                            font.pointSize: 12
                            font.bold: true
                        }

                        ComboBox {
                            id: fbCategoryCombo
                            Layout.fillWidth: true
                            model: [
                                { text: qsTr("General"), value: "general" },
                                { text: qsTr("Bug Report"), value: "bug" },
                                { text: qsTr("Feature Request"), value: "feature" },
                                { text: qsTr("Flight Issue"), value: "flight" }
                            ]
                            textRole: "text"
                        }

                        TextField {
                            id: fbSubjectField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Subject")
                            placeholderTextColor: CompanyTheme.textMuted
                            color: CompanyTheme.textPrimary
                            font.pointSize: 9.5
                            selectByMouse: true
                            background: Rectangle {
                                color: CompanyTheme.bgInput
                                radius: 6
                                border.color: fbSubjectField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                                border.width: 1
                            }
                        }

                        TextArea {
                            id: fbMessageField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 84
                            placeholderText: qsTr("Describe your feedback for the admin team…")
                            placeholderTextColor: CompanyTheme.textMuted
                            color: CompanyTheme.textPrimary
                            font.pointSize: 9.5
                            wrapMode: TextEdit.Wrap
                            selectByMouse: true
                            background: Rectangle {
                                color: CompanyTheme.bgInput
                                radius: 6
                                border.color: fbMessageField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                                border.width: 1
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: heroContainer.feedbackStatus.length > 0
                            text: heroContainer.feedbackStatus
                            color: heroContainer.feedbackError ? CompanyTheme.danger : CompanyTheme.primary
                            font.pointSize: 9
                            wrapMode: Text.WordWrap
                        }

                        Button {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            enabled: !heroContainer.feedbackSending
                            text: heroContainer.feedbackSending ? qsTr("Sending…") : qsTr("Send Feedback")
                            onClicked: {
                                var cat = fbCategoryCombo.model[fbCategoryCombo.currentIndex].value
                                heroContainer.sendFeedback(cat, fbSubjectField.text, fbMessageField.text)
                            }
                            background: Rectangle {
                                radius: 6
                                color: parent.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary
                            }
                            contentItem: Text {
                                text: parent.text
                                color: "#0B1118"
                                font.pointSize: 9.5
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }
            }

            // 2. Notification Icon
            Rectangle {
                id: homeNotificationBtn
                width: 40
                height: 40
                radius: 20
                color: homeNotificationPopup.opened || homeNotificationMouse.containsMouse
                    ? Qt.rgba(0.14, 0.16, 0.20, 0.94)
                    : Qt.rgba(0.08, 0.09, 0.11, 0.78)
                border.color: homeNotificationPopup.opened || homeNotificationMouse.containsMouse
                    ? root._accent
                    : Qt.rgba(1, 1, 1, 0.18)
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#FFFFFF"
                        ctx.lineWidth = 1.8
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        ctx.moveTo(15, 7)
                        ctx.bezierCurveTo(15, 4.2, 12.8, 2, 10, 2)
                        ctx.bezierCurveTo(7.2, 2, 5, 4.2, 5, 7)
                        ctx.bezierCurveTo(5, 12.5, 2.5, 14.5, 2.5, 14.5)
                        ctx.lineTo(17.5, 14.5)
                        ctx.bezierCurveTo(17.5, 14.5, 15, 12.5, 15, 7)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.arc(10, 17, 1.5, 0, Math.PI)
                        ctx.stroke()
                    }
                }

                Rectangle {
                    visible: heroContainer.unreadCount > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -2
                    anchors.rightMargin: -2
                    width: 18
                    height: 18
                    radius: 9
                    color: CompanyTheme.danger

                    Text {
                        anchors.centerIn: parent
                        text: heroContainer.unreadCount > 9 ? "9+" : String(heroContainer.unreadCount)
                        color: "#FFFFFF"
                        font.pointSize: 8
                        font.bold: true
                    }
                }

                MouseArea {
                    id: homeNotificationMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (homeNotificationPopup.opened) {
                            homeNotificationPopup.close()
                        } else {
                            heroContainer.fetchNotifications()
                            homeNotificationPopup.open()
                        }
                    }
                }

                Popup {
                    id: homeNotificationPopup
                    x: parent.width - width
                    y: parent.height + 8
                    width: 340
                    padding: 16
                    modal: false
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Notifications")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 12
                                font.bold: true
                                Layout.fillWidth: true
                            }
                            Button {
                                flat: true
                                visible: heroContainer.unreadCount > 0
                                text: qsTr("Mark read")
                                onClicked: heroContainer.markNotificationsRead()
                                contentItem: Text {
                                    text: parent.text
                                    color: CompanyTheme.primary
                                    font.pointSize: 9
                                    font.bold: true
                                }
                            }
                        }

                        ScrollView {
                            Layout.fillWidth: true
                            Layout.preferredHeight: heroContainer.notificationsList.length > 0 ? Math.min(280, notifColumn.implicitHeight + 8) : 0
                            visible: heroContainer.notificationsList.length > 0
                            contentWidth: availableWidth
                            clip: true

                            ColumnLayout {
                                id: notifColumn
                                width: 308
                                spacing: 8

                                Repeater {
                                    model: heroContainer.notificationsList

                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: notifCol.implicitHeight + 16
                                        radius: 6
                                        color: modelData.unread ? CompanyTheme.bgCardElevated : CompanyTheme.bgInput
                                        border.color: modelData.unread ? CompanyTheme.primary : CompanyTheme.borderCard
                                        border.width: 1

                                        ColumnLayout {
                                            id: notifCol
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 3

                                            Text {
                                                text: modelData.title || ""
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: 9.5
                                                font.bold: true
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                visible: (modelData.message || "").length > 0
                                                text: modelData.message || ""
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: 9
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: modelData.sender || ""
                                                color: CompanyTheme.textMuted
                                                font.pointSize: 8
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: heroContainer.notificationsList.length === 0
                            text: qsTr("No notifications yet.")
                            color: CompanyTheme.textMuted
                            font.pointSize: 9.5
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }
            }

            // 3. Operator Profile Icon
            Rectangle {
                id: homeProfileBtn
                width: 40
                height: 40
                radius: 20
                color: homeProfilePopup.opened || homeProfileMouse.containsMouse
                    ? Qt.rgba(0.14, 0.16, 0.20, 0.94)
                    : Qt.rgba(0.08, 0.09, 0.11, 0.78)
                border.color: homeProfilePopup.opened || homeProfileMouse.containsMouse
                    ? root._accent
                    : Qt.rgba(1, 1, 1, 0.18)
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#FFFFFF"
                    ctx.lineWidth = 1.8
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    ctx.arc(10, 6.5, 3.2, 0, Math.PI * 2)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(3.5, 17.5)
                    ctx.bezierCurveTo(3.5, 13.5, 6.5, 12, 10, 12)
                    ctx.bezierCurveTo(13.5, 12, 16.5, 13.5, 16.5, 17.5)
                    ctx.stroke()
                }
            }

                MouseArea {
                    id: homeProfileMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (homeProfilePopup.opened) {
                            homeProfilePopup.close()
                        } else {
                            FleetSession.refreshProfile()
                            homeProfilePopup.open()
                        }
                    }
                }

                Popup {
                    id: homeProfilePopup
                    x: parent.width - width
                    y: parent.height + 8
                    width: 370
                    padding: 18
                    modal: false
                    focus: true
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                    property string certFeedback: ""
                    property bool certError: false
                    property bool certSaving: false
                    property var rpcDraftList: []
                    readonly property bool isVerifiedPilot: FleetSession.user && FleetSession.user.certificationStatus === "verified"
                    readonly property string editReqStatus: (FleetSession.user && FleetSession.user.editRequestStatus) ? FleetSession.user.editRequestStatus : "none"
                    readonly property bool canEditRegistration: !isVerifiedPilot || editReqStatus === "approved"

                    function addRpcToDraft(val) {
                        var trimmed = (val || "").trim()
                        if (trimmed.length === 0) return
                        var next = rpcDraftList.slice()
                        if (next.indexOf(trimmed) < 0) {
                            next.push(trimmed)
                            rpcDraftList = next
                        }
                    }

                    onOpened: {
                        certFeedback = ""
                        certError = false
                        if (FleetSession.user && Array.isArray(FleetSession.user.rpcNumbers) && FleetSession.user.rpcNumbers.length > 0) {
                            rpcDraftList = FleetSession.user.rpcNumbers.slice()
                        } else if (FleetSession.user && FleetSession.user.rpcNumber) {
                            rpcDraftList = [FleetSession.user.rpcNumber]
                        } else {
                            rpcDraftList = []
                        }
                        rpcInputField.text = ""
                        uinInputField.text = (FleetSession.user && FleetSession.user.uinNumber) ? FleetSession.user.uinNumber : ""
                    }

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        radius: CompanyTheme.radiusMd
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                    }

                    contentItem: ColumnLayout {
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                width: 40
                                height: 40
                                radius: 20
                                color: CompanyTheme.primaryDim
                                border.color: CompanyTheme.primary
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: {
                                        var name = FleetSession.user && FleetSession.user.username ? FleetSession.user.username : "?"
                                        return name.slice(0, 2).toUpperCase()
                                    }
                                    color: CompanyTheme.primary
                                    font.pointSize: 12
                                    font.bold: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: FleetSession.user ? FleetSession.user.username : qsTr("Operator")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: 12
                                    font.bold: true
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: FleetSession.user ? FleetSession.user.email : ""
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 9.5
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: CompanyTheme.borderSubtle
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 8
                            columnSpacing: 12

                            Text { text: qsTr("Role"); color: CompanyTheme.textMuted; font.pointSize: 9 }
                            Text {
                                text: FleetSession.user && FleetSession.user.role === "admin" ? qsTr("Administrator") : qsTr("Operator")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 9.5
                                font.bold: true
                                horizontalAlignment: Text.AlignRight
                                Layout.fillWidth: true
                            }

                            Text { text: qsTr("Status"); color: CompanyTheme.textMuted; font.pointSize: 9 }
                            Text {
                                text: FleetSession.user && FleetSession.user.status === "suspended" ? qsTr("Suspended") : qsTr("Active")
                                color: FleetSession.user && FleetSession.user.status === "suspended" ? CompanyTheme.danger : CompanyTheme.primary
                                font.pointSize: 9.5
                                font.bold: true
                                horizontalAlignment: Text.AlignRight
                                Layout.fillWidth: true
                            }

                            Text { text: qsTr("Total Flight Hours"); color: CompanyTheme.textMuted; font.pointSize: 9 }
                            Text {
                                text: {
                                    var hrs = (FleetSession.user && FleetSession.user.totalFlightHours !== undefined)
                                        ? Number(FleetSession.user.totalFlightHours) : 0
                                    return hrs.toFixed(1) + " hrs"
                                }
                                color: "#38BDF8"
                                font.pointSize: 9.5
                                font.bold: true
                                horizontalAlignment: Text.AlignRight
                                Layout.fillWidth: true
                            }

                            Text { text: qsTr("User ID"); color: CompanyTheme.textMuted; font.pointSize: 9 }
                            Text {
                                text: FleetSession.user && FleetSession.user.id ? FleetSession.user.id : "—"
                                color: CompanyTheme.textSecondary
                                font.pointSize: 8.5
                                elide: Text.ElideMiddle
                                horizontalAlignment: Text.AlignRight
                                Layout.fillWidth: true
                            }

                            Text { text: qsTr("Pilot Status"); color: CompanyTheme.textMuted; font.pointSize: 9 }
                            Rectangle {
                                readonly property string cStatus: (FleetSession.user && FleetSession.user.certificationStatus) ? FleetSession.user.certificationStatus : "unverified"
                                Layout.alignment: Qt.AlignRight
                                implicitWidth: certBadgeTxt.implicitWidth + 14
                                implicitHeight: 20
                                radius: 10
                                color: {
                                    if (cStatus === "verified") return Qt.rgba(0.133, 0.773, 0.369, 0.18)
                                    if (cStatus === "pending") return Qt.rgba(0.961, 0.620, 0.043, 0.18)
                                    if (cStatus === "rejected") return Qt.rgba(0.937, 0.267, 0.267, 0.18)
                                    return CompanyTheme.bgInput
                                }
                                border.color: {
                                    if (cStatus === "verified") return "#22C55E"
                                    if (cStatus === "pending") return "#F59E0B"
                                    if (cStatus === "rejected") return "#EF4444"
                                    return CompanyTheme.borderCard
                                }
                                border.width: 1

                                Text {
                                    id: certBadgeTxt
                                    anchors.centerIn: parent
                                    text: {
                                        if (parent.cStatus === "verified") return qsTr("✓ Certified Pilot")
                                        if (parent.cStatus === "pending") return qsTr("Pending Verification")
                                        if (parent.cStatus === "rejected") return qsTr("Rejected")
                                        return qsTr("Unverified")
                                    }
                                    color: {
                                        if (parent.cStatus === "verified") return "#4ADE80"
                                        if (parent.cStatus === "pending") return "#FBBF24"
                                        if (parent.cStatus === "rejected") return "#F87171"
                                        return CompanyTheme.textSecondary
                                    }
                                    font.pointSize: 8
                                    font.bold: true
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: CompanyTheme.borderSubtle
                        }

                        // Read-only view once verified by Admin (until edit request is approved)
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: verifiedCol.implicitHeight + 20
                            radius: 8
                            color: "#131D31"
                            border.color: homeProfilePopup.editReqStatus === "pending" ? "#F59E0B" : "#223047"
                            border.width: 1
                            visible: !homeProfilePopup.canEditRegistration

                            ColumnLayout {
                                id: verifiedCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: qsTr("Verified Pilot & Drone Details")
                                        color: "#F8FAFC"
                                        font.pointSize: 9.5
                                        font.bold: true
                                        Layout.fillWidth: true
                                    }

                                    CompanyButton {
                                        visible: homeProfilePopup.editReqStatus !== "pending"
                                        text: homeProfilePopup.certSaving ? qsTr("Sending…") : qsTr("Edit")
                                        isOutline: true
                                        enabled: !homeProfilePopup.certSaving
                                        onClicked: {
                                            homeProfilePopup.certSaving = true
                                            homeProfilePopup.certFeedback = ""
                                            FleetSession.requestCertificationEdit(function(ok, msg) {
                                                homeProfilePopup.certSaving = false
                                                homeProfilePopup.certError = !ok
                                                homeProfilePopup.certFeedback = msg
                                            })
                                        }
                                    }
                                }

                                Text {
                                    text: {
                                        var list = (FleetSession.user && Array.isArray(FleetSession.user.rpcNumbers) && FleetSession.user.rpcNumbers.length > 0)
                                            ? FleetSession.user.rpcNumbers
                                            : ((FleetSession.user && FleetSession.user.rpcNumber) ? [FleetSession.user.rpcNumber] : [])
                                        return qsTr("RPC No.: %1").arg(list.length > 0 ? list.join(", ") : "—")
                                    }
                                    color: "#4ADE80"
                                    font.pointSize: 9
                                    font.bold: true
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: FleetSession.user && FleetSession.user.uinNumber && FleetSession.user.uinNumber.length > 0
                                    text: qsTr("Drone UIN: %1").arg(FleetSession.user ? (FleetSession.user.uinNumber || "") : "")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: 9
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: homeProfilePopup.editReqStatus === "pending"
                                    text: qsTr("⏳ Edit request pending administrator approval.")
                                    color: "#FBBF24"
                                    font.pointSize: 8.5
                                    font.bold: true
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: homeProfilePopup.editReqStatus === "denied"
                                    text: qsTr("Edit request was denied by administrator.")
                                    color: CompanyTheme.danger
                                    font.pointSize: 8.5
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: homeProfilePopup.certFeedback.length > 0 && !homeProfilePopup.canEditRegistration
                                    text: homeProfilePopup.certFeedback
                                    color: homeProfilePopup.certError ? CompanyTheme.danger : "#4ADE80"
                                    font.pointSize: 8.5
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        // Editable form when unverified/pending/rejected OR when admin approved edit request
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: homeProfilePopup.canEditRegistration

                            Text {
                                text: qsTr("Pilot & Drone Registration")
                                color: CompanyTheme.textPrimary
                                font.pointSize: 9.5
                                font.bold: true
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                visible: homeProfilePopup.rpcDraftList.length > 0

                                Repeater {
                                    model: homeProfilePopup.rpcDraftList
                                    delegate: Rectangle {
                                        required property string modelData
                                        required property int index
                                        implicitWidth: rpcChipRow.implicitWidth + 12
                                        implicitHeight: 22
                                        radius: 11
                                        color: CompanyTheme.bgInput
                                        border.color: root._accent
                                        border.width: 1

                                        RowLayout {
                                            id: rpcChipRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                text: modelData
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: 8
                                                font.bold: true
                                            }
                                            Text {
                                                text: "✕"
                                                color: CompanyTheme.textMuted
                                                font.pointSize: 8
                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        var next = homeProfilePopup.rpcDraftList.slice()
                                                        next.splice(index, 1)
                                                        homeProfilePopup.rpcDraftList = next
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                TextField {
                                    id: rpcInputField
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("RPC Number * (Mandatory)")
                                    placeholderTextColor: CompanyTheme.textMuted
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: 9
                                    selectByMouse: true
                                    background: Rectangle {
                                        color: CompanyTheme.bgInput
                                        radius: 6
                                        border.color: rpcInputField.activeFocus ? root._accent : CompanyTheme.borderCard
                                        border.width: 1
                                    }
                                    onAccepted: {
                                        homeProfilePopup.addRpcToDraft(text)
                                        text = ""
                                    }
                                }

                                CompanyButton {
                                    text: qsTr("+ Add")
                                    isOutline: true
                                    onClicked: {
                                        homeProfilePopup.addRpcToDraft(rpcInputField.text)
                                        rpcInputField.text = ""
                                    }
                                }
                            }

                            TextField {
                                id: uinInputField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Drone UIN Number (Optional)")
                                placeholderTextColor: CompanyTheme.textMuted
                                color: CompanyTheme.textPrimary
                                font.pointSize: 9
                                selectByMouse: true
                                background: Rectangle {
                                    color: CompanyTheme.bgInput
                                    radius: 6
                                    border.color: uinInputField.activeFocus ? root._accent : CompanyTheme.borderCard
                                    border.width: 1
                                }
                            }

                            Text {
                                visible: homeProfilePopup.certFeedback.length > 0
                                text: homeProfilePopup.certFeedback
                                color: homeProfilePopup.certError ? CompanyTheme.danger : "#4ADE80"
                                font.pointSize: 8.5
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            CompanyButton {
                                Layout.fillWidth: true
                                text: homeProfilePopup.certSaving ? qsTr("Saving…") : qsTr("Save RPC & UIN")
                                isPrimary: true
                                enabled: !homeProfilePopup.certSaving
                                onClicked: {
                                    homeProfilePopup.addRpcToDraft(rpcInputField.text)
                                    rpcInputField.text = ""
                                    if (homeProfilePopup.rpcDraftList.length === 0) {
                                        homeProfilePopup.certError = true
                                        homeProfilePopup.certFeedback = qsTr("RPC number is mandatory. Enter at least one RPC number.")
                                        return
                                    }
                                    homeProfilePopup.certSaving = true
                                    homeProfilePopup.certFeedback = ""
                                    FleetSession.updateCertification(homeProfilePopup.rpcDraftList, uinInputField.text, function(ok, msg) {
                                        homeProfilePopup.certSaving = false
                                        homeProfilePopup.certError = !ok
                                        homeProfilePopup.certFeedback = msg
                                    })
                                }
                            }
                        }

                        Button {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            text: qsTr("Sign Out")
                            onClicked: {
                                homeProfilePopup.close()
                                FleetSession.logout()
                            }
                            background: Rectangle {
                                radius: 6
                                color: parent.hovered ? CompanyTheme.dangerDim : "transparent"
                                border.color: CompanyTheme.danger
                                border.width: 1
                            }
                            contentItem: Text {
                                text: parent.text
                                color: CompanyTheme.danger
                                font.pointSize: 9.5
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }
            }
        }

    }

    // ------------------------------------------------------------------------
    // 6. BOTTOM TELEMETRY STRIP
    // ------------------------------------------------------------------------
    Rectangle {
        id: bottomTelemetryStrip
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: 50
        color: root._chrome
        z: 20

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: root._panelBorder
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: CompanyTheme.spacingLg
            anchors.rightMargin: CompanyTheme.spacingLg
            spacing: CompanyTheme.spacingLg

            // Vehicle identity
            RowLayout {
                spacing: 10
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    width: 28
                    height: 28
                    radius: 6
                    color: CompanyTheme.tintFaint
                    border.color: root._panelBorder
                    border.width: 1

                    IconVector {
                        anchors.centerIn: parent
                        name: "drone"
                        size: 15
                        color: root._hasVehicle ? CompanyTheme.success : CompanyTheme.textSecondary
                    }
                }

                ColumnLayout {
                    spacing: 1

                    Text {
                        text: {
                            if (root._hasVehicle && root._activeVehicle) {
                                return root._activeVehicle.id ? ("UAS #" + root._activeVehicle.id) : qsTr("VEHICLE CONNECTED")
                            }
                            return qsTr("NO VEHICLE CONNECTED")
                        }
                        color: CompanyTheme.textPrimary
                        font.pointSize: 10
                        font.bold: true
                    }

                    Text {
                        text: {
                            if (root._hasVehicle && root._activeVehicle) {
                                var vType = root._activeVehicle.vehicleTypeString || "UAS"
                                var aType = root._activeVehicle.autopilotTypeName || "Autopilot"
                                return vType + " • " + aType
                            }
                            return qsTr("Awaiting Telemetry Link")
                        }
                        color: CompanyTheme.textSecondary
                        font.pointSize: 8.5
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Telemetry readouts
            Repeater {
                model: [
                    { label: qsTr("Alt"),     icon: "altitude",
                      value: (root._hasVehicle && CompanyTelemetry.altitudeRelativeStr !== "--") ? CompanyTelemetry.altitudeRelativeStr : "-- m" },
                    { label: qsTr("Speed"),   icon: "speedometer",
                      value: (root._hasVehicle && CompanyTelemetry.groundSpeedStr !== "--") ? CompanyTelemetry.groundSpeedStr : "-- m/s" },
                    { label: qsTr("V.Speed"), icon: "vspeed",
                      value: (root._hasVehicle && CompanyTelemetry.climbRateStr !== "--") ? CompanyTelemetry.climbRateStr : "-- m/s" },
                    { label: qsTr("Battery"), icon: "battery",
                      value: (root._hasVehicle && CompanyTelemetry.hasBattery) ? CompanyTelemetry.batteryPercentStr : "--" },
                    { label: qsTr("GPS"),     icon: "gps",
                      value: (root._hasVehicle && CompanyTelemetry.gpsSatellites >= 0) ? String(CompanyTelemetry.gpsSatellites) : "--" },
                    { label: qsTr("RC"),      icon: "signal",
                      value: (root._hasVehicle && CompanyTelemetry.hasRcRSSI) ? CompanyTelemetry.rcRSSIStr : "--" }
                ]

                delegate: RowLayout {
                    id: readout

                    required property var modelData

                    spacing: 6
                    Layout.alignment: Qt.AlignVCenter

                    IconVector {
                        name: readout.modelData.icon
                        size: 14
                        color: CompanyTheme.textSecondary
                    }

                    ColumnLayout {
                        spacing: 0

                        Text {
                            text: readout.modelData.label
                            color: CompanyTheme.textSecondary
                            font.pointSize: 8.5
                        }

                        Text {
                            text: readout.modelData.value
                            color: root._hasVehicle ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
                            font.pointSize: 10.5
                            font.bold: true
                            font.family: CompanyTheme.fontMono
                        }
                    }
                }
            }
        }
    }
}
