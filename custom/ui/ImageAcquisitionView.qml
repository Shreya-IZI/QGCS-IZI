pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

import QGroundControl
import Company.UI

Item {
    id: root
    anchors.fill: parent

    signal openULogGeoTagRequested()

    readonly property bool _isLight: CompanyTheme.isSunlightMode
    readonly property color _bgPage:    _isLight ? "#F8FAFC" : CompanyTheme.bgApp
    readonly property color _bgCard:    _isLight ? "#FFFFFF" : CompanyTheme.bgCard
    readonly property color _border:    _isLight ? "#E2E8F0" : CompanyTheme.borderCard
    readonly property color _textMain:  _isLight ? "#0F172A" : CompanyTheme.textPrimary
    readonly property color _textSub:   _isLight ? "#64748B" : CompanyTheme.textSecondary
    readonly property color _blueFg:    "#2563EB"
    readonly property color _blueBg:    _isLight ? "#EFF6FF" : Qt.rgba(0.15, 0.39, 0.92, 0.18)
    readonly property color _greenFg:   _isLight ? "#15803D" : "#4ADE80"
    readonly property color _greenBg:   _isLight ? "#DCFCE7" : Qt.rgba(0.13, 0.77, 0.37, 0.16)
    readonly property color _amberFg:   _isLight ? "#B45309" : "#FBBF24"
    readonly property color _amberBg:   _isLight ? "#FEF3C7" : Qt.rgba(0.96, 0.62, 0.04, 0.16)
    readonly property color _redFg:     _isLight ? "#B91C1C" : "#F87171"
    readonly property color _redBg:     _isLight ? "#FEE2E2" : Qt.rgba(0.94, 0.27, 0.27, 0.16)

    readonly property var _summary: ImageAcquisitionManager.qualitySummary || ({})
    readonly property var _images:  ImageAcquisitionManager.missionImages || []
    readonly property var _missions: ImageAcquisitionManager.missions || []

    property string qualityFilter: "ALL" // "ALL", "PASS", "WARN", "FAIL"

    readonly property var filteredImages: {
        var list = root._images || []
        if (root.qualityFilter === "ALL") return list
        var out = []
        for (var i = 0; i < list.length; ++i) {
            if (list[i].status === root.qualityFilter) out.push(list[i])
        }
        return out
    }

    FileDialog {
        id: importPhotosDialog
        title: qsTr("Import Photos into Active Mission")
        fileMode: FileDialog.OpenFiles
        nameFilters: [ qsTr("Images (*.jpg *.jpeg *.png)"), qsTr("All files (*)") ]
        onAccepted: {
            var paths = []
            for (var i = 0; i < selectedFiles.length; ++i) {
                paths.push(selectedFiles[i].toString())
            }
            ImageAcquisitionManager.importImagesToActiveMission(paths)
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root._bgPage
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // --------------------------------------------------------------------
        // Top Header + Status Banner
        // --------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                spacing: 2
                Text {
                    text: qsTr("Image Acquisition Management")
                    color: root._textMain
                    font.pointSize: CompanyTheme.fontH2 + 2
                    font.bold: true
                }
                Text {
                    text: qsTr("Automatic triggering, EXIF GPS geotagging, image quality validation, and mission-based photo organization.")
                    color: root._textSub
                    font.pointSize: CompanyTheme.fontSmall
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                visible: ImageAcquisitionManager.statusMessage.length > 0
                Layout.preferredHeight: 28
                implicitWidth: Math.min(420, statusMsgTxt.implicitWidth + 20)
                radius: 14
                color: ImageAcquisitionManager.autoTriggerActive ? root._greenBg : root._blueBg
                border.color: ImageAcquisitionManager.autoTriggerActive ? root._greenFg : root._blueFg
                border.width: 1

                Text {
                    id: statusMsgTxt
                    anchors.centerIn: parent
                    width: parent.width - 16
                    text: ImageAcquisitionManager.statusMessage
                    color: ImageAcquisitionManager.autoTriggerActive ? root._greenFg : root._blueFg
                    font.pointSize: CompanyTheme.fontTiny
                    font.bold: true
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // --------------------------------------------------------------------
        // Row 1: Two Control Cards (Auto Triggering + Mission Organization)
        // --------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            // Card A: Automatic Image Triggering
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 158
                radius: 10
                color: root._bgCard
                border.color: ImageAcquisitionManager.autoTriggerActive ? root._greenFg : root._border
                border.width: ImageAcquisitionManager.autoTriggerActive ? 1.5 : 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: qsTr("Automatic Image Triggering")
                            color: root._textMain
                            font.pointSize: CompanyTheme.fontBody
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            height: 20
                            implicitWidth: trigStateTxt.implicitWidth + 14
                            radius: 10
                            color: ImageAcquisitionManager.autoTriggerActive ? root._greenBg : root._blueBg
                            Text {
                                id: trigStateTxt
                                anchors.centerIn: parent
                                text: ImageAcquisitionManager.autoTriggerActive
                                    ? qsTr("ACTIVE • %1 shots").arg(ImageAcquisitionManager.sessionShotCount)
                                    : qsTr("STANDBY")
                                color: ImageAcquisitionManager.autoTriggerActive ? root._greenFg : root._blueFg
                                font.pointSize: 7.5
                                font.bold: true
                            }
                        }
                    }

                    // Trigger Mode Selector + Parameter Input
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { id: 0, label: qsTr("Distance") },
                                { id: 1, label: qsTr("Time") },
                                { id: 2, label: qsTr("Manual") }
                            ]
                            delegate: Rectangle {
                                id: modePill
                                required property var modelData
                                readonly property bool active: ImageAcquisitionManager.triggerMode === modelData.id
                                height: 28
                                implicitWidth: modePillTxt.implicitWidth + 18
                                radius: 6
                                color: active ? root._blueFg : (root._isLight ? "#F1F5F9" : CompanyTheme.bgInput)
                                border.color: active ? root._blueFg : root._border
                                Text {
                                    id: modePillTxt
                                    anchors.centerIn: parent
                                    text: modePill.modelData.label
                                    color: modePill.active ? "#FFFFFF" : root._textMain
                                    font.pointSize: CompanyTheme.fontTiny
                                    font.bold: modePill.active
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ImageAcquisitionManager.triggerMode = modePill.modelData.id
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        RowLayout {
                            visible: ImageAcquisitionManager.triggerMode === 0
                            spacing: 4
                            Text { text: qsTr("Every"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny }
                            TextField {
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 28
                                text: ImageAcquisitionManager.triggerDistanceM.toFixed(1)
                                color: root._textMain
                                font.pointSize: CompanyTheme.fontTiny
                                font.family: CompanyTheme.fontMono
                                horizontalAlignment: Text.AlignRight
                                selectByMouse: true
                                background: Rectangle { radius: 5; color: root._isLight ? "#F8FAFC" : CompanyTheme.bgInput; border.color: root._border }
                                onEditingFinished: {
                                    var v = Number(text)
                                    if (!isNaN(v) && v >= 1.0) ImageAcquisitionManager.triggerDistanceM = v
                                }
                            }
                            Text { text: "m"; color: root._textSub; font.pointSize: CompanyTheme.fontTiny }
                        }

                        RowLayout {
                            visible: ImageAcquisitionManager.triggerMode === 1
                            spacing: 4
                            Text { text: qsTr("Every"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny }
                            TextField {
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 28
                                text: ImageAcquisitionManager.triggerIntervalSec.toFixed(1)
                                color: root._textMain
                                font.pointSize: CompanyTheme.fontTiny
                                font.family: CompanyTheme.fontMono
                                horizontalAlignment: Text.AlignRight
                                selectByMouse: true
                                background: Rectangle { radius: 5; color: root._isLight ? "#F8FAFC" : CompanyTheme.bgInput; border.color: root._border }
                                onEditingFinished: {
                                    var v = Number(text)
                                    if (!isNaN(v) && v >= 0.5) ImageAcquisitionManager.triggerIntervalSec = v
                                }
                            }
                            Text { text: "s"; color: root._textSub; font.pointSize: CompanyTheme.fontTiny }
                        }
                    }

                    // Auto-Geotag & Auto-Validate Checkboxes
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        CheckBox {
                            text: qsTr("Auto-Geotag EXIF GPS")
                            checked: ImageAcquisitionManager.autoGeotagEnabled
                            onToggled: ImageAcquisitionManager.autoGeotagEnabled = checked
                            font.pointSize: CompanyTheme.fontTiny
                        }
                        CheckBox {
                            text: qsTr("Auto Quality Check")
                            checked: ImageAcquisitionManager.autoValidateEnabled
                            onToggled: ImageAcquisitionManager.autoValidateEnabled = checked
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }

                    // Trigger Action Buttons
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            height: 32
                            radius: 6
                            color: ImageAcquisitionManager.autoTriggerActive ? CompanyTheme.danger : "#16A34A"
                            Text {
                                anchors.centerIn: parent
                                text: ImageAcquisitionManager.autoTriggerActive ? qsTr("Stop Auto-Trigger") : qsTr("Start Auto-Trigger")
                                color: "#FFFFFF"
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (ImageAcquisitionManager.autoTriggerActive) {
                                        ImageAcquisitionManager.stopAutoTrigger()
                                    } else {
                                        ImageAcquisitionManager.startAutoTrigger()
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 120
                            height: 32
                            radius: 6
                            color: root._blueBg
                            border.color: root._blueFg
                            Text {
                                anchors.centerIn: parent
                                text: qsTr("Capture Shot")
                                color: root._blueFg
                                font.pointSize: CompanyTheme.fontSmall
                                font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ImageAcquisitionManager.triggerSingleShot()
                            }
                        }
                    }
                }
            }

            // Card B: Mission-Based Image Organization & Geotagging Actions
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 158
                radius: 10
                color: root._bgCard
                border.color: root._border
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: qsTr("Mission-Based Image Organization")
                            color: root._textMain
                            font.pointSize: CompanyTheme.fontBody
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: qsTr("%1 Mission(s)").arg(root._missions.length)
                            color: root._textSub
                            font.pointSize: CompanyTheme.fontTiny
                        }
                    }

                    // Active Mission Selector + New Mission Creator
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        ComboBox {
                            id: missionCombo
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            model: root._missions
                            textRole: "name"
                            currentIndex: {
                                for (var i = 0; i < root._missions.length; ++i) {
                                    if (root._missions[i].path === ImageAcquisitionManager.activeMissionPath) return i
                                }
                                return 0
                            }
                            onActivated: (idx) => {
                                if (idx >= 0 && idx < root._missions.length) {
                                    ImageAcquisitionManager.selectMission(root._missions[idx].path)
                                }
                            }
                        }

                        TextField {
                            id: newMissionField
                            Layout.preferredWidth: 130
                            Layout.preferredHeight: 30
                            placeholderText: qsTr("New mission name")
                            color: root._textMain
                            font.pointSize: CompanyTheme.fontTiny
                            background: Rectangle { radius: 5; color: root._isLight ? "#F8FAFC" : CompanyTheme.bgInput; border.color: root._border }
                        }

                        Rectangle {
                            height: 30
                            implicitWidth: newMsnTxt.implicitWidth + 16
                            radius: 6
                            color: root._blueFg
                            Text { id: newMsnTxt; anchors.centerIn: parent; text: qsTr("+ New"); color: "#FFFFFF"; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    ImageAcquisitionManager.createMission(newMissionField.text)
                                    newMissionField.text = ""
                                }
                            }
                        }
                    }

                    // Active Mission Path hint
                    Text {
                        Layout.fillWidth: true
                        text: ImageAcquisitionManager.activeMissionPath.length > 0
                            ? qsTr("Folder: %1").arg(ImageAcquisitionManager.activeMissionPath)
                            : qsTr("No mission folder selected — create one to start organizing photos.")
                        color: root._textSub
                        font.pointSize: CompanyTheme.fontTiny
                        font.family: CompanyTheme.fontMono
                        elide: Text.ElideMiddle
                    }

                    // Organization, Geotagging & Validation Actions
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "import",   label: qsTr("Import Photos") },
                                { id: "geotag",   label: qsTr("Geotag All") },
                                { id: "validate", label: qsTr("Validate Quality") },
                                { id: "csv",      label: qsTr("Export CSV") },
                                { id: "folder",   label: qsTr("Open Folder") },
                                { id: "ulog",     label: qsTr("ULog GeoTag ▸") }
                            ]
                            delegate: Rectangle {
                                id: actBtn
                                required property var modelData
                                Layout.fillWidth: true
                                height: 30
                                radius: 6
                                color: actMouse.containsMouse ? root._blueBg : (root._isLight ? "#F1F5F9" : CompanyTheme.bgCardElevated)
                                border.color: actMouse.containsMouse ? root._blueFg : root._border
                                Text {
                                    anchors.centerIn: parent
                                    text: actBtn.modelData.label
                                    color: actMouse.containsMouse ? root._blueFg : root._textMain
                                    font.pointSize: 7.5
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                MouseArea {
                                    id: actMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (actBtn.modelData.id === "import") importPhotosDialog.open()
                                        else if (actBtn.modelData.id === "geotag") ImageAcquisitionManager.geotagActiveMission()
                                        else if (actBtn.modelData.id === "validate") ImageAcquisitionManager.validateActiveMission()
                                        else if (actBtn.modelData.id === "csv") ImageAcquisitionManager.exportMissionGeotagCsv()
                                        else if (actBtn.modelData.id === "folder") ImageAcquisitionManager.openMissionFolder()
                                        else if (actBtn.modelData.id === "ulog") root.openULogGeoTagRequested()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // Row 2: 5 Quality Validation Summary KPI Cards
        // --------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Repeater {
                model: [
                    { key: "ALL",  title: qsTr("Total Images"),  value: String(root._summary.total || 0),      bg: root._blueBg,  fg: root._blueFg },
                    { key: "PASS", title: qsTr("Quality Pass"),  value: String(root._summary.passed || 0),     bg: root._greenBg, fg: root._greenFg },
                    { key: "WARN", title: qsTr("Warnings"),      value: String(root._summary.warnings || 0),   bg: root._amberBg, fg: root._amberFg },
                    { key: "FAIL", title: qsTr("Failed Checks"), value: String(root._summary.failed || 0),     bg: root._redBg,   fg: root._redFg },
                    { key: "GEO",  title: qsTr("EXIF Geotagged"), value: (root._summary.geotaggedPct || 0) + "%", bg: root._blueBg, fg: root._blueFg }
                ]
                delegate: Rectangle {
                    id: kpiCard
                    required property var modelData
                    readonly property bool isFilter: modelData.key !== "GEO" && root.qualityFilter === modelData.key
                    Layout.fillWidth: true
                    Layout.preferredHeight: 62
                    radius: 10
                    color: modelData.bg
                    border.color: isFilter ? modelData.fg : "transparent"
                    border.width: isFilter ? 2 : 0

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: kpiCard.modelData.value
                            color: kpiCard.modelData.fg
                            font.pointSize: 15
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: kpiCard.modelData.title
                            color: root._textSub
                            font.pointSize: CompanyTheme.fontTiny
                            font.bold: true
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: kpiCard.modelData.key !== "GEO" ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (kpiCard.modelData.key !== "GEO") {
                                root.qualityFilter = kpiCard.modelData.key
                            }
                        }
                    }
                }
            }
        }

        // --------------------------------------------------------------------
        // Row 3: Mission Images Table (Thumbnails + Geotag + Quality Validation)
        // --------------------------------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 10
            color: root._bgCard
            border.color: root._border
            border.width: 1
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Table Header
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    color: root._isLight ? "#F1F5F9" : CompanyTheme.bgCardElevated

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10
                        Text { Layout.preferredWidth: 56; text: qsTr("Preview"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 150; text: qsTr("Image"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 96; text: qsTr("Resolution"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 165; text: qsTr("EXIF GPS Geotag"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 115; text: qsTr("Sharpness / Exp"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.preferredWidth: 74; text: qsTr("Quality"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                        Text { Layout.fillWidth: true; text: qsTr("Validation Notes"); color: root._textSub; font.pointSize: CompanyTheme.fontTiny; font.bold: true }
                    }
                }

                // Image Rows
                ListView {
                    id: imageList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: root.filteredImages
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: imgRow
                        required property var modelData
                        required property int index
                        width: imageList.width
                        height: 54
                        color: index % 2 === 0 ? "transparent" : (root._isLight ? "#F8FAFC" : Qt.rgba(1, 1, 1, 0.02))

                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: root._border
                            opacity: 0.4
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            // Thumbnail
                            Rectangle {
                                Layout.preferredWidth: 56
                                Layout.preferredHeight: 38
                                radius: 4
                                color: CompanyTheme.bgInput
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    source: imgRow.modelData.fileUrl || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize.width: 96
                                    sourceSize.height: 64
                                }
                            }

                            // Filename + timestamp
                            ColumnLayout {
                                Layout.preferredWidth: 150
                                spacing: 1
                                Text {
                                    text: imgRow.modelData.fileName || ""
                                    color: root._textMain
                                    font.pointSize: CompanyTheme.fontSmall
                                    font.bold: true
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: imgRow.modelData.timestampUtc || ""
                                    color: root._textSub
                                    font.pointSize: 7
                                    font.family: CompanyTheme.fontMono
                                }
                            }

                            // Resolution
                            Text {
                                Layout.preferredWidth: 96
                                text: (imgRow.modelData.width > 0) ? (imgRow.modelData.width + "×" + imgRow.modelData.height) : "--"
                                color: root._textMain
                                font.pointSize: CompanyTheme.fontTiny
                                font.family: CompanyTheme.fontMono
                            }

                            // EXIF GPS Geotag
                            Text {
                                Layout.preferredWidth: 165
                                text: imgRow.modelData.geotagged
                                    ? ("%1, %2".arg(Number(imgRow.modelData.latitude).toFixed(5)).arg(Number(imgRow.modelData.longitude).toFixed(5)))
                                    : qsTr("Untagged")
                                color: imgRow.modelData.geotagged ? root._greenFg : root._amberFg
                                font.pointSize: CompanyTheme.fontTiny
                                font.family: CompanyTheme.fontMono
                                font.bold: imgRow.modelData.geotagged
                                elide: Text.ElideRight
                            }

                            // Sharpness / Brightness
                            Text {
                                Layout.preferredWidth: 115
                                text: qsTr("S:%1 • B:%2")
                                    .arg(Math.round(imgRow.modelData.sharpness || 0))
                                    .arg(Math.round(imgRow.modelData.brightness || 0))
                                color: root._textSub
                                font.pointSize: CompanyTheme.fontTiny
                                font.family: CompanyTheme.fontMono
                            }

                            // Quality Status Pill
                            Rectangle {
                                Layout.preferredWidth: 66
                                Layout.preferredHeight: 22
                                radius: 11
                                readonly property string st: imgRow.modelData.status || "PASS"
                                color: st === "PASS" ? root._greenBg : (st === "WARN" ? root._amberBg : root._redBg)
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.st
                                    color: parent.st === "PASS" ? root._greenFg : (parent.st === "WARN" ? root._amberFg : root._redFg)
                                    font.pointSize: 7.5
                                    font.bold: true
                                }
                            }

                            // Validation Notes
                            Text {
                                Layout.fillWidth: true
                                text: imgRow.modelData.reason || ""
                                color: root._textSub
                                font.pointSize: CompanyTheme.fontTiny
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Empty State
                    ColumnLayout {
                        visible: imageList.count === 0
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root._images.length === 0
                                ? qsTr("No images in this mission folder yet")
                                : qsTr("No images match the selected quality filter")
                            color: root._textMain
                            font.pointSize: CompanyTheme.fontBody
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root._images.length === 0
                                ? qsTr("Start Auto-Trigger, click Capture Shot, or click Import Photos to organize, geotag, and validate mission imagery.")
                                : qsTr("Click 'Total Images' above to view all photos in this mission.")
                            color: root._textSub
                            font.pointSize: CompanyTheme.fontSmall
                        }
                    }
                }
            }
        }
    }
}
