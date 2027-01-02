pragma ComponentBehavior: Bound
// qmllint disable unqualified

import QtQuick
import QtQuick.Layouts
import QtLocation
import QtPositioning
import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import Company.UI

/// The internet lock, the maps saved on this computer, and saving maps for another computer
ColumnLayout {
    id: root

    signal toggleSection(var section)

    readonly property var _maps: QGroundControl.mapEngineManager
    readonly property bool _locked: CompanyNetworkSettings.offlineOnlyMode
    readonly property bool _busy: _maps.importAction === 1 || _maps.importAction === 2 || OfflineMaps.pictureProgress >= 0
    readonly property var _drone: QGroundControl.multiVehicleManager.activeVehicle

    property bool _confirmUnlock: false
    property var _deleting: null        // The tile set to delete while the operator decides
    property string _mbtiles: ""        // The MBTiles or GeoTIFF file while the operator chooses what it shows
    property string _message: ""
    property bool _messageIsProblem: false
    property var _blocked: []

    // Where the drone is, or the place the maps showed last
    property var _centre: QtPositioning.coordinate(0, 0)
    property var _chosen: ["Google Street Map", "Google Satellite"]
    property int _detail: 16
    readonly property real _sizeKm: Math.min(200, Math.max(1, Number(sizeField.text) || 0))
    readonly property var _area: OfflineMaps.area(_centre, _sizeKm, _sizeKm)
    readonly property var _estimate: OfflineMaps.estimate(_chosen, _area, _detail)
    readonly property int _limit: 500000

    function _show(problem, success) {
        root._messageIsProblem = problem !== ""
        root._message = problem !== "" ? problem : success
    }

    // Size of one point of the picture on the ground
    function _detailText(zoom, latitude) {
        var metres = 156543 * Math.cos(latitude * Math.PI / 180) / Math.pow(2, zoom)
        return metres < 1 ? qsTr("%1 cm per point").arg(Math.round(metres * 100))
                          : qsTr("%1 m per point").arg(metres < 10 ? metres.toFixed(1) : Math.round(metres))
    }

    function _sizeText(bytes) {
        return bytes >= 1e9 ? qsTr("%1 GB").arg((bytes / 1e9).toFixed(1)) : qsTr("%1 MB").arg(Math.max(1, Math.round(bytes / 1e6)))
    }

    function _mapName(map) {
        return map === "Google Street Map" ? qsTr("Streets") : map === "Google Satellite" ? qsTr("Satellite")
             : map === "Google Hybrid" ? qsTr("Satellite with names") : map
    }

    function _kilometres(set) {
        var corner = QtPositioning.coordinate(set.topleftLat, set.topleftLon)
        var wide = corner.distanceTo(QtPositioning.coordinate(set.topleftLat, set.bottomRightLon)) / 1000
        var high = corner.distanceTo(QtPositioning.coordinate(set.bottomRightLat, set.topleftLon)) / 1000
        return qsTr("%1 × %2 km").arg(wide.toFixed(wide < 10 ? 1 : 0)).arg(high.toFixed(high < 10 ? 1 : 0))
    }

    function _isPicture(file) {
        return /\.(tif|tiff|gtif)$/i.test(file)
    }

    function _import(file) {
        root._show("", "")
        var name = file.toLowerCase()
        if (name.endsWith(".mbtiles") || root._isPicture(name)) {
            root._mbtiles = file
            return
        }
        root._maps.resetAction()
        // Adds to the saved maps, never replaces them
        root._maps.importReplace = false
        if (name.endsWith(".zip") || name.endsWith(".tar.gz") || name.endsWith(".tgz")) {
            root._maps.importArchive(file)
        } else {
            root._maps.importSets(file)
        }
    }

    spacing: 10

    Component.onCompleted: {
        root._maps.resetAction()
        root._maps.loadTileSets()
        var place = root._drone && root._drone.coordinate.isValid ? root._drone.coordinate : QGroundControl.flightMapPosition
        root._centre = place
        areaMap.center = place
        OfflineMaps.check()
    }

    Connections {
        target: root._maps
        function onImportActionChanged() {
            if (root._maps.importAction === 3) {
                root._show(root._maps.errorMessage, root._maps.errorMessage === "" ? qsTr("Finished.") : "")
                OfflineMaps.check()
            }
        }
    }

    Connections {
        target: OfflineMaps
        function onPictureFinished(error) { if (error !== "") root._show(error, "") }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.visible
        triggeredOnStart: true
        onTriggered: {
            var hosts = CompanyNetworkSettings.blockedHosts()
            if (JSON.stringify(hosts) !== JSON.stringify(root._blocked)) root._blocked = hosts
        }
    }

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

    component Tick: RowLayout {
        id: tick
        property string text: ""
        property bool on: false
        signal clicked()
        spacing: 8
        SettingsSwitch { checked: tick.on; onToggled: tick.clicked() }
        Info { Layout.fillWidth: false; text: tick.text; color: SettingsStyle.textPrimary }
    }

    // ---- Internet lock
    SettingsSection {
        id: lockSection
        title: qsTr("INTERNET LOCK")
        iconName: "shield"
        statusText: root._locked ? qsTr("NO INTERNET") : qsTr("INTERNET ALLOWED")
        statusKind: root._locked ? "ok" : "warn"
        expanded: true
        onHeaderClicked: root.toggleSection(lockSection)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                SettingsSwitch {
                    checked: root._locked
                    onToggled: {
                        if (root._locked) {
                            root._confirmUnlock = true
                        } else {
                            CompanyNetworkSettings.setOfflineOnlyMode(true)
                        }
                    }
                }
                Info {
                    text: root._locked
                          ? qsTr("This app does not connect to the internet. The drone, the camera and other devices in the local network keep working. Weather, aircraft traffic, airspace updates and corrections from the internet are off. Other programs on this computer are not affected.")
                          : qsTr("This app may connect to the internet. Switch the lock on to stop that.")
                }
            }

            Panel {
                visible: root._confirmUnlock && root._locked
                Info { color: SettingsStyle.textPrimary; text: qsTr("Allow this app to use the internet?") }
                SettingsButton { text: qsTr("Cancel"); onClicked: root._confirmUnlock = false }
                SettingsButton {
                    text: qsTr("Allow")
                    primary: true
                    onClicked: {
                        root._confirmUnlock = false
                        CompanyNetworkSettings.setOfflineOnlyMode(false)
                    }
                }
            }

            Info {
                visible: root._locked
                color: SettingsStyle.textPrimary
                text: root._blocked.length === 0 ? qsTr("Nothing was blocked since the app started.")
                                                 : qsTr("Blocked since the app started:")
            }
            Repeater {
                model: root._blocked.slice(0, 12)
                Info {
                    required property var modelData
                    font.family: SettingsStyle.fontMono
                    text: qsTr("%1   %2 times, last at %3").arg(modelData.host).arg(modelData.count).arg(modelData.last)
                }
            }
            Info {
                visible: root._blocked.length > 12
                text: qsTr("and %1 more").arg(root._blocked.length - 12)
            }
        }
    }

    // ---- Saved maps
    SettingsSection {
        id: savedSection
        title: qsTr("SAVED MAPS")
        iconName: "map"
        statusText: root._busy ? qsTr("WORKING") : ""
        statusKind: "warn"
        expanded: true
        onHeaderClicked: root.toggleSection(savedSection)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Info { text: qsTr("Bring maps on a USB stick: a file saved by this app on another computer, or an MBTiles or GeoTIFF file from a map supplier. Saved maps stay until you delete them.") }
                SettingsButton {
                    text: qsTr("Import")
                    primary: true
                    enabled: !root._busy
                    onClicked: importDialog.openForLoad()
                }
                SettingsButton {
                    text: qsTr("Save selected to a file")
                    enabled: !root._busy && root._maps.selectedCount > 0
                    onClicked: exportDialog.openForSave()
                }
            }

            Panel {
                visible: root._mbtiles !== ""
                Info { color: SettingsStyle.textPrimary; text: qsTr("What does this file show? It is used in place of that map.") }
                Repeater {
                    model: OfflineMaps.kinds
                    SettingsButton {
                        required property string modelData
                        text: root._mapName(modelData)
                        onClicked: {
                            root._maps.resetAction()
                            if (root._isPicture(root._mbtiles)) {
                                OfflineMaps.importGeoTiff(root._mbtiles, modelData)
                            } else {
                                root._maps.importSets(root._mbtiles, modelData)
                            }
                            root._mbtiles = ""
                        }
                    }
                }
                SettingsButton { text: qsTr("Cancel"); onClicked: root._mbtiles = "" }
            }

            Info {
                visible: root._busy
                color: SettingsStyle.textPrimary
                text: OfflineMaps.pictureProgress >= 0 ? qsTr("Preparing the picture: %1%").arg(OfflineMaps.pictureProgress)
                                                       : qsTr("Working: %1%").arg(root._maps.actionProgress)
            }
            Info {
                visible: root._message !== ""
                text: root._message
                color: root._messageIsProblem ? SettingsStyle.statusError : SettingsStyle.statusOk
            }

            Info {
                color: OfflineMaps.droneZoom >= OfflineMaps.neededZoom ? SettingsStyle.statusOk : SettingsStyle.statusWarn
                visible: OfflineMaps.droneZoom >= 0
                text: OfflineMaps.droneZoom >= OfflineMaps.neededZoom
                      ? qsTr("Where the drone is, the map \"%1\" is saved in detail.").arg(OfflineMaps.currentMap)
                      : qsTr("Where the drone is, the map \"%1\" is not saved in detail.").arg(OfflineMaps.currentMap)
            }

            Panel {
                visible: root._deleting !== null
                mark: SettingsStyle.statusError
                Info {
                    color: SettingsStyle.textPrimary
                    text: root._deleting ? qsTr("Delete \"%1\" from this computer?").arg(root._deleting.name) : ""
                }
                SettingsButton { text: qsTr("Cancel"); onClicked: root._deleting = null }
                SettingsButton {
                    text: qsTr("Delete")
                    primary: true
                    onClicked: {
                        var set = root._deleting
                        root._deleting = null
                        root._maps.deleteTileSet(set)
                    }
                }
            }

            Repeater {
                model: root._maps.tileSets
                Rectangle {
                    id: row
                    required property var object
                    Layout.fillWidth: true
                    implicitHeight: rowContent.implicitHeight + 16
                    radius: 8
                    color: SettingsStyle.bgInput
                    border.width: 1
                    border.color: SettingsStyle.border
                    RowLayout {
                        id: rowContent
                        anchors.fill: parent
                        anchors.margins: 8
                        anchors.leftMargin: 12
                        spacing: 12
                        SettingsSwitch {
                            visible: !row.object.defaultSet
                            checked: row.object.selected
                            onToggled: row.object.selected = !row.object.selected
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Info {
                                color: SettingsStyle.textPrimary
                                font.weight: Font.DemiBold
                                text: row.object.defaultSet ? qsTr("All maps on this computer") : row.object.name
                            }
                            Info {
                                text: row.object.defaultSet
                                      ? qsTr("%1 pictures, %2. This includes places that were looked at while the internet was allowed.").arg(row.object.savedTileCount).arg(row.object.savedTileSizeStr)
                                      : row.object.maxZoom <= 1
                                        ? qsTr("Ground heights, %1").arg(root._kilometres(row.object))
                                        : qsTr("%1, %2, %3, %4").arg(root._mapName(row.object.mapTypeStr)).arg(root._kilometres(row.object))
                                              .arg(root._detailText(row.object.maxZoom, row.object.topleftLat)).arg(row.object.savedTileSizeStr)
                            }
                            Info {
                                visible: !row.object.defaultSet && !row.object.complete
                                color: SettingsStyle.statusWarn
                                text: row.object.downloading
                                      ? qsTr("Saving: %1 of %2 pictures").arg(row.object.savedTileCount).arg(row.object.totalTileCount)
                                      : qsTr("Not complete: %1 of %2 pictures").arg(row.object.savedTileCount).arg(row.object.totalTileCount)
                            }
                        }
                        SettingsButton {
                            visible: !row.object.defaultSet
                            text: qsTr("Show")
                            onClicked: areaMap.setVisibleRegion(QtPositioning.rectangle(
                                QtPositioning.coordinate(row.object.topleftLat, row.object.topleftLon),
                                QtPositioning.coordinate(row.object.bottomRightLat, row.object.bottomRightLon)))
                        }
                        SettingsButton {
                            visible: !row.object.defaultSet && (row.object.downloading || (!row.object.complete && !root._locked))
                            text: row.object.downloading ? qsTr("Stop") : qsTr("Continue")
                            onClicked: row.object.downloading ? row.object.cancelDownloadTask() : row.object.resumeDownloadTask()
                        }
                        SettingsButton {
                            visible: !row.object.defaultSet
                            enabled: !row.object.deleting && !row.object.downloading && !root._busy
                            text: qsTr("Delete")
                            danger: true
                            onClicked: root._deleting = row.object
                        }
                    }
                }
            }

            FlightMap {
                id: areaMap
                Layout.fillWidth: true
                Layout.preferredHeight: 320
                mapName: "CompanyOfflineMaps"
                allowGCSLocationCenter: false
                allowVehicleLocationCenter: false
                zoomLevel: 9
                onMapClicked: (position) => {
                    if (!root._locked) root._centre = areaMap.toCoordinate(Qt.point(position.x, position.y), false)
                }

                MapItemView {
                    model: root._maps.tileSets
                    delegate: MapRectangle {
                        required property var object
                        visible: !object.defaultSet
                        topLeft: QtPositioning.coordinate(object.topleftLat, object.topleftLon)
                        bottomRight: QtPositioning.coordinate(object.bottomRightLat, object.bottomRightLon)
                        color: "transparent"
                        border.width: 2
                        border.color: object.complete ? SettingsStyle.statusOk : SettingsStyle.statusWarn
                    }
                }
                MapRectangle {
                    visible: !root._locked
                    topLeft: QtPositioning.coordinate(root._area.north, root._area.west)
                    bottomRight: QtPositioning.coordinate(root._area.south, root._area.east)
                    color: Qt.rgba(1, 1, 1, 0.12)
                    border.width: 2
                    border.color: SettingsStyle.accent
                }
            }
            Info {
                text: root._locked ? qsTr("Green frames are saved areas.")
                                   : qsTr("Green frames are saved areas. The red frame is the area to save next: click the map to move it.")
            }
        }
    }

    // ---- Save an area
    SettingsSection {
        id: areaSection
        title: qsTr("SAVE AN AREA FROM THE INTERNET")
        iconName: "map"
        expanded: true
        onHeaderClicked: root.toggleSection(areaSection)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            Info {
                visible: root._locked
                text: qsTr("Not possible while the internet lock is on. Do this in this app on another computer that may use the internet, then bring the file here.")
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: !root._locked
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    SettingsField {
                        id: nameField
                        Layout.fillWidth: true
                        Layout.preferredWidth: 300
                        label: qsTr("Name")
                        mono: false
                        placeholder: qsTr("For example: Test range")
                    }
                    SettingsField {
                        id: centreField
                        Layout.fillWidth: true
                        Layout.preferredWidth: 300
                        label: qsTr("Centre (latitude, longitude)")
                        value: root._centre.latitude.toFixed(5) + ", " + root._centre.longitude.toFixed(5)
                        onEdited: (text) => {
                            var parts = text.split(",")
                            var place = parts.length === 2 && parts[0].trim() !== "" && parts[1].trim() !== ""
                                        ? QtPositioning.coordinate(Number(parts[0]), Number(parts[1])) : null
                            centreField.errorText = place && place.isValid ? "" : qsTr("Not a position")
                            typedCentre.place = place && place.isValid ? place : null
                        }
                        input.onEditingFinished: typedCentre.use()
                        QtObject {
                            id: typedCentre
                            property var place: null
                            function use() {
                                if (place) {
                                    root._centre = place
                                    areaMap.center = place
                                    place = null
                                }
                            }
                        }
                    }
                    SettingsField {
                        id: sizeField
                        Layout.fillWidth: false
                        Layout.preferredWidth: 150
                        label: qsTr("Size in km (1–200)")
                        value: "20"
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 18
                    Repeater {
                        model: OfflineMaps.kinds
                        Tick {
                            required property string modelData
                            text: root._mapName(modelData)
                            on: root._chosen.indexOf(modelData) >= 0
                            onClicked: root._chosen = on ? root._chosen.filter(m => m !== modelData) : root._chosen.concat([modelData])
                        }
                    }
                    Tick {
                        id: heights
                        text: qsTr("Ground heights")
                        on: true
                        onClicked: on = !on
                    }
                }

                RowLayout {
                    spacing: 10
                    Info { Layout.fillWidth: false; text: qsTr("Detail") }
                    SettingsSegment {
                        model: [15, 16, 17, 18].map(z => ({ label: root._detailText(z, root._centre.latitude), value: z }))
                        currentValue: root._detail
                        onSelected: (value) => root._detail = value
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Info {
                        color: root._estimate.count > root._limit ? SettingsStyle.statusError : SettingsStyle.textPrimary
                        text: root._estimate.count > root._limit
                              ? qsTr("Too large: %1 pictures. Choose a smaller area or less detail.").arg(root._estimate.count)
                              : qsTr("About %1 pictures, %2").arg(root._estimate.count).arg(root._sizeText(root._estimate.bytes))
                    }
                    SettingsButton {
                        text: qsTr("Save this area")
                        primary: true
                        enabled: root._chosen.length > 0 && root._estimate.count <= root._limit && centreField.errorText === ""
                        onClicked: root._show(OfflineMaps.download(nameField.text, root._chosen, root._area, root._detail, heights.on),
                                              qsTr("Saving started. When it is complete, select it above and save it to a file."))
                    }
                }
                Info { text: qsTr("Google does not generally allow saving large areas of its maps. For regular use, get MBTiles files from a supplier whose licence allows offline use.") }
            }
        }
    }

    QGCFileDialog {
        id: importDialog
        folder: QGroundControl.settingsManager.appSettings.missionSavePath
        nameFilters: [ qsTr("Maps (*.qgctiledb *.mbtiles *.tif *.tiff *.qct *.db *.zip *.tar.gz *.tgz)") ]
        title: qsTr("Import maps")
        onAcceptedForLoad: (file) => { close(); root._import(file) }
    }

    QGCFileDialog {
        id: exportDialog
        folder: QGroundControl.settingsManager.appSettings.missionSavePath
        nameFilters: [ qsTr("Maps (*.qgctiledb)") ]
        defaultSuffix: QGroundControl.settingsManager.appSettings.tilesetFileExtension
        title: qsTr("Save maps to a file")
        onAcceptedForSave: (file) => {
            close()
            root._show("", "")
            root._maps.resetAction()
            root._maps.exportSets(file)
        }
    }
}
