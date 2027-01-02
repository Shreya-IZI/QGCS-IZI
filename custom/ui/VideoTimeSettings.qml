pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Company.UI

/// Everything about the drone time on the video. Changes apply at once.
ColumnLayout {
    id: root
    spacing: 12

    component Info: Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: SettingsStyle.textSecondary
        font.family: SettingsStyle.fontUi
        font.pixelSize: 11
    }

    component Label: Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        color: SettingsStyle.textPrimary
        font.family: SettingsStyle.fontUi
        font.pixelSize: 12
        font.weight: Font.DemiBold
    }

    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("Show the time on the live video") }
        SettingsSwitch {
            checked: VideoTimestamps.shown
            onToggled: VideoTimestamps.shown = !VideoTimestamps.shown
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Label { text: qsTr("Corner") }
        Repeater {
            model: [
                { corner: Qt.TopLeftCorner, text: qsTr("Top left") },
                { corner: Qt.TopRightCorner, text: qsTr("Top right") },
                { corner: Qt.BottomLeftCorner, text: qsTr("Bottom left") },
                { corner: Qt.BottomRightCorner, text: qsTr("Bottom right") }
            ]
            delegate: Rectangle {
                id: cornerButton
                required property var modelData
                readonly property bool _selected: VideoTimestamps.corner === modelData.corner
                implicitWidth: cornerText.implicitWidth + 22
                implicitHeight: 32
                radius: SettingsStyle.radiusControl
                color: _selected ? SettingsStyle.bgSelected : (cornerMouse.containsMouse ? SettingsStyle.bgHover : SettingsStyle.bgInput)
                border.width: 1
                border.color: _selected ? SettingsStyle.accent : SettingsStyle.border
                Text {
                    id: cornerText
                    anchors.centerIn: parent
                    text: cornerButton.modelData.text
                    color: cornerButton._selected ? SettingsStyle.textPrimary : SettingsStyle.textMuted
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: 11
                }
                MouseArea {
                    id: cornerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: VideoTimestamps.corner = cornerButton.modelData.corner
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("After recording, make a second copy with the time printed into the picture") }
        Text {
            visible: VideoTimestamps.copiesLeft > 0
            text: qsTr("Making copy… (%1 left)").arg(VideoTimestamps.copiesLeft)
            color: SettingsStyle.statusWarn
            font.family: SettingsStyle.fontUi
            font.pixelSize: 11
        }
        SettingsSwitch {
            checked: VideoTimestamps.printedCopy
            onToggled: VideoTimestamps.printedCopy = !VideoTimestamps.printedCopy
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Label { text: qsTr("Video delay from camera to this computer (0 to %1 ms)").arg(VideoTimestamps.maxDelayMs) }
        TextField {
            id: delayField
            objectName: "videoDelayField"
            Layout.preferredWidth: 90
            text: VideoTimestamps.delayMs
            horizontalAlignment: Text.AlignRight
            inputMethodHints: Qt.ImhDigitsOnly
            validator: IntValidator { bottom: 0; top: VideoTimestamps.maxDelayMs }
            selectByMouse: true
            color: SettingsStyle.textPrimary
            background: Rectangle {
                implicitHeight: 32
                radius: SettingsStyle.radiusControl
                color: SettingsStyle.bgInput
                border.width: 1
                border.color: delayField.activeFocus ? SettingsStyle.accent : SettingsStyle.borderStrong
            }
            onEditingFinished: {
                VideoTimestamps.delayMs = parseInt(text)
                text = Qt.binding(function() { return VideoTimestamps.delayMs })
            }
        }
        Text { text: "ms"; color: SettingsStyle.textSecondary; font.family: SettingsStyle.fontUi; font.pixelSize: 12 }
    }

    Info {
        text: qsTr("To measure the delay once: set it to 0, point the drone's camera at the clock below and record a few seconds. Pause the copy and subtract the clock seen in the picture from the time printed on it. Enter that difference. While it is 0, the time shown is when the picture arrived here, a little later than it was taken.")
    }

    Text {
        id: clock
        Layout.alignment: Qt.AlignHCenter
        color: SettingsStyle.textPrimary
        font.family: CompanyTheme.fontMono
        font.pixelSize: 44
        font.bold: true
        Timer {
            interval: 16
            repeat: true
            triggeredOnStart: true
            running: clock.visible
            onTriggered: clock.text = VideoTimestamps.clockNow()
        }
    }

    Info {
        horizontalAlignment: Text.AlignHCenter
        text: qsTr("UTC, source: %1").arg(CompanyCsvLogger.timeSource)
    }

    Info {
        text: qsTr("DRONE: the drone's own clock. DRONE (held): contact is lost, the clock runs on from the last message. PC: the drone has not sent a time yet, for example without GPS. Recordings also get subtitles and a list with the time of every frame. Recordings on the camera's own card are not stamped.")
    }
}
