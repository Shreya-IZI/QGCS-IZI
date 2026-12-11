import QtQuick
import Company.UI

// "GCS" drawn in the IZI logo's construction: tall narrow letters, thin even strokes with flat
// ends, and corners cut at an angle like the logo's Z. No font reproduces the logo, which is drawn.
Item {
    id: root

    property color color: CompanyTheme.textPrimary
    property real letterHeight: 20

    readonly property real _letterWidth: letterHeight * 0.6
    readonly property real _stroke: Math.max(1.5, letterHeight * 0.1)
    readonly property real _gap: letterHeight * 0.3

    implicitWidth: _letterWidth * 3 + _gap * 2
    implicitHeight: letterHeight

    onColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        function strokePath(ctx, x0, points) {
            ctx.beginPath()
            ctx.moveTo(x0 + points[0][0], points[0][1])
            for (let i = 1; i < points.length; i++) {
                ctx.lineTo(x0 + points[i][0], points[i][1])
            }
            ctx.stroke()
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = root.color
            ctx.lineWidth = root._stroke
            ctx.lineCap = "butt"
            ctx.lineJoin = "miter"

            const w = root._letterWidth
            const h = root.letterHeight
            const t = root._stroke / 2
            const c = w * 0.3
            const mid = h / 2

            // G
            let x = 0
            strokePath(ctx, x, [[w, t], [c, t], [t, c], [t, h - c], [c, h - t],
                                [w - t, h - t], [w - t, mid], [w * 0.45, mid]])

            // C
            x += w + root._gap
            strokePath(ctx, x, [[w, t], [c, t], [t, c], [t, h - c], [c, h - t], [w, h - t]])

            // S
            x += w + root._gap
            strokePath(ctx, x, [[w, t], [c, t], [t, c], [t, mid - c / 2], [t + c / 2, mid],
                                [w - t - c / 2, mid], [w - t, mid + c / 2], [w - t, h - c],
                                [w - c, h - t], [0, h - t]])
        }
    }
}
