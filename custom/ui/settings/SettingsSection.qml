import QtQuick
import QtQuick.Layouts
import Company.UI

// Collapsible settings group. The header always shows the title and status; the body and the
// optional Reset / Cancel / Save bar appear only while expanded.
Rectangle {
    id: root

    property string title: ""
    property string iconName: ""
    property string statusText: ""
    property string statusKind: "idle"     // ok | warn | error | idle
    property bool expanded: false
    property bool showActions: false       // Reset / Cancel / Save bar for sections holding editable settings
    readonly property bool dirty: _opOrder.length > 0
    property bool canSave: true            // false while an edited value is invalid
    property string saveText: qsTr("Save")
    property string dirtyText: ""          // optional override of the "Unsaved changes" hint
    readonly property bool isSettingsSection: true

    default property alias content: bodyColumn.data
    property alias footer: footerRow.data
    property bool showFooter: false

    // Bumped whenever drafts change or are discarded; edit controls re-read their displayed value on it
    property int revision: 0

    // Staged edits: each key holds the value to display and the unchanged apply code to run on Save
    property var _drafts: ({})
    property var _ops: ({})
    property var _opOrder: []

    signal headerClicked()
    signal resetRequested()
    signal saved()

    // Shows `display` for `key` and defers `applyFn` (the original write code) until Save
    function stage(key, display, applyFn) {
        _drafts[key] = display
        _ops[key] = applyFn
        var order = _opOrder.filter(function(k) { return k !== key })
        order.push(key)
        _opOrder = order
        revision++
    }

    // Display-only draft, for values that another staged operation will write
    function setDraft(key, display) {
        _drafts[key] = display
        revision++
    }

    // Value to show: the staged draft if there is one, else the live setting
    function value(key, liveValue) {
        void revision
        return Object.prototype.hasOwnProperty.call(_drafts, key) ? _drafts[key] : liveValue
    }

    function hasDraft(key) {
        void revision
        return Object.prototype.hasOwnProperty.call(_drafts, key)
    }

    function save() {
        var order = _opOrder
        var ops = _ops
        _drafts = ({})
        _ops = ({})
        _opOrder = []
        for (var i = 0; i < order.length; i++) {
            var fn = ops[order[i]]
            if (fn) {
                fn()
            }
        }
        revision++
        saved()
    }

    function discard() {
        _drafts = ({})
        _ops = ({})
        _opOrder = []
        revision++
    }

    Layout.fillWidth: true
    implicitHeight: sectionColumn.implicitHeight
    radius: SettingsStyle.radiusSection
    color: SettingsStyle.bgSection
    border.width: 1
    border.color: (expanded || headerMouse.containsMouse) ? SettingsStyle.borderStrong : SettingsStyle.border
    clip: true

    ColumnLayout {
        id: sectionColumn
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        // Header
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 52

            MouseArea {
                id: headerMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.headerClicked()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 12

                IconVector {
                    name: root.iconName
                    size: 15
                    color: SettingsStyle.textMuted
                    visible: root.iconName !== ""
                }

                Text {
                    text: root.title
                    color: SettingsStyle.textPrimary
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // UNSAVED tag
                Rectangle {
                    visible: root.dirty
                    implicitWidth: unsavedText.implicitWidth + 18
                    implicitHeight: 22
                    radius: height / 2
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.rgba(SettingsStyle.statusWarn.r, SettingsStyle.statusWarn.g, SettingsStyle.statusWarn.b, 0.3)

                    Text {
                        id: unsavedText
                        anchors.centerIn: parent
                        text: qsTr("UNSAVED")
                        color: SettingsStyle.statusWarn
                        font.family: SettingsStyle.fontUi
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.5
                    }
                }

                // Status pill: thin outline + dot
                Rectangle {
                    readonly property color _c: SettingsStyle.statusColor(root.statusKind)
                    visible: root.statusText !== ""
                    implicitWidth: statusRow.implicitWidth + 20
                    implicitHeight: 24
                    radius: height / 2
                    color: "transparent"
                    border.width: 1
                    border.color: root.statusKind === "idle" ? SettingsStyle.borderStrong : Qt.rgba(_c.r, _c.g, _c.b, 0.28)

                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: 6

                        Rectangle {
                            Layout.preferredWidth: 6
                            Layout.preferredHeight: 6
                            radius: 3
                            color: parent.parent._c
                        }

                        Text {
                            text: root.statusText
                            color: root.statusKind === "idle" ? SettingsStyle.textSecondary : parent.parent._c
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.5
                        }
                    }
                }

                // Thick chevron in a round button: points down when closed, up when open
                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    Layout.leftMargin: 4
                    radius: 14
                    color: (root.expanded || headerMouse.containsMouse) ? SettingsStyle.bgSelected : SettingsStyle.bgElevated
                    border.width: 1
                    border.color: SettingsStyle.borderStrong

                    Canvas {
                        id: chevron
                        anchors.centerIn: parent
                        width: 16
                        height: 16
                        rotation: root.expanded ? 180 : 0
                        readonly property color strokeColor: (root.expanded || headerMouse.containsMouse) ? SettingsStyle.textPrimary : SettingsStyle.textSecondary
                        onStrokeColorChanged: requestPaint()

                        Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.reset()
                            ctx.strokeStyle = strokeColor
                            ctx.lineWidth = 2.6
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(width * 0.25, height * 0.375)
                            ctx.lineTo(width * 0.5, height * 0.625)
                            ctx.lineTo(width * 0.75, height * 0.375)
                            ctx.stroke()
                        }
                    }
                }
            }
        }

        // Body
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: SettingsStyle.border
            visible: root.expanded
        }

        ColumnLayout {
            id: bodyColumn
            Layout.fillWidth: true
            Layout.leftMargin: 18
            Layout.rightMargin: 18
            Layout.topMargin: 16
            Layout.bottomMargin: 16
            spacing: 14
            visible: root.expanded
        }

        // Optional footer strip for live read-outs
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            visible: root.expanded && root.showFooter
            color: SettingsStyle.bgFooter

            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: SettingsStyle.border }

            RowLayout {
                id: footerRow
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                spacing: 14
            }
        }

        // Reset / Cancel / Save bar
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 50
            visible: root.expanded && root.showActions
            color: "transparent"

            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: SettingsStyle.border }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                spacing: 8

                // Reset to defaults: always available, amber so it stands apart from Save
                Rectangle {
                    implicitWidth: resetRow.implicitWidth + 24
                    implicitHeight: 30
                    radius: SettingsStyle.radiusControl
                    color: resetMouse.containsMouse ? Qt.rgba(SettingsStyle.statusWarn.r, SettingsStyle.statusWarn.g, SettingsStyle.statusWarn.b, 0.16)
                                                    : Qt.rgba(SettingsStyle.statusWarn.r, SettingsStyle.statusWarn.g, SettingsStyle.statusWarn.b, 0.08)
                    border.width: 1
                    border.color: resetMouse.containsMouse ? SettingsStyle.statusWarn
                                                           : Qt.rgba(SettingsStyle.statusWarn.r, SettingsStyle.statusWarn.g, SettingsStyle.statusWarn.b, 0.45)

                    RowLayout {
                        id: resetRow
                        anchors.centerIn: parent
                        spacing: 7

                        Canvas {
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.reset()
                                ctx.strokeStyle = SettingsStyle.statusWarn
                                ctx.lineWidth = 2.2
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"
                                ctx.beginPath()
                                ctx.arc(7, 7, 5, Math.PI * 1.1, Math.PI * 2.85, false)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(1.2, 2.2)
                                ctx.lineTo(1.6, 6.0)
                                ctx.lineTo(5.2, 5.2)
                                ctx.stroke()
                            }
                        }

                        Text {
                            text: qsTr("Reset to defaults")
                            color: SettingsStyle.statusWarn
                            font.family: SettingsStyle.fontUi
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }
                    }

                    MouseArea {
                        id: resetMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.resetRequested()
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: root.dirty ? SettingsStyle.statusWarn : SettingsStyle.statusIdle
                }

                Text {
                    text: root.dirty ? (root.dirtyText !== "" ? root.dirtyText : qsTr("Unsaved changes")) : qsTr("No unsaved changes")
                    color: root.dirty ? SettingsStyle.statusWarn : SettingsStyle.textMuted
                    font.family: SettingsStyle.fontUi
                    font.pixelSize: 11
                    Layout.rightMargin: 6
                }

                SettingsButton {
                    text: qsTr("Cancel")
                    enabled: root.dirty
                    onClicked: root.discard()
                }

                SettingsButton {
                    text: root.saveText
                    primary: true
                    enabled: root.dirty && root.canSave
                    onClicked: root.save()
                }
            }
        }
    }
}
