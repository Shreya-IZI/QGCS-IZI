pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl.Controls
import Company.UI

Item {
    id: root

    property string noticeText: ""
    property bool noticeIsError: false

    function formatFileSize(bytes) {
        if (bytes < 1024) {
            return bytes + " B"
        }
        if (bytes < 1024 * 1024) {
            return (bytes / 1024).toFixed(1) + " KB"
        }
        return (bytes / (1024 * 1024)).toFixed(1) + " MB"
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: CompanyTheme.spacingLg
        spacing: CompanyTheme.spacingMd

        RowLayout {
            Layout.fillWidth: true
            spacing: CompanyTheme.spacingMd

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: qsTr("FLEET MANAGEMENT")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontH1
                    font.bold: true
                    font.letterSpacing: 0.6
                }

                Text {
                    text: qsTr("Flight logs stored securely in your account")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody
                }
            }

            Text {
                text: FleetSession.user ? FleetSession.user.username : ""
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontSmall
                elide: Text.ElideRight
            }

            CompanyButton {
                text: qsTr("REFRESH")
                enabled: !FleetSyncManager.busy
                onClicked: FleetSyncManager.fetchLogs(FleetSession.accessToken)
            }

            CompanyButton {
                text: qsTr("UPLOAD LOG")
                isPrimary: true
                enabled: !FleetSyncManager.busy
                onClicked: uploadDialog.openForLoad()
            }

            CompanyButton {
                text: qsTr("SIGN OUT")
                isOutline: true
                enabled: !FleetSyncManager.busy
                onClicked: FleetSession.logout()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: CompanyTheme.borderCard
        }

        Text {
            Layout.fillWidth: true
            visible: root.noticeText.length > 0
            text: root.noticeText
            color: root.noticeIsError ? CompanyTheme.danger : CompanyTheme.success
            font.pointSize: CompanyTheme.fontSmall
            wrapMode: Text.WordWrap
        }

        Text {
            Layout.fillWidth: true
            visible: FleetSyncManager.errorMessage.length > 0
            text: FleetSyncManager.errorMessage
            color: CompanyTheme.danger
            font.pointSize: CompanyTheme.fontSmall
            wrapMode: Text.WordWrap
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: CompanyTheme.bgCard
            radius: CompanyTheme.radiusMd
            border.color: CompanyTheme.borderCard
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: CompanyTheme.spacingLg
                spacing: CompanyTheme.spacingMd

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        Layout.fillWidth: true
                        text: qsTr("YOUR FLIGHT LOGS")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                        font.letterSpacing: 0.8
                    }

                    Text {
                        text: qsTr("%1 files").arg(FleetSyncManager.logs.length)
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontSmall
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: CompanyTheme.borderSubtle
                }

                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    running: FleetSyncManager.busy
                    visible: running
                }

                ListView {
                    id: logList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: CompanyTheme.spacingSm
                    model: FleetSyncManager.logs
                    visible: model.length > 0

                    delegate: Rectangle {
                        id: logRow
                        required property var modelData
                        width: logList.width
                        height: Math.max(CompanyTheme.spacingXl * 3, details.implicitHeight + CompanyTheme.spacingMd * 2)
                        color: CompanyTheme.bgCardSecondary
                        radius: CompanyTheme.radiusSm
                        border.color: CompanyTheme.borderSubtle
                        border.width: 1

                        RowLayout {
                            id: details
                            anchors.fill: parent
                            anchors.margins: CompanyTheme.spacingMd
                            spacing: CompanyTheme.spacingMd

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    text: logRow.modelData.originalName
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontBody
                                    font.bold: true
                                    elide: Text.ElideMiddle
                                }

                                Text {
                                    text: "%1  •  %2".arg(root.formatFileSize(logRow.modelData.size))
                                                        .arg(new Date(logRow.modelData.uploadedAt).toLocaleString())
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontTiny
                                }
                            }

                            CompanyButton {
                                text: qsTr("DOWNLOAD")
                                enabled: !FleetSyncManager.busy
                                onClicked: FleetSyncManager.downloadLogFile(
                                    FleetSession.accessToken,
                                    logRow.modelData.id,
                                    logRow.modelData.originalName)
                            }
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: FleetSyncManager.logs.length === 0 && !FleetSyncManager.busy
                    text: FleetSyncManager.errorMessage.length > 0
                        ? qsTr("Could not load your Fleet logs.")
                        : qsTr("No flight logs uploaded yet. Upload a .tlog, .ulg, .bin, or .csv file to store it in your Fleet account.")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontBody
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    QGCFileDialog {
        id: uploadDialog
        title: qsTr("Select a flight log to upload")
        nameFilters: [ qsTr("Flight logs (*.tlog *.ulg *.bin *.csv)"), qsTr("All files (*)") ]

        onAcceptedForLoad: (file) => {
            close()
            root.noticeText = ""
            FleetSyncManager.uploadLogFile(FleetSession.accessToken, file)
        }
    }

    Connections {
        target: FleetSyncManager
        function onUploadCompleted(success, message) {
            root.noticeText = message
            root.noticeIsError = !success
        }
        function onDownloadCompleted(success, message) {
            root.noticeText = message
            root.noticeIsError = !success
        }
    }

    Component.onCompleted: FleetSyncManager.fetchLogs(FleetSession.accessToken)
}
