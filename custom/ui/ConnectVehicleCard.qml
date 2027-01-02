pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtCore as QtSys
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

// Modal card for connecting to a vehicle: a new TCP / UDP / Serial link entered by the operator, or a saved link
Item {
    id: root

    property bool isOpen: false

    // The card closes as soon as a connection attempt starts; these report its progress to the
    // connect animation overlay.
    signal connectionStarted()
    signal connectionSucceeded()
    signal connectionFailed(string reason)

    readonly property bool attemptLinkOpen: _pendingConfig !== null && _pendingConfig.linkActive
    property var _lastConfig: null
    property bool _attemptInBackground: false

    readonly property var _linkManager: QGroundControl.linkManager
    readonly property bool _serialAvailable: ScreenTools.isSerialAvailable
    readonly property int _connectTimeoutMs: 10000

    readonly property int _maxSavedLinks: 3

    // Names of the links the active vehicle is actually talking through
    readonly property var _vehicleLinkNames: (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle.vehicleLinkManager)
                                             ? CompanyTelemetry.activeVehicle.vehicleLinkManager.linkNames : []

    // Saved links, most recently used first (LIFO); collapsed view shows only _maxSavedLinks
    readonly property var _orderedLinks: _orderRecent(_linkManager.linkConfigurations.count, recentStore.names)
    property bool _showAllLinks: false
    readonly property var _recentLinks: _showAllLinks ? _orderedLinks : _orderedLinks.slice(0, _maxSavedLinks)

    property string _protocol: "TCP"
    property var _pendingConfig: null
    property int _elapsedMs: 0
    property string _status: ""
    property color _statusColor: CompanyTheme.textSecondary

    readonly property bool _inputValid: {
        if (_protocol === "TCP") {
            return _isValidHost(hostField.text) && _isValidPort(tcpPortField.text)
        }
        if (_protocol === "UDP") {
            return _isValidPort(udpPortField.text)
        }
        return serialPortCombo.currentIndex >= 0 && baudCombo.currentIndex >= 0
    }

    visible: isOpen || backdrop.opacity > 0
    anchors.fill: parent
    z: 2000

    onIsOpenChanged: {
        if (isOpen) {
            _resetStatus()
            _showAllLinks = false
        } else if (!_attemptInBackground) {
            _stopWaiting()
        }
    }

    function retryLastConnection() {
        if (_lastConfig) {
            _connect(_lastConfig)
        }
    }

    function _isValidPort(text) {
        const trimmed = text.trim()
        const port = Number(trimmed)
        return /^\d+$/.test(trimmed) && port >= 1 && port <= 65535
    }

    function _isValidHost(text) {
        return /^[A-Za-z0-9.\-]+$/.test(text.trim())
    }

    function _parseRecent(names) {
        try {
            const list = JSON.parse(names)
            return Array.isArray(list) ? list : []
        } catch (e) {
            return []
        }
    }

    function _markRecent(name) {
        if (!name) {
            return
        }
        const list = _parseRecent(recentStore.names).filter(n => n !== name)
        list.unshift(name)
        recentStore.names = JSON.stringify(list.slice(0, 20))
    }

    // count is passed only so the binding re-evaluates when links are added or removed
    function _orderRecent(count, names) {
        const configs = _linkManager.linkConfigurations
        const remaining = []
        for (let i = count - 1; i >= 0; i--) {
            const c = configs.get(i)
            if (c) {
                remaining.push(c)
            }
        }
        const ordered = []
        for (const name of _parseRecent(names)) {
            const idx = remaining.findIndex(c => c.name === name)
            if (idx >= 0) {
                ordered.push(remaining.splice(idx, 1)[0])
            }
        }
        return ordered.concat(remaining)
    }

    function _isVehicleLink(config) {
        return config !== null && config !== undefined && config.linkActive && _vehicleLinkNames.indexOf(config.name) >= 0
    }

    function _resetStatus() {
        _status = ""
        _statusColor = CompanyTheme.textSecondary
    }

    function _setStatus(text, color) {
        _status = text
        _statusColor = color
    }

    function _stopWaiting() {
        waitTimer.stop()
        _pendingConfig = null
    }

    function _describe(config) {
        if (!config) {
            return ""
        }
        switch (config.linkType) {
        case LinkConfiguration.TypeTcp:
            return qsTr("TCP  %1:%2").arg(config.host).arg(config.port)
        case LinkConfiguration.TypeUdp:
            return qsTr("UDP  listen port %1").arg(config.localPort)
        default:
            if (_serialAvailable && config.linkType === LinkConfiguration.TypeSerial) {
                return qsTr("Serial  %1 @ %2").arg(config.portDisplayName || config.portName).arg(config.baud)
            }
            return ""
        }
    }

    function _findMatchingConfig() {
        const configs = _linkManager.linkConfigurations
        for (let i = 0; i < configs.count; i++) {
            const c = configs.get(i)
            if (!c) {
                continue
            }
            if (_protocol === "TCP" && c.linkType === LinkConfiguration.TypeTcp
                    && c.host === hostField.text.trim() && c.port === Number(tcpPortField.text)) {
                return c
            }
            if (_protocol === "UDP" && c.linkType === LinkConfiguration.TypeUdp
                    && c.localPort === Number(udpPortField.text)) {
                return c
            }
            if (_protocol === "SERIAL" && _serialAvailable && c.linkType === LinkConfiguration.TypeSerial
                    && c.portName === _linkManager.serialPorts[serialPortCombo.currentIndex]) {
                return c
            }
        }
        return null
    }

    function _createConfig() {
        const save = saveCheck.checked
        let config = null
        if (_protocol === "TCP") {
            const host = hostField.text.trim()
            const port = Number(tcpPortField.text)
            config = _linkManager.createConfiguration(LinkConfiguration.TypeTcp, qsTr("TCP %1:%2").arg(host).arg(port))
            if (config) {
                config.host = host
                config.port = port
            }
        } else if (_protocol === "UDP") {
            const localPort = Number(udpPortField.text)
            config = _linkManager.createConfiguration(LinkConfiguration.TypeUdp, qsTr("UDP %1").arg(localPort))
            if (config) {
                // autoConnect first: UDPConfiguration::setAutoConnect resets localPort to the auto-connect port
                config.autoConnect = save
                config.localPort = localPort
            }
        } else {
            const portName = _linkManager.serialPorts[serialPortCombo.currentIndex]
            const baud = Number(baudCombo.currentText)
            config = _linkManager.createConfiguration(LinkConfiguration.TypeSerial, qsTr("Serial %1 %2").arg(portName).arg(baud))
            if (config) {
                config.portName = portName
                config.baud = baud
            }
        }
        if (!config) {
            return null
        }
        config.autoConnect = save
        config.dynamic = !save
        _linkManager.endCreateConfiguration(config)
        return config
    }

    function _connectNew() {
        let config = _findMatchingConfig()
        if (!config) {
            config = _createConfig()
        }
        if (!config) {
            _setStatus(qsTr("Could not create the link. Check the entered values."), CompanyTheme.danger)
            return
        }
        _connect(config)
    }

    function _connect(config) {
        if (!config) {
            return
        }
        if (!config.linkActive) {
            _linkManager.createConnectedLink(config)
        }
        _markRecent(config.name)
        _lastConfig = config
        _pendingConfig = config
        _elapsedMs = 0
        _resetStatus()
        // Keep waiting after the card closes; the overlay shows progress from here on
        _attemptInBackground = true
        isOpen = false
        connectionStarted()
        waitTimer.restart()
    }

    function _onWaitTick() {
        _elapsedMs += waitTimer.interval
        if (CompanyTelemetry.hasVehicle) {
            waitTimer.stop()
            _attemptInBackground = false
            connectionSucceeded()
            return
        }
        if (_elapsedMs >= _connectTimeoutMs) {
            const linkOpen = attemptLinkOpen
            _stopWaiting()
            _attemptInBackground = false
            connectionFailed(linkOpen ? qsTr("No heartbeat received from the vehicle")
                                      : qsTr("The link could not be opened"))
        }
    }

    QtSys.Settings {
        id: recentStore
        category: "ConnectVehicleCard"
        property string names: "[]"
    }

    // Links that connect on their own (auto-connect) also count as recently used
    Connections {
        target: CompanyTelemetry
        function onHasVehicleChanged() {
            if (CompanyTelemetry.hasVehicle && CompanyTelemetry.activeVehicle.vehicleLinkManager) {
                root._markRecent(CompanyTelemetry.activeVehicle.vehicleLinkManager.primaryLinkName)
            }
        }
    }

    Timer {
        id: waitTimer
        interval: 500
        repeat: true
        onTriggered: root._onWaitTick()
    }

    component FieldLabel: Text {
        color: CompanyTheme.textSecondary
        font.pixelSize: 12
        font.bold: true
        font.letterSpacing: 0.4
    }

    component InputField: TextField {
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        leftPadding: 12
        rightPadding: 12
        color: CompanyTheme.textPrimary
        placeholderTextColor: CompanyTheme.textMuted
        font.pixelSize: 14
        font.family: CompanyTheme.fontMono
        selectByMouse: true
        background: Rectangle {
            radius: 8
            color: parent.activeFocus ? CompanyTheme.tintStrong : CompanyTheme.tintFaint
        }
    }

    // Borderless pill button; every variant changes colour on hover.
    //   primary:     red -> brighter red
    //   ghost:       dark -> lighter grey
    //   tint:        dark red tint -> solid red
    //   dangerGhost: dark -> red
    component PillButton: Rectangle {
        id: pill

        property string text: ""
        property string variant: "ghost"
        property bool active: true

        signal clicked()

        readonly property bool _hover: pillMouse.containsMouse && active

        implicitWidth: pillLabel.implicitWidth + 36
        implicitHeight: 38
        radius: height / 2
        opacity: active ? 1.0 : 0.45
        color: {
            if (pillMouse.pressed) {
                return variant === "ghost" ? CompanyTheme.tintStrong : Qt.darker(CompanyTheme.brandRed, 1.15)
            }
            switch (variant) {
            case "primary":
                if (!active) return CompanyTheme.tintSoft
                return _hover ? CompanyTheme.brandRedHover : CompanyTheme.brandRed
            case "tint":
                return _hover ? CompanyTheme.hoverRed : Qt.rgba(0.89, 0.07, 0.11, 0.20)
            case "dangerGhost":
                return _hover ? CompanyTheme.hoverRed : CompanyTheme.tintSoft
            default:
                return _hover ? CompanyTheme.hoverRed : CompanyTheme.tintSoft
            }
        }

        Behavior on color { ColorAnimation { duration: 120 } }

        Text {
            id: pillLabel
            anchors.centerIn: parent
            text: pill.text
            color: pill.variant === "primary" ? CompanyTheme.textLight : (pill.variant === "tint" && !pill._hover ? "#FF6B70" : CompanyTheme.textPrimary)
            font.pixelSize: 13
            font.bold: true
            font.letterSpacing: 0.4
        }

        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: pill.active
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.clicked()
        }
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: root.isOpen ? 0.7 : 0.0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.isOpen = false
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 580)
        height: Math.min(parent.height - 40, cardFlick.contentHeight + 48)
        radius: 14
        color: CompanyTheme.isSunlightMode ? CompanyTheme.bgSidebar : Qt.rgba(0.05, 0.06, 0.07, 0.97)
        clip: true

        scale: root.isOpen ? 1.0 : 0.95
        opacity: root.isOpen ? 1.0 : 0.0
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea { anchors.fill: parent } // consume clicks so the backdrop does not close the card

        Flickable {
            id: cardFlick
            anchors.fill: parent
            anchors.margins: 24
            contentHeight: colLayout.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: colLayout
                width: cardFlick.width
                spacing: 14

                // ---- Header ----
                RowLayout {
                    Layout.fillWidth: true
                    Layout.rightMargin: 36 // room for the close button in the card corner
                    spacing: 12

                    // Original black-and-white IZI app icon
                    Image {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        source: "qrc:/res/icons/qgroundcontrol.png"
                        fillMode: Image.PreserveAspectFit
                        sourceSize.width: 88
                        sourceSize.height: 88
                        mipmap: true
                        smooth: true
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Connect Vehicle")
                            color: CompanyTheme.textPrimary
                            font.pixelSize: 19
                            font.bold: true
                        }
                        Text {
                            text: qsTr("Link this station to a drone or radio")
                            color: CompanyTheme.textSecondary
                            font.pixelSize: 12
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.glassBorder }

                // ---- New connection ----
                FieldLabel { text: qsTr("PROTOCOL") }

                // Segmented protocol selector
                Rectangle {
                    Layout.preferredHeight: 40
                    implicitWidth: protocolRow.implicitWidth + 8
                    radius: height / 2
                    color: CompanyTheme.tintFaint

                    Row {
                        id: protocolRow
                        anchors.centerIn: parent
                        spacing: 4

                        Repeater {
                            model: root._serialAvailable ? ["TCP", "UDP", "SERIAL"] : ["TCP", "UDP"]
                            delegate: Rectangle {
                                id: segment

                                required property string modelData

                                readonly property bool isSelected: root._protocol === modelData

                                width: Math.max(84, segmentLabel.implicitWidth + 32)
                                height: 32
                                radius: height / 2
                                color: isSelected ? CompanyTheme.brandRed
                                                  : (segmentMouse.containsMouse ? CompanyTheme.hoverRed : "transparent")

                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    id: segmentLabel
                                    anchors.centerIn: parent
                                    text: segment.modelData
                                    color: segment.isSelected ? "#FFFFFF" : CompanyTheme.textSecondary
                                    font.pixelSize: 13
                                    font.bold: true
                                    font.letterSpacing: 0.6
                                }

                                MouseArea {
                                    id: segmentMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root._protocol = segment.modelData
                                        root._resetStatus()
                                    }
                                }
                            }
                        }
                    }
                }

                GridLayout {
                    visible: root._protocol === "TCP"
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 6

                    FieldLabel { text: qsTr("Vehicle / radio IP address") }
                    FieldLabel { text: qsTr("TCP port") }
                    InputField {
                        id: hostField
                        placeholderText: qsTr("e.g. %1").arg(AddressBook.droneHost)
                    }
                    InputField {
                        id: tcpPortField
                        Layout.fillWidth: false
                        Layout.preferredWidth: 140
                        placeholderText: qsTr("e.g. 20002")
                        inputMethodHints: Qt.ImhDigitsOnly
                    }
                }

                ColumnLayout {
                    visible: root._protocol === "UDP"
                    Layout.fillWidth: true
                    spacing: 6

                    FieldLabel { text: qsTr("UDP listen port (on this PC)") }
                    InputField {
                        id: udpPortField
                        Layout.fillWidth: false
                        Layout.preferredWidth: 180
                        placeholderText: qsTr("e.g. 14550")
                        inputMethodHints: Qt.ImhDigitsOnly
                    }
                }

                GridLayout {
                    visible: root._protocol === "SERIAL"
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 6

                    FieldLabel { text: qsTr("COM port") }
                    FieldLabel { text: qsTr("Baud rate") }
                    ComboBox {
                        id: serialPortCombo
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        model: root._linkManager.serialPortStrings
                        currentIndex: -1
                        displayText: currentIndex < 0
                                     ? (count > 0 ? qsTr("Select COM port") : qsTr("No serial ports detected"))
                                     : currentText
                    }
                    ComboBox {
                        id: baudCombo
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 40
                        model: root._linkManager.serialBaudRates
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Select baud") : currentText
                    }
                }

                // Save-link checkbox (custom; the native style renders an oversized indicator)
                RowLayout {
                    spacing: 10

                    Rectangle {
                        id: saveCheck

                        property bool checked: true

                        function toggle() {
                            checked = !checked
                        }

                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20
                        radius: 5
                        color: checked ? CompanyTheme.brandRed : CompanyTheme.tintStrong

                        Text {
                            anchors.centerIn: parent
                            visible: saveCheck.checked
                            text: "✓"
                            color: "#FFFFFF"
                            font.pixelSize: 13
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: saveCheck.toggle()
                        }
                    }

                    Text {
                        text: qsTr("Save this link for next time")
                        color: CompanyTheme.textSecondary
                        font.pixelSize: 13

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: saveCheck.toggle()
                        }
                    }
                }

                Text {
                    visible: root._status !== ""
                    Layout.fillWidth: true
                    text: root._status
                    color: root._statusColor
                    font.pixelSize: 13
                    font.bold: true
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Item { Layout.fillWidth: true }
                    PillButton {
                        text: qsTr("Cancel")
                        variant: "ghost"
                        onClicked: root.isOpen = false
                    }
                    PillButton {
                        text: qsTr("Connect")
                        variant: "primary"
                        implicitWidth: 130
                        active: root._inputValid && !waitTimer.running
                        onClicked: root._connectNew()
                    }
                }

                // ---- Saved links ----
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    Layout.topMargin: 4
                    color: CompanyTheme.glassBorder
                }

                FieldLabel { text: qsTr("SAVED LINKS") }

                Text {
                    visible: root._recentLinks.length === 0
                    text: qsTr("No saved links yet.")
                    color: CompanyTheme.textMuted
                    font.pixelSize: 13
                }

                Repeater {
                    model: root._recentLinks
                    delegate: Rectangle {
                        id: savedRow
                        required property var modelData
                        readonly property var config: modelData
                        // Connected only while the vehicle is talking through this link, not merely while it is open
                        readonly property bool isActive: root._isVehicleLink(config)

                        Layout.fillWidth: true
                        implicitHeight: 58
                        radius: 10
                        color: CompanyTheme.tintFaint

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 10
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 9
                                Layout.preferredHeight: 9
                                radius: 4.5
                                color: savedRow.isActive ? CompanyTheme.brandRed : CompanyTheme.textMuted
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Text {
                                    Layout.fillWidth: true
                                    text: savedRow.config ? savedRow.config.name : ""
                                    color: CompanyTheme.textPrimary
                                    font.pixelSize: 14
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: root._describe(savedRow.config)
                                    color: CompanyTheme.textMuted
                                    font.pixelSize: 12
                                    font.family: CompanyTheme.fontMono
                                    elide: Text.ElideRight
                                }
                            }

                            PillButton {
                                text: savedRow.isActive ? qsTr("Disconnect") : qsTr("Connect")
                                variant: savedRow.isActive ? "dangerGhost" : "tint"
                                implicitWidth: 120
                                implicitHeight: 34
                                active: !waitTimer.running
                                onClicked: {
                                    if (savedRow.isActive) {
                                        root._linkManager.disconnectLinkConfiguration(savedRow.config)
                                    } else {
                                        root._connect(savedRow.config)
                                    }
                                }
                            }
                        }
                    }
                }

                // Expand / collapse the saved-link list beyond the most recent ones
                Text {
                    visible: root._orderedLinks.length > root._maxSavedLinks
                    Layout.alignment: Qt.AlignHCenter
                    text: root._showAllLinks
                          ? qsTr("Show less ▴")
                          : qsTr("Show more (%1) ▾").arg(root._orderedLinks.length - root._maxSavedLinks)
                    color: showMoreMouse.containsMouse ? CompanyTheme.brandRed : CompanyTheme.textSecondary
                    font.pixelSize: 13
                    font.bold: true

                    MouseArea {
                        id: showMoreMouse
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root._showAllLinks = !root._showAllLinks
                    }
                }
            }
        }

        // Close button pinned to the card's top-right corner
        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 14
            width: 32
            height: 32
            radius: 16
            color: closeMouse.pressed ? Qt.darker(CompanyTheme.brandRed, 1.15)
                                      : (closeMouse.containsMouse ? CompanyTheme.brandRedHover : CompanyTheme.brandRed)

            Behavior on color { ColorAnimation { duration: 120 } }

            Text {
                anchors.centerIn: parent
                text: "✕"
                color: "#FFFFFF"
                font.pixelSize: 14
                font.bold: true
            }

            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.isOpen = false
            }
        }
    }
}
