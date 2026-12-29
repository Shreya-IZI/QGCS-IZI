pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import Company.UI

Item {
    id: root

    property string activeSubTab: "TELEMETRY" // "TELEMETRY", "NETWORK", "OFFLINE_MAPS", "MAP_OVERLAYS"
    readonly property bool _isNarrow: width < 900 || ScreenTools.isMobile
    property bool _settingsSavedFeedback: false

    Timer {
        id: savedFeedbackTimer
        interval: 3000
        repeat: false
        onTriggered: root._settingsSavedFeedback = false
    }

    function saveAllSettingsNow() {
        if (root._netSettings && root._netSettings.saveSettings) {
            root._netSettings.saveSettings()
        }
        if (typeof joystickSubTabCol !== "undefined" && joystickSubTabCol._activeJoystick && joystickSubTabCol._activeJoystick.saveAllSettings) {
            joystickSubTabCol._activeJoystick.saveAllSettings()
        }
        if (typeof vioAdapterSettings !== "undefined" && vioAdapterSettings && vioAdapterSettings.sync) {
            vioAdapterSettings.sync()
        }
        root._settingsSavedFeedback = true
        savedFeedbackTimer.restart()
    }

    NumberAnimation {
        id: scrollAnim
        target: tabFlickable
        property: "contentX"
        duration: 200
        easing.type: Easing.OutQuad
    }

    function ensureTabVisible(item) {
        if (!item || typeof tabFlickable === "undefined" || !tabFlickable) return
        var itemLeft = item.x
        var itemRight = item.x + item.width
        var maxContentX = Math.max(0, tabFlickable.contentWidth - tabFlickable.width)
        var targetX = tabFlickable.contentX

        if (itemLeft < tabFlickable.contentX) {
            targetX = Math.max(0, itemLeft - 8)
        } else if (itemRight > tabFlickable.contentX + tabFlickable.width) {
            targetX = Math.min(maxContentX, itemRight - tabFlickable.width + 8)
        }

        if (targetX !== tabFlickable.contentX) {
            scrollAnim.stop()
            scrollAnim.to = targetX
            scrollAnim.start()
        }
    }

    onActiveSubTabChanged: {
        Qt.callLater(function() {
            if (activeSubTab === "TELEMETRY") ensureTabVisible(subTabLoggingBtn)
            else if (activeSubTab === "NETWORK") ensureTabVisible(subTabNetworkBtn)
            else if (activeSubTab === "JOYSTICK") ensureTabVisible(subTabJoystickBtn)
            else if (activeSubTab === "OFFLINE_MAPS") ensureTabVisible(subTabOfflineMapsBtn)
            else if (activeSubTab === "MAP_OVERLAYS") ensureTabVisible(subTabMapOverlaysBtn)
            else if (activeSubTab === "TETHER") ensureTabVisible(subTabTetherBtn)
        })
    }

    readonly property var _mapEngineManager: QGroundControl.mapEngineManager
    // ImportAction enum values: ActionNone = 0, ActionImporting = 1, ActionExporting = 2, ActionDone = 3
    readonly property bool _currentlyImportOrExporting: _mapEngineManager ? (_mapEngineManager.importAction === 1 || _mapEngineManager.importAction === 2) : false

    readonly property bool _hasVehicle:    CompanyTelemetry.hasVehicle
    readonly property bool _logging: {
        if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) return CompanyCsvLogger.loggingActive
        if (typeof companyCsvLogger !== "undefined" && companyCsvLogger) return companyCsvLogger.loggingActive
        return false
    }
    readonly property int  _rateHz: {
        if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) return CompanyCsvLogger.loggingRateHz
        if (typeof companyCsvLogger !== "undefined" && companyCsvLogger) return companyCsvLogger.loggingRateHz
        return 1
    }
    readonly property int  _sampleCount:   CompanyCsvLogger ? CompanyCsvLogger.samplesLogged : 0
    readonly property int  _eventCount:    CompanyCsvLogger ? CompanyCsvLogger.eventsLogged : 0
    readonly property string _fileName:    CompanyCsvLogger ? CompanyCsvLogger.currentLogFileName : ""
    readonly property string _savePath:    CompanyCsvLogger ? CompanyCsvLogger.logSavePath : ""

    // Native QGC Settings References
    readonly property var _autoConnectSettings: QGroundControl.settingsManager ? QGroundControl.settingsManager.autoConnectSettings : null
    readonly property var _mavlinkSettings:     QGroundControl.settingsManager ? QGroundControl.settingsManager.mavlinkSettings : null
    readonly property var _videoSettings:       QGroundControl.settingsManager ? QGroundControl.settingsManager.videoSettings : null
    readonly property var _appSettings:         QGroundControl.settingsManager ? QGroundControl.settingsManager.appSettings : null
    readonly property var _netSettings:         (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) ? CompanyNetworkSettings : (typeof companyNetworkSettings !== "undefined" ? companyNetworkSettings : null)
    // Chandipur build exposes iziVioCameraUi (true when the Gremsy VIO adapter is active); Tethered leaves it undefined
    readonly property bool _isChandipurBuild:   typeof iziVioCameraUi !== "undefined"
    readonly property bool _vioUi:              _isChandipurBuild && iziVioCameraUi === true
    readonly property var _gremsyVio:           (typeof gremsyVio !== "undefined" && gremsyVio) ? gremsyVio : null
    readonly property var _payload:             (typeof CompanyPayloadInterface !== "undefined" && CompanyPayloadInterface) ? CompanyPayloadInterface : (typeof companyPayload !== "undefined" ? companyPayload : null)

    // Read by CustomPlugin at startup (GremsyVioPayloadAdapter::enabledInSettings)
    Settings {
        id: vioAdapterSettings
        category: "Company_GremsyVio"
        property bool enabled: true
    }

    readonly property var _dataOutput:          (typeof CompanyDataOutput !== "undefined" && CompanyDataOutput) ? CompanyDataOutput : (typeof companyDataOutput !== "undefined" ? companyDataOutput : null)

    // True when a saved link of this type/port (and host, for TCP) is currently connected
    function _presetLinkActive(linkType, port, host) {
        var lm = QGroundControl.linkManager
        if (!lm || !lm.linkConfigurations) {
            return false
        }
        var configs = lm.linkConfigurations
        for (var i = 0; i < configs.count; i++) {
            var c = configs.get(i)
            if (!c || c.linkType !== linkType || !c.linkActive) {
                continue
            }
            if (linkType === 1 && c.localPort === port) {
                return true
            }
            if (linkType === 2 && c.port === port && (host === undefined || c.host === host)) {
                return true
            }
        }
        return false
    }

    // Collapsible sections: with "One at a time" on, opening a section closes the others in its tab
    property bool _singleOpen: true

    function _toggleSection(section) {
        if (!section) {
            return
        }
        if (section.expanded) {
            section.expanded = false
            return
        }
        if (_singleOpen && section.parent) {
            var siblings = section.parent.children
            for (var i = 0; i < siblings.length; i++) {
                if (siblings[i] !== section && siblings[i].isSettingsSection) {
                    siblings[i].expanded = false
                }
            }
        }
        section.expanded = true
    }

    component SectionToolbar: RowLayout {
        property string title: ""
        Layout.fillWidth: true
        Layout.bottomMargin: 2
        spacing: 8

        Text {
            text: parent.title
            color: SettingsStyle.textMuted
            font.family: SettingsStyle.fontUi
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            Layout.fillWidth: true
        }

        Text {
            text: qsTr("One at a time")
            color: SettingsStyle.textSecondary
            font.family: SettingsStyle.fontUi
            font.pixelSize: 11
        }

        SettingsSwitch {
            checked: root._singleOpen
            onToggled: root._singleOpen = !root._singleOpen
        }
    }

    // Small uppercase sub-heading inside a section
    component SubHeading: Text {
        color: SettingsStyle.textMuted
        font.family: SettingsStyle.fontUi
        font.pixelSize: 10
        font.weight: Font.Bold
        font.letterSpacing: 0.8
    }

    // Live read-out line for section footers
    component FooterText: Text {
        color: SettingsStyle.textSecondary
        font.family: SettingsStyle.fontMono
        font.pixelSize: 11
    }

    // Labelled on/off row inside a section
    component SwitchRow: Rectangle {
        id: switchRow
        property string label: ""
        property bool checked: false
        signal toggled()
        Layout.fillWidth: true
        implicitHeight: 44
        radius: 8
        color: SettingsStyle.bgInput
        border.width: 1
        border.color: SettingsStyle.border

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            Text {
                text: switchRow.label
                color: SettingsStyle.textPrimary
                font.family: SettingsStyle.fontUi
                font.pixelSize: 12
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            SettingsSwitch {
                checked: switchRow.checked
                onToggled: switchRow.toggled()
            }
        }
    }

    // One-line notice with a coloured left edge (info / warn / error)
    component Notice: Rectangle {
        id: notice
        property string text: ""
        property string kind: "info"
        Layout.fillWidth: true
        implicitHeight: noticeText.implicitHeight + 16
        color: Qt.rgba(1, 1, 1, 0.02)
        radius: 6

        Rectangle {
            width: 2
            height: parent.height
            color: notice.kind === "warn" ? SettingsStyle.statusWarn : (notice.kind === "error" ? SettingsStyle.statusError : SettingsStyle.statusIdle)
        }

        Text {
            id: noticeText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            text: notice.text
            wrapMode: Text.WordWrap
            color: notice.kind === "warn" ? SettingsStyle.statusWarn : (notice.kind === "error" ? SettingsStyle.statusError : SettingsStyle.textSecondary)
            font.family: SettingsStyle.fontUi
            font.pixelSize: 11
        }
    }

    // The stock text field stays white in every theme, which hides the theme's white text
    component BaseStationField: TextField {
        color: SettingsStyle.textPrimary
        selectionColor: SettingsStyle.accent
        selectedTextColor: SettingsStyle.textPrimary
        selectByMouse: true
        background: Rectangle {
            implicitHeight: 36
            radius: SettingsStyle.radiusControl
            color: SettingsStyle.bgInput
            border.width: 1
            border.color: parent.activeFocus ? SettingsStyle.accent : SettingsStyle.borderStrong
        }
    }

    // Outlined chip for one-tap presets
    component PresetChip: Rectangle {
        id: chip
        property string text: ""
        property bool active: false
        signal clicked()
        implicitWidth: chipText.implicitWidth + (active ? 34 : 22)
        implicitHeight: 30
        radius: SettingsStyle.radiusControl
        color: (chipMouse.containsMouse || active) ? SettingsStyle.bgElevated : "transparent"
        border.width: 1
        border.color: SettingsStyle.borderStrong

        Rectangle {
            visible: chip.active
            width: 6
            height: 6
            radius: 3
            color: SettingsStyle.statusOk
            anchors.left: parent.left
            anchors.leftMargin: 11
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: chipText
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: chip.active ? 23 : 11
            text: chip.text
            color: (chipMouse.containsMouse || chip.active) ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
            font.family: SettingsStyle.fontUi
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: SettingsStyle.bgPage
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: CompanyTheme.spacingLg
        spacing: CompanyTheme.spacingMd

        // ================================================================
        // 1. TOP HEADER (FIXED AT TOP)
        // ================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: CompanyTheme.spacingMd

            ColumnLayout {
                spacing: 2
                Layout.fillWidth: true

                Text {
                    text: qsTr("SYSTEM SETTINGS & TELEMETRY")
                    color: SettingsStyle.textPrimary
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: root._isNarrow ? 16 : 19
                    font.weight: Font.Bold
                    font.letterSpacing: 0.4
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // Text {
                //     text: qsTr("Configure telemetry data logging, vehicle comms, dual video streams and tactical data links")
                //     color: CompanyTheme.textSecondary
                //     font.pointSize: CompanyTheme.fontBody
                //     elide: Text.ElideRight
                //     Layout.fillWidth: true
                //     visible: !root._isNarrow
                // }
            }

            // Save Settings Button & Feedback
            Rectangle {
                visible: root._settingsSavedFeedback
                Layout.preferredHeight: 30
                radius: CompanyTheme.radiusSm
                color: Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.14)
                border.color: CompanyTheme.success
                border.width: 1
                implicitWidth: savedLabel.implicitWidth + 18

                Text {
                    id: savedLabel
                    anchors.centerIn: parent
                    text: qsTr("✓ Saved")
                    color: CompanyTheme.success
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }
            }

            CompanyButton {
                text: qsTr("Save")
                isPrimary: true
                onClicked: root.saveAllSettingsNow()
            }

            // High-Visibility Recording / Offline Status Badge
            Rectangle {
                Layout.preferredHeight: 26
                radius: height / 2
                color: "transparent"
                border.color: SettingsStyle.borderStrong
                border.width: 1
                implicitWidth: statusBadgeLayout.implicitWidth + CompanyTheme.spacingMd * 2

                RowLayout {
                    id: statusBadgeLayout
                    anchors.centerIn: parent
                    spacing: 6

                    Rectangle {
                        Layout.preferredWidth: 6
                        Layout.preferredHeight: 6
                        radius: 3
                        color: {
                            if (root.activeSubTab === "OFFLINE_MAPS") {
                                return root._currentlyImportOrExporting ? SettingsStyle.statusWarn : SettingsStyle.statusOk
                            }
                            return root._logging ? SettingsStyle.statusOk : SettingsStyle.statusIdle
                        }
                    }

                    Text {
                        text: {
                            if (root.activeSubTab === "OFFLINE_MAPS") {
                                if (root._currentlyImportOrExporting) return qsTr("IMPORTING TILES (%1%)").arg(root._mapEngineManager ? root._mapEngineManager.actionProgress : 0)
                                return qsTr("OFFLINE CACHE READY")
                            }
                            return root._logging ? qsTr("RECORDING (%1 HZ)").arg(root._rateHz) : qsTr("LOGGING STOPPED")
                        }
                        color: {
                            if (root.activeSubTab === "OFFLINE_MAPS") {
                                return root._currentlyImportOrExporting ? SettingsStyle.statusWarn : SettingsStyle.statusOk
                            }
                            return root._logging ? SettingsStyle.statusOk : SettingsStyle.textSecondary
                        }
                        font.family: SettingsStyle.fontUi
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.5
                    }
                }
            }
        }

        // ================================================================
        // 1B. HORIZONTAL SUB-TAB NAVIGATION STRIP (INDEPENDENTLY SCROLLABLE)
        // ================================================================
        Flickable {
            id: tabFlickable
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            implicitHeight: 34
            contentWidth: Math.max(width, settingsTabsRow.implicitWidth + 8)
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            clip: true

            Row {
                id: settingsTabsRow
                spacing: 14
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: 8

                Rectangle {
                    id: subTabLoggingBtn
                    implicitWidth: Math.max(120, subTabLoggingRow.implicitWidth + 24)
                    implicitHeight: 32
                    color: "transparent"

                    // Active tab: IZI red underline
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        color: root.activeSubTab === "TELEMETRY" ? SettingsStyle.accent : "transparent"
                    }

                    RowLayout {
                        id: subTabLoggingRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "logs"
                            size: 14
                            color: root.activeSubTab === "TELEMETRY" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                        }
                        Text {
                            text: qsTr("DATA LOGGING")
                            color: root.activeSubTab === "TELEMETRY" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 12
                            font.weight: root.activeSubTab === "TELEMETRY" ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSubTab = "TELEMETRY"
                    }
                }

                Rectangle {
                    id: subTabNetworkBtn
                    implicitWidth: Math.max(140, subTabNetworkRow.implicitWidth + 24)
                    implicitHeight: 32
                    color: "transparent"

                    // Active tab: IZI red underline
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        color: root.activeSubTab === "NETWORK" ? SettingsStyle.accent : "transparent"
                    }

                    RowLayout {
                        id: subTabNetworkRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "radio"
                            size: 14
                            color: root.activeSubTab === "NETWORK" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                        }
                        Text {
                            text: qsTr("NETWORK & LINKS")
                            color: root.activeSubTab === "NETWORK" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 12
                            font.weight: root.activeSubTab === "NETWORK" ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSubTab = "NETWORK"
                    }
                }

                // SUB-TAB C: JOYSTICK & RC TRANSMITTER
                Rectangle {
                    id: subTabJoystickBtn
                    implicitWidth: Math.max(140, subTabJoystickRow.implicitWidth + 24)
                    implicitHeight: 32
                    color: "transparent"

                    // Active tab: IZI red underline
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        color: root.activeSubTab === "JOYSTICK" ? SettingsStyle.accent : "transparent"
                    }

                    RowLayout {
                        id: subTabJoystickRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "joystick"
                            size: 14
                            color: root.activeSubTab === "JOYSTICK" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                        }
                        Text {
                            text: qsTr("JOYSTICK & RC")
                            color: root.activeSubTab === "JOYSTICK" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 12
                            font.weight: root.activeSubTab === "JOYSTICK" ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSubTab = "JOYSTICK"
                    }
                }

                // SUB-TAB D: OFFLINE MAPS
                Rectangle {
                    id: subTabOfflineMapsBtn
                    implicitWidth: Math.max(120, subTabOfflineMapsRow.implicitWidth + 24)
                    implicitHeight: 32
                    color: "transparent"

                    // Active tab: IZI red underline
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        color: root.activeSubTab === "OFFLINE_MAPS" ? SettingsStyle.accent : "transparent"
                    }

                    RowLayout {
                        id: subTabOfflineMapsRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "map"
                            size: 14
                            color: root.activeSubTab === "OFFLINE_MAPS" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                        }
                        Text {
                            text: qsTr("OFFLINE MAPS")
                            color: root.activeSubTab === "OFFLINE_MAPS" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 12
                            font.weight: root.activeSubTab === "OFFLINE_MAPS" ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.activeSubTab = "OFFLINE_MAPS"
                            if (root._mapEngineManager) {
                                root._mapEngineManager.loadTileSets()
                            }
                        }
                    }
                }

                // SUB-TAB E: MAP OVERLAYS
                Rectangle {
                    id: subTabMapOverlaysBtn
                    implicitWidth: Math.max(140, subTabMapOverlaysRow.implicitWidth + 24)
                    implicitHeight: 30
                    radius: CompanyTheme.radiusSm
                    color: root.activeSubTab === "MAP_OVERLAYS" ? CompanyTheme.primary : CompanyTheme.bgCardSecondary
                    border.color: root.activeSubTab === "MAP_OVERLAYS" ? CompanyTheme.primary : CompanyTheme.borderCard
                    border.width: 1

                    RowLayout {
                        id: subTabMapOverlaysRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "map"
                            size: 14
                            color: root.activeSubTab === "MAP_OVERLAYS" ? CompanyTheme.textLight : CompanyTheme.textSecondary
                        }
                        Text {
                            text: qsTr("MAP OVERLAYS")
                            color: root.activeSubTab === "MAP_OVERLAYS" ? CompanyTheme.textLight : CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: root.activeSubTab === "MAP_OVERLAYS"
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSubTab = "MAP_OVERLAYS"
                    }
                }

                // SUB-TAB F: SAFETY (GEOFENCE)
                Rectangle {
                    id: subTabSafetyBtn
                    implicitWidth: Math.max(115, subTabSafetyRow.implicitWidth + 24)
                    implicitHeight: 30
                    radius: CompanyTheme.radiusSm
                    color: root.activeSubTab === "SAFETY" ? CompanyTheme.primary : CompanyTheme.bgCardSecondary
                    border.color: root.activeSubTab === "SAFETY" ? CompanyTheme.primary : CompanyTheme.borderCard
                    border.width: 1

                    RowLayout {
                        id: subTabSafetyRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "shield"
                            size: 14
                            color: root.activeSubTab === "SAFETY" ? CompanyTheme.textLight : CompanyTheme.textSecondary
                        }
                        Text {
                            text: qsTr("SAFETY")
                            color: root.activeSubTab === "SAFETY" ? CompanyTheme.textLight : CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: root.activeSubTab === "SAFETY"
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSubTab = "SAFETY"
                    }
                }

                Rectangle {
                    id: subTabTetherBtn
                    readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager : (typeof safeTManager !== "undefined" ? safeTManager : null)
                    visible: _tether !== null
                    implicitWidth: Math.max(140, subTabTetherRow.implicitWidth + 24)
                    implicitHeight: 32
                    color: "transparent"

                    // Active tab: IZI red underline
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        color: root.activeSubTab === "TETHER" ? SettingsStyle.accent : "transparent"
                    }

                    RowLayout {
                        id: subTabTetherRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "activity"
                            size: 14
                            color: root.activeSubTab === "TETHER" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                        }
                        Text {
                            text: qsTr("TETHER STATION")
                            color: root.activeSubTab === "TETHER" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 12
                            font.weight: root.activeSubTab === "TETHER" ? Font.DemiBold : Font.Medium
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeSubTab = "TETHER"
                    }
                }
            }

            ScrollBar.horizontal: ScrollBar {
                id: hScrollBar
                policy: (tabFlickable.contentWidth > tabFlickable.width) ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                height: 2
                anchors.bottom: parent.bottom
                contentItem: Rectangle {
                    implicitHeight: 2
                    radius: 1
                    color: hScrollBar.pressed ? CompanyTheme.primary : (hScrollBar.hovered ? CompanyTheme.borderActive : CompanyTheme.borderCard)
                }
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (event) => {
                    var delta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y
                    var maxContentX = Math.max(0, tabFlickable.contentWidth - tabFlickable.width)
                    tabFlickable.contentX = Math.max(0, Math.min(maxContentX, tabFlickable.contentX - delta))
                }
            }
        }

        // Subtle separator below tab strip
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: SettingsStyle.border
        }

            // ================================================================
            // 2. SCROLLABLE CONTENT BODY (TELEMETRY & NETWORK SUB-TABS)
            // ================================================================
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true

                ColumnLayout {
                    width: parent.width
                    spacing: CompanyTheme.spacingMd

                    // ================================================================
                    // SUB-TAB A: TELEMETRY & LOGGING (PHASE 7B ARCHITECTURE)
                    // ================================================================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: CompanyTheme.spacingMd
                visible: root.activeSubTab === "TELEMETRY"

                SectionToolbar { title: qsTr("DATA LOGGING") }

                // 2. MAIN CARD: TELEMETRY CSV LOGGING CONFIGURATION
                SettingsSection {
                    id: csvSection
                    title: qsTr("TELEMETRY CSV DATA LOGGING")
                    iconName: "logs"
                    statusText: root._logging ? qsTr("LOGGING: ON") : qsTr("LOGGING: OFF")
                    statusKind: root._logging ? "ok" : "idle"
                    expanded: true
                    showActions: true
                    onHeaderClicked: root._toggleSection(csvSection)
                    onResetRequested: {
                        // CompanyCsvLogger default sample rate
                        csvSection.discard()
                        csvSection.stage("csvRate", 10, function() {
                            if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) {
                                CompanyCsvLogger.setLoggingRateHz(10)
                            } else if (typeof companyCsvLogger !== "undefined" && companyCsvLogger) {
                                companyCsvLogger.setLoggingRateHz(10)
                            }
                        })
                    }

                    ColumnLayout {
                        id: csvCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // // Card Header
                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm

                            // IconVector {
                                // name: "logs"
                                // size: 18
                                // color: CompanyTheme.primary
                            // }

                            // Text {
                                // text: qsTr("TELEMETRY CSV DATA LOGGING")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                        // }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Row A: Master ON / OFF Toggle
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            // ColumnLayout {
                                // spacing: 2
                                // Layout.fillWidth: true

                                // Text {
                                    // text: qsTr("CSV Telemetry Recording")
                                    // color: CompanyTheme.textPrimary
                                    // font.pointSize: CompanyTheme.fontBody
                                    // font.bold: true
                                // }

                                // Text {
                                    // text: qsTr("Record continuous flight telemetry, raw sensors (barometer, magnetometer, LRF) and payload FOV to CSV")
                                    // color: CompanyTheme.textSecondary
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }
                            // }

                            // Toggle (starts / stops recording immediately)
                            SwitchRow {
                                id: toggleLoggingBtn
                                label: qsTr("CSV Telemetry Recording")
                                checked: root._logging
                                onToggled: {
                                    if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) {
                                        CompanyCsvLogger.setLoggingActive(!root._logging)
                                    } else if (typeof companyCsvLogger !== "undefined" && companyCsvLogger) {
                                        companyCsvLogger.setLoggingActive(!root._logging)
                                    }
                                }
                            }
                        }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Row B: Logging Rate Selector
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            Text {
                                text: qsTr("Telemetry Sample Rate")
                                color: SettingsStyle.textPrimary
                                font.family: SettingsStyle.fontUi
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                            }
                            // ColumnLayout {
                                // spacing: 2
                                // Layout.fillWidth: true

                                // Text {
                                    // text: qsTr("Telemetry Sample Rate")
                                    // color: CompanyTheme.textPrimary
                                    // font.pointSize: CompanyTheme.fontBody
                                    // font.bold: true
                                // }

                                // Text {
                                    // text: qsTr("Interval between periodic telemetry rows written to CSV (1 Hz recommended for standard flights)")
                                    // color: CompanyTheme.textSecondary
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }
                            // }

                            // Rate Selector Segmented Buttons
                            RowLayout {
                                spacing: 4

                                Repeater {
                                    model: [1, 2, 5, 10]
                                    delegate: Rectangle {
                                        id: rateBtn
                                        required property int modelData

                                        readonly property bool isSelected: csvSection.value("csvRate", root._rateHz) === rateBtn.modelData
                                        implicitWidth: 54
                                        implicitHeight: 32
                                        radius: SettingsStyle.radiusControl
                                        color: isSelected ? SettingsStyle.bgSelected : (rateMouseArea.containsMouse ? SettingsStyle.bgHover : SettingsStyle.bgInput)
                                        border.color: isSelected ? Qt.rgba(1, 1, 1, 0.18) : SettingsStyle.border
                                        border.width: 1

                                        Text {
                                            anchors.centerIn: parent
                                            text: rateBtn.modelData + " Hz"
                                            color: rateBtn.isSelected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            font.family: SettingsStyle.fontUi
                                        }

                                        MouseArea {
                                            id: rateMouseArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: csvSection.stage("csvRate", rateBtn.modelData, function() {
                                                if (typeof CompanyCsvLogger !== "undefined" && CompanyCsvLogger) {
                                                    CompanyCsvLogger.setLoggingRateHz(rateBtn.modelData)
                                                } else if (typeof companyCsvLogger !== "undefined" && companyCsvLogger) {
                                                    companyCsvLogger.setLoggingRateHz(rateBtn.modelData)
                                                }
                                            })
                                        }
                                    }
                                }
                            }
                        }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Row C: Active File & Statistics
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingSm

                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true

                                Text {
                                    text: qsTr("CURRENT ACTIVE LOG FILE")
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                Text {
                                    text: root._fileName !== "" ? root._fileName : qsTr("No active file (logging idle)")
                                    color: root._fileName !== "" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.family: CompanyTheme.fontMono
                                    font.bold: root._fileName !== ""
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }

                            ColumnLayout {
                                spacing: 2
                                Layout.preferredWidth: 140

                                Text {
                                    text: qsTr("SAMPLES LOGGED")
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                Text {
                                    text: qsTr("%1 rows").arg(root._sampleCount)
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.family: CompanyTheme.fontMono
                                    font.bold: true
                                }
                            }

                            ColumnLayout {
                                spacing: 2
                                Layout.preferredWidth: 160

                                Text {
                                    text: qsTr("EVENT RECORDS")
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                Text {
                                    text: qsTr("%1 events (snapshots / videos)").arg(root._eventCount)
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.family: CompanyTheme.fontMono
                                    font.bold: true
                                }
                            }
                        }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Row D: Storage Directory & Open Button
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true

                                Text {
                                    text: qsTr("TELEMETRY STORAGE DIRECTORY")
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                Text {
                                    text: root._savePath !== "" ? root._savePath : qsTr("Standard IZI GCS / Telemetry")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.family: CompanyTheme.fontMono
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }

                            SettingsButton {
                                text: qsTr("Open Log Folder")
                                onClicked: {
                                    if (CompanyCsvLogger) {
                                        CompanyCsvLogger.openLogFolder()
                                    }
                                }
                            }
                        }
                    }
                }

                // 2A. RTK / PPK BASE STATION CONFIGURATION & STATUS
                SettingsSection {
                    id: rtkBaseSection
                    title: qsTr("RTK / PPK BASE STATION")
                    iconName: "gps"
                    readonly property var _gpsRtk: QGroundControl.gpsRtk
                    readonly property var _rtkSettings: QGroundControl.settingsManager ? QGroundControl.settingsManager.rtkSettings : null
                    readonly property var _autoConnect: QGroundControl.settingsManager ? QGroundControl.settingsManager.autoConnectSettings : null
                    readonly property bool _baseConnected: _gpsRtk !== null && _gpsRtk.connected && _gpsRtk.connected.value === true
                    readonly property bool _baseValid: _gpsRtk !== null && _gpsRtk.valid && _gpsRtk.valid.value === true
                    readonly property bool _baseSurveying: _gpsRtk !== null && _gpsRtk.active && _gpsRtk.active.value === true
                    readonly property bool _isFixedMode: _rtkSettings && _rtkSettings.useFixedBasePosition && Number(_rtkSettings.useFixedBasePosition.rawValue) === 1
                    readonly property bool _networkConnected: QGroundControl.ntripManager.connectionStatus === NTRIPManager.Connected
                    statusText: {
                        if (_baseValid) return qsTr("BASE: LOCKED")
                        if (_networkConnected) return qsTr("BASE: NETWORK")
                        return _baseSurveying ? qsTr("BASE: SURVEYING") : (_baseConnected ? qsTr("BASE: CONNECTED") : qsTr("BASE: STANDBY"))
                    }
                    statusKind: (_baseValid || _networkConnected) ? "ok" : (_baseConnected ? "warn" : "idle")
                    expanded: true
                    onHeaderClicked: root._toggleSection(rtkBaseSection)

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Connect a USB (u-blox ZED-F9P, Trimble, Septentrio, Femtomes) or network RTK/PPK GNSS base station to supply RTCM3 corrections to the drone and record base observations for PPK.")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            wrapMode: Text.WordWrap
                        }

                        // Live Base Station Telemetry Tiles
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: 10
                            rowSpacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("BASE STATUS"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text {
                                        text: rtkBaseSection._baseValid ? qsTr("Survey Valid") : rtkBaseSection._networkConnected ? qsTr("Network Connected") : (rtkBaseSection._baseSurveying ? qsTr("Surveying...") : (rtkBaseSection._baseConnected ? qsTr("Connected") : qsTr("Not Connected")))
                                        color: (rtkBaseSection._baseValid || rtkBaseSection._networkConnected) ? CompanyTheme.success : (rtkBaseSection._baseConnected ? CompanyTheme.warning : CompanyTheme.textPrimary)
                                        font.pointSize: 10.5
                                        font.bold: true
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("SURVEY ACCURACY / TIME"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text {
                                        text: (rtkBaseSection._baseConnected && rtkBaseSection._gpsRtk && rtkBaseSection._gpsRtk.currentAccuracy)
                                              ? (Number(rtkBaseSection._gpsRtk.currentAccuracy.value).toFixed(2) + " m · " + Math.round(Number(rtkBaseSection._gpsRtk.currentDuration.value)) + "s")
                                              : "--"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: 10.5
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("BASE SATELLITES"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text {
                                        text: (rtkBaseSection._baseConnected && rtkBaseSection._gpsRtk && rtkBaseSection._gpsRtk.numSatellites)
                                              ? (Number(rtkBaseSection._gpsRtk.numSatellitesUsed.value) + " / " + Number(rtkBaseSection._gpsRtk.numSatellites.value))
                                              : "--"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: 11
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("BASE POSITION"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text {
                                        text: (rtkBaseSection._baseConnected && rtkBaseSection._gpsRtk && rtkBaseSection._gpsRtk.currentLatitude && Math.abs(Number(rtkBaseSection._gpsRtk.currentLatitude.value)) > 0.0001)
                                              ? (Number(rtkBaseSection._gpsRtk.currentLatitude.value).toFixed(5) + ", " + Number(rtkBaseSection._gpsRtk.currentLongitude.value).toFixed(5))
                                              : "--"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: 9.5
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }

                        // Auto-Connect USB RTK Base & Position Mode Selector
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            SwitchRow {
                                Layout.fillWidth: true
                                label: qsTr("Auto-Connect USB RTK/PPK Base Station")
                                checked: rtkBaseSection._autoConnect && rtkBaseSection._autoConnect.autoConnectRTKGPS && rtkBaseSection._autoConnect.autoConnectRTKGPS.rawValue === true
                                onToggled: {
                                    if (rtkBaseSection._autoConnect && rtkBaseSection._autoConnect.autoConnectRTKGPS) {
                                        rtkBaseSection._autoConnect.autoConnectRTKGPS.rawValue = !rtkBaseSection._autoConnect.autoConnectRTKGPS.rawValue
                                    }
                                }
                            }

                            RowLayout {
                                spacing: 6
                                Text {
                                    text: qsTr("Base Mode:")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                }
                                Button {
                                    text: qsTr("Survey-In")
                                    highlighted: !rtkBaseSection._isFixedMode
                                    onClicked: {
                                        if (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.useFixedBasePosition) {
                                            rtkBaseSection._rtkSettings.useFixedBasePosition.rawValue = 0
                                        }
                                    }
                                }
                                Button {
                                    text: qsTr("Fixed Base")
                                    highlighted: rtkBaseSection._isFixedMode
                                    onClicked: {
                                        if (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.useFixedBasePosition) {
                                            rtkBaseSection._rtkSettings.useFixedBasePosition.rawValue = 1
                                        }
                                    }
                                }
                            }
                        }

                        // Survey-In Parameters
                        RowLayout {
                            Layout.fillWidth: true
                            visible: !rtkBaseSection._isFixedMode
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { text: qsTr("Survey-In Accuracy Limit (m)"); color: CompanyTheme.textSecondary; font.pointSize: 8.5 }
                                BaseStationField {
                                    Layout.fillWidth: true
                                    text: (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.surveyInAccuracyLimit) ? String(rtkBaseSection._rtkSettings.surveyInAccuracyLimit.rawValue) : "2.0"
                                    onEditingFinished: {
                                        var v = parseFloat(text)
                                        if (!isNaN(v) && v > 0 && rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.surveyInAccuracyLimit) {
                                            rtkBaseSection._rtkSettings.surveyInAccuracyLimit.rawValue = v
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { text: qsTr("Min Observation Duration (s)"); color: CompanyTheme.textSecondary; font.pointSize: 8.5 }
                                BaseStationField {
                                    Layout.fillWidth: true
                                    text: (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.surveyInMinObservationDuration) ? String(rtkBaseSection._rtkSettings.surveyInMinObservationDuration.rawValue) : "60"
                                    onEditingFinished: {
                                        var v = parseInt(text)
                                        if (!isNaN(v) && v >= 0 && rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.surveyInMinObservationDuration) {
                                            rtkBaseSection._rtkSettings.surveyInMinObservationDuration.rawValue = v
                                        }
                                    }
                                }
                            }
                        }

                        // Fixed Base Coordinates
                        GridLayout {
                            Layout.fillWidth: true
                            visible: rtkBaseSection._isFixedMode
                            columns: 4
                            columnSpacing: 10
                            rowSpacing: 6

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Text { text: qsTr("Base Latitude (°)"); color: CompanyTheme.textSecondary; font.pointSize: 8.5 }
                                BaseStationField {
                                    Layout.fillWidth: true
                                    text: (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionLatitude) ? String(rtkBaseSection._rtkSettings.fixedBasePositionLatitude.rawValue) : "0"
                                    onEditingFinished: {
                                        var v = parseFloat(text)
                                        if (!isNaN(v) && rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionLatitude) {
                                            rtkBaseSection._rtkSettings.fixedBasePositionLatitude.rawValue = v
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Text { text: qsTr("Base Longitude (°)"); color: CompanyTheme.textSecondary; font.pointSize: 8.5 }
                                BaseStationField {
                                    Layout.fillWidth: true
                                    text: (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionLongitude) ? String(rtkBaseSection._rtkSettings.fixedBasePositionLongitude.rawValue) : "0"
                                    onEditingFinished: {
                                        var v = parseFloat(text)
                                        if (!isNaN(v) && rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionLongitude) {
                                            rtkBaseSection._rtkSettings.fixedBasePositionLongitude.rawValue = v
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Text { text: qsTr("Base Altitude (m)"); color: CompanyTheme.textSecondary; font.pointSize: 8.5 }
                                BaseStationField {
                                    Layout.fillWidth: true
                                    text: (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionAltitude) ? String(rtkBaseSection._rtkSettings.fixedBasePositionAltitude.rawValue) : "0"
                                    onEditingFinished: {
                                        var v = parseFloat(text)
                                        if (!isNaN(v) && rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionAltitude) {
                                            rtkBaseSection._rtkSettings.fixedBasePositionAltitude.rawValue = v
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Text { text: qsTr("Accuracy (m)"); color: CompanyTheme.textSecondary; font.pointSize: 8.5 }
                                BaseStationField {
                                    Layout.fillWidth: true
                                    text: (rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionAccuracy) ? String(rtkBaseSection._rtkSettings.fixedBasePositionAccuracy.rawValue) : "0.05"
                                    onEditingFinished: {
                                        var v = parseFloat(text)
                                        if (!isNaN(v) && v >= 0 && rtkBaseSection._rtkSettings && rtkBaseSection._rtkSettings.fixedBasePositionAccuracy) {
                                            rtkBaseSection._rtkSettings.fixedBasePositionAccuracy.rawValue = v
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            visible: rtkBaseSection._isFixedMode
                            Button {
                                text: qsTr("Copy Current Survey-In Position")
                                enabled: rtkBaseSection._baseConnected && rtkBaseSection._gpsRtk && Math.abs(Number(rtkBaseSection._gpsRtk.currentLatitude.value)) > 0.0001
                                onClicked: {
                                    if (rtkBaseSection._rtkSettings && rtkBaseSection._gpsRtk) {
                                        rtkBaseSection._rtkSettings.fixedBasePositionLatitude.rawValue = Number(rtkBaseSection._gpsRtk.currentLatitude.value)
                                        rtkBaseSection._rtkSettings.fixedBasePositionLongitude.rawValue = Number(rtkBaseSection._gpsRtk.currentLongitude.value)
                                        rtkBaseSection._rtkSettings.fixedBasePositionAltitude.rawValue = Number(rtkBaseSection._gpsRtk.currentAltitude.value)
                                        rtkBaseSection._rtkSettings.fixedBasePositionAccuracy.rawValue = Number(rtkBaseSection._gpsRtk.currentAccuracy.value)
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // Network base station (NTRIP caster, or raw RTCM over TCP without a mount point)
                        ColumnLayout {
                            id: networkBase
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            spacing: 10

                            readonly property var _ntrip: QGroundControl.settingsManager.ntripSettings
                            readonly property var _manager: QGroundControl.ntripManager
                            readonly property bool _enabled: _ntrip.ntripServerConnectEnabled.rawValue === true
                            readonly property bool _sameIp: root._netSettings.rtkBaseUsesDroneIp
                            readonly property string _host: hostField.text.trim()
                            readonly property bool _hostValid: root._netSettings.isValidHost(_host)
                            readonly property bool _portValid: /^\d+$/.test(portField.text.trim()) && root._netSettings.isValidPort(Number(portField.text))

                            function saveAndConnect() {
                                _ntrip.ntripServerHostAddress.rawValue = _host
                                _ntrip.ntripServerPort.rawValue = Number(portField.text)
                                _ntrip.ntripMountpoint.rawValue = mountField.text.trim()
                                _ntrip.ntripUsername.rawValue = userField.text.trim()
                                _ntrip.ntripPassword.rawValue = passwordField.text
                                _ntrip.ntripServerConnectEnabled.rawValue = true
                            }

                            SubHeading { text: qsTr("NETWORK BASE (NTRIP / TCP)") }

                            SwitchRow {
                                label: root._netSettings.droneTcpHost !== "" ? qsTr("Same IP as drone (%1)").arg(root._netSettings.droneTcpHost) : qsTr("Same IP as drone (TCP connection)")
                                checked: networkBase._sameIp
                                onToggled: root._netSettings.rtkBaseUsesDroneIp = !networkBase._sameIp
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: root._isNarrow ? 1 : 3
                                columnSpacing: 10
                                rowSpacing: 10

                                SettingsField {
                                    id: hostField
                                    Layout.fillWidth: true
                                    label: qsTr("Base IP / host")
                                    value: String(networkBase._ntrip.ntripServerHostAddress.rawValue)
                                    placeholder: networkBase._sameIp ? qsTr("Filled in when the drone connects") : "192.168.144.10"
                                    fieldEnabled: !networkBase._sameIp
                                    errorText: text !== "" && !networkBase._hostValid ? qsTr("Invalid address") : ""
                                }
                                SettingsField {
                                    id: portField
                                    Layout.fillWidth: true
                                    label: qsTr("Base port")
                                    value: String(networkBase._ntrip.ntripServerPort.rawValue)
                                    errorText: networkBase._portValid ? "" : qsTr("1–65535")
                                }
                                SettingsField {
                                    id: mountField
                                    Layout.fillWidth: true
                                    label: qsTr("Mount point")
                                    value: String(networkBase._ntrip.ntripMountpoint.rawValue)
                                    placeholder: qsTr("Blank for a plain TCP base")
                                }
                                SettingsField {
                                    id: userField
                                    Layout.fillWidth: true
                                    label: qsTr("Username")
                                    value: String(networkBase._ntrip.ntripUsername.rawValue)
                                    placeholder: qsTr("Optional")
                                }
                                SettingsField {
                                    id: passwordField
                                    Layout.fillWidth: true
                                    label: qsTr("Password")
                                    value: String(networkBase._ntrip.ntripPassword.rawValue)
                                    placeholder: qsTr("Optional")
                                    input.echoMode: TextInput.Password
                                }
                            }

                            SwitchRow {
                                label: qsTr("Encrypted connection (TLS)")
                                checked: networkBase._ntrip.ntripUseTls.rawValue === true
                                onToggled: networkBase._ntrip.ntripUseTls.rawValue = !checked
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                SettingsButton {
                                    text: qsTr("Save & Connect")
                                    primary: true
                                    enabled: networkBase._hostValid && networkBase._portValid
                                    onClicked: networkBase.saveAndConnect()
                                }
                                SettingsButton {
                                    text: qsTr("Disconnect")
                                    enabled: networkBase._enabled
                                    onClicked: networkBase._ntrip.ntripServerConnectEnabled.rawValue = false
                                }
                                FooterText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: {
                                        if (!rtkBaseSection._networkConnected) return networkBase._manager.statusMessage
                                        var stats = networkBase._manager.connectionStats
                                        if (stats.messagesReceived === 0) return qsTr("Connected, waiting for base data")
                                        return qsTr("Connected · %1 messages · %2 KB").arg(stats.messagesReceived).arg((stats.bytesReceived / 1024).toFixed(1))
                                    }
                                }
                            }

                            Notice {
                                visible: networkBase._sameIp && root._netSettings.droneTcpHost === ""
                                text: qsTr("The drone is not connected over TCP. The base address updates when it connects.")
                            }
                            Notice {
                                visible: networkBase._manager.securityWarning !== ""
                                kind: "warn"
                                text: networkBase._manager.securityWarning
                            }
                        }
                    }
                }

                // 2B. GPS PPK LOGGING CARD (Post-Processed Kinematic)
                SettingsSection {
                    id: ppkSection
                    title: qsTr("GPS PPK LOGGING (POST-PROCESSED KINEMATIC)")
                    iconName: "gps"
                    statusText: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.isLogging) ? qsTr("PPK: RECORDING") : qsTr("PPK: STANDBY")
                    statusKind: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.isLogging) ? "ok" : "idle"
                    expanded: true
                    onHeaderClicked: root._toggleSection(ppkSection)

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Logs raw base-station RTCM3 (base_rtcm.rtcm3), high-precision rover GNSS epochs (rover_gps_raw.csv), and RTKLIB/Emlid camera event marks (events.mrk) for centimeter-level PPK post-processing.")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                            wrapMode: Text.WordWrap
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            SwitchRow {
                                Layout.fillWidth: true
                                label: qsTr("PPK Session Recording")
                                checked: typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.isLogging
                                onToggled: {
                                    if (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) {
                                        if (ppkGpsLogger.isLogging) {
                                            ppkGpsLogger.stopSession()
                                        } else {
                                            ppkGpsLogger.startSession()
                                        }
                                    }
                                }
                            }

                            SwitchRow {
                                Layout.fillWidth: true
                                label: qsTr("Auto-Log on Arm")
                                checked: typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.autoLogOnArm
                                onToggled: {
                                    if (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) {
                                        ppkGpsLogger.autoLogOnArm = !ppkGpsLogger.autoLogOnArm
                                    }
                                }
                            }
                        }

                        // Live PPK Counters Row
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: 10
                            rowSpacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("ROVER EPOCHS"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text { text: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) ? String(ppkGpsLogger.roverEpochs) : "0"; color: CompanyTheme.textPrimary; font.pointSize: 12; font.bold: true; font.family: CompanyTheme.fontMono }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("BASE RTCM3"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text { text: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) ? ((ppkGpsLogger.rtcmBytes / 1024.0).toFixed(1) + " KB") : "0.0 KB"; color: CompanyTheme.textPrimary; font.pointSize: 12; font.bold: true; font.family: CompanyTheme.fontMono }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("EVENT MARKS (.mrk)"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text { text: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) ? String(ppkGpsLogger.eventMarkCount) : "0"; color: CompanyTheme.textPrimary; font.pointSize: 12; font.bold: true; font.family: CompanyTheme.fontMono }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 54
                                radius: 6
                                color: CompanyTheme.bgInput
                                border.color: CompanyTheme.borderSubtle
                                border.width: 1
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text { text: qsTr("GPS WEEK / TOW"); color: CompanyTheme.textMuted; font.pointSize: 7.5; font.bold: true }
                                    Text {
                                        text: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.gpsWeek > 0)
                                              ? ("W" + ppkGpsLogger.gpsWeek + " · " + ppkGpsLogger.gpsTowSec.toFixed(1) + "s")
                                              : "--"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: 10.5
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }

                        // Action Buttons Row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Button {
                                text: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.onboardPpkEnabled)
                                      ? qsTr("Onboard GPS_RAW_DATA: ON")
                                      : qsTr("Enable Onboard PPK (GPS_RAW_DATA=1)")
                                onClicked: {
                                    if (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) {
                                        ppkGpsLogger.enableOnboardPpkParams()
                                    }
                                }
                            }

                            Button {
                                text: qsTr("Mark Event (.mrk)")
                                onClicked: {
                                    if (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) {
                                        ppkGpsLogger.markEvent("MANUAL")
                                    }
                                }
                            }

                            Button {
                                text: qsTr("Open PPK Folder")
                                onClicked: {
                                    if (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger) {
                                        ppkGpsLogger.openPpkFolder()
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: typeof ppkGpsLogger !== "undefined" && ppkGpsLogger && ppkGpsLogger.statusMessage.length > 0
                            text: (typeof ppkGpsLogger !== "undefined" && ppkGpsLogger)
                                  ? (ppkGpsLogger.statusMessage + (ppkGpsLogger.sessionDirectory.length > 0 ? ("  (" + ppkGpsLogger.sessionDirectory + ")") : ""))
                                  : ""
                            color: CompanyTheme.textMuted
                            font.pointSize: 8.5
                            elide: Text.ElideMiddle
                        }
                    }
                }

                // 3. LIVE RAW SENSORS STREAM CARD
                SettingsSection {
                    id: sensorsSection
                    title: qsTr("LIVE SENSOR STREAMS")
                    iconName: "chart"
                    onHeaderClicked: root._toggleSection(sensorsSection)

                    ColumnLayout {
                        id: sensorsCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // // Header
                        // Text {
                            // text: qsTr("LIVE SENSOR STREAMS (CHANDIPUR REQUIREMENT MAPPING)")
                            // color: CompanyTheme.textPrimary
                            // font.pointSize: CompanyTheme.fontH2
                            // font.bold: true
                        // }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Sensor Matrix Grid (4 columns)
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingMd

                            // Tile 1: GPS Navigation
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("GPS NAVIGATION")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: CompanyTelemetry.gpsFixValid ?
                                              (CompanyTelemetry.latitude.toFixed(4) + "°, " + CompanyTelemetry.longitude.toFixed(4) + "°") :
                                              qsTr("No GPS Fix")
                                        color: CompanyTelemetry.gpsFixValid ? SettingsStyle.statusOk : SettingsStyle.statusWarn
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Sats: %1 • HDOP: %2").arg(CompanyTelemetry.satelliteCount).arg(CompanyTelemetry.hdopStr)
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 2: Autopilot Attitude
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("AUTOPILOT ATTITUDE")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: qsTr("P: %1°  R: %2°").arg(CompanyTelemetry.pitch.toFixed(1)).arg(CompanyTelemetry.roll.toFixed(1))
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Heading: %1°").arg(CompanyTelemetry.heading.toFixed(0))
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 3: Gimbal Attitude
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("GIMBAL ATTITUDE")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: qsTr("P: %1  Y: %2").arg(CompanyTelemetry.gimbalPitchStr).arg(CompanyTelemetry.gimbalYawStr)
                                        color: CompanyTelemetry.gimbalTelemetryAvailable ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Roll: %1").arg(CompanyTelemetry.gimbalRollStr)
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 4: LRF Distance
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("LRF DISTANCE")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: (CompanyCsvLogger && CompanyCsvLogger.hasLrfDistance) ?
                                              qsTr("%1 m").arg(CompanyCsvLogger.lastLrfDistance.toFixed(2)) :
                                              qsTr("N/A")
                                        color: (CompanyCsvLogger && CompanyCsvLogger.hasLrfDistance) ? SettingsStyle.statusOk : SettingsStyle.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("MAVLink #173 Rangefinder")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 5: Barometer Pressure
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("BAROMETER PRESSURE")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: (CompanyCsvLogger && CompanyCsvLogger.hasBaroPressure) ?
                                              qsTr("%1 hPa").arg(CompanyCsvLogger.lastBaroPressure.toFixed(1)) :
                                              qsTr("N/A")
                                        color: (CompanyCsvLogger && CompanyCsvLogger.hasBaroPressure) ? SettingsStyle.statusOk : SettingsStyle.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Altitude: %1 m").arg((CompanyTelemetry.altitudeAmsl || 0).toFixed(1))
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 6: Magnetometer Field
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("MAGNETOMETER (mG)")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: (CompanyCsvLogger && CompanyCsvLogger.hasMag) ?
                                              qsTr("%1, %2, %3").arg(CompanyCsvLogger.lastMagX.toFixed(0)).arg(CompanyCsvLogger.lastMagY.toFixed(0)).arg(CompanyCsvLogger.lastMagZ.toFixed(0)) :
                                              qsTr("N/A")
                                        color: (CompanyCsvLogger && CompanyCsvLogger.hasMag) ? SettingsStyle.statusOk : SettingsStyle.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Raw IMU X, Y, Z Field")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 7: Camera Optical FOV
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("CAMERA FOV")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: CompanyTelemetry.rgbHfovStr !== "--" ? CompanyTelemetry.rgbHfovStr : qsTr("N/A")
                                        color: CompanyTelemetry.rgbHfovStr !== "--" ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Thermal FOV: %1").arg(CompanyTelemetry.thermalHfovStr)
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }

                            // Tile 8: Snapshot Correlation Log
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: CompanyTheme.spacingSm
                                    spacing: 2

                                    Text {
                                        text: qsTr("SNAPSHOT EVENT LOG")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                    Text {
                                        text: qsTr("snapshots_metadata.csv")
                                        color: SettingsStyle.textPrimary
                                        font.pointSize: CompanyTheme.fontSmall
                                        font.bold: true
                                        font.family: CompanyTheme.fontMono
                                    }
                                    Text {
                                        text: qsTr("Auto-correlated on shutter")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: 8
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // SUB-TAB B: NETWORK & COMMUNICATIONS CONFIGURATION (PHASE 7C)
            // ================================================================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: CompanyTheme.spacingMd
                visible: root.activeSubTab === "NETWORK"

                SectionToolbar { title: qsTr("NETWORK & LINKS") }

                // ------------------------------------------------------------
                // 1. MAVLINK TELEMETRY & COMM LINKS ROUTER
                // ------------------------------------------------------------
                SettingsSection {
                    id: commLinksCard
                    title: qsTr("MAVLINK TELEMETRY & COMM LINKS")
                    iconName: "radio"
                    statusText: root._hasVehicle ? qsTr("VEHICLE ONLINE") : qsTr("SCANNING / LISTENING")
                    statusKind: root._hasVehicle ? "ok" : "warn"
                    expanded: true
                    showActions: true
                    onHeaderClicked: root._toggleSection(commLinksCard)
                    onResetRequested: {
                        // Auto-connect switches back to their QGC defaults
                        var ac = root._autoConnectSettings
                        if (ac) {
                            commLinksCard.stage("autoConnectUDP", ac.autoConnectUDP.defaultValue, function() { ac.autoConnectUDP.rawValue = ac.autoConnectUDP.defaultValue })
                            commLinksCard.stage("autoConnectPixhawk", ac.autoConnectPixhawk.defaultValue, function() { ac.autoConnectPixhawk.rawValue = ac.autoConnectPixhawk.defaultValue })
                            commLinksCard.stage("autoConnectSiKRadio", ac.autoConnectSiKRadio.defaultValue, function() { ac.autoConnectSiKRadio.rawValue = ac.autoConnectSiKRadio.defaultValue })
                        }
                        var app = root._appSettings
                        if (app && app.androidUsePosixSerial) {
                            commLinksCard.stage("androidUsePosixSerial", app.androidUsePosixSerial.defaultValue, function() { app.androidUsePosixSerial.rawValue = app.androidUsePosixSerial.defaultValue })
                        }
                    }

                    property string statusMessage: ""
                    property var _pendingLink: null

                    // Links open asynchronously, so the outcome is read shortly after the request
                    function reportLinkResult(link) {
                        commLinksCard._pendingLink = link
                        commLinksCard.statusMessage = qsTr("Connecting %1...").arg(link.name)
                        linkResultTimer.restart()
                    }

                    Timer {
                        id: linkResultTimer
                        interval: 1500
                        onTriggered: {
                            var link = commLinksCard._pendingLink
                            if (!link) {
                                return
                            }
                            commLinksCard.statusMessage = link.linkActive
                                    ? qsTr("Connected %1").arg(link.name)
                                    : qsTr("Could not open %1 (check port / IP)").arg(link.name)
                            commLinksCard._pendingLink = null
                        }
                    }
                    property bool showAddCustomForm: false

                    ColumnLayout {
                        id: commLinksCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // // Header & Status
                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm

                            // IconVector { name: "radio"; size: 18; color: CompanyTheme.primary }
                            // Text {
                                // text: qsTr("MAVLINK TELEMETRY & COMM LINKS ROUTER")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // StatusBadge {
                                // text: root._hasVehicle ? qsTr("VEHICLE ONLINE") : qsTr("SCANNING / LISTENING")
                                // badgeColor: root._hasVehicle ? CompanyTheme.success : CompanyTheme.warning
                            // }
                        // }

                        // Text {
                            // text: qsTr("Live telemetry routing for Skydroid G30 handheld ground stations, UDP network streams, direct TCP sockets, and internal POSIX serial ports.")
                            // color: CompanyTheme.textMuted
                            // font.pointSize: CompanyTheme.fontSmall
                            // Layout.fillWidth: true
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // 1-Touch Quick Connect Presets
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm

                            RowLayout {
                                Layout.fillWidth: true
                                SubHeading {
                                    text: qsTr("FAST PRESETS")
                                    Layout.fillWidth: true
                                }
                                // Text {
                                //     text: qsTr("Click to add & connect standard flight controller endpoints")
                                //     color: CompanyTheme.textMuted
                                //     font.pointSize: CompanyTheme.fontTiny
                                // }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: CompanyTheme.spacingSm

                                PresetChip {
                                    text: qsTr("+ Skydroid G30 (UDP 14551)")
                                    active: root._presetLinkActive(1, 14551)
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var existing = null
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && c.linkType === 1 && c.localPort === 14551) {
                                                existing = c
                                                break
                                            }
                                        }
                                        if (existing) {
                                            QGroundControl.linkManager.createConnectedLink(existing)
                                            commLinksCard.statusMessage = qsTr("Connected existing Skydroid G30 link (UDP 14551)")
                                        } else {
                                            var cfg = QGroundControl.linkManager.createConfiguration(1, "Skydroid G30 (UDP 14551)")
                                            if (cfg) {
                                                // autoConnect first: UDPConfiguration::setAutoConnect resets localPort to the auto-connect port
                                                cfg.autoConnect = true
                                                cfg.localPort = 14551
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created & connected Skydroid G30 link on UDP port 14551")
                                            }
                                        }
                                    }
                                }

                                PresetChip {
                                    text: qsTr("+ Skydroid Alt (UDP 14451)")
                                    active: root._presetLinkActive(1, 14451)
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var existing = null
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && c.linkType === 1 && c.localPort === 14451) {
                                                existing = c
                                                break
                                            }
                                        }
                                        if (existing) {
                                            QGroundControl.linkManager.createConnectedLink(existing)
                                            commLinksCard.statusMessage = qsTr("Connected existing Skydroid Alt link (UDP 14451)")
                                        } else {
                                            var cfg = QGroundControl.linkManager.createConfiguration(1, "Skydroid Alt (UDP 14451)")
                                            if (cfg) {
                                                // autoConnect first: UDPConfiguration::setAutoConnect resets localPort to the auto-connect port
                                                cfg.autoConnect = true
                                                cfg.localPort = 14451
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created & connected Skydroid Alt link on UDP port 14451")
                                            }
                                        }
                                    }
                                }

                                PresetChip {
                                    text: qsTr("+ Standard UDP (14550)")
                                    active: root._presetLinkActive(1, 14550)
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var existing = null
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && c.linkType === 1 && c.localPort === 14550) {
                                                existing = c
                                                break
                                            }
                                        }
                                        if (existing) {
                                            QGroundControl.linkManager.createConnectedLink(existing)
                                            commLinksCard.statusMessage = qsTr("Connected existing Standard UDP link (14550)")
                                        } else {
                                            var cfg = QGroundControl.linkManager.createConfiguration(1, "Standard MAVLink (UDP 14550)")
                                            if (cfg) {
                                                // autoConnect first: UDPConfiguration::setAutoConnect resets localPort to the auto-connect port
                                                cfg.autoConnect = true
                                                cfg.localPort = 14550
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created & connected Standard UDP link on port 14550")
                                            }
                                        }
                                    }
                                }

                                PresetChip {
                                    text: qsTr("+ Local TCP (5760)")
                                    active: root._presetLinkActive(2, 5760, "127.0.0.1")
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var existing = null
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && c.linkType === 2 && c.port === 5760) {
                                                existing = c
                                                break
                                            }
                                        }
                                        if (existing) {
                                            QGroundControl.linkManager.createConnectedLink(existing)
                                            commLinksCard.statusMessage = qsTr("Connected existing Local TCP link (5760)")
                                        } else {
                                            var cfg = QGroundControl.linkManager.createConfiguration(2, "Local TCP (5760)")
                                            if (cfg) {
                                                cfg.host = "127.0.0.1"
                                                cfg.port = 5760
                                                cfg.autoConnect = true
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created & connected Local TCP link on 127.0.0.1:5760")
                                            }
                                        }
                                    }
                                }

                                PresetChip {
                                    text: qsTr("+ Drone TCP (192.168.168.11:5760)")
                                    active: root._presetLinkActive(2, 5760, "192.168.168.11")
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var existing = null
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && c.linkType === 2 && (c.port === 5760 || c.port === 5762)) {
                                                existing = c
                                                break
                                            }
                                        }
                                        if (existing) {
                                            QGroundControl.linkManager.createConnectedLink(existing)
                                            commLinksCard.statusMessage = qsTr("Connected existing TCP link (%1:%2)").arg(existing.host).arg(existing.port)
                                        } else {
                                            var cfg = QGroundControl.linkManager.createConfiguration(2, "Skydroid Drone TCP (5760)")
                                            if (cfg) {
                                                cfg.host = "192.168.168.11"
                                                cfg.port = 5760
                                                cfg.autoConnect = true
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created & connected TCP link to 192.168.168.11:5760")
                                            }
                                        }
                                    }
                                }

                                PresetChip {
                                    text: qsTr("+ Gremsy G1 (UDP 14565)")
                                    visible: !root._vioUi
                                    active: root._presetLinkActive(1, 14565)
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var existing = null
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && c.linkType === 1 && c.localPort === 14565) {
                                                existing = c
                                                break
                                            }
                                        }
                                        if (existing) {
                                            QGroundControl.linkManager.createConnectedLink(existing)
                                            commLinksCard.statusMessage = qsTr("Connected existing Gremsy G1 telemetry link (UDP 14565)")
                                        } else {
                                            var cfg = QGroundControl.linkManager.createConfiguration(1, "Gremsy VIO G1 (UDP 14565)")
                                            if (cfg) {
                                                // autoConnect first: UDPConfiguration::setAutoConnect resets localPort to the auto-connect port
                                                cfg.autoConnect = true
                                                cfg.localPort = 14565
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created & connected Gremsy VIO G1 telemetry on UDP 14565")
                                            }
                                        }
                                    }
                                }

                                SettingsButton {
                                    text: qsTr("CONNECT ALL LINKS")
                                    onClicked: {
                                        var configs = QGroundControl.linkManager.linkConfigurations
                                        var connectedCount = 0
                                        for (var i = 0; i < configs.count; i++) {
                                            var c = configs.get(i)
                                            if (c && !c.linkActive) {
                                                QGroundControl.linkManager.createConnectedLink(c)
                                                connectedCount++
                                            }
                                        }
                                        commLinksCard.statusMessage = qsTr("Triggered connection on %1 link(s)").arg(connectedCount)
                                    }
                                }
                            }
                        }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Configured Link Configurations List
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm

                            RowLayout {
                                Layout.fillWidth: true
                                SubHeading {
                                    text: qsTr("ACTIVE COMM LINK CONFIGURATIONS")
                                    Layout.fillWidth: true
                                }
                                SettingsButton {
                                    text: commLinksCard.showAddCustomForm ? qsTr("CLOSE ADD FORM") : qsTr("+ ADD CUSTOM LINK")
                                    primary: !commLinksCard.showAddCustomForm
                                    onClicked: commLinksCard.showAddCustomForm = !commLinksCard.showAddCustomForm
                                }
                            }

                            // Empty state notice
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 40
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border
                                border.width: 1
                                visible: !QGroundControl.linkManager || !QGroundControl.linkManager.linkConfigurations || QGroundControl.linkManager.linkConfigurations.count === 0

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8
                                    IconVector { name: "info"; size: 14; color: SettingsStyle.textMuted }
                                    Text {
                                        text: qsTr("No communication links configured. Use the fast presets above or add a custom link.")
                                        color: SettingsStyle.textSecondary
                                        font.family: SettingsStyle.fontUi
                                        font.pixelSize: 11
                                    }
                                }
                            }

                            // Link cards list
                            Repeater {
                                model: QGroundControl.linkManager ? QGroundControl.linkManager.linkConfigurations : null

                                Rectangle {
                                    id: linkCardItem
                                    required property var object
                                    readonly property var linkObj: object

                                    Layout.fillWidth: true
                                    implicitHeight: linkRowLayout.implicitHeight + 16
                                    radius: 8
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.border
                                    border.width: 1
                                    readonly property string _autoKey: "linkAuto_" + (linkObj ? linkObj.name : "")

                                    RowLayout {
                                        id: linkRowLayout
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: CompanyTheme.spacingMd

                                        // Status Dot
                                        Rectangle {
                                            width: 8
                                            height: 8
                                            radius: 4
                                            color: (linkCardItem.linkObj && linkCardItem.linkObj.linkActive) ? SettingsStyle.statusOk : SettingsStyle.statusIdle
                                        }

                                        // Link Name & Details
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: linkCardItem.linkObj ? linkCardItem.linkObj.name : ""
                                                    color: SettingsStyle.textPrimary
                                                    font.family: SettingsStyle.fontUi
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }

                                                // Type badge
                                                Rectangle {
                                                    radius: 4
                                                    color: "transparent"
                                                    border.color: SettingsStyle.borderStrong
                                                    border.width: 1
                                                    implicitWidth: typeText.implicitWidth + 12
                                                    implicitHeight: typeText.implicitHeight + 4
                                                    Text {
                                                        id: typeText
                                                        anchors.centerIn: parent
                                                        text: {
                                                            if (!linkCardItem.linkObj) return "LINK"
                                                            if (linkCardItem.linkObj.linkType === 1) return "UDP"
                                                            if (linkCardItem.linkObj.linkType === 2) return "TCP"
                                                            if (linkCardItem.linkObj.linkType === 0) return "SERIAL"
                                                            return "LINK"
                                                        }
                                                        color: SettingsStyle.textSecondary
                                                        font.pixelSize: 9
                                                        font.weight: Font.Bold
                                                        font.family: SettingsStyle.fontUi
                                                        font.letterSpacing: 0.4
                                                    }
                                                }

                                                // // AutoConnect badge
                                                // Rectangle {
                                                    // radius: 3
                                                    // color: (linkCardItem.linkObj && linkCardItem.linkObj.autoConnect) ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.15) : CompanyTheme.bgDark
                                                    // border.color: (linkCardItem.linkObj && linkCardItem.linkObj.autoConnect) ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.4) : CompanyTheme.borderSubtle
                                                    // border.width: 1
                                                    // implicitWidth: autoText.implicitWidth + 8
                                                    // implicitHeight: autoText.implicitHeight + 4
                                                    // Text {
                                                        // id: autoText
                                                        // anchors.centerIn: parent
                                                        // text: (linkCardItem.linkObj && linkCardItem.linkObj.autoConnect) ? qsTr("AUTOCONNECT: ON") : qsTr("AUTOCONNECT: OFF")
                                                        // color: (linkCardItem.linkObj && linkCardItem.linkObj.autoConnect) ? CompanyTheme.success : CompanyTheme.textMuted
                                                        // font.pointSize: 8
                                                        // font.bold: true
                                                    // }
                                                    // MouseArea {
                                                        // anchors.fill: parent
                                                        // cursorShape: Qt.PointingHandCursor
                                                        // onClicked: {
                                                            // if (linkCardItem.linkObj) {
                                                                // linkCardItem.linkObj.autoConnect = !linkCardItem.linkObj.autoConnect
                                                            // }
                                                        // }
                                                    // }
                                                // }

                                                // Per-link auto-connect, applied on Save
                                                RowLayout {
                                                    spacing: 6
                                                    Text {
                                                        text: qsTr("AUTOCONNECT")
                                                        color: SettingsStyle.textMuted
                                                        font.family: SettingsStyle.fontUi
                                                        font.pixelSize: 9
                                                        font.weight: Font.Bold
                                                        font.letterSpacing: 0.5
                                                    }
                                                    SettingsSwitch {
                                                        checked: commLinksCard.value(linkCardItem._autoKey, linkCardItem.linkObj ? linkCardItem.linkObj.autoConnect : false)
                                                        onToggled: {
                                                            var link = linkCardItem.linkObj
                                                            if (!link) {
                                                                return
                                                            }
                                                            var newValue = !checked
                                                            commLinksCard.stage(linkCardItem._autoKey, newValue, function() { link.autoConnect = newValue })
                                                        }
                                                    }
                                                }
                                            }

                                            // Sub-detail text
                                            Text {
                                                color: SettingsStyle.textSecondary
                                                font.pixelSize: 11
                                                font.family: SettingsStyle.fontMono
                                                text: {
                                                    if (!linkCardItem.linkObj) return ""
                                                    if (linkCardItem.linkObj.linkType === 1) {
                                                        return qsTr("Listening Port: %1").arg(linkCardItem.linkObj.localPort)
                                                    } else if (linkCardItem.linkObj.linkType === 2) {
                                                        return qsTr("Host: %1:%2").arg(linkCardItem.linkObj.host).arg(linkCardItem.linkObj.port)
                                                    } else if (linkCardItem.linkObj.linkType === 0) {
                                                        return qsTr("Port: %1 | Baud: %2").arg(linkCardItem.linkObj.portDisplayName || linkCardItem.linkObj.portName || "Serial").arg(linkCardItem.linkObj.baud)
                                                    }
                                                    return qsTr("Active: %1").arg(linkCardItem.linkObj.linkActive ? "Yes" : "No")
                                                }
                                            }
                                        }

                                        // Connect / Disconnect Action
                                        SettingsButton {
                                            text: (linkCardItem.linkObj && linkCardItem.linkObj.linkActive) ? qsTr("DISCONNECT") : qsTr("CONNECT")
                                            primary: !(linkCardItem.linkObj && linkCardItem.linkObj.linkActive)
                                            onClicked: {
                                                if (!linkCardItem.linkObj) return
                                                if (linkCardItem.linkObj.linkActive) {
                                                    QGroundControl.linkManager.disconnectLinkConfiguration(linkCardItem.linkObj)
                                                    commLinksCard.statusMessage = qsTr("Disconnected %1").arg(linkCardItem.linkObj.name)
                                                } else {
                                                    QGroundControl.linkManager.createConnectedLink(linkCardItem.linkObj)
                                                    commLinksCard.reportLinkResult(linkCardItem.linkObj)
                                                }
                                            }
                                        }

                                        // Delete Action
                                        SettingsButton {
                                            text: qsTr("DELETE")
                                            danger: true
                                            visible: linkCardItem.linkObj ? !linkCardItem.linkObj.dynamic : true
                                            onClicked: {
                                                if (!linkCardItem.linkObj) return
                                                var n = linkCardItem.linkObj.name
                                                var countBefore = QGroundControl.linkManager.linkConfigurations.count
                                                QGroundControl.linkManager.removeConfiguration(linkCardItem.linkObj)
                                                commLinksCard.statusMessage = (QGroundControl.linkManager.linkConfigurations.count < countBefore)
                                                        ? qsTr("Removed configuration: %1").arg(n)
                                                        : qsTr("Could not remove %1").arg(n)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Inline Custom Link Creator Form
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: customFormCol.implicitHeight + 28
                            radius: 8
                            color: SettingsStyle.bgInput
                            border.color: SettingsStyle.borderStrong
                            border.width: 1
                            visible: commLinksCard.showAddCustomForm

                            ColumnLayout {
                                id: customFormCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12

                                SubHeading {
                                    text: qsTr("CREATE NEW CUSTOM LINK")
                                }

                                // Mobile & Tablet friendly responsive layout
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    // 1. Link Type Toggle (UDP vs TCP)
                                    ColumnLayout {
                                        spacing: 4
                                        width: 150

                                        Text {
                                            text: qsTr("Connection Protocol")
                                            color: SettingsStyle.textSecondary
                                            font.family: SettingsStyle.fontUi
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                        }

                                        RowLayout {
                                            spacing: 4
                                            property int selectedType: 1 // 1=UDP, 2=TCP
                                            id: typeSelectorGroup

                                            SettingsButton {
                                                text: "UDP"
                                                primary: typeSelectorGroup.selectedType === 1
                                                onClicked: {
                                                    typeSelectorGroup.selectedType = 1
                                                    if (newLinkNameInput.text === "Custom TCP" || newLinkNameInput.text === "") newLinkNameInput.text = "Custom UDP"
                                                    if (newLinkPortInput.text === "5760") newLinkPortInput.text = "14551"
                                                }
                                            }

                                            SettingsButton {
                                                text: "TCP"
                                                primary: typeSelectorGroup.selectedType === 2
                                                onClicked: {
                                                    typeSelectorGroup.selectedType = 2
                                                    if (newLinkNameInput.text === "Custom UDP" || newLinkNameInput.text === "") newLinkNameInput.text = "Custom TCP"
                                                    if (newLinkPortInput.text === "14551" || newLinkPortInput.text === "14550") newLinkPortInput.text = "5760"
                                                }
                                            }
                                        }
                                    }

                                    // 2. Link Name
                                    ColumnLayout {
                                        spacing: 4
                                        width: Math.max(180, (commLinksCardCol.width - 40) * 0.28)

                                        Text {
                                            text: qsTr("Link Display Name")
                                            color: SettingsStyle.textSecondary
                                            font.family: SettingsStyle.fontUi
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgPage
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1

                                            TextInput {
                                                id: newLinkNameInput
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: SettingsStyle.textPrimary
                                                font.family: SettingsStyle.fontUi
                                                font.pixelSize: 13
                                                text: "Custom UDP"
                                            }
                                        }
                                    }

                                    // 3. Target Host (TCP Only)
                                    ColumnLayout {
                                        spacing: 4
                                        width: Math.max(160, (commLinksCardCol.width - 40) * 0.28)
                                        visible: typeSelectorGroup.selectedType === 2

                                        Text {
                                            text: qsTr("Target Host IP / Domain")
                                            color: SettingsStyle.textSecondary
                                            font.family: SettingsStyle.fontUi
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgPage
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1

                                            TextInput {
                                                id: newLinkHostInput
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: SettingsStyle.textPrimary
                                                font.pixelSize: 13
                                                font.family: SettingsStyle.fontMono
                                                text: "192.168.168.11"
                                            }
                                        }
                                    }

                                    // 4. Port Input (UDP Listen Port or TCP Target Port)
                                    ColumnLayout {
                                        spacing: 4
                                        width: 130

                                        Text {
                                            text: typeSelectorGroup.selectedType === 1 ? qsTr("UDP Listen Port") : qsTr("TCP Server Port")
                                            color: SettingsStyle.textSecondary
                                            font.family: SettingsStyle.fontUi
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgPage
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1

                                            TextInput {
                                                id: newLinkPortInput
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: SettingsStyle.textPrimary
                                                font.pixelSize: 13
                                                font.family: SettingsStyle.fontMono
                                                font.bold: true
                                                text: typeSelectorGroup.selectedType === 1 ? "14551" : "5760"
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SettingsButton {
                                        text: qsTr("ADD & CONNECT LINK")
                                        primary: true
                                        onClicked: {
                                            var name = newLinkNameInput.text.trim()
                                            var type = typeSelectorGroup.selectedType
                                            var port = parseInt(newLinkPortInput.text)
                                            if (name === "") name = type === 1 ? "Custom UDP " + port : "Custom TCP " + port
                                            if (isNaN(port) || port < 1 || port > 65535) {
                                                commLinksCard.statusMessage = qsTr("Invalid port number: %1").arg(newLinkPortInput.text)
                                                return
                                            }

                                            var cfg = QGroundControl.linkManager.createConfiguration(type, name)
                                            if (cfg) {
                                                if (type === 1) {
                                                    cfg.localPort = port
                                                } else if (type === 2) {
                                                    cfg.host = newLinkHostInput.text.trim()
                                                    cfg.port = port
                                                }
                                                cfg.autoConnect = true
                                                cfg.dynamic = false
                                                QGroundControl.linkManager.endCreateConfiguration(cfg)
                                                QGroundControl.linkManager.createConnectedLink(cfg)
                                                commLinksCard.statusMessage = qsTr("Created and connected %1").arg(name)
                                                commLinksCard.showAddCustomForm = false
                                            }
                                        }
                                    }

                                    SettingsButton {
                                        text: qsTr("CANCEL")
                                        onClicked: commLinksCard.showAddCustomForm = false
                                    }
                                }
                            }
                        }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Hardware Subsystems & Auto-Connect Controls
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm

                            SubHeading {
                                text: qsTr("HARDWARE ADAPTERS & AUTOCONNECT DAEMONS")
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 10
                                rowSpacing: 10

                                // UDP AutoConnect
                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingMd
                                    // ColumnLayout {
                                        // Layout.fillWidth: true; spacing: 2
                                        // Text { text: qsTr("UDP Daemon AutoConnect"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; font.bold: true }
                                        // Text { text: qsTr("Automatically binds default telemetry sockets upon launch"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    // }
                                    // CompanyButton {
                                        // text: (root._autoConnectSettings && root._autoConnectSettings.autoConnectUDP.rawValue) ? qsTr("UDP: ON") : qsTr("UDP: OFF")
                                        // isOutline: !(root._autoConnectSettings && root._autoConnectSettings.autoConnectUDP.rawValue)
                                        // onClicked: {
                                            // if (root._autoConnectSettings) {
                                                // root._autoConnectSettings.autoConnectUDP.rawValue = !root._autoConnectSettings.autoConnectUDP.rawValue
                                            // }
                                        // }
                                    // }
                                // }
                                SwitchRow {
                                    label: qsTr("UDP Daemon AutoConnect")
                                    checked: commLinksCard.value("autoConnectUDP", root._autoConnectSettings ? root._autoConnectSettings.autoConnectUDP.rawValue : false)
                                    onToggled: {
                                        if (root._autoConnectSettings) {
                                            var newValue = !checked
                                            commLinksCard.stage("autoConnectUDP", newValue, function() {
                                                root._autoConnectSettings.autoConnectUDP.rawValue = newValue
                                            })
                                        }
                                    }
                                }

                                // Android POSIX Serial (/dev/tty*)
                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingMd
                                    // ColumnLayout {
                                        // Layout.fillWidth: true; spacing: 2
                                        // Text { text: qsTr("Android POSIX Serial (/dev/tty*)"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; font.bold: true }
                                        // Text { text: qsTr("Required for handheld internal UART buses (Skydroid / Herelink)"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    // }
                                    // CompanyButton {
                                        // text: (root._appSettings && root._appSettings.androidUsePosixSerial && root._appSettings.androidUsePosixSerial.rawValue) ? qsTr("POSIX: ON") : qsTr("POSIX: OFF")
                                        // isOutline: !(root._appSettings && root._appSettings.androidUsePosixSerial && root._appSettings.androidUsePosixSerial.rawValue)
                                        // onClicked: {
                                            // if (root._appSettings && root._appSettings.androidUsePosixSerial) {
                                                // root._appSettings.androidUsePosixSerial.rawValue = !root._appSettings.androidUsePosixSerial.rawValue
                                                // commLinksCard.statusMessage = qsTr("POSIX Serial set to: %1 (Restart app if needed)").arg(root._appSettings.androidUsePosixSerial.rawValue ? "ON" : "OFF")
                                            // }
                                        // }
                                    // }
                                // }
                                SwitchRow {
                                    label: qsTr("Android POSIX Serial (/dev/tty*)")
                                    checked: commLinksCard.value("androidUsePosixSerial", (root._appSettings && root._appSettings.androidUsePosixSerial) ? root._appSettings.androidUsePosixSerial.rawValue : false)
                                    onToggled: {
                                        if (root._appSettings && root._appSettings.androidUsePosixSerial) {
                                            var newValue = !checked
                                            commLinksCard.stage("androidUsePosixSerial", newValue, function() {
                                                root._appSettings.androidUsePosixSerial.rawValue = newValue
                                                commLinksCard.statusMessage = qsTr("POSIX Serial set to: %1 (Restart app if needed)").arg(root._appSettings.androidUsePosixSerial.rawValue ? "ON" : "OFF")
                                            })
                                        }
                                    }
                                }

                                // Pixhawk USB
                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingMd
                                    // ColumnLayout {
                                        // Layout.fillWidth: true; spacing: 2
                                        // Text { text: qsTr("Pixhawk USB Auto-Connect"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; font.bold: true }
                                        // Text { text: qsTr("Scans for direct USB OTG flight controllers"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    // }
                                    // CompanyButton {
                                        // text: (root._autoConnectSettings && root._autoConnectSettings.autoConnectPixhawk.rawValue) ? qsTr("USB: ON") : qsTr("USB: OFF")
                                        // isOutline: !(root._autoConnectSettings && root._autoConnectSettings.autoConnectPixhawk.rawValue)
                                        // onClicked: {
                                            // if (root._autoConnectSettings) {
                                                // root._autoConnectSettings.autoConnectPixhawk.rawValue = !root._autoConnectSettings.autoConnectPixhawk.rawValue
                                            // }
                                        // }
                                    // }
                                // }
                                SwitchRow {
                                    label: qsTr("Pixhawk USB Auto-Connect")
                                    checked: commLinksCard.value("autoConnectPixhawk", root._autoConnectSettings ? root._autoConnectSettings.autoConnectPixhawk.rawValue : false)
                                    onToggled: {
                                        if (root._autoConnectSettings) {
                                            var newValue = !checked
                                            commLinksCard.stage("autoConnectPixhawk", newValue, function() {
                                                root._autoConnectSettings.autoConnectPixhawk.rawValue = newValue
                                            })
                                        }
                                    }
                                }

                                // SiK Radio
                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingMd
                                    // ColumnLayout {
                                        // Layout.fillWidth: true; spacing: 2
                                        // Text { text: qsTr("SiK Radio Auto-Connect"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; font.bold: true }
                                        // Text { text: qsTr("Scans for 433MHz/915MHz telemetry transceivers"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    // }
                                    // CompanyButton {
                                        // text: (root._autoConnectSettings && root._autoConnectSettings.autoConnectSiKRadio.rawValue) ? qsTr("RADIO: ON") : qsTr("RADIO: OFF")
                                        // isOutline: !(root._autoConnectSettings && root._autoConnectSettings.autoConnectSiKRadio.rawValue)
                                        // onClicked: {
                                            // if (root._autoConnectSettings) {
                                                // root._autoConnectSettings.autoConnectSiKRadio.rawValue = !root._autoConnectSettings.autoConnectSiKRadio.rawValue
                                            // }
                                        // }
                                    // }
                                // }
                                SwitchRow {
                                    label: qsTr("SiK Radio Auto-Connect")
                                    checked: commLinksCard.value("autoConnectSiKRadio", root._autoConnectSettings ? root._autoConnectSettings.autoConnectSiKRadio.rawValue : false)
                                    onToggled: {
                                        if (root._autoConnectSettings) {
                                            var newValue = !checked
                                            commLinksCard.stage("autoConnectSiKRadio", newValue, function() {
                                                root._autoConnectSettings.autoConnectSiKRadio.rawValue = newValue
                                            })
                                        }
                                    }
                                }
                            }
                        }

                        // Guidance Notice & Status feedback
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: routerNoticeRow.implicitHeight + 16
                            radius: 6
                            color: SettingsStyle.bgInput
                            border.color: SettingsStyle.border
                            border.width: 1
                            visible: routerNoticeText.text !== ""

                            RowLayout {
                                id: routerNoticeRow
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 7
                                    Layout.preferredHeight: 7
                                    radius: 3.5
                                    color: root._hasVehicle ? SettingsStyle.statusOk : SettingsStyle.statusIdle
                                }

                                Text {
                                    id: routerNoticeText
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    font.family: SettingsStyle.fontMono
                                    font.pixelSize: 11
                                    color: SettingsStyle.textSecondary
                                    text: {
                                        if (root._hasVehicle) {
                                            return qsTr("Vehicle telemetry link is active and communicating in real-time.")
                                        }
                                        if (commLinksCard.statusMessage !== "") {
                                            return commLinksCard.statusMessage
                                        }
                                        // return qsTr("Skydroid G30 Connection Guide: Skydroid G30 handheld unit transmits telemetry via UDP port 14551 by default (or UDP port 14451 on legacy transmitters). The app auto-listens on these ports. If your DeviceTool is configured to forward to another port, click '+ ADD CUSTOM LINK' above.")
                                        return ""
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 2. RGB PAYLOAD VIDEO STREAM
                // ------------------------------------------------------------
                SettingsSection {
                    id: rgbVideoSection
                    title: qsTr("RGB OPTICAL PAYLOAD STREAM")
                    iconName: "video"
                    statusText: QGroundControl.videoManager.decoding ? qsTr("DECODING (%1)").arg(CompanyTelemetry.resolutionStr) : qsTr("STANDBY")
                    statusKind: QGroundControl.videoManager.decoding ? "ok" : "idle"
                    showActions: true
                    onHeaderClicked: root._toggleSection(rgbVideoSection)
                    onResetRequested: {
                        var vs = root._videoSettings
                        if (!vs) {
                            return
                        }
                        // Chandipur camera address for the URL; QGC defaults for the rest
                        var defaultRtsp = "rtsp://192.168.168.119:554/live/ch0"
                        rgbVideoSection.discard()
                        rgbVideoSection.setDraft("videoSource", "RTSP Video Stream")
                        rgbVideoSection.setDraft("rtspUrl", defaultRtsp)
                        rgbVideoSection.setDraft("udpUrl", vs.udpUrl.defaultValue)
                        rgbVideoSection.setDraft("streamEnabled", vs.streamEnabled.defaultValue)
                        rgbVideoSection.stage("rgbDefaults", "", function() {
                            vs.videoSource.rawValue = "RTSP Video Stream"
                            vs.rtspUrl.rawValue = defaultRtsp
                            vs.udpUrl.rawValue = vs.udpUrl.defaultValue
                            vs.streamEnabled.rawValue = vs.streamEnabled.defaultValue
                            QGroundControl.videoManager.stopVideo()
                            if (vs.streamEnabled.rawValue) {
                                QGroundControl.videoManager.startVideo()
                            }
                        })
                    }

                    ColumnLayout {
                        id: rgbCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "video"; size: 18; color: CompanyTheme.primary }
                            // Text {
                                // text: qsTr("RGB OPTICAL PAYLOAD STREAM")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Text {
                                // text: QGroundControl.videoManager.decoding ? qsTr("DECODING (%1)").arg(CompanyTelemetry.resolutionStr) : qsTr("STANDBY")
                                // color: QGroundControl.videoManager.decoding ? CompanyTheme.success : CompanyTheme.warning
                                // font.pointSize: CompanyTheme.fontSmall
                                // font.bold: true
                            // }
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Video Stream Source Protocol Selection
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Text { text: qsTr("Video Source Protocol"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Repeater {
                                    model: [
                                        { label: "RTSP Stream", val: "RTSP Video Stream" },
                                        { label: "UDP H.264",   val: "UDP h.264 Video Stream" },
                                        { label: "UDP H.265",   val: "UDP h.265 Video Stream" },
                                        { label: "TCP-MPEG2",   val: "TCP-MPEG2 Video Stream" },
                                        { label: "Disabled",    val: "Video Stream Disabled" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isSelected: root._videoSettings && rgbVideoSection.value("videoSource", root._videoSettings.videoSource.rawValue) === modelData.val
                                        Layout.fillWidth: true
                                        height: 32
                                        radius: SettingsStyle.radiusControl
                                        color: isSelected ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                        border.color: isSelected ? Qt.rgba(1, 1, 1, 0.18) : SettingsStyle.border
                                        border.width: 1

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: isSelected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                                            font.family: SettingsStyle.fontUi
                                            font.weight: Font.DemiBold
                                            font.pixelSize: 11
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: rgbVideoSection.stage("videoSource", modelData.val, function() {
                                                if (root._videoSettings) {
                                                    root._videoSettings.videoSource.rawValue = modelData.val
                                                    if (modelData.val !== "Video Stream Disabled") {
                                                        root._videoSettings.streamEnabled.rawValue = true
                                                        QGroundControl.videoManager.stopVideo()
                                                        QGroundControl.videoManager.startVideo()
                                                    } else {
                                                        QGroundControl.videoManager.stopVideo()
                                                    }
                                                }
                                            })
                                        }
                                    }
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingSm

                            // RTSP Stream URL
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("RTSP Stream URL"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: SettingsStyle.radiusControl
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: rgbRtspUrlInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: SettingsStyle.textPrimary
                                        font.pixelSize: 13
                                        font.family: SettingsStyle.fontMono
                                        selectByMouse: true
                                        text: rgbVideoSection.value("rtspUrl", root._videoSettings ? root._videoSettings.rtspUrl.rawValue : "rtsp://127.0.0.1:8554/live")
                                        onTextEdited: rgbVideoSection.stage("rtspUrl", text, function() {
                                            if (root._videoSettings) {
                                                root._videoSettings.rtspUrl.rawValue = text
                                                if (root._videoSettings.videoSource.rawValue === "Video Stream Disabled" || root._videoSettings.videoSource.rawValue === "") {
                                                    root._videoSettings.videoSource.rawValue = "RTSP Video Stream"
                                                }
                                                QGroundControl.videoManager.stopVideo()
                                                QGroundControl.videoManager.startVideo()
                                            }
                                        })
                                    }
                                }
                            }

                            // UDP Port
                            ColumnLayout {
                                spacing: 4
                                Layout.preferredWidth: 200
                                Text { text: qsTr("UDP Port (H.264 / H.265)"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: SettingsStyle.radiusControl
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: rgbUdpPortInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: SettingsStyle.textPrimary
                                        font.pixelSize: 13
                                        font.family: SettingsStyle.fontMono
                                        selectByMouse: true
                                        text: rgbVideoSection.value("udpUrl", root._videoSettings ? root._videoSettings.udpUrl.rawValue : "5600")
                                        onTextEdited: rgbVideoSection.stage("udpUrl", text, function() {
                                            if (root._videoSettings) {
                                                root._videoSettings.udpUrl.rawValue = text
                                                if (root._videoSettings.videoSource.rawValue === "Video Stream Disabled" || root._videoSettings.videoSource.rawValue === "") {
                                                    root._videoSettings.videoSource.rawValue = "UDP h.264 Video Stream"
                                                }
                                                QGroundControl.videoManager.stopVideo()
                                                QGroundControl.videoManager.startVideo()
                                            }
                                        })
                                    }
                                }
                            }
                        }

                        // Quick Presets Row for Field Testing (Skydroid G30 / Ethernet)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: qsTr("Quick Presets:")
                                color: SettingsStyle.textSecondary
                                font.family: SettingsStyle.fontUi
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }

                            Rectangle {
                                implicitWidth: skyUdpText.implicitWidth + 22
                                height: 30
                                radius: SettingsStyle.radiusControl
                                color: "transparent"
                                border.color: SettingsStyle.borderStrong
                                border.width: 1
                                Text {
                                    id: skyUdpText
                                    anchors.centerIn: parent
                                    text: qsTr("Skydroid G30 (UDP 5600)")
                                    color: SettingsStyle.textSecondary
                                    font.family: SettingsStyle.fontUi
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        rgbVideoSection.setDraft("videoSource", "UDP h.264 Video Stream")
                                        rgbVideoSection.setDraft("udpUrl", "5600")
                                        rgbVideoSection.setDraft("streamEnabled", true)
                                        rgbVideoSection.stage("rgbPreset", "", function() {
                                        if (root._videoSettings) {
                                            root._videoSettings.videoSource.rawValue = "UDP h.264 Video Stream"
                                            root._videoSettings.udpUrl.rawValue = "5600"
                                            root._videoSettings.streamEnabled.rawValue = true
                                            QGroundControl.videoManager.stopVideo()
                                            QGroundControl.videoManager.startVideo()
                                        }
                                        })
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: skyRtspText.implicitWidth + 22
                                height: 30
                                radius: SettingsStyle.radiusControl
                                color: "transparent"
                                border.color: SettingsStyle.borderStrong
                                border.width: 1
                                Text {
                                    id: skyRtspText
                                    anchors.centerIn: parent
                                    text: qsTr("Skydroid Air Unit (RTSP 192.168.144.108)")
                                    color: SettingsStyle.textSecondary
                                    font.family: SettingsStyle.fontUi
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        rgbVideoSection.setDraft("videoSource", "RTSP Video Stream")
                                        rgbVideoSection.setDraft("rtspUrl", "rtsp://192.168.144.108:554/stream=0")
                                        rgbVideoSection.setDraft("streamEnabled", true)
                                        rgbVideoSection.stage("rgbPreset", "", function() {
                                        if (root._videoSettings) {
                                            root._videoSettings.videoSource.rawValue = "RTSP Video Stream"
                                            root._videoSettings.rtspUrl.rawValue = "rtsp://192.168.144.108:554/stream=0"
                                            root._videoSettings.streamEnabled.rawValue = true
                                            QGroundControl.videoManager.stopVideo()
                                            QGroundControl.videoManager.startVideo()
                                        }
                                        })
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: ethRtspText.implicitWidth + 22
                                height: 30
                                radius: SettingsStyle.radiusControl
                                color: "transparent"
                                border.color: SettingsStyle.borderStrong
                                border.width: 1
                                Text {
                                    id: ethRtspText
                                    anchors.centerIn: parent
                                    text: qsTr("Ethernet pMDDL (RTSP 127.0.0.1)")
                                    color: SettingsStyle.textSecondary
                                    font.family: SettingsStyle.fontUi
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        rgbVideoSection.setDraft("videoSource", "RTSP Video Stream")
                                        rgbVideoSection.setDraft("rtspUrl", "rtsp://127.0.0.1:8554/live")
                                        rgbVideoSection.setDraft("streamEnabled", true)
                                        rgbVideoSection.stage("rgbPreset", "", function() {
                                        if (root._videoSettings) {
                                            root._videoSettings.videoSource.rawValue = "RTSP Video Stream"
                                            root._videoSettings.rtspUrl.rawValue = "rtsp://127.0.0.1:8554/live"
                                            root._videoSettings.streamEnabled.rawValue = true
                                            QGroundControl.videoManager.stopVideo()
                                            QGroundControl.videoManager.startVideo()
                                        }
                                        })
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: gremsyRtspText.implicitWidth + 22
                                height: 30
                                radius: SettingsStyle.radiusControl
                                color: "transparent"
                                border.color: SettingsStyle.borderStrong
                                border.width: 1
                                Text {
                                    id: gremsyRtspText
                                    anchors.centerIn: parent
                                    text: qsTr("Gremsy VIO G1 (RTSP 192.168.144.240)")
                                    color: SettingsStyle.textSecondary
                                    font.family: SettingsStyle.fontUi
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        rgbVideoSection.setDraft("videoSource", "RTSP Video Stream")
                                        rgbVideoSection.setDraft("rtspUrl", "rtsp://192.168.144.240:8554/payload")
                                        rgbVideoSection.setDraft("streamEnabled", true)
                                        rgbVideoSection.stage("rgbPreset", "", function() {
                                        if (root._videoSettings) {
                                            root._videoSettings.videoSource.rawValue = "RTSP Video Stream"
                                            root._videoSettings.rtspUrl.rawValue = "rtsp://192.168.144.240:8554/payload"
                                            root._videoSettings.streamEnabled.rawValue = true
                                            QGroundControl.videoManager.stopVideo()
                                            QGroundControl.videoManager.startVideo()
                                        }
                                        if (root._netSettings) {
                                            root._netSettings.setEoVideoUrl("rtsp://192.168.144.240:8554/payload")
                                            root._netSettings.setIrVideoUrl("rtsp://192.168.144.240:8554/payload_ir")
                                            root._netSettings.setThermalVideoUrl("rtsp://192.168.144.240:8554/payload_ir")
                                        }
                                        })
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true
                                Text { text: qsTr("Video Stream Decode Engine"); color: SettingsStyle.textPrimary; font.family: SettingsStyle.fontUi; font.weight: Font.DemiBold; font.pixelSize: 12 }
                                // Text { text: qsTr("Enable GStreamer video pipeline decoding for primary camera viewport"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                            }

                            SettingsButton {
                                text: qsTr("RESTART VIDEO")
                                onClicked: {
                                    QGroundControl.videoManager.stopVideo()
                                    QGroundControl.videoManager.startVideo()
                                }
                            }

                            Text {
                                text: _streamSwitch.checked ? qsTr("STREAM: ENABLED") : qsTr("STREAM: DISABLED")
                                color: _streamSwitch.checked ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                font.family: SettingsStyle.fontUi
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }

                            SettingsSwitch {
                                id: _streamSwitch
                                checked: rgbVideoSection.value("streamEnabled", root._videoSettings ? root._videoSettings.streamEnabled.rawValue : false)
                                onToggled: {
                                    var newValue = !checked
                                    rgbVideoSection.stage("streamEnabled", newValue, function() {
                                    if (root._videoSettings) {
                                        root._videoSettings.streamEnabled.rawValue = newValue
                                        if (root._videoSettings.streamEnabled.rawValue) {
                                            if (root._videoSettings.videoSource.rawValue === "Video Stream Disabled" || root._videoSettings.videoSource.rawValue === "") {
                                                root._videoSettings.videoSource.rawValue = "RTSP Video Stream"
                                            }
                                            QGroundControl.videoManager.startVideo()
                                        } else {
                                            QGroundControl.videoManager.stopVideo()
                                        }
                                    }
                                    })
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 3a. GREMSY VIO G1 CAMERA (Chandipur build only)
                // ------------------------------------------------------------
                SettingsSection {
                    id: vioSection
                    visible: root._isChandipurBuild
                    title: qsTr("GREMSY VIO G1 CAMERA")
                    iconName: "camera"
                    statusText: !root._vioUi ? qsTr("SIMULATED PAYLOAD") : (root._payload && root._payload.cameraConnected ? qsTr("CAMERA CONNECTED") : qsTr("NO CAMERA HEARTBEAT"))
                    statusKind: (root._vioUi && root._payload && root._payload.cameraConnected) ? "ok" : (root._vioUi ? "warn" : "idle")
                    showActions: true
                    showFooter: root._vioUi && root._gremsyVio !== null
                    onHeaderClicked: root._toggleSection(vioSection)
                    onResetRequested: {
                        // GremsyVioPayloadAdapter defaults: VIO camera, RTSP host, ports 14566 / 14565, EO + IR recording
                        vioSection.discard()
                        vioSection.stage("vioAdapter", true, function() { vioAdapterSettings.enabled = true })
                        var vio = root._gremsyVio
                        if (vio) {
                            vioSection.stage("vio_host", "", function() { vio.vioHost = "" })
                            vioSection.stage("vio_port", "14566", function() { vio.vioPort = 14566 })
                            vioSection.stage("vio_localPort", "14565", function() { vio.vioLocalPort = 14565 })
                        }
                        var payload = root._payload
                        if (payload && root._vioUi) {
                            vioSection.stage("recSource", "BOTH", function() { payload.setCameraRecordSource("BOTH") })
                        }
                    }

                    footer: [
                        Text {
                            text: qsTr("VIDEO:")
                            color: SettingsStyle.textMuted
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        },
                        FooterText {
                            text: root._gremsyVio ? root._gremsyVio.videoUrl : ""
                            color: SettingsStyle.textPrimary
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        },
                        Text {
                            text: qsTr("CONTROL:")
                            color: SettingsStyle.textMuted
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        },
                        FooterText {
                            text: root._gremsyVio ? (root._gremsyVio.vioHost + ":" + root._gremsyVio.vioPort) : ""
                            color: SettingsStyle.textPrimary
                        }
                    ]

                    ColumnLayout {
                        id: vioCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "video"; size: 18; color: CompanyTheme.primary }
                            // Text {
                                // text: qsTr("GREMSY VIO G1 CAMERA")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Text {
                                // text: !root._vioUi ? qsTr("SIMULATED PAYLOAD") : (root._payload && root._payload.cameraConnected ? qsTr("CAMERA CONNECTED") : qsTr("NO CAMERA HEARTBEAT"))
                                // color: (root._vioUi && root._payload && root._payload.cameraConnected) ? CompanyTheme.success : CompanyTheme.warning
                                // font.pointSize: CompanyTheme.fontSmall
                                // font.bold: true
                            // }
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Payload adapter choice (applied on next start)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm
                            Text {
                                text: qsTr("Payload source")
                                color: SettingsStyle.textSecondary
                                font.family: SettingsStyle.fontUi
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                Layout.fillWidth: true
                            }
                            Repeater {
                                model: [
                                    { value: true,  label: qsTr("VIO G1 CAMERA") },
                                    { value: false, label: qsTr("SIMULATED") }
                                ]
                                delegate: Rectangle {
                                    id: adapterBtn
                                    required property var modelData
                                    readonly property bool isSelected: vioSection.value("vioAdapter", vioAdapterSettings.enabled) === adapterBtn.modelData.value
                                    implicitWidth: adapterBtnText.implicitWidth + 24
                                    height: 30
                                    radius: SettingsStyle.radiusControl
                                    color: adapterBtn.isSelected ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                    border.color: adapterBtn.isSelected ? Qt.rgba(1, 1, 1, 0.18) : SettingsStyle.border
                                    border.width: 1
                                    Text {
                                        id: adapterBtnText
                                        anchors.centerIn: parent
                                        text: adapterBtn.modelData.label
                                        color: adapterBtn.isSelected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                                        font.family: SettingsStyle.fontUi
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: vioSection.stage("vioAdapter", adapterBtn.modelData.value, function() { vioAdapterSettings.enabled = adapterBtn.modelData.value })
                                    }
                                }
                            }
                        }

                        Notice {
                            visible: vioAdapterSettings.enabled !== root._vioUi
                            text: qsTr("Restart IZI GCS to apply the payload source change.")
                            kind: "warn"
                        }

                        GridLayout {
                            visible: root._vioUi && root._gremsyVio !== null
                            Layout.fillWidth: true
                            columns: root._isNarrow ? 1 : 3
                            columnSpacing: 12
                            rowSpacing: 10

                            Repeater {
                                model: [
                                    { key: "host",      label: qsTr("Camera IP override (blank = RTSP URL host)") },
                                    { key: "port",      label: qsTr("Camera MAVLink port (UDP)") },
                                    { key: "localPort", label: qsTr("GCS local port (UDP)") }
                                ]
                                delegate: ColumnLayout {
                                    id: vioField
                                    required property var modelData
                                    spacing: 4
                                    Layout.fillWidth: true
                                    Text { text: vioField.modelData.label; color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 36
                                        radius: SettingsStyle.radiusControl
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.borderStrong
                                        border.width: 1
                                        TextInput {
                                            id: vioInput
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            anchors.leftMargin: 11
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: SettingsStyle.textPrimary
                                            font.pixelSize: 13
                                            font.family: SettingsStyle.fontMono
                                            selectByMouse: true
                                            clip: true
                                            readonly property string _draftKey: "vio_" + vioField.modelData.key
                                            text: vioSection.value(vioInput._draftKey, vioInput.storedValue())

                                            function storedValue() {
                                                if (!root._gremsyVio) return ""
                                                if (vioField.modelData.key === "host") return root._gremsyVio.vioHostOverride
                                                if (vioField.modelData.key === "port") return String(root._gremsyVio.vioPort)
                                                return String(root._gremsyVio.vioLocalPort)
                                            }

                                            onTextEdited: vioSection.stage(vioInput._draftKey, text, function() {
                                                if (!root._gremsyVio) return
                                                if (vioField.modelData.key === "host") {
                                                    root._gremsyVio.vioHost = text.trim()
                                                } else if (vioField.modelData.key === "port") {
                                                    root._gremsyVio.vioPort = parseInt(text)
                                                } else {
                                                    root._gremsyVio.vioLocalPort = parseInt(text)
                                                }
                                                // Typing breaks the text binding; show what was actually stored (e.g. URL -> IP)
                                                if (vioField.modelData.key !== "host" || root._gremsyVio.vioHostError === "") {
                                                    text = vioInput.storedValue()
                                                }
                                            })

                                            Connections {
                                                target: root._gremsyVio
                                                function onLinkSettingsChanged() {
                                                    if (!vioInput.activeFocus && !vioSection.hasDraft(vioInput._draftKey)) {
                                                        vioInput.text = vioInput.storedValue()
                                                    }
                                                }
                                            }

                                            // Saving writes `text` directly, so re-read the shown value after Save / Cancel / Reset
                                            Connections {
                                                target: vioSection
                                                function onRevisionChanged() {
                                                    vioInput.text = vioSection.value(vioInput._draftKey, vioInput.storedValue())
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            visible: root._vioUi && root._gremsyVio !== null
                                     && (root._gremsyVio.vioHostOverride !== "" || root._gremsyVio.vioHostError !== "")
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            Text {
                                Layout.fillWidth: true
                                visible: root._gremsyVio !== null && root._gremsyVio.vioHostError !== ""
                                text: root._gremsyVio ? root._gremsyVio.vioHostError : ""
                                color: SettingsStyle.statusError
                                font.family: SettingsStyle.fontUi
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }
                            Item {
                                Layout.fillWidth: true
                                visible: root._gremsyVio === null || root._gremsyVio.vioHostError === ""
                            }
                            SettingsButton {
                                text: qsTr("USE RTSP HOST")
                                onClicked: vioSection.stage("vio_host", "", function() { root._gremsyVio.vioHost = "" })
                            }
                        }

                        // Text {
                            // visible: root._vioUi && root._gremsyVio !== null
                            // Layout.fillWidth: true
                            // text: root._gremsyVio
                                  // ? qsTr("Video: %1   |   Camera control: %2:%3").arg(root._gremsyVio.videoUrl).arg(root._gremsyVio.vioHost).arg(root._gremsyVio.vioPort)
                                  // : ""
                            // color: CompanyTheme.textSecondary
                            // font.pointSize: CompanyTheme.fontSmall
                            // font.family: CompanyTheme.fontMono
                            // elide: Text.ElideRight
                        // }

                        // Which sensor the camera writes to its SD card
                        RowLayout {
                            visible: root._vioUi
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm
                            Text {
                                text: qsTr("Camera SD recording source")
                                color: SettingsStyle.textSecondary
                                font.family: SettingsStyle.fontUi
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                Layout.fillWidth: true
                            }
                            Repeater {
                                model: [
                                    { id: "BOTH", label: qsTr("EO + IR") },
                                    { id: "EO",   label: qsTr("EO") },
                                    { id: "IR",   label: qsTr("IR") },
                                    { id: "OSD",  label: qsTr("OSD") }
                                ]
                                delegate: Rectangle {
                                    id: recSrcBtn
                                    required property var modelData
                                    readonly property bool isSelected: root._payload !== null && vioSection.value("recSource", root._payload.cameraRecordSource) === recSrcBtn.modelData.id
                                    implicitWidth: recSrcText.implicitWidth + 24
                                    height: 30
                                    radius: SettingsStyle.radiusControl
                                    color: recSrcBtn.isSelected ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                    border.color: recSrcBtn.isSelected ? Qt.rgba(1, 1, 1, 0.18) : SettingsStyle.border
                                    border.width: 1
                                    Text {
                                        id: recSrcText
                                        anchors.centerIn: parent
                                        text: recSrcBtn.modelData.label
                                        color: recSrcBtn.isSelected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                                        font.family: SettingsStyle.fontUi
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: vioSection.stage("recSource", recSrcBtn.modelData.id, function() {
                                            if (root._payload) {
                                                root._payload.setCameraRecordSource(recSrcBtn.modelData.id)
                                            }
                                        })
                                    }
                                }
                            }
                        }

                        Notice {
                            visible: root._vioUi
                            text: qsTr("Do not also add the \"Gremsy G1 (UDP 14565)\" comm link: this camera link already uses the local port.")
                        }

                        Notice {
                            visible: root._vioUi && root._gremsyVio !== null && root._gremsyVio.lastError !== ""
                            text: qsTr("Last camera error: ") + (root._gremsyVio ? root._gremsyVio.lastError : "")
                            kind: "error"
                        }
                    }
                }

                // ------------------------------------------------------------
                // 3b. DAYLIGHT CAMERA LENS CALIBRATION
                // ------------------------------------------------------------
                SettingsSection {
                    id: lensSection
                    title: qsTr("CAMERA LENS CALIBRATION")
                    iconName: "camera"
                    statusText: LensCalibration.loaded ? qsTr("CALIBRATED") : qsTr("NOT CALIBRATED")
                    statusKind: LensCalibration.loaded ? "ok" : "idle"
                    onHeaderClicked: root._toggleSection(lensSection)

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        Notice {
                            text: qsTr("Corrects the bending of a wide-angle lens, so that double-click aiming and splash locations stay accurate near the edges of the daylight picture. Take at least 10 pictures of a printed checkerboard on the Image Acquisition page with the camera zoomed fully out, then run tools/calibrate_lens.py on them and import the result here.")
                        }

                        Notice {
                            visible: LensCalibration.loaded
                            text: LensCalibration.summary + qsTr(". Used only while the camera is zoomed fully out.")
                        }

                        Notice {
                            visible: LensCalibration.loaded && CompanyTelemetry.hasRgbHfov
                                     && !LensCalibration.fits(CompanyTelemetry.rgbHfov, true)
                            text: qsTr("Not in use now: the camera reports a view %1° wide, or shows the thermal or dual picture.").arg(CompanyTelemetry.rgbHfov.toFixed(1))
                            kind: "warn"
                        }

                        Notice {
                            id: lensErrorNotice
                            visible: text !== ""
                            kind: "error"
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            SettingsButton {
                                text: qsTr("Import calibration")
                                primary: true
                                onClicked: {
                                    lensErrorNotice.text = ""
                                    lensImportDialog.openForLoad()
                                }
                            }

                            SettingsButton {
                                text: qsTr("Remove")
                                enabled: LensCalibration.loaded
                                onClicked: LensCalibration.remove()
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 3. THERMAL IR PAYLOAD STREAM
                // ------------------------------------------------------------
                SettingsSection {
                    id: thermalSection
                    visible: !root._vioUi
                    title: qsTr("THERMAL IR PAYLOAD STREAM")
                    iconName: "satellite"
                    statusText: QGroundControl.videoManager.hasThermal ? qsTr("THERMAL ACTIVE") : qsTr("THERMAL STANDBY")
                    statusKind: QGroundControl.videoManager.hasThermal ? "ok" : "idle"
                    showActions: true
                    onHeaderClicked: root._toggleSection(thermalSection)
                    onResetRequested: {
                        var ns = root._netSettings
                        if (!ns) {
                            return
                        }
                        // Chandipur camera channels (EO ch0 / IR ch1); thermal endpoint as the page's own default
                        thermalSection.discard()
                        thermalSection.stage("eoUrl", "rtsp://192.168.168.119:554/live/ch0", function() { ns.setEoVideoUrl("rtsp://192.168.168.119:554/live/ch0") })
                        thermalSection.stage("irUrl", "rtsp://192.168.168.119:554/live/ch1", function() { ns.setIrVideoUrl("rtsp://192.168.168.119:554/live/ch1") })
                        thermalSection.stage("thermalUrl", "rtsp://192.168.168.119:8554/thermal", function() { ns.setThermalVideoUrl("rtsp://192.168.168.119:8554/thermal") })
                        thermalSection.stage("thermalPort", "8554", function() { ns.setThermalVideoPort(8554) })
                    }

                    ColumnLayout {
                        id: thermalCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "satellite"; size: 18; color: CompanyTheme.warning }
                            // Text {
                                // text: qsTr("THERMAL IR PAYLOAD STREAM")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Text {
                                // text: QGroundControl.videoManager.hasThermal ? qsTr("THERMAL ACTIVE") : qsTr("THERMAL STANDBY")
                                // color: QGroundControl.videoManager.hasThermal ? CompanyTheme.success : CompanyTheme.warning
                                // font.pointSize: CompanyTheme.fontSmall
                                // font.bold: true
                            // }
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingSm

                            // Normal / EO Stream URL
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("Normal / EO Camera URL (RTSP)"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: SettingsStyle.radiusControl
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: eoUrlInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: SettingsStyle.textPrimary
                                        font.pixelSize: 13
                                        font.family: SettingsStyle.fontMono
                                        selectByMouse: true
                                        text: thermalSection.value("eoUrl", root._netSettings ? root._netSettings.eoVideoUrl : "rtsp://192.168.168.119:554/live/ch0")
                                        onTextEdited: thermalSection.stage("eoUrl", text, function() {
                                            if (root._netSettings) {
                                                root._netSettings.setEoVideoUrl(text)
                                            }
                                        })
                                    }
                                }
                            }

                            // IR Camera (Night Vision) Stream URL
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("IR Camera URL (Night Vision RTSP)"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: SettingsStyle.radiusControl
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: irUrlInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: SettingsStyle.textPrimary
                                        font.pixelSize: 13
                                        font.family: SettingsStyle.fontMono
                                        selectByMouse: true
                                        text: thermalSection.value("irUrl", root._netSettings ? root._netSettings.irVideoUrl : "rtsp://192.168.168.119:554/live/ch1")
                                        onTextEdited: thermalSection.stage("irUrl", text, function() {
                                            if (root._netSettings) {
                                                root._netSettings.setIrVideoUrl(text)
                                            }
                                        })
                                    }
                                }
                            }

                            // Thermal Stream Endpoint URL
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("Thermal Stream Endpoint URL (RTSP / UDP)"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: SettingsStyle.radiusControl
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: thermalUrlInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: SettingsStyle.textPrimary
                                        font.pixelSize: 13
                                        font.family: SettingsStyle.fontMono
                                        selectByMouse: true
                                        text: thermalSection.value("thermalUrl", root._netSettings ? root._netSettings.thermalVideoUrl : "rtsp://192.168.168.119:8554/thermal")
                                        onTextEdited: thermalSection.stage("thermalUrl", text, function() {
                                            if (root._netSettings) {
                                                root._netSettings.setThermalVideoUrl(text)
                                            }
                                        })
                                    }
                                }
                            }

                            // Thermal Stream Port
                            ColumnLayout {
                                spacing: 4
                                Layout.preferredWidth: 200
                                Text { text: qsTr("Thermal Stream Port"); color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 11; font.weight: Font.Medium }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: SettingsStyle.radiusControl
                                    color: SettingsStyle.bgInput
                                    border.color: SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: thermalPortInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: SettingsStyle.textPrimary
                                        font.pixelSize: 13
                                        font.family: SettingsStyle.fontMono
                                        selectByMouse: true
                                        text: thermalSection.value("thermalPort", root._netSettings ? root._netSettings.thermalVideoPort.toString() : "8554")
                                        onTextEdited: thermalSection.stage("thermalPort", text, function() {
                                            var p = parseInt(text)
                                            if (p >= 1 && p <= 65535 && root._netSettings) {
                                                root._netSettings.setThermalVideoPort(p)
                                            }
                                        })
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 4. UDP TELEMETRY OUTPUT (CHANDIPUR FORWARDING)
                // ------------------------------------------------------------
                SettingsSection {
                    id: udpSection
                    title: qsTr("UDP TELEMETRY BROADCAST")
                    iconName: "flight"
                    statusText: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? qsTr("BROADCASTING") : qsTr("MUTED")
                    statusKind: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? "ok" : "idle"
                    showActions: true
                    canSave: !root._netSettings || root._netSettings.isValidIPv4(destIpInput.text)
                    onHeaderClicked: root._toggleSection(udpSection)
                    onResetRequested: {
                        // CompanyNetworkSettings defaults
                        var ns = root._netSettings
                        if (!ns) {
                            return
                        }
                        udpSection.discard()
                        udpSection.stage("udpEnabled", false, function() { ns.setUdpTelemetryEnabled(false) })
                        udpSection.stage("udpDestIp", "127.0.0.1", function() { ns.setUdpTelemetryDestIP("127.0.0.1") })
                        udpSection.stage("udpDestPort", "14445", function() { ns.setUdpTelemetryDestPort(14445) })
                        udpSection.stage("udpRate", 5, function() { ns.setUdpTelemetryRateHz(5) })
                    }

                    ColumnLayout {
                        id: fwdCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "flight"; size: 18; color: CompanyTheme.info }
                            // Text {
                                // text: qsTr("UDP TELEMETRY BROADCAST (CHANDIPUR EVALUATION)")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Rectangle {
                                // implicitWidth: 100
                                // implicitHeight: 24
                                // radius: CompanyTheme.radiusSm
                                // color: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? CompanyTheme.successDim : CompanyTheme.bgCardSecondary
                                // border.color: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? CompanyTheme.success : CompanyTheme.borderCard
                                // border.width: 1
                                // Text {
                                    // anchors.centerIn: parent
                                    // text: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? qsTr("BROADCASTING") : qsTr("MUTED")
                                    // color: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? CompanyTheme.success : CompanyTheme.textMuted
                                    // font.pointSize: CompanyTheme.fontTiny
                                    // font.bold: true
                                // }
                            // }
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            SwitchRow {
                                label: qsTr("Forward MAVLink / CSV Telemetry Stream")
                                checked: udpSection.value("udpEnabled", root._netSettings ? root._netSettings.udpTelemetryEnabled : false)
                                onToggled: {
                                    var newValue = !checked
                                    udpSection.stage("udpEnabled", newValue, function() {
                                    if (root._netSettings) {
                                        root._netSettings.setUdpTelemetryEnabled(newValue)
                                    }
                                    })
                                }
                            }
                            // ColumnLayout {
                                // spacing: 2
                                // Layout.fillWidth: true
                                // Text { text: qsTr("Forward MAVLink / CSV Telemetry Stream"); color: CompanyTheme.textPrimary; font.bold: true; font.pointSize: CompanyTheme.fontSmall }
                                // Text { text: qsTr("Transmit real-time telemetry stream packets to external radar or range monitoring software"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                            // }

                            // CompanyButton {
                                // text: (root._netSettings && root._netSettings.udpTelemetryEnabled) ? qsTr("FORWARDING: ON") : qsTr("FORWARDING: OFF")
                                // isOutline: !(root._netSettings && root._netSettings.udpTelemetryEnabled)
                                // onClicked: {
                                    // if (root._netSettings) {
                                        // root._netSettings.setUdpTelemetryEnabled(!root._netSettings.udpTelemetryEnabled)
                                    // }
                                // }
                            // }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingSm

                            // Destination IP
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                RowLayout {
                                    Text { text: qsTr("Destination IPv4 Address"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall; Layout.fillWidth: true }
                                    Text {
                                        visible: root._netSettings && !root._netSettings.isValidIPv4(destIpInput.text)
                                        text: qsTr("INVALID IP")
                                        color: SettingsStyle.statusError
                                        font.family: SettingsStyle.fontUi
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: (root._netSettings && root._netSettings.isValidIPv4(destIpInput.text)) ? SettingsStyle.borderStrong : SettingsStyle.statusError
                                    border.width: 1
                                    TextInput {
                                        id: destIpInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        selectByMouse: true
                                        text: udpSection.value("udpDestIp", root._netSettings ? root._netSettings.udpTelemetryDestIP : "127.0.0.1")
                                        onTextEdited: udpSection.stage("udpDestIp", text, function() {
                                            if (root._netSettings && root._netSettings.isValidIPv4(text)) {
                                                root._netSettings.setUdpTelemetryDestIP(text)
                                            }
                                        })
                                    }
                                }
                            }

                            // Destination Port
                            ColumnLayout {
                                spacing: 4
                                Layout.preferredWidth: 160
                                Text { text: qsTr("Destination UDP Port"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1
                                    TextInput {
                                        id: destPortInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        selectByMouse: true
                                        text: udpSection.value("udpDestPort", root._netSettings ? root._netSettings.udpTelemetryDestPort.toString() : "14445")
                                        onTextEdited: udpSection.stage("udpDestPort", text, function() {
                                            var p = parseInt(text)
                                            if (p >= 1024 && p <= 65535 && root._netSettings) {
                                                root._netSettings.setUdpTelemetryDestPort(p)
                                            }
                                        })
                                    }
                                }
                            }

                            // Transmission Rate
                            ColumnLayout {
                                spacing: 4
                                Layout.preferredWidth: 220
                                Text { text: qsTr("Transmission Rate"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                RowLayout {
                                    spacing: 4
                                    Repeater {
                                        model: [1, 2, 5, 10]
                                        delegate: Rectangle {
                                            id: fwdRateBtn
                                            required property int modelData
                                            readonly property bool isSelected: root._netSettings !== null && udpSection.value("udpRate", root._netSettings.udpTelemetryRateHz) === fwdRateBtn.modelData
                                            implicitWidth: 52
                                            implicitHeight: 34
                                            radius: SettingsStyle.radiusControl
                                            color: isSelected ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                            border.color: isSelected ? Qt.rgba(1, 1, 1, 0.18) : SettingsStyle.border
                                            border.width: 1
                                            Text {
                                                anchors.centerIn: parent
                                                text: fwdRateBtn.modelData + " Hz"
                                                color: fwdRateBtn.isSelected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                                font.family: SettingsStyle.fontUi
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: udpSection.stage("udpRate", fwdRateBtn.modelData, function() {
                                                    if (root._netSettings) {
                                                        root._netSettings.setUdpTelemetryRateHz(fwdRateBtn.modelData)
                                                    }
                                                })
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Live Telemetry Output Status & Metrics Strip
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: 8
                            color: SettingsStyle.bgFooter
                            border.color: (root._dataOutput && root._dataOutput.lastError.length > 0) ? SettingsStyle.statusError : SettingsStyle.border
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: CompanyTheme.spacingMd

                                RowLayout {
                                    spacing: 6
                                    Rectangle {
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: (root._dataOutput && root._dataOutput.isStreaming) ? SettingsStyle.statusOk : SettingsStyle.statusIdle
                                    }
                                    Text {
                                        text: (root._dataOutput && root._dataOutput.isStreaming) ? qsTr("BROADCAST ACTIVE") : qsTr("BROADCAST IDLE")
                                        color: (root._dataOutput && root._dataOutput.isStreaming) ? SettingsStyle.statusOk : SettingsStyle.statusIdle
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.bold: true
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("Packets Sent:"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        text: root._dataOutput ? root._dataOutput.packetsSent.toString() : "0"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.family: CompanyTheme.fontMono
                                        font.bold: true
                                    }
                                }

                                Rectangle { width: 1; height: 16; color: CompanyTheme.borderSubtle }

                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("Bytes Sent:"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        text: root._dataOutput ? (root._dataOutput.bytesSent > 1048576 ? (root._dataOutput.bytesSent / 1048576).toFixed(1) + " MB" : (root._dataOutput.bytesSent / 1024).toFixed(1) + " KB") : "0 KB"
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.family: CompanyTheme.fontMono
                                    }
                                }

                                Rectangle { width: 1; height: 16; color: CompanyTheme.borderSubtle }

                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("ICD Schema:"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        text: qsTr("IZI TEST V1 (PENDING DRDO ICD)")
                                        color: SettingsStyle.textSecondary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.family: CompanyTheme.fontMono
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 5. HIGH-SPEED ETHERNET LOG & PAYLOAD OFFLOAD
                // ------------------------------------------------------------
                SettingsSection {
                    id: ethSection
                    title: qsTr("HIGH-SPEED ETHERNET LOG & PAYLOAD OFFLOAD")
                    iconName: "signal"
                    statusText: (root._netSettings && root._netSettings.ethernetLogEnabled) ? qsTr("ENABLED") : qsTr("DISABLED")
                    statusKind: (root._netSettings && root._netSettings.ethernetLogEnabled) ? "ok" : "idle"
                    showActions: true
                    canSave: !root._netSettings || root._netSettings.isValidIPv4(ethDroneIpInput.text.trim())
                    onHeaderClicked: root._toggleSection(ethSection)
                    onResetRequested: {
                        // CompanyNetworkSettings defaults, with the Chandipur drone address
                        var ns = root._netSettings
                        if (!ns) {
                            return
                        }
                        ethSection.discard()
                        ethSection.stage("ethEnabled", true, function() { ns.setEthernetLogEnabled(true) })
                        ethSection.stage("ethDroneIp", "192.168.168.240", function() { ns.setEthernetLogDroneIP("192.168.168.240") })
                        ethSection.stage("ethPort", "14550", function() { ns.setEthernetLogPort(14550) })
                        ethSection.stage("ethHttpPort", "8080", function() { ns.setEthernetLogHttpPort(8080) })
                        ethSection.stage("ethAutoOffload", true, function() { ns.setEthernetLogAutoOffload(true) })
                    }

                    ColumnLayout {
                        id: ethLogCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "signal"; size: 18; color: CompanyTheme.success }
                            // Text {
                                // text: qsTr("HIGH-SPEED ETHERNET LOG & PAYLOAD OFFLOAD")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // StatusBadge {
                                // text: (root._netSettings && root._netSettings.ethernetLogEnabled) ? qsTr("ENABLED") : qsTr("DISABLED")
                                // badgeColor: (root._netSettings && root._netSettings.ethernetLogEnabled) ? CompanyTheme.success : CompanyTheme.textMuted
                            // }
                        // }

                        // Text {
                            // text: qsTr("High-bandwidth Ethernet data path for rapid onboard .bin flight log & payload acquisition (prevents IP conflicts with range networks).")
                            // color: CompanyTheme.textSecondary
                            // font.pointSize: CompanyTheme.fontBody
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingSm

                            // Drone Ethernet IPv4 Address (Configurable to prevent IP conflict)
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("Drone / Payload IP Address"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                    Text {
                                        visible: root._netSettings && !root._netSettings.isValidIPv4(ethDroneIpInput.text)
                                        text: qsTr("(Invalid IPv4)")
                                        color: SettingsStyle.statusError
                                        font.family: SettingsStyle.fontUi
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: (root._netSettings && !root._netSettings.isValidIPv4(ethDroneIpInput.text)) ? SettingsStyle.statusError : SettingsStyle.borderStrong
                                    border.width: 1
                                    TextInput {
                                        id: ethDroneIpInput
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        text: ethSection.value("ethDroneIp", root._netSettings ? root._netSettings.ethernetLogDroneIP : "192.168.168.2")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        verticalAlignment: TextInput.AlignVCenter
                                        onTextEdited: ethSection.stage("ethDroneIp", text, function() {
                                            if (root._netSettings && (root._netSettings.isValidIPv4(text.trim()) || root._netSettings.isValidHost(text.trim()))) {
                                                root._netSettings.setEthernetLogDroneIP(text.trim())
                                            }
                                        })
                                    }
                                }
                            }

                            // MAVLink FTP Port (UDP)
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("MAVLink FTP Port (UDP)"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1
                                    TextInput {
                                        id: ethLogPortInput
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        text: ethSection.value("ethPort", root._netSettings ? root._netSettings.ethernetLogPort.toString() : "14550")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        verticalAlignment: TextInput.AlignVCenter
                                        onTextEdited: ethSection.stage("ethPort", text, function() {
                                            var p = parseInt(text.trim())
                                            if (root._netSettings && root._netSettings.isValidPort(p)) {
                                                root._netSettings.setEthernetLogPort(p)
                                            }
                                        })
                                    }
                                }
                            }

                            // Direct HTTP / TCP Port
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("Companion HTTP Offload Port"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1
                                    TextInput {
                                        id: ethHttpPortInput
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        text: ethSection.value("ethHttpPort", root._netSettings ? root._netSettings.ethernetLogHttpPort.toString() : "8080")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        verticalAlignment: TextInput.AlignVCenter
                                        onTextEdited: ethSection.stage("ethHttpPort", text, function() {
                                            var p = parseInt(text.trim())
                                            if (root._netSettings && root._netSettings.isValidPort(p)) {
                                                root._netSettings.setEthernetLogHttpPort(p)
                                            }
                                        })
                                    }
                                }
                            }
                        }

                        // Switches and Action Row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            // // Enable Toggle
                            // RowLayout {
                                // spacing: CompanyTheme.spacingSm
                                // Switch {
                                    // id: ethLogEnableSwitch
                                    // checked: root._netSettings ? root._netSettings.ethernetLogEnabled : true
                                    // onToggled: {
                                        // if (root._netSettings) root._netSettings.setEthernetLogEnabled(checked)
                                    // }
                                // }
                                // Text {
                                    // text: qsTr("Enable High-Speed Offload")
                                    // color: CompanyTheme.textPrimary
                                    // font.pointSize: CompanyTheme.fontSmall
                                    // font.bold: true
                                // }
                            // }

                            // // Auto-Offload Toggle
                            // RowLayout {
                                // spacing: CompanyTheme.spacingSm
                                // Switch {
                                    // id: ethAutoOffloadSwitch
                                    // checked: root._netSettings ? root._netSettings.ethernetLogAutoOffload : true
                                    // onToggled: {
                                        // if (root._netSettings) root._netSettings.setEthernetLogAutoOffload(checked)
                                    // }
                                // }
                                // Text {
                                    // text: qsTr("Auto-Offload Post-Flight")
                                    // color: CompanyTheme.textPrimary
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }
                            // }

                            // Item { Layout.fillWidth: true }

                            SwitchRow {
                                id: ethLogEnableSwitch
                                label: qsTr("Enable High-Speed Offload")
                                checked: ethSection.value("ethEnabled", root._netSettings ? root._netSettings.ethernetLogEnabled : true)
                                onToggled: {
                                    var newValue = !checked
                                    ethSection.stage("ethEnabled", newValue, function() {
                                        if (root._netSettings) root._netSettings.setEthernetLogEnabled(newValue)
                                    })
                                }
                            }

                            SwitchRow {
                                id: ethAutoOffloadSwitch
                                label: qsTr("Auto-Offload Post-Flight")
                                checked: ethSection.value("ethAutoOffload", root._netSettings ? root._netSettings.ethernetLogAutoOffload : true)
                                onToggled: {
                                    var newValue = !checked
                                    ethSection.stage("ethAutoOffload", newValue, function() {
                                        if (root._netSettings) root._netSettings.setEthernetLogAutoOffload(newValue)
                                    })
                                }
                            }

                            // Quick Action Button
                            SettingsButton {
                                text: qsTr("Save & Test Link")
                                small: false
                                onClicked: {
                                    if (root._netSettings) {
                                        var conflict = root._netSettings.checkIpConflict(ethDroneIpInput.text.trim())
                                        if (conflict.length > 0) {
                                            QGroundControl.showMessageDialog(root, qsTr("IP Conflict Detected"), conflict + "\n\n" + qsTr("Choose a different approved static IP or switch to DHCP / Hostname."))
                                            return
                                        }
                                        root._netSettings.saveSettings()
                                        QGroundControl.showMessageDialog(root, qsTr("Ethernet Configuration"), qsTr("High-speed Ethernet configuration updated.\nMode: %1\nDrone Host/IP: %2\nMAVLink Port: %3\nHTTP Offload: %4").arg(root._netSettings.ethernetIpMode).arg(root._netSettings.ethernetLogDroneIP).arg(root._netSettings.ethernetLogPort).arg(root._netSettings.ethernetLogHttpPort))
                                    }
                                }
                            }
                        }

                        // IP Addressing Mode (DHCP vs Approved Static IP) & Conflict Guard
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                text: qsTr("IP Addressing Mode:")
                                color: CompanyTheme.textSecondary
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: true
                            }

                            Button {
                                text: qsTr("DHCP / Hostname")
                                highlighted: !root._netSettings || root._netSettings.ethernetIpMode !== "Approved Static IP"
                                onClicked: {
                                    if (root._netSettings) root._netSettings.setEthernetIpMode("DHCP / Hostname")
                                }
                            }

                            Button {
                                text: qsTr("Approved Static IP")
                                highlighted: root._netSettings && root._netSettings.ethernetIpMode === "Approved Static IP"
                                onClicked: {
                                    if (root._netSettings) root._netSettings.setEthernetIpMode("Approved Static IP")
                                }
                            }

                            SwitchRow {
                                visible: root._netSettings && root._netSettings.ethernetIpMode === "Approved Static IP"
                                label: qsTr("Static IP Approved (No Conflict)")
                                checked: root._netSettings ? root._netSettings.ethernetStaticIpApproved : false
                                onToggled: {
                                    if (root._netSettings) root._netSettings.setEthernetStaticIpApproved(!checked)
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        // Live Local Interface IP Conflict Warning Banner
                        Rectangle {
                            Layout.fillWidth: true
                            readonly property string _conflictMsg: (root._netSettings && root._netSettings.ethernetIpMode === "Approved Static IP")
                                ? root._netSettings.checkIpConflict(ethDroneIpInput.text.trim())
                                : ""
                            visible: _conflictMsg.length > 0
                            implicitHeight: 32
                            radius: 6
                            color: CompanyTheme.dangerDim
                            border.color: CompanyTheme.danger
                            border.width: 1
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                text: parent._conflictMsg
                                color: CompanyTheme.danger
                                font.pointSize: 8.5
                                font.bold: true
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }
                        }

                        // Fast Direct Ethernet Offload Actions (.bin + Payload Media)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            SettingsButton {
                                text: qsTr("Fast Offload .bin Log (Ethernet)")
                                onClicked: {
                                    if (typeof companyFlightLogManager !== "undefined" && companyFlightLogManager) {
                                        companyFlightLogManager.downloadDirectEthernet(0)
                                    }
                                }
                            }

                            SettingsButton {
                                text: qsTr("Offload Payload Media (Photos/Video)")
                                onClicked: {
                                    if (typeof companyFlightLogManager !== "undefined" && companyFlightLogManager) {
                                        companyFlightLogManager.downloadPayloadDataEthernet()
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                visible: typeof companyFlightLogManager !== "undefined" && companyFlightLogManager && companyFlightLogManager.payloadOffloadStatus.length > 0
                                text: (typeof companyFlightLogManager !== "undefined" && companyFlightLogManager) ? companyFlightLogManager.payloadOffloadStatus : ""
                                color: CompanyTheme.textSecondary
                                font.pointSize: 8.5
                                elide: Text.ElideMiddle
                            }
                        }

                        // Operational Status Pill Bar
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            radius: 8
                            color: SettingsStyle.bgFooter
                            border.color: SettingsStyle.border
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: CompanyTheme.spacingMd
                                anchors.rightMargin: CompanyTheme.spacingMd
                                spacing: CompanyTheme.spacingLg

                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("Link Transport:"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        text: (typeof companyFlightLogManager !== "undefined" && companyFlightLogManager) ? companyFlightLogManager.activeTransportName : qsTr("DISCONNECTED")
                                        color: (typeof companyFlightLogManager !== "undefined" && companyFlightLogManager && companyFlightLogManager.isEthernetLink) ? SettingsStyle.statusOk : SettingsStyle.textPrimary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.family: CompanyTheme.fontMono
                                        font.bold: true
                                    }
                                }

                                Rectangle { width: 1; height: 16; color: CompanyTheme.borderSubtle }

                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("Offload Throughput:"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        text: (typeof companyFlightLogManager !== "undefined" && companyFlightLogManager && companyFlightLogManager.isEthernetLink) ? qsTr("~100 Mbps (Wire Speed)") : qsTr("57.6 kbps (Serial)")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.family: CompanyTheme.fontMono
                                    }
                                }

                                Rectangle { width: 1; height: 16; color: CompanyTheme.borderSubtle }

                                RowLayout {
                                    spacing: 4
                                    Text { text: qsTr("Network Isolation:"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny }
                                    Text {
                                        text: qsTr("CONFIGURABLE (NO IP CONFLICT)")
                                        color: SettingsStyle.textPrimary
                                        font.pointSize: CompanyTheme.fontTiny
                                        font.family: CompanyTheme.fontMono
                                        font.bold: true
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 6. STORAGE DIRECTORIES
                // ------------------------------------------------------------
                SettingsSection {
                    id: storageSection
                    title: qsTr("STORAGE DIRECTORIES & LOG LOCATIONS")
                    iconName: "logs"
                    onHeaderClicked: root._toggleSection(storageSection)

                    ColumnLayout {
                        id: storageCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "logs"; size: 18; color: CompanyTheme.secondaryBlue }
                            // Text {
                                // text: qsTr("STORAGE DIRECTORIES & LOG LOCATIONS")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                        // }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Telemetry CSV Path
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd
                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true
                                Text { text: qsTr("Telemetry CSV Logs Directory"); color: SettingsStyle.textPrimary; font.family: SettingsStyle.fontUi; font.weight: Font.DemiBold; font.pixelSize: 12 }
                                Text {
                                    text: root._appSettings ? root._appSettings.telemetrySavePath : "/home/Documents/Telemetry"
                                    color: SettingsStyle.textMuted
                                    font.pixelSize: 11
                                    font.family: SettingsStyle.fontMono
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }
                            SettingsButton {
                                text: qsTr("Open Telemetry Folder")
                                onClicked: {
                                    if (CompanyCsvLogger) {
                                        CompanyCsvLogger.openLogFolder()
                                    }
                                }
                            }
                        }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Onboard Flight Logs Path
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd
                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true
                                Text { text: qsTr("Onboard Dataflash Logs Directory"); color: SettingsStyle.textPrimary; font.family: SettingsStyle.fontUi; font.weight: Font.DemiBold; font.pixelSize: 12 }
                                Text {
                                    text: root._appSettings ? root._appSettings.logSavePath : "/home/Documents/Logs"
                                    color: SettingsStyle.textMuted
                                    font.pixelSize: 11
                                    font.family: SettingsStyle.fontMono
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }
                            SettingsButton {
                                text: qsTr("Open Logs Folder")
                                onClicked: {
                                    if (root._appSettings) {
                                        Qt.openUrlExternally("file://" + root._appSettings.logSavePath)
                                    }
                                }
                            }
                        }

                        // Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderSubtle }

                        // Photo / Snapshot Path
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd
                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true
                                Text { text: qsTr("Camera Snapshots & Metadata Directory"); color: SettingsStyle.textPrimary; font.family: SettingsStyle.fontUi; font.weight: Font.DemiBold; font.pixelSize: 12 }
                                Text {
                                    text: root._appSettings ? root._appSettings.photoSavePath : "/home/Documents/Photo"
                                    color: SettingsStyle.textMuted
                                    font.pixelSize: 11
                                    font.family: SettingsStyle.fontMono
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                            }
                            SettingsButton {
                                text: qsTr("Open Photos Folder")
                                onClicked: {
                                    if (root._appSettings) {
                                        Qt.openUrlExternally("file://" + root._appSettings.photoSavePath)
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 6. PMDDL (POINT-TO-MULTIPOINT DIGITAL DATA LINK)
                // ------------------------------------------------------------
                SettingsSection {
                    id: pmddlSection
                    title: qsTr("PMDDL TACTICAL DATA LINK (INTERFACE BOUNDARY)")
                    iconName: "fleet"
                    statusText: root._netSettings ? root._netSettings.pmddlStatusText : qsTr("STANDBY")
                    statusKind: "idle"
                    showActions: true
                    canSave: !root._netSettings || root._netSettings.isValidIPv4(pmddlIpInput.text)
                    onHeaderClicked: root._toggleSection(pmddlSection)
                    onResetRequested: {
                        // CompanyNetworkSettings defaults
                        var ns = root._netSettings
                        if (!ns) {
                            return
                        }
                        pmddlSection.discard()
                        pmddlSection.stage("pmddlMode", "STANDBY", function() { ns.setPmddlLinkMode("STANDBY") })
                        pmddlSection.stage("pmddlIp", "192.168.1.10", function() { ns.setPmddlRemoteIP("192.168.1.10") })
                        pmddlSection.stage("pmddlPort", "14555", function() { ns.setPmddlDataPort(14555) })
                    }

                    ColumnLayout {
                        id: pmddlCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm
                            // IconVector { name: "fleet"; size: 18; color: CompanyTheme.warning }
                            // Text {
                                // text: qsTr("PMDDL TACTICAL DATA LINK (INTERFACE BOUNDARY)")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Rectangle {
                                // implicitWidth: 120
                                // implicitHeight: 24
                                // radius: CompanyTheme.radiusSm
                                // color: CompanyTheme.bgCardSecondary
                                // border.color: CompanyTheme.borderCard
                                // border.width: 1
                                // Text {
                                    // anchors.centerIn: parent
                                    // text: root._netSettings ? root._netSettings.pmddlStatusText : qsTr("STANDBY")
                                    // color: CompanyTheme.warning
                                    // font.pointSize: CompanyTheme.fontTiny
                                    // font.bold: true
                                // }
                            // }
                        // }

                        // // Boundary Disclaimer Card
                        // Rectangle {
                            // Layout.fillWidth: true
                            // implicitHeight: 36
                            // radius: CompanyTheme.radiusSm
                            // color: Qt.rgba(0.96, 0.62, 0.04, 0.10)
                            // border.color: Qt.rgba(0.96, 0.62, 0.04, 0.35)
                            // border.width: 1

                            // RowLayout {
                                // anchors.fill: parent
                                // anchors.margins: 8
                                // spacing: 8
                                // IconVector { name: "flight"; size: 14; color: CompanyTheme.warning }
                                // Text {
                                    // text: qsTr("TACTICAL DATA LINK INTERFACE BOUNDARY — NO PROPRIETARY PACKET FORMAT ASSUMED")
                                    // color: CompanyTheme.warning
                                    // font.pointSize: CompanyTheme.fontTiny
                                    // font.bold: true
                                    // Layout.fillWidth: true
                                // }
                            // }
                        // }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: CompanyTheme.spacingMd
                            rowSpacing: CompanyTheme.spacingSm

                            // Operating Mode
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                Text { text: qsTr("Link Operating Mode"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        spacing: 2
                                        Repeater {
                                            model: ["STANDBY", "AIRBORNE", "GROUND", "DISABLED"]
                                            delegate: Rectangle {
                                                id: pmddlModeBtn
                                                required property string modelData
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                readonly property bool isSelected: root._netSettings !== null && pmddlSection.value("pmddlMode", root._netSettings.pmddlLinkMode) === pmddlModeBtn.modelData
                                                radius: 5
                                                color: isSelected ? SettingsStyle.bgSelected : "transparent"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: pmddlModeBtn.modelData
                                                    color: pmddlModeBtn.isSelected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                                                    font.family: SettingsStyle.fontUi
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: pmddlSection.stage("pmddlMode", pmddlModeBtn.modelData, function() {
                                                        if (root._netSettings) {
                                                            root._netSettings.setPmddlLinkMode(pmddlModeBtn.modelData)
                                                        }
                                                    })
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Transceiver IP
                            ColumnLayout {
                                spacing: 4
                                Layout.fillWidth: true
                                RowLayout {
                                    Text { text: qsTr("Transceiver Remote IP"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall; Layout.fillWidth: true }
                                    Text {
                                        visible: root._netSettings && !root._netSettings.isValidIPv4(pmddlIpInput.text)
                                        text: qsTr("INVALID IP")
                                        color: SettingsStyle.statusError
                                        font.family: SettingsStyle.fontUi
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: (root._netSettings && root._netSettings.isValidIPv4(pmddlIpInput.text)) ? SettingsStyle.borderStrong : SettingsStyle.statusError
                                    border.width: 1
                                    TextInput {
                                        id: pmddlIpInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        selectByMouse: true
                                        text: pmddlSection.value("pmddlIp", root._netSettings ? root._netSettings.pmddlRemoteIP : "192.168.1.10")
                                        onTextEdited: pmddlSection.stage("pmddlIp", text, function() {
                                            if (root._netSettings && root._netSettings.isValidIPv4(text)) {
                                                root._netSettings.setPmddlRemoteIP(text)
                                            }
                                        })
                                    }
                                }
                            }

                            // Data Port
                            ColumnLayout {
                                spacing: 4
                                Layout.preferredWidth: 160
                                Text { text: qsTr("Data Port"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34
                                    radius: CompanyTheme.radiusSm
                                    color: CompanyTheme.bgInput
                                    border.color: CompanyTheme.borderCard
                                    border.width: 1
                                    TextInput {
                                        id: pmddlPortInput
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.family: CompanyTheme.fontMono
                                        selectByMouse: true
                                        text: pmddlSection.value("pmddlPort", root._netSettings ? root._netSettings.pmddlDataPort.toString() : "14555")
                                        onTextEdited: pmddlSection.stage("pmddlPort", text, function() {
                                            var p = parseInt(text)
                                            if (p >= 1024 && p <= 65535 && root._netSettings) {
                                                root._netSettings.setPmddlDataPort(p)
                                            }
                                        })
                                    }
                                }
                            }
                        }
                        }
                    }
                    }

                    // ================================================================
                    // SUB-TAB C: OFFLINE MAPS & TILE CACHE (PHASE 8A ARCHITECTURE)
                    // ================================================================
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: CompanyTheme.spacingMd
                        visible: root.activeSubTab === "OFFLINE_MAPS"

                        SectionToolbar { title: qsTr("OFFLINE MAPS") }

                        // 0. AIR-GAPPED / STRICT OFFLINE MODE (NO INTERNET)
                        SettingsSection {
                            id: airGappedSection
                            title: qsTr("AIR-GAPPED OFFLINE MODE (NO INTERNET)")
                            iconName: "shield"
                            readonly property bool _isOfflineOnly: typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings && CompanyNetworkSettings.offlineOnlyMode
                            statusText: _isOfflineOnly ? qsTr("OFFLINE ONLY") : qsTr("ONLINE ALLOWED")
                            statusKind: _isOfflineOnly ? "ok" : "warn"
                            expanded: true
                            onHeaderClicked: root._toggleSection(airGappedSection)

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("When enabled, IZIGCS blocks all outbound internet connections (map tile servers, weather, airspace API, OpenSky) and renders maps strictly from the local offline SQLite cache (qgcMapCache.db) and imported .qgctiledb map packs.")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontSmall
                                    wrapMode: Text.WordWrap
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SwitchRow {
                                        Layout.fillWidth: true
                                        label: qsTr("Strict Offline-Only Mode (Block All Internet Traffic)")
                                        checked: airGappedSection._isOfflineOnly
                                        onToggled: {
                                            if (typeof CompanyNetworkSettings !== "undefined" && CompanyNetworkSettings) {
                                                CompanyNetworkSettings.offlineOnlyMode = !CompanyNetworkSettings.offlineOnlyMode
                                            }
                                        }
                                    }

                                    SettingsButton {
                                        text: qsTr("Import .qgctiledb Map Pack")
                                        enabled: !root._currentlyImportOrExporting
                                        onClicked: importFileDialog.open()
                                    }
                                }
                            }
                        }

                        // 1. OFFLINE MAP ENGINE STATUS & METRICS CARD
                        SettingsSection {
                            id: mapCacheSection
                            title: qsTr("OFFLINE MAP CACHE & CHANDIPUR TILE ENGINE")
                            iconName: "map"
                            statusText: root._currentlyImportOrExporting ? qsTr("IMPORTING") : qsTr("READY")
                            statusKind: root._currentlyImportOrExporting ? "warn" : "ok"
                            expanded: true
                            onHeaderClicked: root._toggleSection(mapCacheSection)

                            ColumnLayout {
                                id: mapOverviewCol
                                Layout.fillWidth: true
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingSm

                                    // IconVector {
                                        // name: "map"
                                        // size: 18
                                        // color: CompanyTheme.primary
                                    // }

                                    // ColumnLayout {
                                        // spacing: 1
                                        // Layout.fillWidth: true
                                        // Text {
                                            // text: qsTr("OFFLINE MAP CACHE & CHANDIPUR TILE ENGINE")
                                            // color: CompanyTheme.textPrimary
                                            // font.pointSize: CompanyTheme.fontH2
                                            // font.bold: true
                                        // }
                                        // Text {
                                            // text: qsTr("Local SQLite tile database (qgcMapCache.db) provides instant, seamless mapping when disconnected from the internet")
                                            // color: CompanyTheme.textSecondary
                                            // font.pointSize: CompanyTheme.fontSmall
                                        // }
                                    // }

                                    Item { Layout.fillWidth: true }

                                    SettingsButton {
                                        text: qsTr("Reload Tile Sets")
                                        // isOutline: true
                                        enabled: !root._currentlyImportOrExporting
                                        onClicked: {
                                            if (root._mapEngineManager) {
                                                root._mapEngineManager.loadTileSets()
                                            }
                                        }
                                    }
                                }

                                // Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.borderCard }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    // Tile 1: Installed Tile Sets
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 64
                                        radius: 8
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.border
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: CompanyTheme.spacingSm
                                            spacing: 2

                                            Text {
                                                text: qsTr("INSTALLED TILE SETS")
                                                color: CompanyTheme.textMuted
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                            Text {
                                                text: root._mapEngineManager && root._mapEngineManager.tileSets ? root._mapEngineManager.tileSets.count.toString() : "0"
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontH2
                                                font.bold: true
                                                font.family: CompanyTheme.fontMono
                                            }
                                            Text {
                                                text: qsTr("sets")
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: 8
                                            }
                                        }
                                    }

                                    // Tile 2: Total Cached Tiles
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 64
                                        radius: 8
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.border
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: CompanyTheme.spacingSm
                                            spacing: 2

                                            Text {
                                                text: qsTr("TOTAL CACHED TILES")
                                                color: CompanyTheme.textMuted
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                            Text {
                                                text: root._mapEngineManager ? root._mapEngineManager.tileCountStr : "0"
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontH2
                                                font.bold: true
                                                font.family: CompanyTheme.fontMono
                                            }
                                            Text {
                                                text: qsTr("tiles")
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: 8
                                            }
                                        }
                                    }

                                    // Tile 3: Disk Cache Size
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 64
                                        radius: 8
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.border
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: CompanyTheme.spacingSm
                                            spacing: 2

                                            Text {
                                                text: qsTr("DISK CACHE SIZE")
                                                color: CompanyTheme.textMuted
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                            Text {
                                                text: root._mapEngineManager ? root._mapEngineManager.tileSizeStr : "0 MB"
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontH2
                                                font.bold: true
                                                font.family: CompanyTheme.fontMono
                                            }
                                            Text {
                                                text: qsTr("storage")
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: 8
                                            }
                                        }
                                    }

                                    // Tile 4: Offline Status
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 64
                                        radius: 8
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.border
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: CompanyTheme.spacingSm
                                            spacing: 2

                                            Text {
                                                text: qsTr("OFFLINE STATUS")
                                                color: CompanyTheme.textMuted
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTr("READY")
                                                color: CompanyTheme.success
                                                font.pointSize: CompanyTheme.fontH2
                                                font.bold: true
                                                font.family: CompanyTheme.fontMono
                                            }
                                            Text {
                                                text: qsTr("zero-net")
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: 8
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 2. OFFLINE MAP PACKAGE IMPORT WORKFLOW CARD
                        SettingsSection {
                            id: mapImportSection
                            title: qsTr("IMPORT OFFLINE MAP PACKAGE")
                            iconName: "logs"
                            statusText: root._currentlyImportOrExporting ? qsTr("IMPORTING") : ""
                            statusKind: "warn"
                            onHeaderClicked: root._toggleSection(mapImportSection)

                            ColumnLayout {
                                id: importWorkflowCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm

                                    // IconVector {
                                        // name: "logs"
                                        // size: 18
                                        // color: CompanyTheme.primary
                                    // }

                                    // ColumnLayout {
                                        // spacing: 1
                                        // Layout.fillWidth: true
                                        // Text {
                                            // text: qsTr("IMPORT OFFLINE MAP PACKAGE")
                                            // color: CompanyTheme.textPrimary
                                            // font.pointSize: CompanyTheme.fontH2
                                            // font.bold: true
                                        // }
                                        // Text {
                                            // text: qsTr("Ingest pre-packaged satellite imagery and elevation terrain files (.qct, .zip, .tar.gz) into the local QGC map cache")
                                            // color: CompanyTheme.textSecondary
                                            // font.pointSize: CompanyTheme.fontSmall
                                        // }
                                    // }
                                // }

                                // Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.borderCard }

                                // Import Action Row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SettingsButton {
                                        text: qsTr("Select Map Package (.qct / .zip / .tar.gz)")
                                        primary: true
                                        small: false
                                        enabled: !root._currentlyImportOrExporting
                                        onClicked: {
                                            if (root._mapEngineManager) {
                                                root._mapEngineManager.resetAction()
                                            }
                                            mapImportDialog.openForLoad()
                                        }
                                    }

                                    Text {
                                        text: qsTr("Supported formats: QGC Tile Set (*.qct), Archive (*.zip, *.tar.gz, *.tgz)")
                                        color: CompanyTheme.textMuted
                                        font.pointSize: CompanyTheme.fontSmall
                                        Layout.fillWidth: true
                                    }
                                }

                                // Active Import Progress Banner
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    visible: root._currentlyImportOrExporting
                                    radius: CompanyTheme.radiusSm
                                    color: Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.15)
                                    border.color: CompanyTheme.primary
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: CompanyTheme.spacingMd
                                        spacing: CompanyTheme.spacingMd

                                        IconVector {
                                            name: "signal"
                                            size: 16
                                            color: CompanyTheme.primary
                                        }

                                        ColumnLayout {
                                            spacing: 2
                                            Layout.fillWidth: true

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text {
                                                    text: qsTr("Ingesting Map Package into Local Cache...")
                                                    color: CompanyTheme.textPrimary
                                                    font.pointSize: CompanyTheme.fontSmall
                                                    font.bold: true
                                                }
                                                Item { Layout.fillWidth: true }
                                                Text {
                                                    text: "%1%".arg(root._mapEngineManager ? root._mapEngineManager.actionProgress : 0)
                                                    color: CompanyTheme.primary
                                                    font.pointSize: CompanyTheme.fontSmall
                                                    font.family: CompanyTheme.fontMono
                                                    font.bold: true
                                                }
                                            }

                                            // Progress bar track
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 6
                                                radius: 3
                                                color: CompanyTheme.bgCardSecondary

                                                Rectangle {
                                                    height: parent.height
                                                    radius: 3
                                                    color: CompanyTheme.primary
                                                    width: parent.width * (root._mapEngineManager ? Math.max(0, Math.min(100, root._mapEngineManager.actionProgress)) / 100.0 : 0)
                                                }
                                            }
                                        }
                                    }
                                }

                                // Error Banner
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 40
                                    visible: root._mapEngineManager && root._mapEngineManager.errorMessage !== ""
                                    radius: CompanyTheme.radiusSm
                                    color: Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.15)
                                    border.color: CompanyTheme.danger
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: CompanyTheme.spacingMd
                                        spacing: CompanyTheme.spacingSm

                                        Text {
                                            text: qsTr("Import Error: %1").arg(root._mapEngineManager ? root._mapEngineManager.errorMessage : "")
                                            color: CompanyTheme.danger
                                            font.pointSize: CompanyTheme.fontSmall
                                            font.bold: true
                                            Layout.fillWidth: true
                                        }

                                        SettingsButton {
                                            text: qsTr("Dismiss")
                                            // isOutline: true
                                            onClicked: {
                                                if (root._mapEngineManager) {
                                                    root._mapEngineManager.errorMessage = ""
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 3. INSTALLED TILE SETS LIST CARD
                        SettingsSection {
                            id: tileSetsSection
                            title: qsTr("INSTALLED TILE SETS")
                            iconName: "layers"
                            onHeaderClicked: root._toggleSection(tileSetsSection)

                            ColumnLayout {
                                id: tileSetsListCol
                                Layout.fillWidth: true
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingSm

                                    // Text {
                                        // text: qsTr("INSTALLED TILE SETS")
                                        // color: CompanyTheme.textPrimary
                                        // font.pointSize: CompanyTheme.fontH2
                                        // font.bold: true
                                    // }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        text: qsTr("Stored in ~/.local/share/QGroundControl.org/QGroundControl/qgcMapCache.db")
                                        color: SettingsStyle.textMuted
                                        font.pixelSize: 11
                                        font.family: SettingsStyle.fontMono
                                    }
                                }

                                // Rectangle { Layout.fillWidth: true; height: 1; color: CompanyTheme.borderCard }

                                // Empty State
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingSm
                                    visible: !root._mapEngineManager || !root._mapEngineManager.tileSets || root._mapEngineManager.tileSets.count === 0

                                    Item { Layout.preferredHeight: 12 }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: qsTr("NO CUSTOM TILE SETS INSTALLED")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontBody
                                        font.bold: true
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: qsTr("Import a Chandipur range tile set package above for complete offline mission planning.")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                    }
                                    Item { Layout.preferredHeight: 12 }
                                }

                                // Repeater for Installed Tile Sets
                                Repeater {
                                    model: root._mapEngineManager ? root._mapEngineManager.tileSets : null

                                    Rectangle {
                                        id: tileSetRow
                                        required property var object
                                        required property int index

                                        Layout.fillWidth: true
                                        implicitHeight: 44
                                        radius: CompanyTheme.radiusSm
                                        color: index % 2 === 0 ? "transparent" : CompanyTheme.bgCardSecondary
                                        border.color: CompanyTheme.borderCard
                                        border.width: 1

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: CompanyTheme.spacingMd
                                            spacing: CompanyTheme.spacingMd

                                            Text {
                                                text: tileSetRow.object ? tileSetRow.object.name : ""
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontSmall
                                                font.bold: true
                                                Layout.fillWidth: true
                                            }

                                            Text {
                                                text: tileSetRow.object ? tileSetRow.object.mapTypeStr : ""
                                                color: CompanyTheme.textSecondary
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.family: CompanyTheme.fontMono
                                                Layout.preferredWidth: 140
                                            }

                                            Text {
                                                text: (tileSetRow.object && tileSetRow.object.totalTileCountStr) ? tileSetRow.object.totalTileCountStr : "0"
                                                color: CompanyTheme.primary
                                                font.pointSize: CompanyTheme.fontSmall
                                                font.family: CompanyTheme.fontMono
                                                font.bold: true
                                                Layout.preferredWidth: 100
                                            }

                                            Text {
                                                text: (tileSetRow.object && tileSetRow.object.totalTilesSizeStr) ? tileSetRow.object.totalTilesSizeStr : "0 B"
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontSmall
                                                font.family: CompanyTheme.fontMono
                                                Layout.preferredWidth: 90
                                            }

                                            SettingsButton {
                                                text: qsTr("Delete")
                                                // isOutline: true
                                                danger: true
                                                enabled: !tileSetRow.object.deleting && !root._currentlyImportOrExporting
                                                onClicked: {
                                                    if (root._mapEngineManager && tileSetRow.object) {
                                                        root._mapEngineManager.deleteTileSet(tileSetRow.object)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ================================================================
                    // MAP OVERLAYS: FACILITY AIRSPACE ZONES
                    // ================================================================
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: CompanyTheme.spacingMd
                        visible: root.activeSubTab === "MAP_OVERLAYS"

                        Rectangle {
                            Layout.fillWidth: true
                            radius: CompanyTheme.radiusMd
                            color: CompanyTheme.bgCard
                            border.color: CompanyTheme.borderCard
                            border.width: 1
                            implicitHeight: airspaceSettingsCol.implicitHeight + CompanyTheme.spacingLg * 2

                            ColumnLayout {
                                id: airspaceSettingsCol
                                anchors.fill: parent
                                anchors.margins: CompanyTheme.spacingLg
                                spacing: CompanyTheme.spacingMd

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingSm

                                    IconVector { name: "map"; size: 18; color: CompanyTheme.primary }
                                    Text {
                                        text: qsTr("AIRSPACE MAP ZONES")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontH2
                                        font.bold: true
                                        Layout.fillWidth: true
                                    }
                                    Switch {
                                        checked: FacilityAirspaceData.enabled
                                        onToggled: FacilityAirspaceData.enabled = checked
                                    }
                                }

                                Text {
                                    text: qsTr("Show facility airspace zones on the tactical and mission-planning maps.")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontBody
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        // MAP OVERLAYS: OPENSKY NEARBY AIRCRAFT
                        Rectangle {
                            Layout.fillWidth: true
                            radius: CompanyTheme.radiusMd
                            color: CompanyTheme.bgCard
                            border.color: CompanyTheme.borderCard
                            border.width: 1
                            implicitHeight: openSkySettingsCol.implicitHeight + CompanyTheme.spacingLg * 2

                            ColumnLayout {
                                id: openSkySettingsCol
                                anchors.fill: parent
                                anchors.margins: CompanyTheme.spacingLg
                                spacing: CompanyTheme.spacingMd

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingSm

                                    IconVector { name: "compass"; size: 18; color: CompanyTheme.primary }
                                    Text {
                                        text: qsTr("OPENSKY NEARBY AIRCRAFT")
                                        color: CompanyTheme.textPrimary
                                        font.pointSize: CompanyTheme.fontH2
                                        font.bold: true
                                        Layout.fillWidth: true
                                    }
                                    Switch {
                                        checked: OpenSkyData.enabled
                                        onToggled: OpenSkyData.enabled = checked
                                    }
                                }

                                Text {
                                    text: qsTr("Monitor nearby aircraft on the tactical and mission-planning maps using OpenSky Network.")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontBody
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: {
                                                if (!OpenSkyData.enabled) return qsTr("OpenSky monitoring disabled")
                                                if (OpenSkyData.loading && OpenSkyData.aircraftCount === 0) return qsTr("Scanning OpenSky traffic…")
                                                if (OpenSkyData.errorMessage.length > 0 && OpenSkyData.aircraftCount === 0) return qsTr("Traffic data unavailable")
                                                if (OpenSkyData.nearbyWarningCount > 0) {
                                                    return qsTr("%1 aircraft detected (%2 within 5 km)").arg(OpenSkyData.aircraftCount).arg(OpenSkyData.nearbyWarningCount)
                                                }
                                                return qsTr("%1 aircraft nearby").arg(OpenSkyData.aircraftCount)
                                            }
                                            color: OpenSkyData.nearbyWarningCount > 0
                                                   ? CompanyTheme.danger
                                                   : (OpenSkyData.errorMessage.length > 0 ? CompanyTheme.warning : CompanyTheme.textPrimary)
                                            font.pointSize: CompanyTheme.fontBody
                                            font.bold: true
                                        }

                                        Text {
                                            visible: OpenSkyData.enabled && OpenSkyData.nearestSummary.length > 0
                                            text: qsTr("Nearest: %1").arg(OpenSkyData.nearestSummary)
                                            color: OpenSkyData.nearbyWarningCount > 0 ? CompanyTheme.danger : CompanyTheme.textMuted
                                            font.pointSize: CompanyTheme.fontSmall
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            visible: OpenSkyData.errorMessage.length > 0
                                            text: OpenSkyData.errorMessage
                                            color: CompanyTheme.warning
                                            font.pointSize: CompanyTheme.fontSmall
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    CompanyButton {
                                        text: OpenSkyData.loading ? qsTr("Refreshing…") : qsTr("Refresh")
                                        isOutline: true
                                        enabled: OpenSkyData.enabled && !OpenSkyData.loading
                                        onClicked: OpenSkyData.refresh()
                                    }
                                }
                            }
                        }
                    }

                    // ================================================================
                    // SUB-TAB F: SAFETY (AUTOMATIC MISSION GEOFENCE)
                    // ================================================================
                    ColumnLayout {
                        id: safetySettingsCol
                        Layout.fillWidth: true
                        spacing: CompanyTheme.spacingMd
                        visible: root.activeSubTab === "SAFETY"

                        SectionToolbar { title: qsTr("SAFETY & GEOFENCE") }

                        SettingsSection {
                            id: safetyGeoFenceSection
                            title: qsTr("AUTOMATIC MISSION GEOFENCE")
                            iconName: "shield"
                            statusText: (root._netSettings && root._netSettings.geoFenceEnabled)
                                        ? qsTr("ACTIVE · %1 m FROM DRONE").arg(Math.round(root._netSettings.geoFenceDiameterM))
                                        : qsTr("DISABLED")
                            statusKind: (root._netSettings && root._netSettings.geoFenceEnabled) ? "ok" : "idle"
                            expanded: true
                            onHeaderClicked: root._toggleSection(safetyGeoFenceSection)

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                Text {
                                    text: qsTr("When enabled, a circular inclusion GeoFence is calculated from the drone's center point outward by the configured distance for every mission, shown on both the Mission Planner and Fly maps, and uploaded with the mission.")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontBody
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                SwitchRow {
                                    label: qsTr("Enable GeoFence for Every Mission")
                                    checked: root._netSettings ? root._netSettings.geoFenceEnabled : false
                                    onToggled: {
                                        if (root._netSettings) {
                                            root._netSettings.setGeoFenceEnabled(!root._netSettings.geoFenceEnabled)
                                        }
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: CompanyTheme.spacingMd
                                    rowSpacing: CompanyTheme.spacingSm

                                    ColumnLayout {
                                        spacing: 4
                                        Layout.fillWidth: true
                                        Text {
                                            text: qsTr("GeoFence Distance from Drone Center (m)")
                                            color: CompanyTheme.textSecondary
                                            font.pointSize: CompanyTheme.fontSmall
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            radius: CompanyTheme.radiusSm
                                            color: CompanyTheme.bgInput
                                            border.color: geoFenceDiameterInput.acceptableInput ? SettingsStyle.borderStrong : SettingsStyle.statusError
                                            border.width: 1

                                            TextInput {
                                                id: geoFenceDiameterInput
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontBody
                                                font.family: CompanyTheme.fontMono
                                                selectByMouse: true
                                                validator: DoubleValidator { bottom: 20.0; top: 50000.0; decimals: 1 }
                                                text: root._netSettings ? root._netSettings.geoFenceDiameterM.toFixed(0) : "500"
                                                onEditingFinished: {
                                                    var val = parseFloat(text)
                                                    if (isFinite(val) && val >= 20.0 && val <= 50000.0 && root._netSettings) {
                                                        root._netSettings.setGeoFenceDiameterM(val)
                                                    } else if (root._netSettings) {
                                                        text = root._netSettings.geoFenceDiameterM.toFixed(0)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        spacing: 4
                                        Layout.fillWidth: true
                                        Text {
                                            text: qsTr("Fence Boundary Summary")
                                            color: CompanyTheme.textSecondary
                                            font.pointSize: CompanyTheme.fontSmall
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            implicitHeight: 36
                                            radius: CompanyTheme.radiusSm
                                            color: CompanyTheme.bgCardSecondary
                                            border.color: CompanyTheme.borderCard
                                            border.width: 1

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 10
                                                text: root._netSettings
                                                      ? qsTr("%1 m from drone center  (Total span: %2 m)").arg(root._netSettings.geoFenceRadiusM.toFixed(0)).arg((root._netSettings.geoFenceRadiusM * 2.0).toFixed(0))
                                                      : qsTr("500 m from drone center")
                                                color: (root._netSettings && root._netSettings.geoFenceEnabled) ? CompanyTheme.primary : CompanyTheme.textMuted
                                                font.pointSize: CompanyTheme.fontBody
                                                font.family: CompanyTheme.fontMono
                                                font.bold: true
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("Quick Presets:")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                    }

                                    Repeater {
                                        model: [200, 500, 1000, 2000, 5000]
                                        delegate: Rectangle {
                                            required property int modelData
                                            readonly property bool isCurrent: root._netSettings && Math.abs(root._netSettings.geoFenceDiameterM - modelData) < 0.5
                                            implicitWidth: 68
                                            implicitHeight: 30
                                            radius: SettingsStyle.radiusControl
                                            color: isCurrent ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                            border.color: isCurrent ? CompanyTheme.primary : SettingsStyle.border
                                            border.width: 1

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData >= 1000 ? ((modelData / 1000) + " km") : (modelData + " m")
                                                color: isCurrent ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                                font.family: SettingsStyle.fontUi
                                                font.pixelSize: 11
                                                font.weight: isCurrent ? Font.DemiBold : Font.Medium
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (root._netSettings) {
                                                        root._netSettings.setGeoFenceDiameterM(modelData)
                                                        geoFenceDiameterInput.text = String(modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }
                    }

                    // ================================================================
                    // SUB-TAB G: TETHER STATION CONFIGURATION & PILOT CONTROLS
                    // ================================================================
                    ColumnLayout {
                        id: tetherSettingsCol
                        Layout.fillWidth: true
                        spacing: CompanyTheme.spacingMd
                        visible: root.activeSubTab === "TETHER"

                        SectionToolbar { title: qsTr("TETHER STATION") }

                        readonly property var _tether: (typeof SafeTManager !== "undefined" && SafeTManager) ? SafeTManager : (typeof safeTManager !== "undefined" ? safeTManager : null)

                        // 1. HARDWARE LINK & PROTOCOL CONFIGURATION
                        SettingsSection {
                            id: tetherLinkSection
                            title: qsTr("SAFE-T TETHER STATION TRANSPORT INTERFACE")
                            iconName: "activity"
                            statusText: tetherSettingsCol._tether ? tetherSettingsCol._tether.connectionStatus : "OFFLINE"
                            statusKind: tetherSettingsCol._tether && tetherSettingsCol._tether.isConnected ? "ok" : "idle"
                            expanded: true
                            onHeaderClicked: root._toggleSection(tetherLinkSection)

                            ColumnLayout {
                                id: tetherLinkCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm

                                    // IconVector { name: "activity"; size: 18; color: CompanyTheme.primary }
                                    // Text {
                                        // text: qsTr("SAFE-T TETHER STATION TRANSPORT INTERFACE")
                                        // color: CompanyTheme.textPrimary
                                        // font.bold: true
                                        // font.pointSize: CompanyTheme.fontH3
                                    // }
                                    // Item { Layout.fillWidth: true }

                                    // Rectangle {
                                        // height: 22
                                        // implicitWidth: linkStatusText.implicitWidth + 12
                                        // radius: CompanyTheme.radiusSm
                                        // color: tetherSettingsCol._tether && tetherSettingsCol._tether.isConnected ? CompanyTheme.primaryDim : CompanyTheme.bgCardSecondary
                                        // border.color: tetherSettingsCol._tether && tetherSettingsCol._tether.isConnected ? CompanyTheme.primary : CompanyTheme.borderCard
                                        // border.width: 1
                                        // Text {
                                            // id: linkStatusText
                                            // anchors.centerIn: parent
                                            // text: tetherSettingsCol._tether ? tetherSettingsCol._tether.connectionStatus : "OFFLINE"
                                            // color: tetherSettingsCol._tether && tetherSettingsCol._tether.isConnected ? CompanyTheme.primary : CompanyTheme.textSecondary
                                            // font.pointSize: CompanyTheme.fontTiny
                                            // font.bold: true
                                        // }
                                    // }
                                // }

                                // Text {
                                    // text: qsTr("Configure communication link between IZI GCS and the physical/simulated Elistair SAFE-T station.")
                                    // color: CompanyTheme.textMuted
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }

                                // Transport Type Selector
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: [
                                            { label: "Internal Simulator", modeId: 0, desc: "Synthetic 10 Hz test loop" },
                                            { label: "Ethernet / UDP Socket", modeId: 1, desc: "Direct RJ45 LAN stream" },
                                            { label: "Serial / RS-485 COM", modeId: 2, desc: "Virtual COM / FTDI cable" }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool isSelected: tetherSettingsCol._tether && tetherSettingsCol._tether.linkTransport.indexOf(modelData.label.split(" ")[0].toUpperCase()) !== -1
                                            Layout.fillWidth: true
                                            height: 48
                                            radius: CompanyTheme.radiusSm
                                            color: isSelected ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                            border.color: isSelected ? SettingsStyle.borderStrong : SettingsStyle.border
                                            border.width: isSelected ? 1.5 : 1

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 2
                                                Text {
                                                    text: modelData.label
                                                    color: isSelected ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                                    font.bold: isSelected
                                                    font.pointSize: CompanyTheme.fontSmall
                                                    Layout.alignment: Qt.AlignHCenter
                                                }
                                                Text {
                                                    text: modelData.desc
                                                    color: CompanyTheme.textMuted
                                                    font.pointSize: CompanyTheme.fontTiny
                                                    Layout.alignment: Qt.AlignHCenter
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (tetherSettingsCol._tether) {
                                                        tetherSettingsCol._tether.setTransportType(modelData.modeId)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Connection Parameters
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: CompanyTheme.spacingMd
                                    rowSpacing: CompanyTheme.spacingSm

                                    ColumnLayout {
                                        spacing: 4
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Endpoint IP / Serial Port"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 34
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgInput
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1
                                            TextInput {
                                                id: tetherEndpointInput
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: CompanyTheme.textPrimary
                                                font.family: CompanyTheme.fontMono
                                                font.pointSize: CompanyTheme.fontSmall
                                                text: "192.168.1.150"
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        spacing: 4
                                        Layout.preferredWidth: 200
                                        Text { text: qsTr("Port / Baud Rate"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 34
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgInput
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1
                                            TextInput {
                                                id: tetherPortInput
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: CompanyTheme.textPrimary
                                                font.family: CompanyTheme.fontMono
                                                font.pointSize: CompanyTheme.fontSmall
                                                text: "50000"
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SettingsButton {
                                        text: qsTr("CONNECT TETHER LINK")
                                        primary: true
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.connectLink(tetherEndpointInput.text, parseInt(tetherPortInput.text))
                                            }
                                        }
                                    }

                                    SettingsButton {
                                        text: qsTr("DISCONNECT")
                                        // isOutline: true
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.disconnectLink()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 2. OPERATIONAL LIMITS & TACTICAL SETPOINTS
                        SettingsSection {
                            id: tetherLimitsSection
                            title: qsTr("PILOT SAFETY THRESHOLDS & ALARM LIMITS")
                            iconName: "sliders"
                            showActions: true
                            onHeaderClicked: root._toggleSection(tetherLimitsSection)
                            onResetRequested: {
                                // SAFE-T default limits: 45 N hover, 50 m length, 120 N critical
                                tetherLimitsSection.discard()
                                var t = tetherSettingsCol._tether
                                if (t) {
                                    tetherLimitsSection.stage("tTension", "45", function() { t.setTargetTension(45) })
                                    tetherLimitsSection.stage("tMaxLen", "50", function() { t.setMaxTetherLength(50) })
                                    tetherLimitsSection.stage("tHighTension", "120", function() { t.setHighTensionLimit(120) })
                                }
                            }

                            ColumnLayout {
                                id: tetherLimitsCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm
                                    // IconVector { name: "sliders"; size: 18; color: CompanyTheme.warning }
                                    // Text {
                                        // text: qsTr("PILOT SAFETY THRESHOLDS & ALARM LIMITS")
                                        // color: CompanyTheme.textPrimary
                                        // font.bold: true
                                        // font.pointSize: CompanyTheme.fontH3
                                    // }
                                // }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 3
                                    columnSpacing: CompanyTheme.spacingMd
                                    rowSpacing: CompanyTheme.spacingSm

                                    // Target Hover Tension
                                    ColumnLayout {
                                        spacing: 4
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Target Hover Tension (N)"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 34
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgInput
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1
                                            TextInput {
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: CompanyTheme.textPrimary
                                                font.family: CompanyTheme.fontMono
                                                text: tetherLimitsSection.value("tTension", tetherSettingsCol._tether ? tetherSettingsCol._tether.targetTension.toFixed(0) : "45")
                                                onTextEdited: tetherLimitsSection.stage("tTension", text, function() { if (tetherSettingsCol._tether) tetherSettingsCol._tether.setTargetTension(parseFloat(text)) })
                                            }
                                        }
                                    }

                                    // Max Length Limit
                                    ColumnLayout {
                                        spacing: 4
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Max Deployed Length (m)"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 34
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgInput
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1
                                            TextInput {
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: CompanyTheme.textPrimary
                                                font.family: CompanyTheme.fontMono
                                                text: tetherLimitsSection.value("tMaxLen", tetherSettingsCol._tether ? tetherSettingsCol._tether.maxTetherLength.toFixed(0) : "50")
                                                onTextEdited: tetherLimitsSection.stage("tMaxLen", text, function() { if (tetherSettingsCol._tether) tetherSettingsCol._tether.setMaxTetherLength(parseFloat(text)) })
                                            }
                                        }
                                    }

                                    // Critical High Tension
                                    ColumnLayout {
                                        spacing: 4
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Critical Tension Limit (N)"); color: CompanyTheme.textSecondary; font.pointSize: CompanyTheme.fontSmall }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 34
                                            radius: SettingsStyle.radiusControl
                                            color: SettingsStyle.bgInput
                                            border.color: SettingsStyle.borderStrong
                                            border.width: 1
                                            TextInput {
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: CompanyTheme.danger
                                                font.family: CompanyTheme.fontMono
                                                text: tetherLimitsSection.value("tHighTension", tetherSettingsCol._tether ? tetherSettingsCol._tether.highTensionLimit.toFixed(0) : "120")
                                                onTextEdited: tetherLimitsSection.stage("tHighTension", text, function() { if (tetherSettingsCol._tether) tetherSettingsCol._tether.setHighTensionLimit(parseFloat(text)) })
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 3. GROUND WINCH CALIBRATION & PILOT COMMANDS
                        SettingsSection {
                            id: tetherWinchSection
                            title: qsTr("WINCH CONTROL, POWER & GROUND CALIBRATION")
                            iconName: "terminal"
                            statusText: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? qsTr("400V HVDC ACTIVE") : qsTr("HVDC DISCONNECTED")
                            statusKind: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? "ok" : "error"
                            showActions: true
                            onHeaderClicked: root._toggleSection(tetherWinchSection)
                            onResetRequested: {
                                // SAFE-T default motor torque setpoint: 100 %
                                tetherWinchSection.discard()
                                var t = tetherSettingsCol._tether
                                if (t) {
                                    tetherWinchSection.stage("tTorque", "100%", function() { t.setMotorTorque(100) })
                                }
                            }

                            ColumnLayout {
                                id: tetherWinchCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm
                                    // IconVector { name: "terminal"; size: 18; color: CompanyTheme.primary }
                                    // Text {
                                        // text: qsTr("WINCH CONTROL, POWER & GROUND CALIBRATION")
                                        // color: CompanyTheme.textPrimary
                                        // font.bold: true
                                        // font.pointSize: CompanyTheme.fontH3
                                    // }
                                    // Item { Layout.fillWidth: true }

                                    // // Power Output Status Badge
                                    // Rectangle {
                                        // height: 22
                                        // implicitWidth: pwrStatusText.implicitWidth + 12
                                        // radius: CompanyTheme.radiusSm
                                        // color: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? CompanyTheme.primaryDim : Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2)
                                        // border.color: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? CompanyTheme.primary : CompanyTheme.danger
                                        // border.width: 1
                                        // Text {
                                            // id: pwrStatusText
                                            // anchors.centerIn: parent
                                            // text: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? qsTr("400V HVDC ACTIVE") : qsTr("HVDC DISCONNECTED")
                                            // color: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? CompanyTheme.primary : CompanyTheme.danger
                                            // font.pointSize: CompanyTheme.fontTiny
                                            // font.bold: true
                                        // }
                                    // }
                                // }

                                // Winch Mode & Jog Action Buttons
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    SettingsButton {
                                        text: qsTr("ZERO CABLE LENGTH")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.zeroCableLength()
                                    }

                                    SettingsButton {
                                        text: qsTr("AUTO TENSION")
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.autoTension()
                                    }

                                    SettingsButton {
                                        text: qsTr("HOLD / BRAKE")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.holdTether()
                                    }

                                    SettingsButton {
                                        text: qsTr("REEL IN (DESCENT)")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.reelIn()
                                    }

                                    SettingsButton {
                                        text: qsTr("REEL OUT (CLIMB)")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.reelOut()
                                    }

                                    Item { Layout.fillWidth: true }

                                    // Emergency Cutoff Button
                                    Rectangle {
                                        height: 32
                                        implicitWidth: emergencyBtnText.implicitWidth + 24
                                        radius: CompanyTheme.radiusSm
                                        color: CompanyTheme.danger
                                        Text {
                                            id: emergencyBtnText
                                            anchors.centerIn: parent
                                            text: qsTr("EMERGENCY CUTOFF")
                                            color: CompanyTheme.textLight
                                            font.bold: true
                                            font.pointSize: CompanyTheme.fontSmall
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.emergencyCutoff()
                                        }
                                    }
                                }

                                // Power Output & Torque Controls
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SettingsButton {
                                        text: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled ? qsTr("DISABLE HVDC POWER") : qsTr("ENABLE HVDC POWER")
                                        // isOutline: tetherSettingsCol._tether && tetherSettingsCol._tether.powerOutputEnabled
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.setPowerOutput(!tetherSettingsCol._tether.powerOutputEnabled)
                                            }
                                        }
                                    }

                                    Text {
                                        text: qsTr("Motor Torque Setpoint:")
                                        color: CompanyTheme.textSecondary
                                        font.pointSize: CompanyTheme.fontSmall
                                    }

                                    Rectangle {
                                        width: 80
                                        height: 30
                                        radius: SettingsStyle.radiusControl
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.borderStrong
                                        border.width: 1
                                        TextInput {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            verticalAlignment: TextInput.AlignVCenter
                                            horizontalAlignment: TextInput.AlignHCenter
                                            color: CompanyTheme.textPrimary
                                            font.family: CompanyTheme.fontMono
                                            text: tetherWinchSection.value("tTorque", tetherSettingsCol._tether ? tetherSettingsCol._tether.motorTorquePct.toFixed(0) + "%" : "100%")
                                            onTextEdited: tetherWinchSection.stage("tTorque", text, function() {
                                                if (tetherSettingsCol._tether) {
                                                    var val = parseFloat(text.replace("%", ""))
                                                    if (!isNaN(val)) tetherSettingsCol._tether.setMotorTorque(val)
                                                }
                                            })
                                        }
                                    }
                                }
                            }
                        }

                        // 4. TETHER BLACKBOX FLIGHT RECORDER (CSV LOGGING)
                        SettingsSection {
                            id: tetherLogSection
                            title: qsTr("TETHER BLACKBOX DATA RECORDER")
                            iconName: "database"
                            statusText: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? qsTr("RECORDING (%1 RECS)").arg(tetherSettingsCol._tether.loggedRecordsCount) : qsTr("RECORDER IDLE")
                            statusKind: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? "error" : "idle"
                            onHeaderClicked: root._toggleSection(tetherLogSection)

                            ColumnLayout {
                                id: tetherLogCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm
                                    // IconVector { name: "database"; size: 18; color: CompanyTheme.primary }
                                    // Text {
                                        // text: qsTr("TETHER BLACKBOX DATA RECORDER")
                                        // color: CompanyTheme.textPrimary
                                        // font.bold: true
                                        // font.pointSize: CompanyTheme.fontH3
                                    // }
                                    // Item { Layout.fillWidth: true }

                                    // Rectangle {
                                        // height: 22
                                        // implicitWidth: logBadgeText.implicitWidth + 12
                                        // radius: CompanyTheme.radiusSm
                                        // color: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.25) : CompanyTheme.bgCardSecondary
                                        // border.color: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? CompanyTheme.danger : CompanyTheme.borderCard
                                        // border.width: 1
                                        // Text {
                                            // id: logBadgeText
                                            // anchors.centerIn: parent
                                            // text: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? qsTr("RECORDING (%1 RECS)").arg(tetherSettingsCol._tether.loggedRecordsCount) : qsTr("RECORDER IDLE")
                                            // color: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? CompanyTheme.danger : CompanyTheme.textMuted
                                            // font.pointSize: CompanyTheme.fontTiny
                                            // font.bold: true
                                        // }
                                    // }
                                // }

                                Text {
                                    text: qsTr("Log File: ") + (tetherSettingsCol._tether && tetherSettingsCol._tether.currentLogFile !== "" ? tetherSettingsCol._tether.currentLogFile : qsTr("None (Saved to Documents/QGroundControl/TetherLogs)"))
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.family: CompanyTheme.fontMono
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SettingsButton {
                                        text: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging ? qsTr("STOP RECORDING") : qsTr("START BLACKBOX RECORDING")
                                        // isOutline: tetherSettingsCol._tether && tetherSettingsCol._tether.isLogging
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                if (tetherSettingsCol._tether.isLogging) {
                                                    tetherSettingsCol._tether.stopLogging()
                                                } else {
                                                    tetherSettingsCol._tether.startLogging()
                                                }
                                            }
                                        }
                                    }

                                    SettingsButton {
                                        text: tetherSettingsCol._tether && tetherSettingsCol._tether.autoLogOnConnect ? qsTr("AUTO-LOG ON CONNECT: ENABLED") : qsTr("AUTO-LOG ON CONNECT: DISABLED")
                                        // isOutline: !(tetherSettingsCol._tether && tetherSettingsCol._tether.autoLogOnConnect)
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.setAutoLogOnConnect(!tetherSettingsCol._tether.autoLogOnConnect)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 5. TETHER PAYLOAD IP CAMERA (RTSP STREAM CONFIGURATION)
                        SettingsSection {
                            id: tetherRtspSection
                            title: qsTr("PAYLOAD IP CAMERA (RTSP STREAM CONFIGURATION)")
                            iconName: "video"
                            onHeaderClicked: root._toggleSection(tetherRtspSection)

                            ColumnLayout {
                                id: tetherRtspCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm
                                    // IconVector { name: "video"; size: 18; color: CompanyTheme.primary }
                                    // Text {
                                        // text: qsTr("PAYLOAD IP CAMERA (RTSP STREAM CONFIGURATION)")
                                        // color: CompanyTheme.textPrimary
                                        // font.bold: true
                                        // font.pointSize: CompanyTheme.fontH3
                                    // }
                                // }

                                // Text {
                                    // text: qsTr("Configure high-definition RTSP video ingestion transmitted over the tether optical / Ethernet link.")
                                    // color: CompanyTheme.textMuted
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 34
                                        radius: SettingsStyle.radiusControl
                                        color: SettingsStyle.bgInput
                                        border.color: SettingsStyle.borderStrong
                                        border.width: 1
                                        TextInput {
                                            id: tetherRtspUrlInput
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: CompanyTheme.textPrimary
                                            font.family: CompanyTheme.fontMono
                                            font.pointSize: CompanyTheme.fontSmall
                                            text: root._videoSettings ? root._videoSettings.rtspUrl.rawValue : "rtsp://192.168.1.108:554/live"
                                        }
                                    }

                                    SettingsButton {
                                        text: qsTr("APPLY & CONNECT RTSP")
                                        primary: true
                                        onClicked: {
                                            if (root._videoSettings) {
                                                root._videoSettings.rtspUrl.rawValue = tetherRtspUrlInput.text
                                                root._videoSettings.videoSource.rawValue = "RTSP Video Stream"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 6. BENCH TESTING, SIMULATION & VOICE ANNUNCIATOR
                        SettingsSection {
                            id: tetherBenchSection
                            title: qsTr("AUDIO ANNUNCIATOR & SIMULATION FAULT INJECTION")
                            iconName: "volume-2"
                            onHeaderClicked: root._toggleSection(tetherBenchSection)

                            ColumnLayout {
                                id: tetherBenchCol
                                Layout.fillWidth: true
                                spacing: 14

                                // RowLayout {
                                    // Layout.fillWidth: true
                                    // spacing: CompanyTheme.spacingSm
                                    // IconVector { name: "volume-2"; size: 18; color: CompanyTheme.warning }
                                    // Text {
                                        // text: qsTr("AUDIO ANNUNCIATOR & SIMULATION FAULT INJECTION")
                                        // color: CompanyTheme.textPrimary
                                        // font.bold: true
                                        // font.pointSize: CompanyTheme.fontH3
                                    // }
                                // }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: CompanyTheme.spacingMd

                                    SettingsButton {
                                        text: tetherSettingsCol._tether && tetherSettingsCol._tether.voiceAlertsEnabled ? qsTr("VOICE ALERTS: ACTIVE") : qsTr("VOICE ALERTS: MUTED")
                                        // isOutline: !(tetherSettingsCol._tether && tetherSettingsCol._tether.voiceAlertsEnabled)
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.setVoiceAlertsEnabled(!tetherSettingsCol._tether.voiceAlertsEnabled)
                                            }
                                        }
                                    }

                                    SettingsButton {
                                        text: qsTr("TEST VOICE ALERT")
                                        // isOutline: true
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.testVoiceAlert()
                                            }
                                        }
                                    }

                                    SettingsButton {
                                        text: qsTr("RESET HOVER TIMER")
                                        // isOutline: true
                                        onClicked: {
                                            if (tetherSettingsCol._tether) {
                                                tetherSettingsCol._tether.resetHoverTimer()
                                            }
                                        }
                                    }
                                }

                                Text {
                                    text: qsTr("Inject simulated field faults to verify pilot emergency procedures:")
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontSmall
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    SettingsButton {
                                        text: qsTr("NORMAL FLIGHT")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.simulateFault("NORMAL")
                                    }

                                    SettingsButton {
                                        text: qsTr("SIMULATE HIGH TENSION (138 N)")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.simulateFault("HIGH_TENSION")
                                    }

                                    SettingsButton {
                                        text: qsTr("SIMULATE POWER SAG (280 V)")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.simulateFault("POWER_DROP")
                                    }

                                    SettingsButton {
                                        text: qsTr("SIMULATE CABLE SLACK (8 N)")
                                        // isOutline: true
                                        onClicked: if (tetherSettingsCol._tether) tetherSettingsCol._tether.simulateFault("SLACK")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // SUB-TAB E: JOYSTICK & RC TRANSMITTER CONFIGURATION & TELEMETRY
            // ================================================================
            ColumnLayout {
                id: joystickSubTabCol
                Layout.fillWidth: true
                spacing: CompanyTheme.spacingMd
                visible: root.activeSubTab === "JOYSTICK"

                SectionToolbar { title: qsTr("JOYSTICK & RC") }

                readonly property var _activeJoystick: (typeof joystickManager !== "undefined" && joystickManager) ? joystickManager.activeJoystick : null
                readonly property bool _hasJoystick: _activeJoystick !== null
                readonly property bool _isEnabled: _hasJoystick && (typeof joystickManager !== "undefined") && joystickManager.activeJoystickEnabledForActiveVehicle
                readonly property bool _isCalibrated: _hasJoystick && _activeJoystick.settings && _activeJoystick.settings.calibrated ? _activeJoystick.settings.calibrated.rawValue : false
                readonly property var _availableNames: (typeof joystickManager !== "undefined" && joystickManager && joystickManager.availableJoystickNames) ? joystickManager.availableJoystickNames : []

                property real liveRoll: 0
                property real livePitch: 0
                property real liveYaw: 0
                property real liveThrottle: 0
                property var liveRawValues: []
                property var pressedButtonsMap: ({})
                property bool isConfigPolling: false

                function startPolling() {
                    if (_activeJoystick && !isConfigPolling) {
                        try {
                            _activeJoystick.startConfiguration()
                            isConfigPolling = true
                        } catch(e) {}
                    }
                }

                function stopPolling() {
                    if (_activeJoystick && isConfigPolling) {
                        try {
                            _activeJoystick.stopConfiguration()
                            isConfigPolling = false
                        } catch(e) {}
                    }
                }

                Component.onCompleted: {
                    if (root.activeSubTab === "JOYSTICK") startPolling()
                }

                Component.onDestruction: {
                    stopPolling()
                }

                Connections {
                    target: root
                    function onActiveSubTabChanged() {
                        if (root.activeSubTab === "JOYSTICK") {
                            joystickSubTabCol.startPolling()
                        } else {
                            joystickSubTabCol.stopPolling()
                        }
                    }
                }

                Connections {
                    target: joystickSubTabCol._activeJoystick
                    ignoreUnknownSignals: true
                    function onAxisValues(roll, pitch, yaw, throttle) {
                        joystickSubTabCol.liveRoll = roll
                        joystickSubTabCol.livePitch = pitch
                        joystickSubTabCol.liveYaw = yaw
                        joystickSubTabCol.liveThrottle = throttle
                    }
                    function onRawChannelValuesChanged(values) {
                        if (!values || values.length === 0) return
                        joystickSubTabCol.liveRawValues = values
                        if (values.length > 0) joystickSubTabCol.liveRoll = Math.max(-1.0, Math.min(1.0, values[0] / 32768.0))
                        if (values.length > 1) joystickSubTabCol.livePitch = Math.max(-1.0, Math.min(1.0, values[1] / 32768.0))
                        if (values.length > 2) joystickSubTabCol.liveYaw = Math.max(-1.0, Math.min(1.0, values[2] / 32768.0))
                        if (values.length > 3) joystickSubTabCol.liveThrottle = Math.max(0.0, Math.min(1.0, (values[3] + 32768.0) / 65536.0))
                    }
                    function onRawButtonPressedChanged(index, pressed) {
                        var copy = Object.assign({}, joystickSubTabCol.pressedButtonsMap)
                        copy[index] = pressed
                        joystickSubTabCol.pressedButtonsMap = copy
                    }
                }

                // ------------------------------------------------------------
                // 1. DEVICE IDENTIFICATION & SELECTION CARD
                // ------------------------------------------------------------
                SettingsSection {
                    id: transmitterSection
                    title: qsTr("HARDWARE TRANSMITTER & JOYSTICK SUBSYSTEM")
                    iconName: "joystick"
                    statusText: !joystickSubTabCol._hasJoystick ? qsTr("NO CONTROLLER") : (joystickSubTabCol._isEnabled ? qsTr("ACTIVE") : qsTr("CONNECTED"))
                    statusKind: !joystickSubTabCol._hasJoystick ? "error" : (joystickSubTabCol._isEnabled ? "ok" : "idle")
                    expanded: true
                    showActions: joystickSubTabCol._availableNames.length > 1
                    onHeaderClicked: root._toggleSection(transmitterSection)
                    onResetRequested: {
                        // JoystickManagerSettings default active controller
                        transmitterSection.discard()
                        var jms = QGroundControl.settingsManager.joystickManagerSettings
                        if (jms) {
                            transmitterSection.stage("joyName", jms.activeJoystickName.defaultValue, function() { jms.activeJoystickName.rawValue = jms.activeJoystickName.defaultValue })
                        }
                    }

                    ColumnLayout {
                        id: devCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm

                            // IconVector {
                                // name: "joystick"
                                // size: 18
                                // color: joystickSubTabCol._isEnabled ? CompanyTheme.success : (joystickSubTabCol._hasJoystick ? CompanyTheme.primary : CompanyTheme.textSecondary)
                            // }

                            // ColumnLayout {
                                // spacing: 2
                                // Layout.fillWidth: true

                                // Text {
                                    // text: qsTr("HARDWARE TRANSMITTER & JOYSTICK SUBSYSTEM")
                                    // color: CompanyTheme.textPrimary
                                    // font.pointSize: CompanyTheme.fontH2
                                    // font.bold: true
                                // }
                                // Text {
                                    // text: qsTr("Direct USB HID, Bluetooth, and handheld transmitter stick controls")
                                    // color: CompanyTheme.textSecondary
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }
                            // }

                            Item { Layout.fillWidth: true }

                            // Status Badges
                            RowLayout {
                                spacing: 6
                                Rectangle {
                                    height: 22
                                    implicitWidth: devConnBadgeText.implicitWidth + 12
                                    radius: CompanyTheme.radiusSm
                                    color: joystickSubTabCol._hasJoystick ? Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.2) : Qt.rgba(CompanyTheme.danger.r, CompanyTheme.danger.g, CompanyTheme.danger.b, 0.2)
                                    border.color: joystickSubTabCol._hasJoystick ? CompanyTheme.primary : CompanyTheme.danger
                                    border.width: 1
                                    Text {
                                        id: devConnBadgeText
                                        anchors.centerIn: parent
                                        text: joystickSubTabCol._hasJoystick ? (joystickSubTabCol._activeJoystick.connectionType ? joystickSubTabCol._activeJoystick.connectionType.toUpperCase() : "HID CONNECTED") : "NO CONTROLLER"
                                        color: joystickSubTabCol._hasJoystick ? CompanyTheme.primary : CompanyTheme.danger
                                        font.pointSize: 8
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    height: 22
                                    implicitWidth: devCalBadgeText.implicitWidth + 12
                                    radius: CompanyTheme.radiusSm
                                    color: joystickSubTabCol._isCalibrated ? Qt.rgba(CompanyTheme.success.r, CompanyTheme.success.g, CompanyTheme.success.b, 0.2) : Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.2)
                                    border.color: joystickSubTabCol._isCalibrated ? CompanyTheme.success : CompanyTheme.warning
                                    border.width: 1
                                    Text {
                                        id: devCalBadgeText
                                        anchors.centerIn: parent
                                        text: joystickSubTabCol._isCalibrated ? qsTr("CALIBRATED") : qsTr("UNCALIBRATED")
                                        color: joystickSubTabCol._isCalibrated ? CompanyTheme.success : CompanyTheme.warning
                                        font.pointSize: 8
                                        font.bold: true
                                    }
                                }
                            }
                        }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Controller Selector (if multiple available)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd
                            visible: joystickSubTabCol._availableNames.length > 1

                            Text {
                                text: qsTr("Select Active Controller:")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: true
                            }

                            RowLayout {
                                spacing: 6
                                Repeater {
                                    model: joystickSubTabCol._availableNames
                                    delegate: Rectangle {
                                        id: joySelBtn
                                        required property string modelData
                                        // readonly property bool isSelected: joystickSubTabCol._activeJoystick && joystickSubTabCol._activeJoystick.name === joySelBtn.modelData
                                        readonly property bool isSelected: transmitterSection.value("joyName", joystickSubTabCol._activeJoystick ? joystickSubTabCol._activeJoystick.name : "") === joySelBtn.modelData
                                        implicitWidth: joySelText.implicitWidth + 16
                                        implicitHeight: 28
                                        radius: CompanyTheme.radiusSm
                                        color: isSelected ? SettingsStyle.bgSelected : SettingsStyle.bgInput
                                        border.color: isSelected ? SettingsStyle.borderStrong : SettingsStyle.border
                                        border.width: 1

                                        Text {
                                            id: joySelText
                                            anchors.centerIn: parent
                                            text: joySelBtn.modelData
                                            color: joySelBtn.isSelected ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                                            font.pointSize: 8
                                            font.bold: joySelBtn.isSelected
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: transmitterSection.stage("joyName", joySelBtn.modelData, function() {
                                                if (QGroundControl.settingsManager.joystickManagerSettings) {
                                                    QGroundControl.settingsManager.joystickManagerSettings.activeJoystickName.rawValue = joySelBtn.modelData
                                                }
                                            })
                                        }
                                    }
                                }
                            }
                        }

                        // Device Quick Spec Tiles
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingSm

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 2
                                    Text { text: qsTr("DEVICE NAME"); color: CompanyTheme.textMuted; font.pointSize: 7; font.bold: true }
                                    Text {
                                        text: joystickSubTabCol._hasJoystick ? joystickSubTabCol._activeJoystick.name : qsTr("None")
                                        color: CompanyTheme.textPrimary; font.pointSize: 9; font.bold: true; elide: Text.ElideRight
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 2
                                    Text { text: qsTr("TOTAL AXES"); color: CompanyTheme.textMuted; font.pointSize: 7; font.bold: true }
                                    Text {
                                        text: joystickSubTabCol._hasJoystick ? (joystickSubTabCol._activeJoystick.axisCount + " Axes") : "--"
                                        color: CompanyTheme.info; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 2
                                    Text { text: qsTr("BUTTONS"); color: CompanyTheme.textMuted; font.pointSize: 7; font.bold: true }
                                    Text {
                                        text: joystickSubTabCol._hasJoystick ? (joystickSubTabCol._activeJoystick.buttonCount + " Switches") : "--"
                                        color: CompanyTheme.primary; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 8
                                color: SettingsStyle.bgInput
                                border.color: SettingsStyle.border

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 2
                                    Text { text: qsTr("BATTERY"); color: CompanyTheme.textMuted; font.pointSize: 7; font.bold: true }
                                    Text {
                                        text: (joystickSubTabCol._hasJoystick && joystickSubTabCol._activeJoystick.batteryPercent >= 0) ? (joystickSubTabCol._activeJoystick.batteryPercent + "%") : qsTr("USB Powered")
                                        color: CompanyTheme.success; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono
                                    }
                                }
                            }
                        }

                        // No Controller Warning Banner
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 44
                            visible: !joystickSubTabCol._hasJoystick
                            radius: CompanyTheme.radiusSm
                            color: Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.15)
                            border.color: CompanyTheme.warning
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                IconVector { name: "alert-triangle"; size: 16; color: CompanyTheme.warning }
                                Text {
                                    text: qsTr("No physical HID controller detected. Connect a USB gamepad or ensure the Skydroid transmitter is in HID Mode.")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 2. MASTER FLIGHT CONTROL & SAFETY INTERLOCKS CARD
                // ------------------------------------------------------------
                SettingsSection {
                    id: flightControlSection
                    title: qsTr("FLIGHT CONTROL & SAFETY INTERLOCKS")
                    iconName: "shield"
                    statusText: joystickSubTabCol._isEnabled ? qsTr("ENABLED") : qsTr("DISABLED")
                    statusKind: joystickSubTabCol._isEnabled ? "ok" : "idle"
                    showActions: false
                    onHeaderClicked: root._toggleSection(flightControlSection)

                    ColumnLayout {
                        id: controlCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm

                            // IconVector { name: "shield"; size: 18; color: CompanyTheme.primary }
                            // Text {
                                // text: qsTr("FLIGHT CONTROL & SAFETY INTERLOCKS")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                        // }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Master Toggle Row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true

                                Text {
                                    text: qsTr("Enable Joystick Flight Control (MAVLink)")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontBody
                                    font.bold: true
                                }
                                // Text {
                                    // text: qsTr("Streams MAVLink MANUAL_CONTROL packets to the Cube Orange autopilot in real time")
                                    // color: CompanyTheme.textSecondary
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }
                            }

                            SettingsButton {
                                text: joystickSubTabCol._isEnabled ? qsTr("JOYSTICK: ENABLED (ACTIVE)") : qsTr("JOYSTICK: DISABLED (OFF)")
                                // isOutline: !joystickSubTabCol._isEnabled
                                primary: joystickSubTabCol._isEnabled
                                enabled: joystickSubTabCol._hasJoystick
                                onClicked: {
                                    if (typeof joystickManager !== "undefined" && joystickManager) {
                                        if (!joystickSubTabCol._isCalibrated && !joystickSubTabCol._isEnabled) {
                                            if (joystickSubTabCol._activeJoystick && joystickSubTabCol._activeJoystick.settings && joystickSubTabCol._activeJoystick.settings.calibrated) {
                                                joystickSubTabCol._activeJoystick.settings.calibrated.rawValue = true
                                            }
                                        }
                                        joystickManager.activeJoystickEnabledForActiveVehicle = !joystickManager.activeJoystickEnabledForActiveVehicle
                                    }
                                }
                            }
                        }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // Calibration Bypass / Quick Zero
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true

                                Text {
                                    text: qsTr("Calibration Lock Bypass (Bench Testing)")
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontBody
                                    font.bold: true
                                }
                                // Text {
                                    // text: qsTr("Marks the controller as calibrated to allow bench testing without completing the 10-step wizard")
                                    // color: CompanyTheme.textSecondary
                                    // font.pointSize: CompanyTheme.fontSmall
                                // }
                            }

                            SettingsButton {
                                text: qsTr("SET CALIBRATED (BYPASS)")
                                // isOutline: true
                                enabled: joystickSubTabCol._hasJoystick
                                onClicked: {
                                    if (joystickSubTabCol._activeJoystick && joystickSubTabCol._activeJoystick.settings && joystickSubTabCol._activeJoystick.settings.calibrated) {
                                        joystickSubTabCol._activeJoystick.settings.calibrated.rawValue = true
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 3. REAL-TIME MULTI-AXIS TELEMETRY VISUALIZER
                // ------------------------------------------------------------
                SettingsSection {
                    id: axisSection
                    title: qsTr("REAL-TIME AXIS DEFLECTION TELEMETRY")
                    iconName: "flight"
                    showActions: false
                    onHeaderClicked: root._toggleSection(axisSection)

                    ColumnLayout {
                        id: axisCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm

                            // IconVector { name: "flight"; size: 18; color: CompanyTheme.primary }
                            // Text {
                                // text: qsTr("REAL-TIME AXIS DEFLECTION TELEMETRY")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Text {
                                // text: qsTr("Deflect sticks to observe live telemetry")
                                // color: CompanyTheme.textMuted
                                // font.pointSize: CompanyTheme.fontSmall
                            // }
                        // }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        // 4 Primary Flight Axes
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            // 1. ROLL (Lateral)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                Text { text: "ROLL (CH 1)"; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 100 }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 14; radius: 7; color: SettingsStyle.bgInput
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: Math.abs(joystickSubTabCol.liveRoll) * (parent.width / 2)
                                        height: parent.height; radius: 7
                                        color: CompanyTheme.primary
                                        x: joystickSubTabCol.liveRoll >= 0 ? parent.width / 2 : (parent.width / 2) - width
                                    }
                                    Rectangle { anchors.centerIn: parent; width: 2; height: parent.height + 6; color: CompanyTheme.borderActive }
                                }
                                Text { text: (joystickSubTabCol.liveRoll >= 0 ? "+" : "") + (joystickSubTabCol.liveRoll * 100).toFixed(1) + "%"; color: CompanyTheme.textLight; font.pointSize: 10; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight }
                            }

                            // 2. PITCH (Longitudinal)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                Text { text: "PITCH (CH 2)"; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 100 }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 14; radius: 7; color: SettingsStyle.bgInput
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: Math.abs(joystickSubTabCol.livePitch) * (parent.width / 2)
                                        height: parent.height; radius: 7
                                        color: CompanyTheme.primary
                                        x: joystickSubTabCol.livePitch >= 0 ? parent.width / 2 : (parent.width / 2) - width
                                    }
                                    Rectangle { anchors.centerIn: parent; width: 2; height: parent.height + 6; color: CompanyTheme.borderActive }
                                }
                                Text { text: (joystickSubTabCol.livePitch >= 0 ? "+" : "") + (joystickSubTabCol.livePitch * 100).toFixed(1) + "%"; color: CompanyTheme.textLight; font.pointSize: 10; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight }
                            }

                            // 3. YAW (Heading)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                Text { text: "YAW (CH 3)"; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 100 }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 14; radius: 7; color: SettingsStyle.bgInput
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: Math.abs(joystickSubTabCol.liveYaw) * (parent.width / 2)
                                        height: parent.height; radius: 7
                                        color: CompanyTheme.primary
                                        x: joystickSubTabCol.liveYaw >= 0 ? parent.width / 2 : (parent.width / 2) - width
                                    }
                                    Rectangle { anchors.centerIn: parent; width: 2; height: parent.height + 6; color: CompanyTheme.borderActive }
                                }
                                Text { text: (joystickSubTabCol.liveYaw >= 0 ? "+" : "") + (joystickSubTabCol.liveYaw * 100).toFixed(1) + "%"; color: CompanyTheme.textLight; font.pointSize: 10; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight }
                            }

                            // 4. THROTTLE (Altitude / Power)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                Text { text: "THROTTLE (CH 4)"; color: CompanyTheme.textPrimary; font.pointSize: 10; font.bold: true; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 100 }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 14; radius: 7; color: SettingsStyle.bgInput
                                    Rectangle {
                                        anchors.left: parent.left
                                        width: Math.max(0, Math.min(parent.width, joystickSubTabCol.liveThrottle * parent.width))
                                        height: parent.height; radius: 7
                                        color: CompanyTheme.success
                                    }
                                }
                                Text { text: Math.round(joystickSubTabCol.liveThrottle * 100) + "%"; color: CompanyTheme.textLight; font.pointSize: 10; font.family: CompanyTheme.fontMono; Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 4. HARDWARE BUTTON & SWITCH MATRIX
                // ------------------------------------------------------------
                SettingsSection {
                    id: joyButtonsSection
                    title: qsTr("TRANSMITTER BUTTONS & FLIGHT SWITCHES")
                    iconName: "rc"
                    showActions: false
                    onHeaderClicked: root._toggleSection(joyButtonsSection)

                    ColumnLayout {
                        id: btnCardCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm

                            // IconVector { name: "rc"; size: 18; color: CompanyTheme.primary }
                            // Text {
                                // text: qsTr("TRANSMITTER BUTTONS & FLIGHT SWITCHES")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                            // Text {
                                // text: qsTr("Indicators illuminate when physical buttons/switches are engaged")
                                // color: CompanyTheme.textMuted
                                // font.pointSize: CompanyTheme.fontSmall
                            // }
                        // }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: Math.max(16, joystickSubTabCol._activeJoystick ? Math.min(32, joystickSubTabCol._activeJoystick.buttonCount) : 16)
                                delegate: Rectangle {
                                    id: joyBtnBox
                                    required property int index
                                    readonly property bool isPressed: !!joystickSubTabCol.pressedButtonsMap[joyBtnBox.index]

                                    width: 48
                                    height: 34
                                    radius: CompanyTheme.radiusSm
                                    color: isPressed ? SettingsStyle.accent : SettingsStyle.bgInput
                                    border.color: isPressed ? SettingsStyle.accent : SettingsStyle.border
                                    border.width: 1

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: 1
                                        Text {
                                            text: "B" + (joyBtnBox.index + 1)
                                            color: joyBtnBox.isPressed ? CompanyTheme.textLight : CompanyTheme.textPrimary
                                            font.pointSize: 8
                                            font.bold: true
                                        }
                                        Text {
                                            text: joyBtnBox.isPressed ? "ON" : "OFF"
                                            color: joyBtnBox.isPressed ? CompanyTheme.textLight : CompanyTheme.textMuted
                                            font.pointSize: 6
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------------
                // 5. SKYDROID G30 HARDWARE SETUP & TROUBLESHOOTING GUIDE
                // ------------------------------------------------------------
                SettingsSection {
                    id: g30GuideSection
                    title: qsTr("SKYDROID G30 TRANSMITTER SETUP GUIDE")
                    iconName: "settings"
                    showActions: false
                    onHeaderClicked: root._toggleSection(g30GuideSection)

                    ColumnLayout {
                        id: skyGuideCol
                        Layout.fillWidth: true
                        spacing: 14

                        // RowLayout {
                            // Layout.fillWidth: true
                            // spacing: CompanyTheme.spacingSm

                            // IconVector { name: "settings"; size: 18; color: CompanyTheme.info }
                            // Text {
                                // text: qsTr("SKYDROID G30 TRANSMITTER SETUP GUIDE")
                                // color: CompanyTheme.textPrimary
                                // font.pointSize: CompanyTheme.fontH2
                                // font.bold: true
                                // Layout.fillWidth: true
                            // }
                        // }

                        // Rectangle {
                            // Layout.fillWidth: true
                            // Layout.preferredHeight: 1
                            // color: CompanyTheme.borderSubtle
                        // }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            RowLayout {
                                spacing: 8
                                Rectangle { width: 20; height: 20; radius: 10; color: CompanyTheme.primaryDim; Text { anchors.centerIn: parent; text: "1"; color: CompanyTheme.primary; font.bold: true; font.pointSize: 8 } }
                                Text { text: qsTr("Open the built-in <b>Device Assistant</b> (or Skydroid Assistant) system app on the G30 transmitter."); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; Layout.fillWidth: true }
                            }

                            RowLayout {
                                spacing: 8
                                Rectangle { width: 20; height: 20; radius: 10; color: CompanyTheme.primaryDim; Text { anchors.centerIn: parent; text: "2"; color: CompanyTheme.primary; font.bold: true; font.pointSize: 8 } }
                                Text { text: qsTr("Navigate to <b>Settings ➔ Output Mode</b> and select <b>HID / Gamepad</b> (do not select UART, SBUS, or Trainer)."); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; Layout.fillWidth: true }
                            }

                            RowLayout {
                                spacing: 8
                                Rectangle { width: 20; height: 20; radius: 10; color: CompanyTheme.primaryDim; Text { anchors.centerIn: parent; text: "3"; color: CompanyTheme.primary; font.bold: true; font.pointSize: 8 } }
                                Text { text: qsTr("Perform full circular stick calibration in Device Assistant and tap <b>Save / Finish</b>."); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; Layout.fillWidth: true }
                            }

                            RowLayout {
                                spacing: 8
                                Rectangle { width: 20; height: 20; radius: 10; color: CompanyTheme.primaryDim; Text { anchors.centerIn: parent; text: "4"; color: CompanyTheme.primary; font.bold: true; font.pointSize: 8 } }
                                Text { text: qsTr("Return to IZi GCS and verify the Roll, Pitch, Yaw, and Throttle meters above deflect smoothly."); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontSmall; Layout.fillWidth: true }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: CompanyTheme.spacingMd

                            Item { Layout.fillWidth: true }

                            SettingsButton {
                                text: qsTr("LAUNCH VEHICLE SETUP JOYSTICK CALIBRATION ➔")
                                // isOutline: false
                                primary: true
                                onClicked: {
                                    if (typeof contentArea !== "undefined" && contentArea.switchTab) {
                                        contentArea.switchTab(7) // Tab 7: Vehicle Setup
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

    QGCFileDialog {
        id: lensImportDialog
        folder: QGroundControl.settingsManager.appSettings.savePath.rawValue
        nameFilters: [ qsTr("Lens calibration (*.json)") ]
        title: qsTr("Select Lens Calibration")

        onAcceptedForLoad: (file) => {
            close()
            lensErrorNotice.text = LensCalibration.importFile(file)
        }
    }

    // Offline Map Import File Dialog
    QGCFileDialog {
        id: mapImportDialog
        folder: QGroundControl.settingsManager.appSettings.missionSavePath
        nameFilters: [ qsTr("Map Tile Sets (*.qct *.zip *.tar.gz *.tgz *.db)") ]
        title: qsTr("Select Offline Map Package")

        onAcceptedForLoad: (file) => {
            close()
            if (root._mapEngineManager) {
                root._mapEngineManager.resetAction()
                var f = file.toLowerCase()
                if (f.endsWith(".zip") || f.endsWith(".tar.gz") || f.endsWith(".tgz")) {
                    root._mapEngineManager.importArchive(file)
                } else {
                    root._mapEngineManager.importSets(file)
                }
            }
        }
    }
}
