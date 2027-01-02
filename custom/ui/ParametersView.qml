// qmllint disable unqualified

import Company.UI

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Rectangle {
    id: root

    readonly property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property var _appSettings: QGroundControl.settingsManager.appSettings
    readonly property bool _hasVehicle: _activeVehicle !== null
    readonly property bool _isNarrow: width < 1024 || ScreenTools.isMobile
    readonly property real _loadProgress: (_hasVehicle && _activeVehicle.parameterManager) ? _activeVehicle.parameterManager.loadProgress : 0
    readonly property int _paramCount: (controller.parameters && controller.parameters.rowCount !== undefined) ? controller.parameters.rowCount : 0
    readonly property bool _paramsReady: _hasVehicle && _activeVehicle.parameterManager && _activeVehicle.parameterManager.parametersReady
    readonly property bool _showRCToParam: _hasVehicle && _activeVehicle.px4Firmware
    property bool advancedChecked: false
    property int candidateEnumIndex: -1
    property string candidateValue: ""
    readonly property string constraintsString: {
        if (!selectedFact)
            return "";
        var parts = [];
        if (!selectedFact.minIsDefaultForType && selectedFact.minString !== "") {
            parts.push("Min: " + selectedFact.minString);
        }
        if (!selectedFact.maxIsDefaultForType && selectedFact.maxString !== "") {
            parts.push("Max: " + selectedFact.maxString);
        }
        if (selectedFact.defaultValueAvailable && selectedFact.defaultValueString !== "") {
            parts.push("Default: " + selectedFact.defaultValueString);
        }
        return parts.join("  ");
    }
    property bool forceEditChecked: false
    property bool forceSaveChecked: false
    readonly property bool isSearching: controller.searchText.trim() !== "" || controller.showModifiedOnly || controller.showFavoritesOnly
    property Fact selectedFact: null
    property bool showCategoriesOnMobile: false
    property string validationError: ""

    function applySelectedFact() {
        if (!selectedFact)
            return;
        if (selectedFact.readOnly && !forceEditChecked)
            return;
        if (selectedFact.enumStrings && selectedFact.enumStrings.length > 0 && selectedFact.bitmaskStrings.length === 0) {
            selectedFact.enumIndex = candidateEnumIndex;
            selectedFact = null;
            return;
        }

        var err = selectedFact.validate(candidateValue, forceSaveChecked);
        if (err === "") {
            selectedFact.value = candidateValue;
            selectedFact.valueChanged(selectedFact.value);
            selectedFact = null;
        } else {
            validationError = err;
        }
    }

    function ensureInitialSelection() {
        if (root.isSearching || controller.showAll)
            return;
        if (!controller.currentCategory && controller.categories && controller.categories.count > 0) {
            controller.currentCategory = controller.categories.get(0);
        }
        if (controller.currentCategory && !controller.currentGroup && controller.currentCategory.groups && controller.currentCategory.groups.count > 0) {
            controller.currentGroup = controller.currentCategory.groups.get(0);
        }
    }

    function resetSelectedFactToDefault() {
        if (!selectedFact || !selectedFact.defaultValueAvailable)
            return;
        if (selectedFact.enumStrings && selectedFact.enumStrings.length > 0) {
            var defaultStr = selectedFact.defaultValueString;
            var idx = selectedFact.enumStrings.indexOf(defaultStr);
            if (idx >= 0)
                candidateEnumIndex = idx;
        } else {
            candidateValue = selectedFact.defaultValueString;
            if (editField)
                editField.text = candidateValue;
        }
        validationError = "";
    }

    function showAllParameters() {
        searchInput.text = "";
        controller.searchText = "";
        controller.showModifiedOnly = false;
        controller.showFavoritesOnly = false;
        controller.showAll = true;
    }

    anchors.fill: parent
    color: CompanyTheme.bgApp

    Component.onCompleted: {
        controller.showAll = true;
    }
    onSelectedFactChanged: {
        validationError = "";
        advancedChecked = false;
        forceSaveChecked = false;
        forceEditChecked = false;
        if (selectedFact) {
            candidateValue = selectedFact.valueString;
            candidateEnumIndex = selectedFact.enumIndex;
        } else {
            candidateValue = "";
            candidateEnumIndex = -1;
        }
    }

    ParameterEditorController {
        id: controller

        showAll: true
    }

    Connections {
        function onCurrentCategoryChanged() {
            if (root.isSearching || controller.showAll)
                return;
            if (controller.currentCategory && controller.currentCategory.groups && controller.currentCategory.groups.count > 0) {
                if (!controller.currentGroup || controller.currentCategory.groups.indexOf(controller.currentGroup) === -1) {
                    controller.currentGroup = controller.currentCategory.groups.get(0);
                }
            }
        }

        target: controller
    }

    Connections {
        function onCountChanged() {
            ensureInitialSelection();
        }

        target: controller.categories
    }

    Connections {
        function onParametersReadyChanged() {
            if (root._paramsReady) {
                if (controller.showAll) {
                    controller.showAll = false;
                    controller.showAll = true;
                } else {
                    ensureInitialSelection();
                }
            }
        }

        target: root._activeVehicle ? root._activeVehicle.parameterManager : null
    }

    // ========================================================================
    // Tools Menu & Dialogs (Screenshot 4)
    // ========================================================================
    QGCMenu {
        id: toolsMenu

        QGCMenuItem {
            text: qsTr("Refresh")

            onTriggered: controller.refresh()
        }

        QGCMenuItem {
            text: qsTr("Reset all to defaults")

            onTriggered: QGroundControl.showMessageDialog(root, qsTr("Reset All"), qsTr("Select Reset to reset all parameters to their defaults.\n\nNote that this will also completely reset everything, including UAVCAN nodes, all vehicle settings, setup and calibrations."), Dialog.Cancel | Dialog.Reset, function () {
                controller.resetAllToDefaults();
            })
        }

        QGCMenuSeparator {
        }

        QGCMenuItem {
            text: qsTr("Load from file...")

            onTriggered: {
                fileDialog.title = qsTr("Load Parameters");
                fileDialog.openForLoad();
            }
        }

        QGCMenuItem {
            text: qsTr("Save to file...")

            onTriggered: {
                fileDialog.title = qsTr("Save Parameters");
                fileDialog.openForSave();
            }
        }

        QGCMenuSeparator {
            visible: root._showRCToParam
        }

        QGCMenuItem {
            text: qsTr("Clear RC to Param")
            visible: root._showRCToParam

            onTriggered: {
                if (root._activeVehicle) {
                    root._activeVehicle.clearAllParamMapRC();
                }
            }
        }

        QGCMenuSeparator {
        }

        QGCMenuItem {
            text: qsTr("Reboot Vehicle")

            onTriggered: QGroundControl.showMessageDialog(root, qsTr("Reboot Vehicle"), qsTr("Select Ok to reboot vehicle."), Dialog.Cancel | Dialog.Ok, function () {
                if (root._activeVehicle) {
                    root._activeVehicle.rebootVehicle();
                }
            })
        }
    }

    QGCFileDialog {
        id: fileDialog

        folder: root._appSettings ? root._appSettings.parameterSavePath : ""
        nameFilters: [qsTr("Parameter Files (*.%1)").arg(root._appSettings ? root._appSettings.parameterFileExtension : "params"), qsTr("Mission Planner Files (*.param)"), qsTr("All Files (*)")]

        onAcceptedForLoad: file => {
            close();
            if (controller.buildDiffFromFile(file)) {
                parameterDiffDialogFactory.open();
            }
        }
        onAcceptedForSave: file => {
            controller.saveToFile(file);
            close();
        }
    }

    QGCPopupDialogFactory {
        id: parameterDiffDialogFactory

        dialogComponent: parameterDiffDialog
    }

    Component {
        id: parameterDiffDialog

        ParameterDiffDialog {
            paramController: controller
        }
    }

    // ========================================================================
    // Top Bar: Search: [   ] [Clear]                                   [Tools]
    // (Screenshots 1, 2, 3, 4)
    // ========================================================================
    Item {
        id: header

        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.top: parent.top
        anchors.topMargin: 8
        height: root._isNarrow ? 66 : 32

        ColumnLayout {
            anchors.fill: parent
            spacing: 6

            // Row 1: Search + Input + Clear + (desktop filter buttons) + Spacer + Tools
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                spacing: 8

                Text {
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    text: qsTr("Search:")
                }

                Rectangle {
                    Layout.fillWidth: root._isNarrow
                    Layout.maximumWidth: root._isNarrow ? 360 : 200
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: root._isNarrow ? -1 : 200
                    border.color: searchInput.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard
                    color: CompanyTheme.bgInput
                    radius: 3

                    TextField {
                        id: searchInput

                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        background: null
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        text: controller.searchText

                        onDisplayTextChanged: controller.searchText = displayText
                    }
                }

                Button {
                    id: clearBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 54
                    text: qsTr("Clear")

                    background: Rectangle {
                        border.color: CompanyTheme.borderCard
                        color: clearBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        radius: 3
                    }
                    contentItem: Text {
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: clearBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        root.showAllParameters();
                    }
                }

                // Desktop-only Filter Buttons
                Button {
                    id: modifiedOnlyBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 70
                    checkable: true
                    checked: controller.showModifiedOnly
                    text: qsTr("Modified")
                    visible: !root._isNarrow

                    background: Rectangle {
                        border.color: modifiedOnlyBtn.checked ? CompanyTheme.warning : CompanyTheme.borderCard
                        color: modifiedOnlyBtn.checked ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.18) : (modifiedOnlyBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: modifiedOnlyBtn.checked ? CompanyTheme.warning : CompanyTheme.textPrimary
                        font.bold: modifiedOnlyBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: modifiedOnlyBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        controller.showModifiedOnly = !controller.showModifiedOnly;
                    }
                }

                Button {
                    id: favoritesOnlyBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 86
                    checkable: true
                    checked: controller.showFavoritesOnly
                    text: qsTr("★ Favorites")
                    visible: !root._isNarrow

                    background: Rectangle {
                        border.color: favoritesOnlyBtn.checked ? CompanyTheme.warning : CompanyTheme.borderCard
                        color: favoritesOnlyBtn.checked ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.18) : (favoritesOnlyBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: favoritesOnlyBtn.checked ? CompanyTheme.warning : CompanyTheme.textPrimary
                        font.bold: favoritesOnlyBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: favoritesOnlyBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        controller.showFavoritesOnly = !controller.showFavoritesOnly;
                    }
                }

                Button {
                    id: hideReadOnlyBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 104
                    checkable: true
                    checked: controller.hideReadOnly
                    text: qsTr("Hide Read-Only")
                    visible: !root._isNarrow

                    background: Rectangle {
                        border.color: hideReadOnlyBtn.checked ? CompanyTheme.primary : CompanyTheme.borderCard
                        color: hideReadOnlyBtn.checked ? CompanyTheme.primaryDim : (hideReadOnlyBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: hideReadOnlyBtn.checked ? CompanyTheme.primary : CompanyTheme.textPrimary
                        font.bold: hideReadOnlyBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: hideReadOnlyBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: {
                        controller.hideReadOnly = !controller.hideReadOnly;
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                // Live parameter count / loading badge
                Rectangle {
                    Layout.preferredHeight: 26
                    Layout.preferredWidth: countBadgeText.implicitWidth + 16
                    border.color: CompanyTheme.borderCard
                    color: CompanyTheme.bgCard
                    radius: 13
                    visible: root._hasVehicle

                    Text {
                        id: countBadgeText

                        anchors.centerIn: parent
                        color: root._paramsReady ? CompanyTheme.textSecondary : CompanyTheme.warning
                        font.bold: !root._paramsReady
                        font.pointSize: CompanyTheme.fontSmall
                        text: root._paramsReady ? qsTr("%1 params").arg(root._paramCount) : qsTr("Loading %1%").arg(Math.round(root._loadProgress * 100))
                    }
                }

                Button {
                    id: toolsBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 64
                    text: qsTr("Tools")

                    background: Rectangle {
                        border.color: CompanyTheme.borderCard
                        color: toolsBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                        radius: 3
                    }
                    contentItem: Text {
                        color: CompanyTheme.textPrimary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: toolsBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: toolsMenu.popup()
                }
            }

            // Row 2: Visible ONLY on mobile / narrow viewports
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                spacing: 6
                visible: root._isNarrow

                Button {
                    id: mobileCategoriesBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 88
                    checkable: true
                    checked: root.showCategoriesOnMobile
                    text: root.showCategoriesOnMobile ? qsTr("Hide Groups") : qsTr("Groups")

                    background: Rectangle {
                        border.color: mobileCategoriesBtn.checked ? CompanyTheme.primary : CompanyTheme.borderCard
                        color: mobileCategoriesBtn.checked ? CompanyTheme.primaryDim : (mobileCategoriesBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: mobileCategoriesBtn.checked ? CompanyTheme.primary : CompanyTheme.textPrimary
                        font.bold: mobileCategoriesBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: mobileCategoriesBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: root.showCategoriesOnMobile = !root.showCategoriesOnMobile
                }

                Button {
                    id: mobileModifiedBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 74
                    checkable: true
                    checked: controller.showModifiedOnly
                    text: qsTr("Modified")

                    background: Rectangle {
                        border.color: mobileModifiedBtn.checked ? CompanyTheme.warning : CompanyTheme.borderCard
                        color: mobileModifiedBtn.checked ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.18) : (mobileModifiedBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: mobileModifiedBtn.checked ? CompanyTheme.warning : CompanyTheme.textPrimary
                        font.bold: mobileModifiedBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: mobileModifiedBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: controller.showModifiedOnly = !controller.showModifiedOnly
                }

                Button {
                    id: mobileFavoritesBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 84
                    checkable: true
                    checked: controller.showFavoritesOnly
                    text: qsTr("★ Favorites")

                    background: Rectangle {
                        border.color: mobileFavoritesBtn.checked ? CompanyTheme.warning : CompanyTheme.borderCard
                        color: mobileFavoritesBtn.checked ? Qt.rgba(CompanyTheme.warning.r, CompanyTheme.warning.g, CompanyTheme.warning.b, 0.18) : (mobileFavoritesBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: mobileFavoritesBtn.checked ? CompanyTheme.warning : CompanyTheme.textPrimary
                        font.bold: mobileFavoritesBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: mobileFavoritesBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: controller.showFavoritesOnly = !controller.showFavoritesOnly
                }

                Button {
                    id: mobileHideReadOnlyBtn

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 76
                    checkable: true
                    checked: controller.hideReadOnly
                    text: qsTr("Hide R/O")

                    background: Rectangle {
                        border.color: mobileHideReadOnlyBtn.checked ? CompanyTheme.primary : CompanyTheme.borderCard
                        color: mobileHideReadOnlyBtn.checked ? CompanyTheme.primaryDim : (mobileHideReadOnlyBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                        radius: 3
                    }
                    contentItem: Text {
                        color: mobileHideReadOnlyBtn.checked ? CompanyTheme.primary : CompanyTheme.textPrimary
                        font.bold: mobileHideReadOnlyBtn.checked
                        font.pointSize: CompanyTheme.fontSmall
                        horizontalAlignment: Text.AlignHCenter
                        text: mobileHideReadOnlyBtn.text
                        verticalAlignment: Text.AlignVCenter
                    }

                    onClicked: controller.hideReadOnly = !controller.hideReadOnly
                }

                Item {
                    Layout.fillWidth: true
                }
            }
        }
    }

    // ========================================================================
    // Left Column: Categories & Groups (Screenshots 1 & 3)
    // Hides dynamically when searching (Screenshot 2)
    // ========================================================================
    ScrollView {
        id: groupScroll

        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: ScrollBar.AsNeeded
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.top: header.bottom
        anchors.topMargin: 8
        clip: true
        contentWidth: availableWidth
        visible: !root.isSearching && (!root._isNarrow || root.showCategoriesOnMobile)
        width: ScreenTools.defaultFontPixelWidth * 25
        z: root._isNarrow ? 40 : 1

        Column {
            id: categoryColumn

            spacing: 2
            width: groupScroll.availableWidth

            // "All Parameters" quick selector at top of sidebar
            Rectangle {
                id: allParamsItem

                readonly property bool isSelected: controller.showAll && !root.isSearching

                border.color: isSelected ? CompanyTheme.primary : CompanyTheme.borderCard
                color: isSelected ? Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.22) : (allParamsMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                height: 34
                radius: 3
                width: categoryColumn.width

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        color: allParamsItem.isSelected ? CompanyTheme.primary : CompanyTheme.textPrimary
                        elide: Text.ElideRight
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        text: qsTr("All Parameters")
                    }

                    Text {
                        color: CompanyTheme.primary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        text: root._paramCount
                        visible: allParamsItem.isSelected && root._paramCount > 0
                    }
                }

                MouseArea {
                    id: allParamsMouse

                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true

                    onClicked: {
                        root.showAllParameters();
                        if (root._isNarrow)
                            root.showCategoriesOnMobile = false;
                    }
                }
            }

            Repeater {
                model: controller.categories

                delegate: Column {
                    id: catCol

                    readonly property var categoryObj: (typeof object !== "undefined" && object !== null) ? object : (model && model.object ? model.object : null)
                    readonly property bool isCurrentCat: controller.currentCategory === catCol.categoryObj

                    spacing: 2
                    width: categoryColumn.width

                    Rectangle {
                        border.color: catCol.isCurrentCat ? CompanyTheme.borderActive : CompanyTheme.borderCard
                        color: catCol.isCurrentCat ? "#383838" : (catMouse.containsMouse ? CompanyTheme.bgCardHover : "#282828")
                        height: 32
                        radius: 3
                        width: parent.width
                        color: catCol.isCurrentCat ? CompanyTheme.bgCardElevated : (catMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary)
                        border.color: catCol.isCurrentCat ? CompanyTheme.borderActive : CompanyTheme.borderCard

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                color: catCol.isCurrentCat ? CompanyTheme.primary : CompanyTheme.textMuted
                                font.pointSize: 8
                                text: catCol.isCurrentCat ? "▼" : "▶"
                            }

                            Text {
                                Layout.fillWidth: true
                                color: CompanyTheme.textPrimary
                                elide: Text.ElideRight
                                font.bold: true
                                font.pointSize: CompanyTheme.fontSmall
                                text: catCol.categoryObj ? catCol.categoryObj.name : ""
                            }
                        }

                        MouseArea {
                            id: catMouse

                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            preventStealing: false

                            onClicked: {
                                if (catCol.categoryObj) {
                                    controller.currentCategory = catCol.categoryObj;
                                    if (catCol.categoryObj.groups && catCol.categoryObj.groups.count > 0) {
                                        controller.currentGroup = catCol.categoryObj.groups.get(0);
                                    }
                                }
                            }
                        }
                    }

                    // Child Groups (shown under category)
                    Column {
                        spacing: 2
                        visible: catCol.isCurrentCat
                        width: parent.width

                        Repeater {
                            model: (catCol.isCurrentCat && catCol.categoryObj) ? catCol.categoryObj.groups : null

                            delegate: Button {
                                id: grpBtn

                                readonly property var groupObj: (typeof object !== "undefined" && object !== null) ? object : (model && model.object ? model.object : null)
                                readonly property bool isCurrentGrp: controller.currentGroup === grpBtn.groupObj

                                height: 30
                                width: parent.width

                                background: Rectangle {
                                    border.color: grpBtn.isCurrentGrp ? CompanyTheme.borderActive : "transparent"
                                    border.width: grpBtn.isCurrentGrp ? 1 : 0
                                    color: grpBtn.isCurrentGrp ? "#4a4a4a" : (grpBtn.hovered ? CompanyTheme.bgCardHover : "#333333")
                                    radius: 3
                                }
                                contentItem: Text {
                                    color: grpBtn.isCurrentGrp ? CompanyTheme.textPrimary : CompanyTheme.textSecondary
                                    elide: Text.ElideRight
                                    font.bold: grpBtn.isCurrentGrp
                                    font.pointSize: CompanyTheme.fontSmall
                                    horizontalAlignment: Text.AlignLeft
                                    leftPadding: 14
                                    text: grpBtn.groupObj ? grpBtn.groupObj.name : ""
                                    verticalAlignment: Text.AlignVCenter
                                }

                                onClicked: {
                                    if (grpBtn.groupObj) {
                                        controller.currentGroup = grpBtn.groupObj;
                                        if (root._isNarrow)
                                            root.showCategoriesOnMobile = false;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // Center: Parameter Table View (Screenshots 1, 2, 3)
    // Left: Parameter Name
    // Center: Value (in RED/ORANGE if modified from default)
    // Right: Description
    // ========================================================================
    TableView {
        id: tableView

        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        anchors.left: (root.isSearching || (root._isNarrow && !root.showCategoriesOnMobile)) ? parent.left : groupScroll.right
        anchors.leftMargin: (root.isSearching || (root._isNarrow && !root.showCategoriesOnMobile)) ? 12 : 8
        anchors.right: (!root._isNarrow && root.selectedFact !== null) ? editorDrawer.left : parent.right
        anchors.rightMargin: 12
        anchors.top: header.bottom
        anchors.topMargin: 8
        clip: true
        columnSpacing: 0
        contentWidth: width
        model: controller.parameters
        rowSpacing: 0

        delegate: Rectangle {
            id: cellDelegate

            readonly property bool isSelected: root.selectedFact && fact && (root.selectedFact.name === fact.name)

            clip: true
            color: isSelected ? Qt.rgba(CompanyTheme.primary.r, CompanyTheme.primary.g, CompanyTheme.primary.b, 0.25) : cellMouse.containsMouse ? CompanyTheme.bgCardHover : row % 2 === 0 ? "transparent" : CompanyTheme.tintFaint
            implicitHeight: ScreenTools.defaultFontPixelHeight * 1.8
            implicitWidth: column === 0 ? ScreenTools.defaultFontPixelWidth * 3 : column === 1 ? (root._isNarrow ? Math.max(140, tableView.width * 0.38) : ScreenTools.defaultFontPixelWidth * 22) : column === 2 ? (root._isNarrow ? Math.max(90, tableView.width * 0.24) : ScreenTools.defaultFontPixelWidth * 16) : Math.max(ScreenTools.defaultFontPixelWidth * 20, tableView.width - (root._isNarrow ? (tableView.width * 0.62 + ScreenTools.defaultFontPixelWidth * 3) : ScreenTools.defaultFontPixelWidth * 41))

            // Bottom border line
            Rectangle {
                anchors.bottom: parent.bottom
                color: CompanyTheme.borderCard
                height: 1
                opacity: 0.25
                width: parent.width
            }

            // Selection indicator border (Screenshot 3 red highlight box)
            Rectangle {
                anchors.fill: parent
                border.color: CompanyTheme.warning
                border.width: 1
                color: "transparent"
                visible: cellDelegate.isSelected
            }

            // Column 0: Favorite / Star (Task 1 & Task 2)
            Item {
                anchors.fill: parent
                visible: column === 0

                Text {
                    readonly property bool isFav: Boolean(fact && controller.favoriteParameterNames.indexOf(fact.name) !== -1)

                    anchors.centerIn: parent
                    color: isFav ? CompanyTheme.warning : CompanyTheme.textMuted
                    font.pointSize: 11
                    text: isFav ? "★" : "☆"
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor

                    onClicked: {
                        if (fact) {
                            controller.toggleFavorite(fact.name);
                        }
                    }
                }
            }

            // Column 1: Parameter Name
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: ScreenTools.defaultFontPixelWidth
                anchors.rightMargin: ScreenTools.defaultFontPixelWidth / 2
                spacing: 4
                visible: column === 1

                Text {
                    Layout.fillWidth: true
                    color: cellDelegate.isSelected ? CompanyTheme.primary : CompanyTheme.textPrimary
                    elide: Text.ElideRight
                    font.bold: cellDelegate.isSelected
                    font.family: CompanyTheme.fontMono
                    font.pointSize: CompanyTheme.fontSmall
                    text: (column === 1 && fact) ? fact.name : ""
                }

                IconVector {
                    color: CompanyTheme.textMuted
                    name: "lock"
                    size: 11
                    visible: fact && fact.readOnly
                }
            }

            // Column 2: Value + Units (Highlighted RED/ORANGE if modified)
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: ScreenTools.defaultFontPixelWidth / 2
                anchors.rightMargin: ScreenTools.defaultFontPixelWidth / 2
                spacing: 4
                visible: column === 2

                Text {
                    Layout.fillWidth: true
                    color: (fact && fact.defaultValueAvailable && !fact.valueEqualsDefault) ? CompanyTheme.warning : CompanyTheme.textPrimary
                    elide: Text.ElideRight
                    font.bold: fact && fact.defaultValueAvailable && !fact.valueEqualsDefault
                    font.family: CompanyTheme.fontMono
                    font.pointSize: CompanyTheme.fontSmall
                    text: {
                        if (!fact || column !== 2)
                            return "";
                        if (fact.enumStrings && fact.enumStrings.length > 0)
                            return fact.enumStringValue;
                        if (fact.bitmaskStrings && fact.bitmaskStrings.length > 0)
                            return fact.selectedBitmaskStrings.join(',');
                        return (fact.valueString || "") + (fact.units ? (" " + fact.units) : "");
                    }
                }
            }

            // Column 3: Description
            Text {
                anchors.fill: parent
                anchors.leftMargin: ScreenTools.defaultFontPixelWidth / 2
                anchors.rightMargin: ScreenTools.defaultFontPixelWidth
                color: CompanyTheme.textSecondary
                elide: Text.ElideRight
                font.pointSize: CompanyTheme.fontSmall
                text: (column === 3 && fact) ? (fact.shortDescription || "") : ""
                verticalAlignment: Text.AlignVCenter
                visible: column === 3
            }

            MouseArea {
                id: cellMouse

                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                visible: column !== 0

                onClicked: {
                    if (fact) {
                        root.selectedFact = fact;
                        root.candidateValue = fact.valueString;
                        root.candidateEnumIndex = fact.enumIndex;
                        root.validationError = "";
                        root.forceSaveChecked = false;
                        root.forceEditChecked = false;
                        root.advancedChecked = false;
                    }
                }
            }
        }

        onModelChanged: {
            positionViewAtRow(0, TableView.AlignLeft | TableView.AlignTop);
            forceLayoutTimer.start();
        }
        onTopRowChanged: forceLayoutTimer.start()
        onWidthChanged: forceLayoutTimer.start()

        Timer {
            id: forceLayoutTimer

            interval: 500
            repeat: false

            onTriggered: tableView.forceLayout()
        }
    }

    // ========================================================================
    // Empty State Overlay (shown instead of a blank area when 0 rows match)
    // ========================================================================
    Item {
        id: emptyStateOverlay

        anchors.fill: tableView
        visible: root._paramCount === 0
        z: 5

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 10
            width: Math.min(parent.width - 48, 380)

            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true
                color: CompanyTheme.textPrimary
                font.bold: true
                font.pointSize: CompanyTheme.fontH2
                horizontalAlignment: Text.AlignHCenter
                text: {
                    if (!root._hasVehicle)
                        return qsTr("No Vehicle Connected");
                    if (!root._paramsReady)
                        return qsTr("Loading Vehicle Parameters...");
                    if (controller.showModifiedOnly)
                        return qsTr("No Modified Parameters");
                    if (controller.showFavoritesOnly)
                        return qsTr("No Favorite Parameters");
                    if (controller.searchText.trim() !== "")
                        return qsTr("No Matching Parameters");
                    return qsTr("No Parameters Available");
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontSmall
                horizontalAlignment: Text.AlignHCenter
                text: {
                    if (!root._hasVehicle)
                        return qsTr("Connect a drone or simulator to view and edit available flight controller parameters.");
                    if (!root._paramsReady)
                        return qsTr("Fetching parameter list from vehicle (%1%).").arg(Math.round(root._loadProgress * 100));
                    if (controller.showModifiedOnly)
                        return qsTr("None of the loaded parameters have been modified from their default values.");
                    if (controller.showFavoritesOnly)
                        return qsTr("Click the star icon next to any parameter to pin it to Favorites.");
                    if (controller.searchText.trim() !== "")
                        return qsTr("No parameters matched \"%1\".").arg(controller.searchText.trim());
                    return qsTr("The connected vehicle did not report any parameters yet.");
                }
                wrapMode: Text.WordWrap
            }

            Button {
                id: emptyActionBtn

                Layout.alignment: Qt.AlignHCenter
                Layout.preferredHeight: 32
                Layout.preferredWidth: emptyActionText.implicitWidth + 28
                Layout.topMargin: 6
                text: root.isSearching || !controller.showAll ? qsTr("Show All Parameters") : qsTr("Refresh Parameters")
                visible: root._hasVehicle && (root.isSearching || !controller.showAll || root._paramsReady)

                background: Rectangle {
                    color: emptyActionBtn.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary
                    radius: 4
                }
                contentItem: Text {
                    id: emptyActionText

                    color: CompanyTheme.textLight
                    font.bold: true
                    font.pointSize: CompanyTheme.fontSmall
                    horizontalAlignment: Text.AlignHCenter
                    text: emptyActionBtn.text
                    verticalAlignment: Text.AlignVCenter
                }

                onClicked: {
                    if (root.isSearching || !controller.showAll) {
                        root.showAllParameters();
                    } else {
                        controller.refresh();
                    }
                }
            }
        }
    }

    // ========================================================================
    // Dimming backdrop for mobile overlay editor
    Rectangle {
        anchors.fill: parent
        color: "#80000000"
        visible: root._isNarrow && root.selectedFact !== null
        z: 45

        MouseArea {
            anchors.fill: parent

            onClicked: root.selectedFact = null
        }
    }

    // Right: Parameter Editor Drawer (Screenshot 3)
    // ========================================================================
    Rectangle {
        id: editorDrawer

        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.top: header.bottom
        anchors.topMargin: 8
        border.color: CompanyTheme.borderCard
        border.width: 1
        clip: true
        color: CompanyTheme.bgCard
        radius: 4
        visible: root.selectedFact !== null
        width: root._isNarrow ? Math.min(parent.width - 24, 400) : Math.min(parent.width * 0.45, ScreenTools.defaultFontPixelWidth * 42)
        z: root._isNarrow ? 50 : 1

        onVisibleChanged: {
            if (visible && editField && !enumCombo.visible) {
                editField.forceActiveFocus();
                editField.selectAll();
            }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Header Bar: "Parameter Editor" | [Cancel] [Save]
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                border.color: CompanyTheme.borderCard
                color: CompanyTheme.bgCardElevated

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Text {
                        color: CompanyTheme.textPrimary
                        font.bold: true
                        font.pointSize: CompanyTheme.fontH2
                        text: qsTr("Parameter Editor")
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Button {
                        id: cancelBtn

                        Layout.preferredHeight: 28
                        Layout.preferredWidth: 64
                        text: qsTr("Cancel")

                        background: Rectangle {
                            border.color: CompanyTheme.borderCard
                            color: cancelBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                            radius: 3
                        }
                        contentItem: Text {
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontSmall
                            horizontalAlignment: Text.AlignHCenter
                            text: cancelBtn.text
                            verticalAlignment: Text.AlignVCenter
                        }

                        onClicked: {
                            root.selectedFact = null;
                        }
                    }

                    Button {
                        id: saveBtn

                        Layout.preferredHeight: 28
                        Layout.preferredWidth: 64
                        text: qsTr("Save")

                        background: Rectangle {
                            color: saveBtn.hovered ? CompanyTheme.primaryHover : CompanyTheme.primary
                            radius: 3
                        }
                        contentItem: Text {
                            color: CompanyTheme.textLight
                            font.bold: true
                            font.pointSize: CompanyTheme.fontSmall
                            horizontalAlignment: Text.AlignHCenter
                            text: saveBtn.text
                            verticalAlignment: Text.AlignVCenter
                        }

                        onClicked: {
                            root.applySelectedFact();
                        }
                    }
                }
            }

            // Scrollable Content
            ScrollView {
                Layout.fillHeight: true
                Layout.fillWidth: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy: ScrollBar.AsNeeded
                clip: true
                contentWidth: availableWidth

                ColumnLayout {
                    Layout.bottomMargin: 12
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.topMargin: 12
                    spacing: 12
                    width: editorDrawer.width - 24

                    // Read-only indicator (if applicable)
                    Text {
                        Layout.fillWidth: true
                        color: root.forceEditChecked ? CompanyTheme.warning : CompanyTheme.textMuted
                        font.pointSize: CompanyTheme.fontSmall
                        text: root.forceEditChecked ? qsTr("Warning: This parameter is read-only. Force edit is enabled.") : qsTr("This parameter is read-only and cannot be modified.")
                        visible: root.selectedFact && root.selectedFact.readOnly
                        wrapMode: Text.WordWrap
                    }

                    // Value Edit Row + [Reset to default] button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: !(root.selectedFact && root.selectedFact.readOnly && !root.forceEditChecked)

                        // Enum Dropdown
                        ComboBox {
                            id: enumCombo

                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            currentIndex: root.candidateEnumIndex >= 0 ? root.candidateEnumIndex : 0
                            model: root.selectedFact ? root.selectedFact.enumStrings : []
                            visible: root.selectedFact && root.selectedFact.enumStrings && root.selectedFact.enumStrings.length > 0 && root.selectedFact.bitmaskStrings.length === 0

                            onActivated: index => {
                                root.candidateEnumIndex = index;
                            }
                        }

                        // Text / Numeric Input Field
                        Rectangle {
                            id: textInputBox

                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            border.color: root.validationError !== "" ? CompanyTheme.danger : (editField.activeFocus ? CompanyTheme.borderActive : CompanyTheme.borderCard)
                            color: CompanyTheme.bgInput
                            radius: 3
                            visible: !enumCombo.visible

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 4

                                TextField {
                                    id: editField

                                    Layout.fillWidth: true
                                    background: null
                                    color: CompanyTheme.textPrimary
                                    font.family: CompanyTheme.fontMono
                                    font.pointSize: CompanyTheme.fontSmall
                                    selectByMouse: true
                                    text: root.candidateValue

                                    onAccepted: {
                                        root.applySelectedFact();
                                    }
                                    onTextEdited: {
                                        root.candidateValue = text;
                                        if (root.selectedFact) {
                                            root.validationError = root.selectedFact.validate(text, root.forceSaveChecked);
                                        }
                                    }
                                }

                                Text {
                                    color: CompanyTheme.textMuted
                                    font.pointSize: CompanyTheme.fontSmall
                                    text: (root.selectedFact && root.selectedFact.units) ? root.selectedFact.units : ""
                                }
                            }
                        }

                        // [Reset to default] Button
                        Button {
                            id: resetDefBtn

                            Layout.preferredHeight: 32
                            text: qsTr("Reset to default")
                            visible: root.selectedFact && root.selectedFact.defaultValueAvailable

                            background: Rectangle {
                                border.color: CompanyTheme.borderCard
                                color: resetDefBtn.hovered ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                                radius: 3
                            }
                            contentItem: Text {
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontSmall
                                horizontalAlignment: Text.AlignHCenter
                                leftPadding: 8
                                rightPadding: 8
                                text: resetDefBtn.text
                                verticalAlignment: Text.AlignVCenter
                            }

                            onClicked: {
                                root.resetSelectedFactToDefault();
                            }
                        }
                    }

                    // Bitmask checkboxes (if applicable)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        visible: root.selectedFact && root.selectedFact.bitmaskStrings && root.selectedFact.bitmaskStrings.length > 0

                        Repeater {
                            model: (root.selectedFact && root.selectedFact.bitmaskStrings) ? root.selectedFact.bitmaskStrings : []

                            delegate: CheckBox {
                                required property int index
                                required property var modelData

                                checked: {
                                    if (!root.selectedFact)
                                        return false;
                                    var val = parseInt(root.candidateValue) || 0;
                                    var bitVal = root.selectedFact.bitmaskValues[index];
                                    return (val & bitVal) !== 0;
                                }
                                text: modelData

                                onToggled: {
                                    if (!root.selectedFact)
                                        return;
                                    var val = parseInt(root.candidateValue) || 0;
                                    var bitVal = root.selectedFact.bitmaskValues[index];
                                    if (checked) {
                                        val |= bitVal;
                                    } else {
                                        val &= ~bitVal;
                                    }
                                    root.candidateValue = val.toString();
                                }
                            }
                        }
                    }

                    // Description
                    Text {
                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        text: {
                            if (!root.selectedFact)
                                return "";
                            return root.selectedFact.longDescription || root.selectedFact.shortDescription || qsTr("No description available.");
                        }
                        wrapMode: Text.WordWrap
                    }

                    // Min / Max / Default constraints
                    Text {
                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        text: root.constraintsString
                        visible: root.constraintsString !== ""
                    }

                    // Parameter Name: MIS_TAKEOFF_ALT
                    Text {
                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.family: CompanyTheme.fontMono
                        font.pointSize: CompanyTheme.fontSmall
                        text: qsTr("Parameter name: %1").arg(root.selectedFact ? root.selectedFact.name : "")
                    }

                    // Flight safety warning
                    Text {
                        Layout.fillWidth: true
                        color: "#cccccc"
                        font.pointSize: CompanyTheme.fontSmall
                        text: qsTr("Warning: Modifying values while vehicle is in flight can lead to vehicle instability and possible vehicle loss. Make sure you know what you are doing and double-check your values before Save!")
                        visible: root.selectedFact && !root.selectedFact.readOnly
                        wrapMode: Text.WordWrap
                    }

                    // Validation Error (if any)
                    Text {
                        Layout.fillWidth: true
                        color: CompanyTheme.danger
                        font.bold: true
                        font.pointSize: CompanyTheme.fontSmall
                        text: "⚠ " + root.validationError
                        visible: root.validationError !== ""
                        wrapMode: Text.WordWrap
                    }

                    // Advanced settings divider
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            color: CompanyTheme.borderCard
                            height: 1
                        }

                        CheckBox {
                            id: advCheck

                            checked: root.advancedChecked
                            text: qsTr("Advanced settings")

                            onCheckedChanged: root.advancedChecked = checked
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            color: CompanyTheme.borderCard
                            height: 1
                        }
                    }

                    // Advanced options (visible when checked)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: root.advancedChecked

                        CheckBox {
                            id: forceSaveCheck

                            checked: root.forceSaveChecked
                            text: qsTr("Force save (dangerous!)")

                            onCheckedChanged: root.forceSaveChecked = checked
                        }

                        CheckBox {
                            id: forceEditCheck

                            checked: root.forceEditChecked
                            text: qsTr("Force edit read-only param")
                            visible: root.selectedFact && root.selectedFact.readOnly

                            onCheckedChanged: root.forceEditChecked = checked
                        }
                    }
                }
            }
        }
    }
}
