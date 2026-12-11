// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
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
