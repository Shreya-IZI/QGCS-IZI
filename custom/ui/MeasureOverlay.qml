import QtQuick
import QtPositioning
import QGroundControl.Controls
import Company.UI

/// Crosshair with a scale in ground distance, and the length between two points the operator clicks.
/// Covers one camera picture. Ground positions come from the functions given here.
Item {
    id: root

    /// function(x, y) in this item's coordinates: direction { right, down } relative to the camera axis, or null
    required property var directionAt
    /// function(right, down): { latitude, longitude, distanceM } on the ground, or null
    required property var locateToward
    /// function(): why the ground position at the crosshair is not known
    required property var missingReason

    /// function(latitude, longitude): the position as text
    property var positionText: (latitude, longitude) => latitude.toFixed(6) + ", " + longitude.toFixed(6)

    property real unitsPerMeter: 1
    property string unitName: "m"
    /// The camera did not report its field of view, so all lengths are estimates
    property bool approximate: false
    property string rangeSource: ""

    /// The picture shifted, so the points no longer mark what the operator clicked
    signal pointsLost()

    property var center: null
    property string problem: ""
    property var marks: []
    property var points: []
    property real lengthM: NaN
    property real bearingDeg: NaN
    readonly property bool hasLine: points.length === 2

    readonly property int _gap: 12
    // Whole pixels, or thin lines blur
    readonly property int _middleX: Math.round(width / 2)
    readonly property int _middleY: Math.round(height / 2)
    readonly property int _samples: 24
    readonly property real _minMarkPx: 6
    readonly property real _minLabelPx: 48

    clip: true

    onWidthChanged: _forgetPoints()
    onHeightChanged: _forgetPoints()
    onVisibleChanged: {
        clear()
        if (visible) refresh()
    }
    Component.onCompleted: refresh()

    Timer {
        interval: 200
        repeat: true
        running: root.visible
        onTriggered: root.refresh()
    }

    function clear() {
        points = []
        lengthM = NaN
        bearingDeg = NaN
    }

    function _forgetPoints() {
        if (points.length > 0) {
            clear()
            pointsLost()
        }
    }

    function _locateAt(x, y) {
        var direction = directionAt(x, y)
        var found = direction ? locateToward(direction.right, direction.down) : null
        if (!found || found.latitude === undefined) return null
        return { coord: QtPositioning.coordinate(found.latitude, found.longitude), distanceM: found.distanceM }
    }

    /// Adds a point of the line; a third one starts a new line. Returns false if the ground position is not known.
    function addPoint(x, y) {
        var place = _locateAt(x, y)
        if (!place) return false
        if (points.length !== 1) {
            clear()
            points = [{ x: x, y: y, coord: place.coord }]
            return true
        }
        // Both ends from the same moment, so small movements between the clicks do not add to the length
        var first = _locateAt(points[0].x, points[0].y)
        if (!first) {
            _forgetPoints()
            return false
        }
        lengthM = first.coord.distanceTo(place.coord)
        bearingDeg = first.coord.azimuthTo(place.coord)
        points = [{ x: points[0].x, y: points[0].y, coord: first.coord }, { x: x, y: y, coord: place.coord }]
        return true
    }

    function refresh() {
        for (var i = 0; i < points.length; ++i) {
            if (_hasMoved(points[i])) {
                _forgetPoints()
                break
            }
        }
        center = _locateAt(width / 2, height / 2)
        problem = center ? "" : missingReason()
        marks = center ? _scaleMarks() : []
    }

    // Tolerates what a hovering drone and the gimbal's own noise report
    function _hasMoved(point) {
        var now = _locateAt(point.x, point.y)
        if (!now) return true
        var step = point.x < width / 2 ? 20 : -20
        var beside = _locateAt(point.x + step, point.y)
        if (!beside) return true
        var pictureWidthM = now.coord.distanceTo(beside.coord) / 20 * width
        return now.coord.distanceTo(point.coord) > Math.max(0.5, 0.03 * pictureWidthM)
    }

    function _niceStep(atLeast) {
        var decade = Math.pow(10, Math.floor(Math.log(atLeast) / Math.LN10))
        var factors = [1, 2, 5, 10]
        for (var i = 0; i < factors.length; ++i) {
            if (factors[i] * decade >= atLeast * 0.999) return factors[i] * decade
        }
        return 10 * decade
    }

    function _scaleMarks() {
        var beside = _locateAt(width / 2 + 20, height / 2)
        if (!beside) return []
        var unitsPerPx = center.coord.distanceTo(beside.coord) * unitsPerMeter / 20
        if (!(unitsPerPx > 0)) return []
        var step = _niceStep(unitsPerPx * _minLabelPx)
        var result = []
        _addArm(result, 1, 0, width / 2, step)
        _addArm(result, -1, 0, width / 2, step)
        _addArm(result, 0, 1, height / 2, step)
        _addArm(result, 0, -1, height / 2, step)
        return result
    }

    // Walks outwards and marks every step of ground distance. Tilted, the marks bunch up towards the horizon.
    function _addArm(result, dirX, dirY, lengthPx, step) {
        var previousPx = 0
        var previousUnits = 0
        var next = 1
        var lastMarkPx = 0
        var lastLabelPx = 0
        for (var i = 1; i <= _samples; ++i) {
            // Just inside the edge, where the picture still is
            var px = Math.min(lengthPx * i / _samples, lengthPx - 1)
            var place = _locateAt(width / 2 + dirX * px, height / 2 + dirY * px)
            if (!place) return
            var units = center.coord.distanceTo(place.coord) * unitsPerMeter
            if (units <= previousUnits) return
            while (next * step <= units) {
                var at = previousPx + (px - previousPx) * (next * step - previousUnits) / (units - previousUnits)
                if (at - lastMarkPx < _minMarkPx) return
                var labelled = at - lastLabelPx >= _minLabelPx * 0.9 && at < lengthPx - 14
                if (labelled) lastLabelPx = at
                result.push({
                    x: width / 2 + dirX * at,
                    y: height / 2 + dirY * at,
                    horizontal: dirX !== 0,
                    label: labelled ? _number(next * step) : ""
                })
                lastMarkPx = at
                ++next
            }
            previousPx = px
            previousUnits = units
        }
    }

    function _number(value) {
        return String(Number(value.toPrecision(6)))
    }

    function lengthText(meters) {
        var value = meters * unitsPerMeter
        return (approximate ? "~" : "") + value.toFixed(value < 100 ? 1 : 0) + " " + unitName
    }

    function bearingText(degrees) {
        var names = [qsTr("N"), qsTr("NE"), qsTr("E"), qsTr("SE"), qsTr("S"), qsTr("SW"), qsTr("W"), qsTr("NW")]
        var rounded = Math.round(degrees) % 360
        return String(rounded).padStart(3, "0") + "° " + names[Math.round(degrees / 45) % 8]
    }

    // Dark edges keep the line visible on a bright picture
    component Stroke: Item {
        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            color: CompanyTheme.primary
            border.color: "#000000"
            border.width: 1
        }
    }

    component Note: Rectangle {
        property alias text: noteText.text
        implicitWidth: noteText.implicitWidth + 14
        implicitHeight: noteText.implicitHeight + 8
        radius: CompanyTheme.radiusSm
        color: CompanyTheme.bgOverlayDark
        Text {
            id: noteText
            anchors.centerIn: parent
            color: CompanyTheme.textPrimary
            font.family: ScreenTools.normalFontFamily
            font.pointSize: CompanyTheme.fontSmall
            font.weight: Font.DemiBold
        }
    }

    Stroke { y: root._middleY; width: root._middleX - root._gap; height: 2 }
    Stroke { x: root._middleX + root._gap; y: root._middleY; width: root.width - x; height: 2 }
    Stroke { x: root._middleX; width: 2; height: root._middleY - root._gap }
    Stroke { x: root._middleX; y: root._middleY + root._gap; width: 2; height: root.height - y }
    Stroke { x: root._middleX - 1; y: root._middleY - 1; width: 4; height: 4 }

    Repeater {
        model: root.marks.length
        delegate: Item {
            id: markItem
            required property int index
            readonly property var mark: root.marks[index] ?? null
            readonly property bool horizontal: mark !== null && mark.horizontal
            readonly property int tick: mark !== null && mark.label !== "" ? 14 : 8

            x: mark !== null ? Math.round(mark.x) : 0
            y: mark !== null ? Math.round(mark.y) : 0
            visible: mark !== null

            Stroke {
                x: markItem.horizontal ? 0 : -markItem.tick / 2
                y: markItem.horizontal ? -markItem.tick / 2 : 0
                width: markItem.horizontal ? 2 : markItem.tick
                height: markItem.horizontal ? markItem.tick : 2
            }
            Text {
                x: markItem.horizontal ? -width / 2 : -width - 12
                y: markItem.horizontal ? -height - 9 : -height / 2
                text: markItem.mark !== null ? markItem.mark.label : ""
                color: "#FFFFFF"
                style: Text.Outline
                styleColor: "#000000"
                font.family: ScreenTools.normalFontFamily
                font.pointSize: CompanyTheme.fontTiny
                font.weight: Font.DemiBold
            }
        }
    }

    Note {
        id: centerNote
        objectName: "centerNote"
        x: root.width / 2 + 16
        y: root.height / 2 + 16
        text: root.center === null
              ? qsTr("Cannot measure here") + (root.problem !== "" ? "\n" + root.problem : "")
              : (root.approximate ? "~" : "") + root.positionText(root.center.coord.latitude, root.center.coord.longitude) + "\n"
                + qsTr("%1 from drone").arg(root.lengthText(root.center.distanceM)) + "\n"
                + root.rangeSource + "\n" + qsTr("Scale in %1, level ground").arg(root.unitName)
    }

    Item {
        id: line
        visible: root.hasLine
        readonly property real dx: root.hasLine ? root.points[1].x - root.points[0].x : 0
        readonly property real dy: root.hasLine ? root.points[1].y - root.points[0].y : 0
        x: root.hasLine ? root.points[0].x : 0
        y: root.hasLine ? root.points[0].y : 0
        rotation: Math.atan2(dy, dx) * 180 / Math.PI
        transformOrigin: Item.TopLeft

        Rectangle { y: -2; width: Math.hypot(line.dx, line.dy); height: 4; color: "#000000"; opacity: 0.6 }
        Rectangle { y: -1; width: Math.hypot(line.dx, line.dy); height: 2; color: CompanyTheme.warning }
    }

    Repeater {
        model: root.points
        delegate: Rectangle {
            required property var modelData
            x: modelData.x - width / 2
            y: modelData.y - height / 2
            width: 12
            height: 12
            radius: 6
            color: "transparent"
            border.color: CompanyTheme.warning
            border.width: 2
        }
    }

    Note {
        objectName: "lineNote"
        visible: root.hasLine
        text: root.hasLine ? root.lengthText(root.lengthM) + "  ·  " + root.bearingText(root.bearingDeg) : ""
        border.color: CompanyTheme.warning
        border.width: 1
        // Beside the second point, inside the picture and clear of the note at the centre
        readonly property real _wantedX: root.hasLine ? root.points[1].x + 14 : 0
        readonly property real _wantedY: root.hasLine ? root.points[1].y - height - 10 : 0
        readonly property bool _covered: _wantedX < centerNote.x + centerNote.width && _wantedX + width > centerNote.x
                                         && _wantedY < centerNote.y + centerNote.height && _wantedY + height > centerNote.y
        x: Math.max(4, Math.min(root.width - width - 4, _wantedX))
        y: Math.max(4, Math.min(root.height - height - 4, _covered ? centerNote.y + centerNote.height + 6 : _wantedY))
    }
}
