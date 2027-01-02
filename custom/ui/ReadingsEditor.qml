pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGroundControl.Controls
import Company.UI

/// Lets the operator choose the values in the readings panel and the bottom strip. Changes show at once.
Flickable {
    id: root

    /// What the open list of values is for: "tile", "strip" or "limit"
    property string _pickFor: ""
    property int _pickIndex: -1
    property string _openSection: ""
    property string _limitKey: ""
    property string _limitError: ""

    function _pick(purpose, index) {
        var same = _pickFor === purpose && _pickIndex === index
        _pickFor = same ? "" : purpose
        _pickIndex = same ? -1 : index
    }

    function _picked(key) {
        if (_pickFor === "tile") ReadingsLayout.setTile(_pickIndex, key)
        else if (_pickFor === "strip") ReadingsLayout.setStripValue(_pickIndex, key)
        else _editLimits(key)
        _pickFor = ""
        _pickIndex = -1
    }

    function _editLimits(key) {
        var limits = ReadingsLayout.limits[key] || { below: true }
        _limitKey = key
        _limitError = ""
        limitEditor.below = limits.below
        amberInput.text = limits.amber !== undefined ? String(limits.amber) : ""
        redInput.text = limits.red !== undefined ? String(limits.red) : ""
    }

    function _limitText(key) {
        var limits = ReadingsLayout.limits[key]
        var parts = []
        if (limits.amber !== undefined) parts.push(qsTr("amber %1").arg(limits.amber))
        if (limits.red !== undefined) parts.push(qsTr("red %1").arg(limits.red))
        return (limits.below ? qsTr("Below: ") : qsTr("Above: ")) + parts.join(", ")
    }

    contentWidth: width
    contentHeight: column.implicitHeight + CompanyTheme.spacingMd
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    ScrollBar.vertical: ScrollBar {
        policy: root.contentHeight > root.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
        width: 6
    }

    component Label: Text {
        color: CompanyTheme.textPrimary
        font.family: ScreenTools.normalFontFamily
        font.pointSize: CompanyTheme.fontSmall
        elide: Text.ElideRight
    }

    component Note: Label {
        Layout.fillWidth: true
        color: CompanyTheme.textSecondary
        font.pointSize: CompanyTheme.fontTiny
        wrapMode: Text.WordWrap
    }

    component Group: Rectangle {
        id: group
        required property string title
        default property alias content: groupBody.data
        Layout.fillWidth: true
        implicitHeight: groupBody.implicitHeight + 20
        radius: CompanyTheme.radiusLg
        color: CompanyTheme.bgCard
        ColumnLayout {
            id: groupBody
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 6
            Label { text: group.title; font.pointSize: CompanyTheme.fontBody; font.weight: Font.DemiBold }
        }
    }

    component SmallButton: ReadingsButton {
        implicitWidth: 28
        implicitHeight: 26
        opacity: enabled ? 1 : 0.3
    }

    component Picker: Flow {
        id: picker
        property var used: []
        property string current: ""
        Layout.fillWidth: true
        spacing: 5
        Repeater {
            model: ReadingsCatalog.values
            delegate: ReadingsButton {
                required property var modelData
                visible: root._pickFor !== "limit" || modelData.key !== "gps"
                label: modelData.label
                selected: modelData.key === picker.current
                enabled: root._pickIndex < picker.used.length || picker.used.indexOf(modelData.key) < 0
                opacity: enabled ? (picker.used.indexOf(modelData.key) >= 0 && !selected ? 0.6 : 1) : 0.3
                onClicked: root._picked(modelData.key)
            }
        }
    }

    // The values of the tiles or the strip, one row each
    component Slots: ColumnLayout {
        id: slots
        required property string purpose
        required property var keys
        required property int minimum
        signal removed(int index)
        Layout.fillWidth: true
        spacing: 5

        Repeater {
            model: slots.keys
            delegate: ColumnLayout {
                id: slot
                required property string modelData
                required property int index
                readonly property bool picking: root._pickFor === slots.purpose && root._pickIndex === index
                Layout.fillWidth: true
                spacing: 5
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Label { Layout.preferredWidth: 14; text: slot.index + 1; color: CompanyTheme.textMuted }
                    ReadingsButton {
                        Layout.fillWidth: true
                        implicitHeight: 26
                        label: ReadingsCatalog.value(slot.modelData).label + (slot.picking ? "  ▴" : "  ▾")
                        selected: slot.picking
                        onClicked: root._pick(slots.purpose, slot.index)
                    }
                    SmallButton {
                        label: "✕"
                        enabled: slots.keys.length > slots.minimum
                        onClicked: {
                            root._pickFor = ""
                            slots.removed(slot.index)
                        }
                    }
                }
                Picker { visible: slot.picking; used: slots.keys; current: slot.modelData }
            }
        }
        ReadingsButton {
            readonly property int next: slots.keys.length
            Layout.alignment: Qt.AlignLeft
            visible: next < ReadingsLayout.maxTiles
            label: qsTr("+ Add value")
            selected: root._pickFor === slots.purpose && root._pickIndex === next
            onClicked: root._pick(slots.purpose, next)
        }
        Picker {
            visible: root._pickFor === slots.purpose && root._pickIndex === slots.keys.length
            used: slots.keys
        }
    }

    component NumberInput: Rectangle {
        property alias text: input.text
        required property string name
        Layout.fillWidth: true
        implicitHeight: 28
        radius: CompanyTheme.radiusMd
        color: CompanyTheme.bgInput
        border.width: 1
        border.color: input.activeFocus ? CompanyTheme.primary : CompanyTheme.borderCard
        TextInput {
            id: input
            anchors.fill: parent
            anchors.margins: 6
            color: CompanyTheme.textPrimary
            font.family: ScreenTools.normalFontFamily
            font.pointSize: CompanyTheme.fontSmall
            verticalAlignment: TextInput.AlignVCenter
            selectByMouse: true
            clip: true
            maximumLength: 10
            onAccepted: limitEditor.save()
            Label { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: input.text === ""; text: parent.parent.name; color: CompanyTheme.textMuted }
        }
    }

    ColumnLayout {
        id: column
        x: CompanyTheme.spacingMd
        width: root.width - CompanyTheme.spacingMd * 2
        spacing: 8

        Group {
            title: qsTr("Large tiles")
            Slots {
                purpose: "tile"
                keys: ReadingsLayout.tiles
                minimum: ReadingsLayout.minTiles
                onRemoved: index => ReadingsLayout.removeTile(index)
            }
        }

        Group {
            title: qsTr("Lists")
            Repeater {
                model: ReadingsLayout.sectionOrder
                delegate: ColumnLayout {
                    id: sectionRow
                    required property string modelData
                    required property int index
                    readonly property var info: ReadingsCatalog.section(modelData)
                    readonly property bool shown: ReadingsLayout.hidden.indexOf(modelData) < 0
                    readonly property bool open: root._openSection === modelData
                    Layout.fillWidth: true
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        SettingsSwitch { checked: sectionRow.shown; onToggled: ReadingsLayout.setShown(sectionRow.modelData, !sectionRow.shown) }
                        Label {
                            Layout.fillWidth: true
                            text: sectionRow.info.label + (sectionRow.info.items.length > 0 ? (sectionRow.open ? "  ▴" : "  ▾") : "")
                            color: sectionRow.shown ? CompanyTheme.textPrimary : CompanyTheme.textMuted
                            MouseArea {
                                anchors.fill: parent
                                enabled: sectionRow.info.items.length > 0
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root._openSection = sectionRow.open ? "" : sectionRow.modelData
                            }
                        }
                        SmallButton { label: "↑"; enabled: sectionRow.index > 0; onClicked: ReadingsLayout.moveSection(sectionRow.modelData, -1) }
                        SmallButton { label: "↓"; enabled: sectionRow.index < ReadingsLayout.sectionOrder.length - 1; onClicked: ReadingsLayout.moveSection(sectionRow.modelData, 1) }
                    }
                    Repeater {
                        model: sectionRow.open ? sectionRow.info.items : []
                        delegate: RowLayout {
                            id: itemRow
                            required property var modelData
                            readonly property bool shown: ReadingsLayout.hidden.indexOf(modelData.key) < 0
                            Layout.fillWidth: true
                            Layout.leftMargin: 38
                            Label { Layout.fillWidth: true; text: itemRow.modelData.label; color: CompanyTheme.textSecondary }
                            SettingsSwitch { checked: itemRow.shown; onToggled: ReadingsLayout.setShown(itemRow.modelData.key, !itemRow.shown) }
                        }
                    }
                }
            }
        }

        Group {
            title: qsTr("Bottom strip")
            Note { text: qsTr("Shown while this panel is hidden. The flight mode is always there.") }
            Slots {
                purpose: "strip"
                keys: ReadingsLayout.strip
                minimum: 1
                onRemoved: index => ReadingsLayout.removeStripValue(index)
            }
        }

        Group {
            title: qsTr("Colour limits")
            Note { text: qsTr("Only the colour on this screen. The drone's failsafes and the app's own warnings do not change.") }
            Repeater {
                model: ReadingsCatalog.values.filter(value => ReadingsLayout.limits[value.key] !== undefined)
                delegate: RowLayout {
                    id: limitRow
                    required property var modelData
                    readonly property bool outdated: !!(ReadingsLayout.limits[modelData.key] || {}).outdated
                    Layout.fillWidth: true
                    spacing: 5
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label { Layout.fillWidth: true; text: limitRow.modelData.label }
                        Note {
                            text: limitRow.outdated ? qsTr("Not used: the units have changed. Set again.")
                                                    : (ReadingsLayout.limits[limitRow.modelData.key] ? root._limitText(limitRow.modelData.key) : "")
                            color: limitRow.outdated ? CompanyTheme.warning : CompanyTheme.textSecondary
                        }
                    }
                    ReadingsButton { implicitHeight: 26; label: qsTr("Edit"); onClicked: root._editLimits(limitRow.modelData.key) }
                    SmallButton {
                        label: "✕"
                        onClicked: {
                            if (root._limitKey === limitRow.modelData.key) root._limitKey = ""
                            ReadingsLayout.clearLimits(limitRow.modelData.key)
                        }
                    }
                }
            }
            ReadingsButton {
                label: qsTr("+ Add limits")
                visible: root._limitKey === ""
                selected: root._pickFor === "limit"
                onClicked: root._pick("limit", 0)
            }
            Picker { visible: root._pickFor === "limit"; used: [""] }

            ColumnLayout {
                id: limitEditor
                property bool below: true
                function save() {
                    root._limitError = ReadingsLayout.setLimits(root._limitKey, below, amberInput.text, redInput.text)
                    if (root._limitError === "") root._limitKey = ""
                }
                visible: root._limitKey !== ""
                Layout.fillWidth: true
                spacing: 6

                Label { text: ReadingsCatalog.value(root._limitKey).label; font.weight: Font.DemiBold }
                RowLayout {
                    spacing: 5
                    ReadingsButton { label: qsTr("Warn below"); selected: limitEditor.below; onClicked: limitEditor.below = true }
                    ReadingsButton { label: qsTr("Warn above"); selected: !limitEditor.below; onClicked: limitEditor.below = false }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    NumberInput { id: amberInput; name: qsTr("Amber") }
                    NumberInput { id: redInput; name: qsTr("Red") }
                }
                Note {
                    text: root._limitError !== "" ? root._limitError
                          : (root._limitKey === "targetDistance" ? qsTr("In metres. Leave one empty to use only the other.")
                                                                 : qsTr("In the units shown on screen. Leave one empty to use only the other."))
                    color: root._limitError !== "" ? CompanyTheme.warning : CompanyTheme.textSecondary
                }
                RowLayout {
                    spacing: 5
                    ReadingsButton { label: qsTr("Save"); selected: true; onClicked: limitEditor.save() }
                    ReadingsButton { label: qsTr("Cancel"); onClicked: root._limitKey = "" }
                }
            }
        }

        ReadingsButton {
            property bool sure: false
            Layout.alignment: Qt.AlignLeft
            enabled: !ReadingsLayout.isDefault
            opacity: enabled ? 1 : 0.4
            label: sure ? qsTr("Click again to reset everything") : qsTr("Reset to default")
            selected: sure
            onClicked: {
                if (sure) {
                    root._pickFor = ""
                    root._limitKey = ""
                    ReadingsLayout.reset()
                }
                sure = !sure
            }
            onEnabledChanged: sure = false
        }
    }
}
