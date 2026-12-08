pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl
import Company.UI

// Modal card for connecting to a vehicle: a new TCP / UDP / Serial link entered by the operator, or a saved link
Item {
    id: root

    property bool isOpen: false

    readonly property var _linkManager: QGroundControl.linkManager
    readonly property bool _serialAvailable: ScreenTools.isSerialAvailable
    readonly property int _connectTimeoutMs: 10000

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
        } else {
            _stopWaiting()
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
        _pendingConfig = config
        _elapsedMs = 0
        _setStatus(qsTr("Opening %1...").arg(config.name), CompanyTheme.warning)
        waitTimer.restart()
    }

    function _onWaitTick() {
        _elapsedMs += waitTimer.interval
        if (CompanyTelemetry.hasVehicle) {
            waitTimer.stop()
            _setStatus(qsTr("Vehicle connected (UAS #%1)").arg(CompanyTelemetry.vehicleId), CompanyTheme.success)
            closeTimer.restart()
            return
        }
        const config = _pendingConfig
        if (_elapsedMs >= _connectTimeoutMs) {
            _stopWaiting()
            _setStatus(config && config.linkActive
                       ? qsTr("Link open but no vehicle telemetry. Check IP/port and radio link.")
                       : qsTr("Could not open the link. Check IP/port, cable or COM port."),
                       CompanyTheme.danger)
            return
        }
        if (config && config.linkActive) {
            _setStatus(qsTr("Link open, waiting for vehicle..."), CompanyTheme.warning)
        }
    }

    Timer {
        id: waitTimer
        interval: 500
        repeat: true
        onTriggered: root._onWaitTick()
    }

    Timer {
        id: closeTimer
        interval: 1200
        onTriggered: root.isOpen = false
    }

    component FieldLabel: Text {
        color: CompanyTheme.textSecondary
        font.pointSize: CompanyTheme.fontTiny
        font.bold: true
    }

    component InputField: TextField {
        Layout.fillWidth: true
        Layout.preferredHeight: 34
        color: CompanyTheme.textPrimary
        placeholderTextColor: CompanyTheme.textMuted
        font.pointSize: CompanyTheme.fontSmall
        font.family: CompanyTheme.fontMono
        selectByMouse: true
        background: Rectangle {
            radius: CompanyTheme.radiusSm
            color: CompanyTheme.bgInput
            border.width: 1
            border.color: parent.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
        }
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: root.isOpen ? 0.75 : 0.0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.isOpen = false
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 560)
        height: Math.min(parent.height - 40, cardFlick.contentHeight + 40)
        radius: CompanyTheme.radiusMd
        color: CompanyTheme.bgSidebar
        border.color: CompanyTheme.borderActive
        border.width: 1.5
        clip: true

        scale: root.isOpen ? 1.0 : 0.95
        opacity: root.isOpen ? 1.0 : 0.0
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea { anchors.fill: parent } // consume clicks so the backdrop does not close the card

        Flickable {
            id: cardFlick
            anchors.fill: parent
            anchors.margins: 20
            contentHeight: colLayout.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: colLayout
                width: cardFlick.width
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconVector { name: "link"; size: 18; color: CompanyTheme.primary }
                    Text {
                        text: qsTr("CONNECT VEHICLE")
                        color: CompanyTheme.textPrimary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        font.letterSpacing: 0.8
                        Layout.fillWidth: true
                    }
                    Text {
                        text: "✕"
                        color: CompanyTheme.textMuted
                        font.pointSize: 12
                        font.bold: true
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.isOpen = false
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderCard }

                // ---- New connection ----
                FieldLabel { text: qsTr("PROTOCOL") }

                RowLayout {
                    spacing: 6
                    Repeater {
                        model: root._serialAvailable ? ["TCP", "UDP", "SERIAL"] : ["TCP", "UDP"]
                        delegate: CompanyButton {
                            required property string modelData
                            text: modelData
                            // Green outline marks the selected protocol; the others use the neutral card style
                            isOutline: root._protocol === modelData
                            onClicked: {
                                root._protocol = modelData
                                root._resetStatus()
                            }
                        }
                    }
                }

                GridLayout {
                    visible: root._protocol === "TCP"
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 4

                    FieldLabel { text: qsTr("Vehicle / radio IP address") }
                    FieldLabel { text: qsTr("TCP port") }
                    InputField {
                        id: hostField
                        placeholderText: qsTr("e.g. 192.168.168.11")
                    }
                    InputField {
                        id: tcpPortField
                        Layout.fillWidth: false
                        Layout.preferredWidth: 130
                        placeholderText: qsTr("e.g. 20002")
                        inputMethodHints: Qt.ImhDigitsOnly
                    }
                }

                ColumnLayout {
                    visible: root._protocol === "UDP"
                    Layout.fillWidth: true
                    spacing: 4

                    FieldLabel { text: qsTr("UDP listen port (on this PC)") }
                    InputField {
                        id: udpPortField
                        Layout.fillWidth: false
                        Layout.preferredWidth: 160
                        placeholderText: qsTr("e.g. 14550")
                        inputMethodHints: Qt.ImhDigitsOnly
                    }
                }

                GridLayout {
                    visible: root._protocol === "SERIAL"
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 4

                    FieldLabel { text: qsTr("COM port") }
                    FieldLabel { text: qsTr("Baud rate") }
                    ComboBox {
                        id: serialPortCombo
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        model: root._linkManager.serialPortStrings
                        currentIndex: -1
                        displayText: currentIndex < 0
                                     ? (count > 0 ? qsTr("Select COM port") : qsTr("No serial ports detected"))
                                     : currentText
                    }
                    ComboBox {
                        id: baudCombo
                        Layout.preferredWidth: 140
                        Layout.preferredHeight: 34
                        model: root._linkManager.serialBaudRates
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Select baud") : currentText
                    }
                }

                // Indicator and label laid out side by side; the native style ignores a custom contentItem's padding
                RowLayout {
                    spacing: 6

                    CheckBox {
                        id: saveCheck
                        checked: true
                    }

                    Text {
                        text: qsTr("Save this link for next time")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall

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
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Item { Layout.fillWidth: true }
                    CompanyButton {
                        text: qsTr("CANCEL")
                        isOutline: true
                        onClicked: root.isOpen = false
                    }
                    CompanyButton {
                        text: qsTr("CONNECT")
                        isPrimary: true
                        enabled: root._inputValid && !waitTimer.running
                        onClicked: root._connectNew()
                    }
                }

                // ---- Saved links ----
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: CompanyTheme.borderCard }

                FieldLabel { text: qsTr("SAVED LINKS") }

                Text {
                    visible: root._linkManager.linkConfigurations.count === 0
                    text: qsTr("No saved links yet.")
                    color: CompanyTheme.textMuted
                    font.pointSize: CompanyTheme.fontSmall
                }

                Repeater {
                    model: root._linkManager.linkConfigurations
                    delegate: Rectangle {
                        id: savedRow
                        required property var object
                        readonly property var config: object

                        Layout.fillWidth: true
                        implicitHeight: 48
                        radius: CompanyTheme.radiusSm
                        color: CompanyTheme.bgCard
                        border.width: 1
                        border.color: config && config.linkActive ? CompanyTheme.borderActive : CompanyTheme.borderCard

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 8
                                Layout.preferredHeight: 8
                                radius: 4
                                color: savedRow.config && savedRow.config.linkActive ? CompanyTheme.success : CompanyTheme.textMuted
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: savedRow.config ? savedRow.config.name : ""
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: root._describe(savedRow.config)
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.family: CompanyTheme.fontMono
                                    elide: Text.ElideRight
                                }
                            }

                            CompanyButton {
                                text: savedRow.config && savedRow.config.linkActive ? qsTr("DISCONNECT") : qsTr("CONNECT")
                                isOutline: true
                                enabled: !waitTimer.running
                                onClicked: {
                                    if (savedRow.config.linkActive) {
                                        root._linkManager.disconnectLinkConfiguration(savedRow.config)
                                    } else {
                                        root._connect(savedRow.config)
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
