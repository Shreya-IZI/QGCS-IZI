pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import Company.UI

Item {
    id: root
    Layout.fillWidth: true
    Layout.fillHeight: true

    signal connectVehicleRequested()
    signal analyzeLogRequested(string filePath)

    readonly property bool _hasVehicle:      companyFlightLogManager.hasVehicle
    readonly property bool _isArmed:         companyFlightLogManager.isArmed
    readonly property bool _downloading:     companyFlightLogManager.isDownloading || OnboardLogController.downloadingLogs
    readonly property bool _requestingList:  companyFlightLogManager.isRequestingList || OnboardLogController.requestingList
    readonly property int  _logCount:        companyFlightLogManager.logEntries ? companyFlightLogManager.logEntries.count : 0
    readonly property int  _selectedCount:   companyFlightLogManager.selectedCount
    readonly property bool _isNarrow:        width < 1080 || ScreenTools.isMobile
    readonly property bool _isLight:         CompanyTheme.isSunlightMode

    // Theme-adaptive semantic colors matching the clean mockup aesthetic
    readonly property color _accentBlue:     "#2563EB"
    readonly property color _accentBlueHover:"#1D4ED8"
    readonly property color _accentBlueSoft: _isLight ? "#DBEAFE" : Qt.rgba(0.145, 0.388, 0.922, 0.22)
    readonly property color _accentPurple:   "#6366F1"
    readonly property color _accentPurpleSoft:_isLight ? "#E0E7FF" : Qt.rgba(0.388, 0.400, 0.945, 0.22)
    readonly property color _greenText:      _isLight ? "#15803D" : "#4ADE80"
    readonly property color _greenSoft:      _isLight ? "#DCFCE7" : Qt.rgba(0.133, 0.773, 0.369, 0.18)
    readonly property color _amberBg:        _isLight ? "#FEF9E7" : Qt.rgba(0.961, 0.620, 0.043, 0.14)
    readonly property color _amberBorder:    _isLight ? "#FCD34D" : Qt.rgba(0.961, 0.620, 0.043, 0.55)
    readonly property color _amberIcon:      "#F59E0B"

    property string filterMode:   "all" // "all", "onboard", "telemetry"
    property string searchQuery:  ""
    property string selectedDate: ""    // "" = All dates, or "yyyy-MM-dd"
    property int    currentPage:  1
    property int    pageSize:     6
    property int    _modelRev:    0
    property string _pendingSaveSrcPath: ""

    readonly property var _filteredLogs: {
        var rev = root._modelRev
        var list = []
        var entries = companyFlightLogManager.logEntries
        if (!entries) return list
        var q = root.searchQuery.trim().toLowerCase()
        for (var i = 0; i < entries.count; ++i) {
            var item = entries.get(i)
            if (!item) continue
            if (root.filterMode === "onboard" && !item.isOnboard) continue
            if (root.filterMode === "telemetry" && !item.isTelemetry) continue

            var dt = item.timestamp
            var dateKey = (dt && !isNaN(dt.getTime()) && dt.getFullYear() >= 2015)
                ? Qt.formatDateTime(dt, "yyyy-MM-dd")
                : ""
            if (root.selectedDate.length > 0 && dateKey !== root.selectedDate) continue

            if (q.length > 0) {
                var hay = ("uas #" + item.uasId + " " + (item.logType || "") + " "
                           + (item.localFilePath || "") + " " + dateKey + " " + (item.status || "")).toLowerCase()
                if (hay.indexOf(q) === -1) continue
            }
            list.push(item)
        }
        return list
    }

    readonly property var _availableDates: {
        var rev = root._modelRev
        var seen = {}
        var dates = []
        var entries = companyFlightLogManager.logEntries
        if (!entries) return dates
        for (var i = 0; i < entries.count; ++i) {
            var item = entries.get(i)
            if (!item || !item.timestamp) continue
            var dt = item.timestamp
            if (!isNaN(dt.getTime()) && dt.getFullYear() >= 2015) {
                var key = Qt.formatDateTime(dt, "yyyy-MM-dd")
                if (!seen[key]) {
                    seen[key] = true
                    dates.push(key)
                }
            }
        }
        dates.sort().reverse()
        return dates
    }

    readonly property int _totalFiltered: _filteredLogs.length
    readonly property int _totalPages:    Math.max(1, Math.ceil(_totalFiltered / pageSize))
    readonly property int _safePage:      Math.max(1, Math.min(currentPage, _totalPages))
    readonly property int _startIndex:    (_safePage - 1) * pageSize
    readonly property int _endIndex:      Math.min(_totalFiltered, _startIndex + pageSize)
    readonly property var _pagedLogs:     _filteredLogs.slice(_startIndex, _endIndex)

    function formatBytes(bytes) {
        if (!bytes || bytes <= 0) return "0 B"
        if (bytes < 1024) return bytes + " B"
        if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + " KB"
        if (bytes < 1024 * 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + " MB"
        return (bytes / (1024 * 1024 * 1024)).toFixed(2) + " GB"
    }

    function fileNameOnly(path) {
        if (!path || path.length === 0) return qsTr("None")
        var parts = path.split(/[/\\]/)
        return parts[parts.length - 1] || path
    }

    function getFriendlyStatus(status) {
        switch ((status || "").toUpperCase()) {
        case "IDLE": return qsTr("Ready")
        case "RECORDING": return qsTr("Recording")
        case "WAITING FOR FLIGHT END": return qsTr("Waiting")
        case "LOG DETECTED": return qsTr("Ready")
        case "DOWNLOADING":
        case "DOWNLOADING (ETHERNET)": return qsTr("Downloading")
        case "VERIFYING": return qsTr("Checking")
        case "SAVED":
        case "ALREADY SAVED": return qsTr("Saved")
        case "RETRYING": return qsTr("Retrying")
        case "FAILED": return qsTr("Failed")
        default: return status || qsTr("Saved")
        }
    }

    function statusColor(status) {
        var s = (status || "").toUpperCase()
        if (s === "SAVED" || s === "ALREADY SAVED") return root._greenText
        if (s === "RECORDING" || s.indexOf("DOWNLOADING") === 0) return root._accentBlue
        if (s === "FAILED") return CompanyTheme.danger
        return CompanyTheme.warning
    }

    function statusBg(status) {
        var s = (status || "").toUpperCase()
        if (s === "SAVED" || s === "ALREADY SAVED") return root._greenSoft
        if (s === "RECORDING" || s.indexOf("DOWNLOADING") === 0) return root._accentBlueSoft
        if (s === "FAILED") return CompanyTheme.dangerDim
        return CompanyTheme.warningDim
    }

    function _updateNavigationBlocked() {
        if (typeof globals !== "undefined" && globals && globals.navigationBlockedReason !== undefined) {
            globals.navigationBlockedReason = root._downloading
                ? qsTr("Download in progress — please wait before leaving Logs.")
                : ""
        }
    }

    Connections {
        target: companyFlightLogManager
        function onIsDownloadingChanged() { root._updateNavigationBlocked() }
        function onGroundTelemetryChanged() { root._modelRev++ }
    }

    Connections {
        target: companyFlightLogManager.logEntries
        ignoreUnknownSignals: true
        function onCountChanged() { root._modelRev++ }
    }

    Connections {
        target: OnboardLogController
        function onDownloadingLogsChanged() { root._updateNavigationBlocked() }
    }

    Component.onCompleted: {
        root._updateNavigationBlocked()
        if (root._hasVehicle && root._logCount === 0 && !root._isArmed) {
            companyFlightLogManager.refresh()
        }
    }

    Component.onDestruction: {
        if (typeof globals !== "undefined" && globals && globals.navigationBlockedReason !== undefined) {
            globals.navigationBlockedReason = ""
        }
    }

    Rectangle {
        anchors.fill: parent
        color: CompanyTheme.bgApp
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: CompanyTheme.spacingLg
        spacing: 12

        // ====================================================================
        // 1. HEADER
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: qsTr("Flight Logs")
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontTitle + 2
                    font.bold: true
                }

                Text {
                    text: qsTr("View, download and analyze your flight data.")
                    color: CompanyTheme.textSecondary
                    font.pointSize: CompanyTheme.fontSmall
                }
            }

            // Download Selected button when onboard logs are checked
            Rectangle {
                visible: root._selectedCount > 0 && root._hasVehicle
                Layout.preferredHeight: 34
                implicitWidth: dlSelTxt.implicitWidth + 24
                radius: 8
                color: dlSelMouse.containsMouse ? root._accentBlueHover : root._accentBlue

                Text {
                    id: dlSelTxt
                    anchors.centerIn: parent
                    text: qsTr("Download Selected (%1)").arg(root._selectedCount)
                    color: "#FFFFFF"
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: dlSelMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !root._downloading && !root._isArmed
                    cursorShape: Qt.PointingHandCursor
                    onClicked: companyFlightLogManager.downloadSelected()
                }
            }
        }

        // ====================================================================
        // 2. NO VEHICLE CONNECTED BANNER
        // ====================================================================
        Rectangle {
            visible: !root._hasVehicle
            Layout.fillWidth: true
            Layout.preferredHeight: 58
            radius: 10
            color: root._amberBg
            border.color: root._amberBorder
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 14

                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    radius: 16
                    color: root._amberIcon

                    Text {
                        anchors.centerIn: parent
                        text: "!"
                        color: "#FFFFFF"
                        font.pixelSize: 18
                        font.bold: true
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: qsTr("No vehicle connected")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                    }

                    Text {
                        text: qsTr("Connect a vehicle to download flight logs from the vehicle.")
                        color: CompanyTheme.textSecondary
                        font.pointSize: CompanyTheme.fontTiny
                    }
                }

                Rectangle {
                    Layout.preferredHeight: 34
                    implicitWidth: connBtnRow.implicitWidth + 26
                    radius: 8
                    color: connBtnMouse.containsMouse ? root._accentBlueHover : root._accentBlue

                    RowLayout {
                        id: connBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        IconVector {
                            name: "signal"
                            size: 13
                            color: "#FFFFFF"
                        }
                        Text {
                            text: qsTr("Connect Vehicle")
                            color: "#FFFFFF"
                            font.pointSize: CompanyTheme.fontSmall
                            font.bold: true
                        }
                    }

                    MouseArea {
                        id: connBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.connectVehicleRequested()
                    }
                }
            }
        }

        // ====================================================================
        // 3. TWO OVERVIEW CARDS (Telemetry Recording & Vehicle Flight Logs)
        // ====================================================================
        GridLayout {
            columns: root._isNarrow ? 1 : 2
            Layout.fillWidth: true
            rowSpacing: 10
            columnSpacing: 12

            // Card 1: Telemetry Recording (.tlog)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: 82
                radius: 10
                color: CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    Rectangle {
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        radius: 21
                        color: root._accentBlueSoft

                        IconVector {
                            anchors.centerIn: parent
                            name: "logs"
                            size: 18
                            color: root._accentBlue
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: qsTr("Telemetry Recording (.tlog)")
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontBody
                            font.bold: true
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            text: qsTr("File: %1  |  Size: %2")
                                .arg(root.fileNameOnly(companyFlightLogManager.groundTelemetryPath))
                                .arg(root.formatBytes(companyFlightLogManager.groundTelemetryBytes))
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        Text {
                            text: companyFlightLogManager.groundTelemetryRecording
                                ? qsTr("Recording live telemetry...")
                                : qsTr("Kept after landing")
                            color: companyFlightLogManager.groundTelemetryRecording ? root._accentBlue : root._greenText
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 32
                        implicitWidth: openTelRow.implicitWidth + 20
                        radius: 7
                        color: openTelMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                        border.color: CompanyTheme.borderCard
                        border.width: 1

                        RowLayout {
                            id: openTelRow
                            anchors.centerIn: parent
                            spacing: 6
                            IconVector { name: "folder"; size: 12; color: root._accentBlue }
                            Text {
                                text: qsTr("Open Folder")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontTiny
                                font.bold: true
                            }
                        }

                        MouseArea {
                            id: openTelMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: companyFlightLogManager.openTelemetryFolder()
                        }
                    }
                }
            }

            // Card 2: Vehicle Flight Logs (.ulg / .bin)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: 82
                radius: 10
                color: CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    Rectangle {
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        radius: 21
                        color: root._accentPurpleSoft

                        IconVector {
                            anchors.centerIn: parent
                            name: "logs"
                            size: 18
                            color: root._accentPurple
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: qsTr("Vehicle Flight Logs (.ulg / .bin)")
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontBody
                            font.bold: true
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: {
                                if (!root._hasVehicle) return qsTr("Connect vehicle to sync logs.")
                                return root._isArmed ? qsTr("Downloads pause while flying.") : qsTr("Post-flight sync is ready.")
                            }
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontTiny
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            text: qsTr("Storage: %1").arg(companyFlightLogManager.onboardLogSavePath)
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 32
                        implicitWidth: openOnbRow.implicitWidth + 20
                        radius: 7
                        color: openOnbMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                        border.color: CompanyTheme.borderCard
                        border.width: 1

                        RowLayout {
                            id: openOnbRow
                            anchors.centerIn: parent
                            spacing: 6
                            IconVector { name: "folder"; size: 12; color: root._accentBlue }
                            Text {
                                text: qsTr("Open Folder")
                                color: CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontTiny
                                font.bold: true
                            }
                        }

                        MouseArea {
                            id: openOnbMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: companyFlightLogManager.openLogsFolder()
                        }
                    }
                }
            }
        }

        // Active Download Progress Banner (only while downloading)
        Rectangle {
            visible: root._downloading
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            radius: 8
            color: root._accentBlueSoft
            border.color: root._accentBlue
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 12

                Text {
                    text: qsTr("Downloading onboard log… %1%  (%2, ETA %3)")
                        .arg(Math.round(companyFlightLogManager.downloadPercent))
                        .arg(companyFlightLogManager.downloadSpeedStr)
                        .arg(companyFlightLogManager.downloadEtaStr)
                    color: CompanyTheme.textPrimary
                    font.pointSize: CompanyTheme.fontSmall
                    font.bold: true
                }

                Item { Layout.fillWidth: true }

                CompanyButton {
                    text: qsTr("Cancel")
                    isDanger: true
                    onClicked: companyFlightLogManager.cancel()
                }
            }
        }

        // ====================================================================
        // 4. FILTER PILLS, SEARCH BOX, DATE FILTER & REFRESH BAR
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            // Filter pills: All Logs / Vehicle Logs / Telemetry Logs
            Repeater {
                model: [
                    { id: "all",       label: qsTr("All Logs") },
                    { id: "onboard",   label: qsTr("Vehicle Logs") },
                    { id: "telemetry", label: qsTr("Telemetry Logs") }
                ]

                delegate: Rectangle {
                    id: filterPill
                    required property var modelData
                    readonly property bool active: root.filterMode === filterPill.modelData.id

                    Layout.preferredHeight: 34
                    implicitWidth: filterLbl.implicitWidth + 24
                    radius: 8
                    color: filterPill.active
                        ? root._accentBlue
                        : (filterMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                    border.color: filterPill.active ? root._accentBlue : CompanyTheme.borderCard
                    border.width: 1

                    Text {
                        id: filterLbl
                        anchors.centerIn: parent
                        text: filterPill.modelData.label
                        color: filterPill.active ? "#FFFFFF" : CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: filterPill.active
                    }

                    MouseArea {
                        id: filterMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.filterMode = filterPill.modelData.id
                            root.currentPage = 1
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Search input
            Rectangle {
                Layout.preferredWidth: 210
                Layout.preferredHeight: 34
                radius: 8
                color: CompanyTheme.bgCard
                border.color: searchField.activeFocus ? root._accentBlue : CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 6

                    Text {
                        text: "⌕"
                        color: CompanyTheme.textMuted
                        font.pixelSize: 15
                    }

                    TextInput {
                        id: searchField
                        Layout.fillWidth: true
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        clip: true
                        onTextChanged: {
                            root.searchQuery = text
                            root.currentPage = 1
                        }

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("Search logs...")
                            color: CompanyTheme.textMuted
                            font.pointSize: CompanyTheme.fontSmall
                            visible: searchField.text.length === 0
                        }
                    }
                }
            }

            // Select Date dropdown button
            Rectangle {
                id: dateBtn
                Layout.preferredHeight: 34
                implicitWidth: dateRow.implicitWidth + 20
                radius: 8
                color: dateMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: root.selectedDate.length > 0 ? root._accentBlue : CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    id: dateRow
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        text: root.selectedDate.length > 0 ? root.selectedDate : qsTr("Select Date")
                        color: root.selectedDate.length > 0 ? root._accentBlue : CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: root.selectedDate.length > 0
                    }
                }

                MouseArea {
                    id: dateMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: datePopup.open()
                }

                Popup {
                    id: datePopup
                    x: parent.width - width
                    y: parent.height + 6
                    width: 170
                    padding: 6
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                    background: Rectangle {
                        color: CompanyTheme.bgCard
                        border.color: CompanyTheme.borderCard
                        border.width: 1
                        radius: 8
                    }

                    contentItem: ColumnLayout {
                        spacing: 2

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            radius: 6
                            color: allDatesMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                text: qsTr("All Dates")
                                color: root.selectedDate === "" ? root._accentBlue : CompanyTheme.textPrimary
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: root.selectedDate === ""
                            }
                            MouseArea {
                                id: allDatesMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedDate = ""
                                    root.currentPage = 1
                                    datePopup.close()
                                }
                            }
                        }

                        Repeater {
                            model: root._availableDates
                            delegate: Rectangle {
                                id: dateOpt
                                required property string modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: 6
                                color: dateOptMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    text: dateOpt.modelData
                                    color: root.selectedDate === dateOpt.modelData ? root._accentBlue : CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.family: CompanyTheme.fontMono
                                }
                                MouseArea {
                                    id: dateOptMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.selectedDate = dateOpt.modelData
                                        root.currentPage = 1
                                        datePopup.close()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Refresh button
            Rectangle {
                Layout.preferredHeight: 34
                implicitWidth: refreshRow.implicitWidth + 20
                radius: 8
                color: refreshMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1

                RowLayout {
                    id: refreshRow
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        text: "↻"
                        color: CompanyTheme.textPrimary
                        font.pixelSize: 15
                    }
                    Text {
                        text: root._requestingList ? qsTr("Checking...") : qsTr("Refresh")
                        color: CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontSmall
                        font.bold: true
                    }
                }

                MouseArea {
                    id: refreshMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !root._requestingList && !root._downloading
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        companyFlightLogManager.refresh()
                        root._modelRev++
                    }
                }
            }
        }

        // ====================================================================
        // 5. LOGS DATA TABLE CARD + PAGINATION FOOTER
        // ====================================================================
        Rectangle {
            id: tableCard
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 10
            color: CompanyTheme.bgCard
            border.color: CompanyTheme.borderCard
            border.width: 1
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Table Column Headers
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    color: CompanyTheme.bgCardSecondary

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 12

                        // Master checkbox
                        Item {
                            Layout.preferredWidth: 24
                            Layout.fillHeight: true

                            Rectangle {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                radius: 4
                                color: companyFlightLogManager.allLogsSelected ? root._accentBlue : "transparent"
                                border.color: companyFlightLogManager.allLogsSelected ? root._accentBlue : CompanyTheme.borderCard
                                border.width: 1.5

                                Text {
                                    anchors.centerIn: parent
                                    text: "✓"
                                    color: "#FFFFFF"
                                    font.pixelSize: 10
                                    font.bold: true
                                    visible: companyFlightLogManager.allLogsSelected
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: companyFlightLogManager.selectAll(!companyFlightLogManager.allLogsSelected)
                            }
                        }

                        Text { Layout.preferredWidth: 80;  text: qsTr("Source");      color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 135; text: qsTr("Type");        color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 165; text: qsTr("Date & Time"); color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 85;  text: qsTr("Size");        color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.fillWidth: true;     text: qsTr("Status");      color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 225; text: qsTr("Actions");     color: CompanyTheme.textMuted; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: CompanyTheme.borderSubtle
                    }
                }

                // Rows Area
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Empty state
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: root._totalFiltered === 0
                        spacing: 8

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root._requestingList ? qsTr("Loading flight logs...") : qsTr("No flight logs found")
                            color: CompanyTheme.textPrimary
                            font.pointSize: CompanyTheme.fontBody
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.searchQuery.length > 0 || root.selectedDate.length > 0
                                ? qsTr("Try clearing your search or date filter.")
                                : qsTr("Recorded telemetry and downloaded vehicle logs will appear here.")
                            color: CompanyTheme.textSecondary
                            font.pointSize: CompanyTheme.fontSmall
                        }
                    }

                    ListView {
                        id: logsListView
                        anchors.fill: parent
                        visible: root._totalFiltered > 0
                        clip: true
                        model: root._pagedLogs

                        delegate: Rectangle {
                            id: rowItem
                            required property var modelData
                            required property int index

                            width: logsListView.width
                            height: 52
                            color: rowHoverArea.containsMouse ? CompanyTheme.bgCardHover : "transparent"

                            MouseArea {
                                id: rowHoverArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 12

                                // Checkbox
                                Item {
                                    Layout.preferredWidth: 24
                                    Layout.fillHeight: true

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 16
                                        height: 16
                                        radius: 4
                                        color: rowItem.modelData.selected ? root._accentBlue : "transparent"
                                        border.color: rowItem.modelData.selected ? root._accentBlue : CompanyTheme.borderCard
                                        border.width: 1.5

                                        Text {
                                            anchors.centerIn: parent
                                            text: "✓"
                                            color: "#FFFFFF"
                                            font.pixelSize: 10
                                            font.bold: true
                                            visible: rowItem.modelData.selected
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: rowItem.modelData.selected = !rowItem.modelData.selected
                                    }
                                }

                                // Source
                                Text {
                                    Layout.preferredWidth: 80
                                    text: "UAS #" + rowItem.modelData.uasId
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                    elide: Text.ElideRight
                                }

                                // Type pill
                                Item {
                                    Layout.preferredWidth: 135
                                    Layout.fillHeight: true

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        height: 24
                                        width: Math.min(parent.width, typeTxt.implicitWidth + 18)
                                        radius: 12
                                        color: rowItem.modelData.isTelemetry ? root._accentBlueSoft : root._accentPurpleSoft

                                        Text {
                                            id: typeTxt
                                            anchors.centerIn: parent
                                            text: rowItem.modelData.logType || (rowItem.modelData.isTelemetry ? qsTr("Telemetry (.tlog)") : qsTr("Flight Log"))
                                            color: rowItem.modelData.isTelemetry ? root._accentBlue : root._accentPurple
                                            font.pointSize: CompanyTheme.fontTiny
                                            font.bold: true
                                        }
                                    }
                                }

                                // Date & Time
                                Text {
                                    Layout.preferredWidth: 165
                                    text: {
                                        var dt = rowItem.modelData.timestamp
                                        if (!dt || isNaN(dt.getTime()) || dt.getFullYear() < 2015) return qsTr("Date Unknown")
                                        return Qt.formatDateTime(dt, "yyyy-MM-dd  HH:mm:ss")
                                    }
                                    color: CompanyTheme.textSecondary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.family: CompanyTheme.fontMono
                                }

                                // Size
                                Text {
                                    Layout.preferredWidth: 85
                                    text: rowItem.modelData.fileSizeStr || "--"
                                    color: CompanyTheme.textPrimary
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                }

                                // Status pills (Saved + Verified)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Rectangle {
                                        height: 24
                                        implicitWidth: stRow.implicitWidth + 16
                                        radius: 12
                                        color: root.statusBg(rowItem.modelData.status)

                                        RowLayout {
                                            id: stRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                text: "✓"
                                                color: root.statusColor(rowItem.modelData.status)
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                            Text {
                                                text: root.getFriendlyStatus(rowItem.modelData.status)
                                                color: root.statusColor(rowItem.modelData.status)
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: (rowItem.modelData.integrityStatus || "").length > 0
                                        height: 24
                                        implicitWidth: verRow.implicitWidth + 16
                                        radius: 12
                                        readonly property bool isVerified: (rowItem.modelData.integrityStatus || "").toLowerCase().indexOf("verified") !== -1
                                        color: isVerified ? root._greenSoft : CompanyTheme.warningDim

                                        RowLayout {
                                            id: verRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                text: parent.parent.isVerified ? "✓" : "•"
                                                color: parent.parent.isVerified ? root._greenText : CompanyTheme.warning
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                            Text {
                                                text: rowItem.modelData.integrityStatus
                                                color: parent.parent.isVerified ? root._greenText : CompanyTheme.warning
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                        }
                                    }
                                }

                                // Actions: Analyze, Download/Cloud, Overflow ⋮
                                RowLayout {
                                    Layout.preferredWidth: 225
                                    spacing: 8

                                    // Analyze button
                                    Rectangle {
                                        id: anBtn
                                        readonly property bool hasLocal: rowItem.modelData.localFilePath && rowItem.modelData.localFilePath.length > 0
                                        Layout.preferredHeight: 30
                                        Layout.preferredWidth: 88
                                        radius: 7
                                        opacity: anBtn.hasLocal ? 1.0 : 0.45
                                        color: (anBtn.hasLocal && anMouse.containsMouse) ? root._accentBlueSoft : "transparent"
                                        border.color: anBtn.hasLocal ? root._accentBlue : CompanyTheme.borderCard
                                        border.width: 1

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 5
                                            IconVector { name: "chart"; size: 12; color: root._accentBlue }
                                            Text {
                                                text: qsTr("Analyze")
                                                color: root._accentBlue
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                        }

                                        MouseArea {
                                            id: anMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: anBtn.hasLocal
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: root.analyzeLogRequested(rowItem.modelData.localFilePath)
                                        }
                                    }

                                    // Download button
                                    Rectangle {
                                        id: dlRowBtn
                                        readonly property bool hasLocal: rowItem.modelData.localFilePath && rowItem.modelData.localFilePath.length > 0
                                        Layout.preferredHeight: 30
                                        Layout.preferredWidth: 96
                                        radius: 7
                                        color: dlRowMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCardSecondary
                                        border.color: CompanyTheme.borderCard
                                        border.width: 1

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                text: "↓"
                                                color: CompanyTheme.textPrimary
                                                font.pixelSize: 12
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTr("Download")
                                                color: CompanyTheme.textPrimary
                                                font.pointSize: CompanyTheme.fontTiny
                                                font.bold: true
                                            }
                                        }

                                        MouseArea {
                                            id: dlRowMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (dlRowBtn.hasLocal) {
                                                    root._pendingSaveSrcPath = rowItem.modelData.localFilePath
                                                    saveLogCopyDialog.openForSave()
                                                } else if (root._hasVehicle && !root._isArmed) {
                                                    rowItem.modelData.selected = true
                                                    companyFlightLogManager.downloadSelected()
                                                }
                                            }
                                        }
                                    }

                                    // Overflow ⋮ button
                                    Rectangle {
                                        Layout.preferredHeight: 30
                                        Layout.preferredWidth: 26
                                        radius: 6
                                        color: moreMouse.containsMouse ? CompanyTheme.bgCardHover : "transparent"

                                        Text {
                                            anchors.centerIn: parent
                                            text: "⋮"
                                            color: CompanyTheme.textSecondary
                                            font.pixelSize: 16
                                            font.bold: true
                                        }

                                        MouseArea {
                                            id: moreMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: rowOverflowPopup.open()
                                        }

                                        Popup {
                                            id: rowOverflowPopup
                                            x: parent.width - width
                                            y: parent.height + 4
                                            width: 170
                                            padding: 6
                                            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                                            background: Rectangle {
                                                color: CompanyTheme.bgCard
                                                border.color: CompanyTheme.borderCard
                                                border.width: 1
                                                radius: 8
                                            }

                                            contentItem: ColumnLayout {
                                                spacing: 2

                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 6
                                                    color: m1.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10
                                                        text: qsTr("Open in Summary"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontTiny
                                                    }
                                                    MouseArea {
                                                        id: m1; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        enabled: rowItem.modelData.localFilePath && rowItem.modelData.localFilePath.length > 0
                                                        onClicked: { rowOverflowPopup.close(); root.analyzeLogRequested(rowItem.modelData.localFilePath) }
                                                    }
                                                }

                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 6
                                                    color: m2.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10
                                                        text: qsTr("Upload to Cloud"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontTiny
                                                    }
                                                    MouseArea {
                                                        id: m2; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        enabled: FleetSession.authenticated && rowItem.modelData.localFilePath && rowItem.modelData.localFilePath.length > 0
                                                        onClicked: { rowOverflowPopup.close(); FleetSyncManager.uploadLogFile(FleetSession.accessToken, rowItem.modelData.localFilePath) }
                                                    }
                                                }

                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 6
                                                    color: m3.containsMouse ? CompanyTheme.bgCardHover : "transparent"
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10
                                                        text: qsTr("Open Folder"); color: CompanyTheme.textPrimary; font.pointSize: CompanyTheme.fontTiny
                                                    }
                                                    MouseArea {
                                                        id: m3; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            rowOverflowPopup.close()
                                                            if (rowItem.modelData.isTelemetry) companyFlightLogManager.openTelemetryFolder()
                                                            else companyFlightLogManager.openLogsFolder()
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: CompanyTheme.borderSubtle
                            }
                        }
                    }
                }
            }
        }

        // ====================================================================
        // 6. PAGINATION FOOTER
        // ====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            spacing: 8

            Text {
                text: root._totalFiltered > 0
                    ? qsTr("Showing %1 – %2 of %3 logs").arg(root._startIndex + 1).arg(root._endIndex).arg(root._totalFiltered)
                    : qsTr("Showing 0 logs")
                color: CompanyTheme.textSecondary
                font.pointSize: CompanyTheme.fontSmall
            }

            Item { Layout.fillWidth: true }

            // Prev button
            Rectangle {
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                radius: 7
                color: (root._safePage > 1 && prevMouse.containsMouse) ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1
                opacity: root._safePage > 1 ? 1.0 : 0.45

                Text {
                    anchors.centerIn: parent
                    text: "‹"
                    color: CompanyTheme.textPrimary
                    font.pixelSize: 16
                }

                MouseArea {
                    id: prevMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: root._safePage > 1
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.currentPage = root._safePage - 1
                }
            }

            // Page number buttons (up to 7 clean buttons)
            Repeater {
                model: Math.min(7, root._totalPages)

                delegate: Rectangle {
                    id: pageBtn
                    required property int index
                    readonly property int pageNum: {
                        if (root._totalPages <= 7) return index + 1
                        if (root._safePage <= 4) return index + 1
                        if (root._safePage >= root._totalPages - 3) return root._totalPages - 6 + index
                        return root._safePage - 3 + index
                    }
                    readonly property bool isCurrent: pageNum === root._safePage

                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 7
                    color: isCurrent
                        ? root._accentBlue
                        : (pgMouse.containsMouse ? CompanyTheme.bgCardHover : CompanyTheme.bgCard)
                    border.color: isCurrent ? root._accentBlue : CompanyTheme.borderCard
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: String(pageBtn.pageNum)
                        color: pageBtn.isCurrent ? "#FFFFFF" : CompanyTheme.textPrimary
                        font.pointSize: CompanyTheme.fontTiny
                        font.bold: pageBtn.isCurrent
                    }

                    MouseArea {
                        id: pgMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.currentPage = pageBtn.pageNum
                    }
                }
            }

            // Next button
            Rectangle {
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                radius: 7
                color: (root._safePage < root._totalPages && nextMouse.containsMouse) ? CompanyTheme.bgCardHover : CompanyTheme.bgCard
                border.color: CompanyTheme.borderCard
                border.width: 1
                opacity: root._safePage < root._totalPages ? 1.0 : 0.45

                Text {
                    anchors.centerIn: parent
                    text: "›"
                    color: CompanyTheme.textPrimary
                    font.pixelSize: 16
                }

                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: root._safePage < root._totalPages
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.currentPage = root._safePage + 1
                }
            }
        }
    }

    QGCFileDialog {
        id: saveLogCopyDialog
        title: qsTr("Download / Save Flight Log")
        nameFilters: [ qsTr("Flight Logs (*.tlog *.csv *.bin *.ulg *.log)"), qsTr("All files (*)") ]
        onAcceptedForSave: (file) => {
            close()
            if (root._pendingSaveSrcPath.length > 0) {
                FlightLogAnalyzer.copyLogFile(root._pendingSaveSrcPath, file)
                root._pendingSaveSrcPath = ""
            }
        }
    }
}
