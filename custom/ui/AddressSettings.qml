pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Layouts
import QGroundControl
import QGroundControl.Controls
import Company.UI

/// All network addresses in one list. Each one is checked, tested and saved on its own.
ColumnLayout {
    id: root

    property string _message: ""
    property bool _messageIsProblem: false
    property bool _confirmReset: false
    property var _file: null   // Result of AddressBook.readFile while the operator decides

    function _show(problem, success) {
        root._messageIsProblem = problem !== ""
        root._message = problem !== "" ? problem : success
    }

    /// Saves every edited address. Returns false if one of them cannot be used.
    function saveAll() {
        var edits = []
        for (var i = 0; i < rows.count; i++) {
            var item = rows.itemAt(i)
            if (item && item.edited) {
                edits.push({ id: item.modelData, title: item.entry.title, text: item.typed })
            }
        }
        var problems = []
        edits.forEach(function(edit) {
            var problem = AddressBook.save(edit.id, edit.text)
            if (problem !== "") problems.push(edit.title + ": " + problem)
        })
        if (edits.length > 0) {
            root._show(problems.join("\n"), qsTr("All changed addresses were saved."))
        }
        return problems.length === 0
    }

    spacing: 10

    component Info: Text {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: SettingsStyle.textSecondary
        font.family: SettingsStyle.fontUi
        font.pixelSize: 11
    }

    component Panel: Rectangle {
        default property alias content: panelRow.data
        property color mark: SettingsStyle.statusWarn
        Layout.fillWidth: true
        implicitHeight: panelRow.implicitHeight + 20
        radius: 8
        color: SettingsStyle.bgSection
        border.width: 1
        border.color: SettingsStyle.borderStrong
        Rectangle { width: 3; height: parent.height; color: parent.mark }
        RowLayout {
            id: panelRow
            anchors.fill: parent
            anchors.margins: 10
            anchors.leftMargin: 14
            spacing: 8
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Info { text: qsTr("Where this app connects to. The addresses set inside the drone, radio and camera do not change.") }
        SettingsButton {
            text: qsTr("Export")
            onClicked: exportDialog.openForSave()
        }
        SettingsButton {
            text: qsTr("Import")
            onClicked: importDialog.openForLoad()
        }
        SettingsButton {
            text: qsTr("Reset all")
            danger: true
            enabled: !AddressBook.armed
            onClicked: { root._file = null; root._confirmReset = true }
        }
    }

    Panel {
        visible: root._confirmReset
        Info {
            color: SettingsStyle.textPrimary
            text: qsTr("Reset the camera, device, computer and server addresses to their defaults? Video and control will stop if your camera uses another address. The drone links and the crew station stay.")
        }
        SettingsButton { text: qsTr("Cancel"); onClicked: root._confirmReset = false }
        SettingsButton {
            text: qsTr("Reset")
            primary: true
            onClicked: {
                root._confirmReset = false
                root._show(AddressBook.resetAll(), qsTr("All addresses were reset."))
            }
        }
    }

    Panel {
        visible: root._file !== null
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Info {
                color: SettingsStyle.textPrimary
                text: root._file && root._file.changes.length > 0 ? qsTr("Use these addresses?")
                                                                 : qsTr("Nothing to change: this computer already uses these addresses.")
            }
            Info {
                visible: text !== ""
                font.family: SettingsStyle.fontMono
                text: root._file ? root._file.changes.join("\n") : ""
            }
            Info {
                visible: root._file !== null && root._file.skipped.length > 0
                text: root._file ? qsTr("Left out: %1").arg(root._file.skipped.join(", ")) : ""
            }
        }
        SettingsButton { text: qsTr("Cancel"); onClicked: root._file = null }
        SettingsButton {
            visible: root._file !== null && root._file.changes.length > 0
            text: qsTr("Use them")
            primary: true
            onClicked: {
                root._file = null
                root._show(AddressBook.applyFile(), qsTr("The addresses were imported."))
            }
        }
    }

    Panel {
        visible: AddressBook.strayFeeds.length > 0
        Info {
            color: SettingsStyle.textPrimary
            text: qsTr("Not at the camera's address %1: %2. Only the IP address would be corrected; check the port and path with Test.")
                      .arg(AddressBook.cameraHost).arg(AddressBook.strayFeeds.join(", "))
        }
        SettingsButton {
            text: qsTr("Correct them")
            enabled: !AddressBook.armed
            onClicked: root._show(AddressBook.correctFeeds(), qsTr("The video addresses now use the camera's address."))
        }
    }

    Panel {
        visible: AddressBook.restartNeeded
        Info {
            color: SettingsStyle.textPrimary
            text: qsTr("The new fleet server is used after the app is restarted.")
        }
    }

    Info {
        visible: root._message !== ""
        color: root._messageIsProblem ? SettingsStyle.statusError : SettingsStyle.statusOk
        text: root._message
    }

    Repeater {
        id: rows
        model: AddressBook.ids
        delegate: ColumnLayout {
            id: row

            required property string modelData
            required property int index
            readonly property var entry: AddressBook.entries[modelData] || ({})
            readonly property var result: AddressBook.testResults[modelData]
            readonly property string typed: field.text
            readonly property bool edited: field.text.trim() !== (entry.value || "")
            readonly property string problem: edited ? AddressBook.check(modelData, field.text) : ""

            function save() {
                if (!row.edited || row.problem !== "") {
                    return
                }
                var title = row.entry.title
                // The row can be replaced while saving, so nothing of it is used afterwards
                root._show(AddressBook.save(row.modelData, field.text), qsTr("%1 saved.").arg(title))
            }

            Layout.fillWidth: true
            spacing: 6

            Text {
                visible: row.index === 0 || (AddressBook.entries[AddressBook.ids[row.index - 1]] || {}).group !== row.entry.group
                Layout.topMargin: 8
                text: (row.entry.group || "").toUpperCase()
                color: SettingsStyle.textMuted
                font.family: SettingsStyle.fontUi
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.8
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: rowLayout.implicitHeight + 20
                radius: 8
                color: SettingsStyle.bgSection
                border.width: 1
                border.color: SettingsStyle.border

                RowLayout {
                    id: rowLayout
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 12

                    ColumnLayout {
                        Layout.preferredWidth: 250
                        Layout.maximumWidth: 250
                        Layout.alignment: Qt.AlignTop
                        spacing: 3
                        Info {
                            text: row.entry.title || ""
                            color: SettingsStyle.textPrimary
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        Info {
                            text: row.entry.hint || ""
                            color: row.entry.locked ? SettingsStyle.statusWarn : SettingsStyle.textSecondary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 4
                        SettingsField {
                            id: field
                            Layout.fillWidth: true
                            value: row.entry.value || ""
                            fieldEnabled: !row.entry.locked
                            placeholder: qsTr("Not set")
                            Connections {
                                target: field.input
                                function onAccepted() { row.save() }
                            }
                        }
                        Info {
                            visible: text !== ""
                            text: row.problem !== "" ? row.problem : (row.result ? row.result.text : "")
                            color: row.problem !== "" ? SettingsStyle.statusError
                                 : !row.result ? SettingsStyle.textSecondary
                                 : row.result.state === "ok" ? SettingsStyle.statusOk
                                 : row.result.state === "warn" ? SettingsStyle.statusWarn
                                 : row.result.state === "error" ? SettingsStyle.statusError : SettingsStyle.textSecondary
                        }
                    }

                    // The same width in every row, so that the fields line up
                    Item {
                        Layout.preferredWidth: 212
                        Layout.preferredHeight: 36
                        Layout.alignment: Qt.AlignTop
                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            SettingsButton {
                                visible: row.entry.resettable === true && !row.edited && row.entry.value !== row.entry.fallback
                                enabled: !row.entry.locked
                                text: qsTr("Reset")
                                danger: true
                                // Only fills it in: a stray click must not cut the video or a link
                                onClicked: field.input.text = row.entry.fallback
                            }
                            SettingsButton {
                                visible: row.edited
                                text: qsTr("Undo")
                                danger: true
                                onClicked: field.revision++
                            }
                            SettingsButton {
                                visible: row.entry.testable === true
                                enabled: field.text.trim() !== "" && row.problem === "" && (!row.result || row.result.state !== "busy")
                                text: qsTr("Test")
                                onClicked: AddressBook.test(row.modelData, field.text)
                            }
                            SettingsButton {
                                visible: row.edited
                                enabled: row.problem === "" && !row.entry.locked
                                text: qsTr("Save")
                                primary: true
                                onClicked: row.save()
                            }
                        }
                    }
                }
            }
        }
    }

    QGCFileDialog {
        id: exportDialog
        folder: QGroundControl.settingsManager.appSettings.savePath.rawValue
        nameFilters: [ qsTr("Address list (*.json)") ]
        defaultSuffix: "json"
        title: qsTr("Export Addresses")
        onAcceptedForSave: (file) => {
            close()
            root._show(AddressBook.exportFile(file), qsTr("Exported to %1. Passwords are left out.").arg(file))
        }
    }

    QGCFileDialog {
        id: importDialog
        folder: QGroundControl.settingsManager.appSettings.savePath.rawValue
        nameFilters: [ qsTr("Address list (*.json)") ]
        title: qsTr("Import Addresses")
        onAcceptedForLoad: (file) => {
            close()
            root._confirmReset = false
            root._message = ""
            var result = AddressBook.readFile(file)
            if (result.problem !== "") {
                root._show(result.problem, "")
            } else {
                root._file = result
            }
        }
    }
}
