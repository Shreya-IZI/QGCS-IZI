import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Company.UI

Rectangle {
    id: root

    color: CompanyTheme.bgApp
    property bool registering: false
    property bool showPassword: false
    property bool keepSignedIn: FleetSession.rememberSession

    // Subtle tactical grid background
    Canvas {
        anchors.fill: parent
        opacity: 0.25
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = CompanyTheme.borderSubtle
            ctx.lineWidth = 1
            var step = 48
            for (var x = 0; x < width; x += step) {
                ctx.beginPath()
                ctx.moveTo(x, 0)
                ctx.lineTo(x, height)
                ctx.stroke()
            }
            for (var y = 0; y < height; y += step) {
                ctx.beginPath()
                ctx.moveTo(0, y)
                ctx.lineTo(width, y)
                ctx.stroke()
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 430)
        spacing: 20

        // Brand Header
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 48
                height: 48
                radius: 12
                color: CompanyTheme.primaryDim
                border.color: CompanyTheme.primary
                border.width: 1

                Canvas {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = CompanyTheme.primary
                        ctx.lineWidth = 2
                        ctx.lineCap = "round"
                        ctx.beginPath()
                        ctx.arc(12, 12, 4, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(12, 2); ctx.lineTo(12, 6)
                        ctx.moveTo(12, 18); ctx.lineTo(12, 22)
                        ctx.moveTo(2, 12); ctx.lineTo(6, 12)
                        ctx.moveTo(18, 12); ctx.lineTo(22, 12)
                        ctx.stroke()
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "IZI GCS"
                color: CompanyTheme.textPrimary
                font.pointSize: 22
                font.bold: true
                font.letterSpacing: 1.4
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("FLEET OPERATIONS PORTAL")
                color: CompanyTheme.textSecondary
                font.pointSize: 9
                font.bold: true
                font.letterSpacing: 1.6
            }
        }

        // Auth Card
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: formLayout.implicitHeight + 48
            color: CompanyTheme.bgCard
            radius: 10
            border.color: CompanyTheme.borderCard
            border.width: 1
            clip: true

            // Top tactical green accent bar
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 3
                color: CompanyTheme.primary
            }

            ColumnLayout {
                id: formLayout
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: root.registering ? qsTr("Create operator account") : qsTr("Sign in")
                        color: CompanyTheme.textPrimary
                        font.pointSize: 15
                        font.bold: true
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.registering
                            ? qsTr("Register to sync flight logs, mission plans, and live fleet telemetry.")
                            : qsTr("Enter your operator credentials to access IZI Ground Control.")
                        color: CompanyTheme.textSecondary
                        font.pointSize: 10
                        wrapMode: Text.WordWrap
                    }
                }

                // Registration-only fields
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: root.registering

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: qsTr("Username")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 9
                            font.bold: true
                        }

                        TextField {
                            id: usernameField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40
                            placeholderText: qsTr("e.g. pilot_01")
                            placeholderTextColor: CompanyTheme.textMuted
                            color: CompanyTheme.textPrimary
                            font.pointSize: 10
                            selectByMouse: true
                            leftPadding: 12
                            rightPadding: 12
                            background: Rectangle {
                                color: CompanyTheme.bgInput
                                radius: 6
                                border.color: usernameField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                                border.width: 1
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: qsTr("Email address")
                            color: CompanyTheme.textSecondary
                            font.pointSize: 9
                            font.bold: true
                        }

                        TextField {
                            id: emailField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40
                            placeholderText: qsTr("pilot@izigcs.io")
                            placeholderTextColor: CompanyTheme.textMuted
                            color: CompanyTheme.textPrimary
                            font.pointSize: 10
                            inputMethodHints: Qt.ImhEmailCharactersOnly
                            selectByMouse: true
                            leftPadding: 12
                            rightPadding: 12
                            background: Rectangle {
                                color: CompanyTheme.bgInput
                                radius: 6
                                border.color: emailField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                                border.width: 1
                            }
                        }
                    }
                }

                // Login identifier field
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: !root.registering

                    Text {
                        text: qsTr("Username or email")
                        color: CompanyTheme.textSecondary
                        font.pointSize: 9
                        font.bold: true
                    }

                    TextField {
                        id: identifierField
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        placeholderText: qsTr("Enter username or email")
                        placeholderTextColor: CompanyTheme.textMuted
                        color: CompanyTheme.textPrimary
                        font.pointSize: 10
                        selectByMouse: true
                        leftPadding: 12
                        rightPadding: 12
                        onAccepted: passwordField.forceActiveFocus()
                        background: Rectangle {
                            color: CompanyTheme.bgInput
                            radius: 6
                            border.color: identifierField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                            border.width: 1
                        }
                    }
                }

                // Password field with show/hide toggle
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: qsTr("Password")
                        color: CompanyTheme.textSecondary
                        font.pointSize: 9
                        font.bold: true
                    }

                    TextField {
                        id: passwordField
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        placeholderText: root.registering ? qsTr("Minimum 12 characters") : qsTr("Enter your password")
                        placeholderTextColor: CompanyTheme.textMuted
                        color: CompanyTheme.textPrimary
                        font.pointSize: 10
                        echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "•"
                        selectByMouse: true
                        leftPadding: 12
                        rightPadding: 64
                        onAccepted: root._submit()
                        background: Rectangle {
                            color: CompanyTheme.bgInput
                            radius: 6
                            border.color: passwordField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                            border.width: 1
                        }

                        Button {
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            height: 28
                            flat: true
                            text: root.showPassword ? qsTr("Hide") : qsTr("Show")
                            onClicked: root.showPassword = !root.showPassword
                            contentItem: Text {
                                text: parent.text
                                color: CompanyTheme.textSecondary
                                font.pointSize: 9
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }

                // Keep me signed in
                CheckBox {
                    id: keepSignedInCheck
                    checked: root.keepSignedIn
                    text: qsTr("Keep me signed in")
                    onToggled: root.keepSignedIn = checked
                    contentItem: Text {
                        text: keepSignedInCheck.text
                        color: CompanyTheme.textSecondary
                        font.pointSize: 9.5
                        verticalAlignment: Text.AlignVCenter
                        leftPadding: keepSignedInCheck.indicator.width + 8
                    }
                }

                // Error Banner
                Rectangle {
                    Layout.fillWidth: true
                    visible: FleetSession.errorMessage.length > 0
                    color: CompanyTheme.dangerDim
                    radius: 6
                    border.color: CompanyTheme.danger
                    border.width: 1
                    implicitHeight: errorLabel.implicitHeight + 16

                    Text {
                        id: errorLabel
                        anchors.fill: parent
                        anchors.margins: 8
                        text: FleetSession.errorMessage
                        color: CompanyTheme.danger
                        font.pointSize: 9.5
                        wrapMode: Text.WordWrap
                    }
                }

                // Primary Submit Button
                Button {
                    id: submitButton
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    enabled: !FleetSession.busy
                    text: FleetSession.busy
                        ? qsTr("PLEASE WAIT...")
                        : root.registering ? qsTr("CREATE ACCOUNT") : qsTr("SIGN IN")
                    onClicked: root._submit()
                    background: Rectangle {
                        radius: 6
                        color: !submitButton.enabled
                            ? CompanyTheme.bgCardElevated
                            : submitButton.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary
                    }
                    contentItem: Text {
                        text: submitButton.text
                        color: submitButton.enabled ? "#0B1118" : CompanyTheme.textMuted
                        font.pointSize: 10
                        font.bold: true
                        font.letterSpacing: 0.8
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                // Guest / Offline Login Button
                Button {
                    id: guestButton
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    enabled: !FleetSession.busy
                    text: qsTr("CONTINUE AS GUEST (OFFLINE)")
                    onClicked: FleetSession.loginAsGuest()
                    background: Rectangle {
                        radius: 6
                        color: guestButton.hovered ? CompanyTheme.bgCardElevated : "transparent"
                        border.color: guestButton.hovered ? CompanyTheme.borderActive : CompanyTheme.borderCard
                        border.width: 1
                    }
                    contentItem: Text {
                        text: guestButton.text
                        color: guestButton.enabled ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                        font.pointSize: 9.5
                        font.bold: true
                        font.letterSpacing: 0.6
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                // Switch between Sign in & Register
                Button {
                    Layout.alignment: Qt.AlignHCenter
                    flat: true
                    enabled: !FleetSession.busy
                    text: root.registering
                        ? qsTr("Already have an account? Sign in")
                        : qsTr("New to IZI GCS? Create an account")
                    onClicked: {
                        root.registering = !root.registering
                        FleetSession.errorMessage = ""
                        passwordField.clear()
                    }
                    contentItem: Text {
                        text: parent.text
                        color: CompanyTheme.primary
                        font.pointSize: 9.5
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    function _submit() {
        if (registering) {
            FleetSession.registerAccount(usernameField.text, emailField.text, passwordField.text, root.keepSignedIn)
        } else {
            FleetSession.login(identifierField.text, passwordField.text, root.keepSignedIn)
        }
    }
}
