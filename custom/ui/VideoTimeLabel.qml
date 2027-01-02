pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import Company.UI

/// Drone time of the picture in a video sink. Place it beside the video, not in it: photos are taken of the video.
Rectangle {
    id: root

    property var videoSink: null
    property string stream: "videoContent"
    property bool active: true
    property bool small: false
    property real marginTop: 6
    property real marginBottom: 6
    property real marginLeft: 6
    property real marginRight: 6

    readonly property bool _right: VideoTimestamps.corner === Qt.TopRightCorner || VideoTimestamps.corner === Qt.BottomRightCorner
    readonly property bool _bottom: VideoTimestamps.corner === Qt.BottomLeftCorner || VideoTimestamps.corner === Qt.BottomRightCorner

    x: _right ? parent.width - width - marginRight : marginLeft
    y: _bottom ? parent.height - height - marginBottom : marginTop
    width: timeText.implicitWidth + sourceText.implicitWidth + (small ? 14 : 24)
    height: timeText.implicitHeight + (small ? 2 : 6)
    radius: 3
    color: Qt.rgba(0, 0, 0, 0.7)
    visible: active && VideoTimestamps.shown && frameTime.text !== ""

    VideoFrameTime {
        id: frameTime
        videoSink: root.active && VideoTimestamps.shown ? root.videoSink : null
        stream: root.stream
    }

    Text {
        id: timeText
        anchors.verticalCenter: parent.verticalCenter
        x: root.small ? 4 : 8
        text: frameTime.text
        textFormat: Text.PlainText
        color: "#FFFFFF"
        font.family: CompanyTheme.fontMono
        font.pointSize: root.small ? 7.5 : 13
        font.bold: true
    }

    Text {
        id: sourceText
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: root.small ? 4 : 8
        text: frameTime.source
        textFormat: Text.PlainText
        color: frameTime.source === "DRONE" ? CompanyTheme.success : CompanyTheme.warning
        font.pointSize: root.small ? 6 : 8
        font.bold: true
    }
}
