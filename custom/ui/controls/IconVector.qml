import QtQuick
import Company.UI

Item {
    id: root

    property string name: "dashboard"
    property color color: CompanyTheme.textSecondary
    property real size: 16
    // Charge level 0..1 for the "battery_level" icon (its inner bar fills proportionally)
    property real level: 0

    implicitWidth: size
    implicitHeight: size

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = root.color
            ctx.fillStyle = root.color
            ctx.lineWidth = 1.5
            ctx.lineCap = "round"
            ctx.lineJoin = "round"

            var s = width
            var f = s / 16.0 // scale factor based on 16x16 coordinate space

            switch (root.name) {
                case "dashboard":
                    // 4 rounded squares
                    ctx.strokeRect(2*f, 2*f, 4.5*f, 4.5*f)
                    ctx.strokeRect(9.5*f, 2*f, 4.5*f, 4.5*f)
                    ctx.strokeRect(2*f, 9.5*f, 4.5*f, 4.5*f)
                    ctx.strokeRect(9.5*f, 9.5*f, 4.5*f, 4.5*f)
                    break

                case "flight":
                    // Target reticle / flight shield
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 6*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(8*f, 2*f); ctx.lineTo(8*f, 5*f)
                    ctx.moveTo(8*f, 11*f); ctx.lineTo(8*f, 14*f)
                    ctx.moveTo(2*f, 8*f); ctx.lineTo(5*f, 8*f)
                    ctx.moveTo(11*f, 8*f); ctx.lineTo(14*f, 8*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 1.5*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "missions":
                    // Navigation / Rocket
                    ctx.beginPath()
                    ctx.moveTo(8*f, 2*f)
                    ctx.lineTo(13*f, 13*f)
                    ctx.lineTo(8*f, 10.5*f)
                    ctx.lineTo(3*f, 13*f)
                    ctx.closePath()
                    ctx.stroke()
                    break

                case "fleet":
                    // Multi-user / Fleet
                    ctx.beginPath()
                    ctx.arc(6*f, 5*f, 2.5*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(6*f, 14*f, 4.5*f, Math.PI, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(11.5*f, 6*f, 2*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(11.5*f, 14*f, 3.5*f, Math.PI * 1.1, 2*Math.PI)
                    ctx.stroke()
                    break

                case "logs":
                    // Document with lines
                    ctx.strokeRect(3*f, 2*f, 10*f, 12*f)
                    ctx.beginPath()
                    ctx.moveTo(5.5*f, 5.5*f); ctx.lineTo(10.5*f, 5.5*f)
                    ctx.moveTo(5.5*f, 8*f);   ctx.lineTo(10.5*f, 8*f)
                    ctx.moveTo(5.5*f, 10.5*f); ctx.lineTo(8.5*f, 10.5*f)
                    ctx.stroke()
                    break

                case "settings":
                    // Gear icon
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 4*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 1.8*f, 0, 2*Math.PI)
                    ctx.stroke()
                    for (var i = 0; i < 6; i++) {
                        var ang = i * Math.PI / 3.0
                        var x1 = 8*f + Math.cos(ang) * 4*f
                        var y1 = 8*f + Math.sin(ang) * 4*f
                        var x2 = 8*f + Math.cos(ang) * 6.5*f
                        var y2 = 8*f + Math.sin(ang) * 6.5*f
                        ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke()
                    }
                    break

                case "uas":
                case "radio":
                    // Antenna mast
                    ctx.beginPath()
                    ctx.moveTo(8*f, 14*f); ctx.lineTo(8*f, 6*f)
                    ctx.moveTo(4*f, 14*f); ctx.lineTo(12*f, 14*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 5*f, 1.5*f, 0, 2*Math.PI)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.arc(8*f, 5*f, 4*f, Math.PI * 1.25, Math.PI * 1.75)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 5*f, 6.5*f, Math.PI * 1.25, Math.PI * 1.75)
                    ctx.stroke()
                    break

                case "link":
                case "chain":
                    // Two interlocking link loops
                    ctx.beginPath()
                    ctx.moveTo(3*f, 9.5*f)
                    ctx.lineTo(6.5*f, 6*f)
                    ctx.moveTo(9.5*f, 10*f)
                    ctx.lineTo(13*f, 6.5*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(5*f, 11*f); ctx.lineTo(11*f, 5*f)
                    ctx.stroke()
                    break

                case "chain_link": {
                    // Two overlapping rounded chain links on a 45-degree diagonal
                    var r = 2.4 * f
                    var halfLen = 2.6 * f
                    ctx.save()
                    ctx.lineWidth = 2.0 * f
                    ctx.translate(8 * f, 8 * f)
                    ctx.rotate(-Math.PI / 4)
                    for (var cx of [-3.2 * f, 3.2 * f]) {
                        ctx.beginPath()
                        ctx.arc(cx - halfLen, 0, r, Math.PI / 2, 3 * Math.PI / 2)
                        ctx.lineTo(cx + halfLen, -r)
                        ctx.arc(cx + halfLen, 0, r, -Math.PI / 2, Math.PI / 2)
                        ctx.closePath()
                        ctx.stroke()
                    }
                    ctx.restore()
                    break
                }

                case "wifi":
                    // Concentric arcs with signal dot
                    ctx.beginPath()
                    ctx.arc(8*f, 13*f, 1.2*f, 0, 2*Math.PI)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.arc(8*f, 13*f, 4.5*f, Math.PI * 1.25, Math.PI * 1.75)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 13*f, 7.5*f, Math.PI * 1.25, Math.PI * 1.75)
                    ctx.stroke()
                    break

                case "rc":
                case "joystick":
                    // Radio transmitter / joystick controller
                    ctx.strokeRect(3*f, 7*f, 10*f, 7*f)
                    ctx.beginPath()
                    ctx.arc(6*f, 10.5*f, 1.2*f, 0, 2*Math.PI)
                    ctx.arc(10*f, 10.5*f, 1.2*f, 0, 2*Math.PI)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(4.5*f, 7*f); ctx.lineTo(2.5*f, 3*f)
                    ctx.stroke()
                    break

                case "arm":
                case "lock":
                    // Padlock
                    ctx.strokeRect(4*f, 7*f, 8*f, 7*f)
                    ctx.beginPath()
                    ctx.arc(8*f, 7*f, 3*f, Math.PI, 0)
                    ctx.stroke()
                    break

                case "rtl":
                    // House with arrow
                    ctx.beginPath()
                    ctx.moveTo(8*f, 2.5*f)
                    ctx.lineTo(13.5*f, 7.5*f)
                    ctx.lineTo(11.5*f, 7.5*f)
                    ctx.lineTo(11.5*f, 13.5*f)
                    ctx.lineTo(4.5*f, 13.5*f)
                    ctx.lineTo(4.5*f, 7.5*f)
                    ctx.lineTo(2.5*f, 7.5*f)
                    ctx.closePath()
                    ctx.stroke()
                    break

                case "hold":
                    // Pause bars in circle
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 6*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(6.5*f, 5.5*f); ctx.lineTo(6.5*f, 10.5*f)
                    ctx.moveTo(9.5*f, 5.5*f); ctx.lineTo(9.5*f, 10.5*f)
                    ctx.stroke()
                    break

                case "land":
                    // Down arrow into runway line
                    ctx.beginPath()
                    ctx.moveTo(8*f, 3*f); ctx.lineTo(8*f, 10.5*f)
                    ctx.moveTo(5*f, 7.5*f); ctx.lineTo(8*f, 10.5*f); ctx.lineTo(11*f, 7.5*f)
                    ctx.moveTo(3*f, 13.5*f); ctx.lineTo(13*f, 13.5*f)
                    ctx.stroke()
                    break

                case "battery":
                    // Battery
                    ctx.strokeRect(2.5*f, 5*f, 10*f, 6*f)
                    ctx.fillRect(12.5*f, 6.5*f, 1.5*f, 3*f)
                    break

                case "battery_level": {
                    ctx.lineWidth = 1.3*f
                    ctx.strokeRect(1.5*f, 4.5*f, 11.5*f, 7*f)
                    ctx.fillRect(13*f, 6.5*f, 1.6*f, 3*f)
                    var lvl = Math.max(0, Math.min(1, root.level))
                    if (lvl > 0) {
                        ctx.fillRect(2.8*f, 5.8*f, 8.9*f*lvl, 4.4*f)
                    }
                    break
                }

                case "satellite":
                    // Satellite dish / waves
                    ctx.beginPath()
                    ctx.arc(4*f, 12*f, 2*f, 0, 2*Math.PI)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.arc(4*f, 12*f, 5*f, Math.PI * 1.5, 0)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(4*f, 12*f, 8.5*f, Math.PI * 1.5, 0)
                    ctx.stroke()
                    break

                case "signal":
                    // Signal bars
                    ctx.fillRect(2*f, 11*f, 2*f, 3*f)
                    ctx.fillRect(5.5*f, 8.5*f, 2*f, 5.5*f)
                    ctx.fillRect(9*f, 6*f, 2*f, 8*f)
                    ctx.fillRect(12.5*f, 3*f, 2*f, 11*f)
                    break

                case "video":
                    // Video camera
                    ctx.strokeRect(2.5*f, 4*f, 7.5*f, 8*f)
                    ctx.beginPath()
                    ctx.moveTo(10*f, 6.5*f); ctx.lineTo(13.5*f, 4.5*f); ctx.lineTo(13.5*f, 11.5*f); ctx.lineTo(10*f, 9.5*f)
                    ctx.stroke()
                    break

                case "gps":
                    // Location pin
                    ctx.beginPath()
                    ctx.arc(8*f, 5.5*f, 3.5*f, 0, 2*Math.PI)
                    ctx.moveTo(8*f, 9*f); ctx.lineTo(8*f, 14*f)
                    ctx.stroke()
                    break

                case "chevron_down":
                    ctx.beginPath()
                    ctx.moveTo(4*f, 6*f); ctx.lineTo(8*f, 10*f); ctx.lineTo(12*f, 6*f)
                    ctx.stroke()
                    break

                case "image_placeholder":
                    // Image placeholder outline
                    ctx.strokeRect(3*f, 3*f, 10*f, 10*f)
                    ctx.beginPath()
                    ctx.arc(6*f, 6*f, 1.2*f, 0, 2*Math.PI)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(4*f, 11*f); ctx.lineTo(7*f, 8*f); ctx.lineTo(9.5*f, 10*f); ctx.lineTo(12*f, 7.5*f)
                    ctx.stroke()
                    break

                case "camera":
                    // Camera body with top shutter bump & center lens
                    ctx.strokeRect(2*f, 4.5*f, 12*f, 9*f)
                    ctx.beginPath()
                    ctx.moveTo(5.5*f, 4.5*f); ctx.lineTo(6.5*f, 2.5*f); ctx.lineTo(9.5*f, 2.5*f); ctx.lineTo(10.5*f, 4.5*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 9*f, 2.5*f, 0, 2*Math.PI)
                    ctx.stroke()
                    break

                case "record":
                    // Recording circle
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 5*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "stop":
                    // Stop recording square
                    ctx.fillRect(4*f, 4*f, 8*f, 8*f)
                    break

                case "plus":
                    // Plus / Zoom in
                    ctx.beginPath()
                    ctx.moveTo(8*f, 3*f); ctx.lineTo(8*f, 13*f)
                    ctx.moveTo(3*f, 8*f); ctx.lineTo(13*f, 8*f)
                    ctx.stroke()
                    break

                case "minus":
                    // Minus / Zoom out
                    ctx.beginPath()
                    ctx.moveTo(3*f, 8*f); ctx.lineTo(13*f, 8*f)
                    ctx.stroke()
                    break

                case "crosshair":
                    // Subtle reticle
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 5.5*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(8*f, 1*f); ctx.lineTo(8*f, 4.5*f)
                    ctx.moveTo(8*f, 11.5*f); ctx.lineTo(8*f, 15*f)
                    ctx.moveTo(1*f, 8*f); ctx.lineTo(4.5*f, 8*f)
                    ctx.moveTo(11.5*f, 8*f); ctx.lineTo(15*f, 8*f)
                    ctx.stroke()
                    break

                case "params":
                case "tuning":
                    // 3 horizontal slider bars with indicator nodes
                    ctx.beginPath()
                    ctx.moveTo(2.5*f, 4.5*f); ctx.lineTo(13.5*f, 4.5*f)
                    ctx.moveTo(2.5*f, 8*f);   ctx.lineTo(13.5*f, 8*f)
                    ctx.moveTo(2.5*f, 11.5*f); ctx.lineTo(13.5*f, 11.5*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(6*f, 4.5*f, 1.6*f, 0, 2*Math.PI)
                    ctx.arc(10.5*f, 8*f, 1.6*f, 0, 2*Math.PI)
                    ctx.arc(5*f, 11.5*f, 1.6*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "setup":
                case "calibrate":
                    // Wrench / Tool symbol
                    ctx.beginPath()
                    ctx.moveTo(13*f, 5*f)
                    ctx.lineTo(11*f, 3*f)
                    ctx.lineTo(8.5*f, 5.5*f)
                    ctx.lineTo(4*f, 10*f)
                    ctx.lineTo(6*f, 12*f)
                    ctx.lineTo(10.5*f, 7.5*f)
                    ctx.closePath()
                    ctx.stroke()
                    break

                case "volume":
                case "volume-2":
                    // Speaker body
                    ctx.beginPath()
                    ctx.moveTo(2*f, 6*f)
                    ctx.lineTo(4.5*f, 6*f)
                    ctx.lineTo(8.5*f, 3*f)
                    ctx.lineTo(8.5*f, 13*f)
                    ctx.lineTo(4.5*f, 10*f)
                    ctx.lineTo(2*f, 10*f)
                    ctx.closePath()
                    ctx.fill()
                    // Sound waves
                    ctx.beginPath()
                    ctx.arc(8.5*f, 8*f, 3.2*f, -Math.PI * 0.28, Math.PI * 0.28)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8.5*f, 8*f, 5.5*f, -Math.PI * 0.28, Math.PI * 0.28)
                    ctx.stroke()
                    break

                case "volume-x":
                case "volume-off":
                case "mute":
                    // Speaker body
                    ctx.beginPath()
                    ctx.moveTo(2*f, 6*f)
                    ctx.lineTo(4.5*f, 6*f)
                    ctx.lineTo(8.5*f, 3*f)
                    ctx.lineTo(8.5*f, 13*f)
                    ctx.lineTo(4.5*f, 10*f)
                    ctx.lineTo(2*f, 10*f)
                    ctx.closePath()
                    ctx.fill()
                    // Cross 'X'
                    ctx.beginPath()
                    ctx.moveTo(11*f, 6*f); ctx.lineTo(15*f, 10*f)
                    ctx.moveTo(15*f, 6*f); ctx.lineTo(11*f, 10*f)
                    ctx.stroke()
                    break

                case "alert-triangle":
                case "warning":
                    // Equilateral triangle with exclamation
                    ctx.beginPath()
                    ctx.moveTo(8*f, 2*f)
                    ctx.lineTo(14.5*f, 13.5*f)
                    ctx.lineTo(1.5*f, 13.5*f)
                    ctx.closePath()
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(8*f, 6*f); ctx.lineTo(8*f, 9.5*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 11.5*f, 0.8*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "shield":
                case "safety":
                    ctx.beginPath()
                    ctx.moveTo(8*f, 2*f)
                    ctx.lineTo(13.5*f, 4*f)
                    ctx.lineTo(13.5*f, 8*f)
                    ctx.bezierCurveTo(13.5*f, 12*f, 8*f, 14.5*f, 8*f, 14.5*f)
                    ctx.bezierCurveTo(8*f, 14.5*f, 2.5*f, 12*f, 2.5*f, 8*f)
                    ctx.lineTo(2.5*f, 4*f)
                    ctx.closePath()
                    ctx.stroke()
                    break

                case "drone":
                case "uav":
                    // Minimal Drone Outline (Fly Card)
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 2.2*f, 0, 2*Math.PI)
                    ctx.stroke()
                    // 4 diagonal arms
                    ctx.beginPath()
                    ctx.moveTo(6.4*f, 6.4*f); ctx.lineTo(3.2*f, 3.2*f)
                    ctx.moveTo(9.6*f, 6.4*f); ctx.lineTo(12.8*f, 3.2*f)
                    ctx.moveTo(6.4*f, 9.6*f); ctx.lineTo(3.2*f, 12.8*f)
                    ctx.moveTo(9.6*f, 9.6*f); ctx.lineTo(12.8*f, 12.8*f)
                    ctx.stroke()
                    // 4 rotor bars
                    ctx.beginPath()
                    ctx.moveTo(1.5*f, 3.2*f); ctx.lineTo(4.9*f, 3.2*f)
                    ctx.moveTo(11.1*f, 3.2*f); ctx.lineTo(14.5*f, 3.2*f)
                    ctx.moveTo(1.5*f, 12.8*f); ctx.lineTo(4.9*f, 12.8*f)
                    ctx.moveTo(11.1*f, 12.8*f); ctx.lineTo(14.5*f, 12.8*f)
                    ctx.stroke()
                    break

                case "plan":
                case "route":
                    // Waypoint Pin & Curving Flight Path (Plan Card)
                    ctx.beginPath()
                    ctx.arc(4.5*f, 4.5*f, 2.0*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(4.5*f, 6.5*f)
                    ctx.bezierCurveTo(4.5*f, 10.5*f, 13.5*f, 6.5*f, 13.5*f, 10.5*f)
                    ctx.lineTo(11.5*f, 13.5*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(11.5*f, 13.5*f, 1.2*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "chart":
                case "analyze":
                    // Bar Chart (Analyze Card)
                    ctx.beginPath()
                    ctx.moveTo(2.5*f, 13.5*f); ctx.lineTo(13.5*f, 13.5*f)
                    ctx.stroke()
                    // 3 bars
                    ctx.beginPath()
                    ctx.moveTo(4.5*f, 13.5*f); ctx.lineTo(4.5*f, 8.5*f)
                    ctx.moveTo(8.0*f, 13.5*f); ctx.lineTo(8.0*f, 5.0*f)
                    ctx.moveTo(11.5*f, 13.5*f); ctx.lineTo(11.5*f, 2.5*f)
                    ctx.stroke()
                    break

                case "sliders":
                case "configure":
                    // Configuration Sliders (Configure Card)
                    ctx.beginPath()
                    ctx.moveTo(2.5*f, 4.0*f); ctx.lineTo(13.5*f, 4.0*f)
                    ctx.moveTo(2.5*f, 8.0*f); ctx.lineTo(13.5*f, 8.0*f)
                    ctx.moveTo(2.5*f, 12.0*f); ctx.lineTo(13.5*f, 12.0*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(5.5*f, 4.0*f, 1.5*f, 0, 2*Math.PI)
                    ctx.arc(10.5*f, 8.0*f, 1.5*f, 0, 2*Math.PI)
                    ctx.arc(6.5*f, 12.0*f, 1.5*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "layers":
                case "fleet_stack":
                    // Stacked Fleet Layers (Fleet Card)
                    for (var ly = 0; ly < 3; ly++) {
                        var yOff = ly * 3.5 * f
                        ctx.beginPath()
                        ctx.moveTo(8*f, (3.5 + ly*3.5)*f)
                        ctx.lineTo(13.5*f, (6.0 + ly*3.5)*f)
                        ctx.lineTo(8*f, (8.5 + ly*3.5)*f)
                        ctx.lineTo(2.5*f, (6.0 + ly*3.5)*f)
                        ctx.closePath()
                        ctx.stroke()
                    }
                    break

                case "speedometer":
                case "speed":
                    ctx.beginPath()
                    ctx.arc(8*f, 9*f, 5.5*f, Math.PI * 0.8, Math.PI * 2.2)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(8*f, 9*f); ctx.lineTo(10.5*f, 6.5*f)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(8*f, 9*f, 1.2*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "altitude":
                    // Slanted Navigation Vector Arrow
                    ctx.beginPath()
                    ctx.moveTo(2.5*f, 13.5*f)
                    ctx.lineTo(13.5*f, 2.5*f)
                    ctx.lineTo(7.5*f, 2.5*f)
                    ctx.moveTo(13.5*f, 2.5*f)
                    ctx.lineTo(13.5*f, 8.5*f)
                    ctx.stroke()
                    break

                case "vspeed":
                    // Vertical Up/Down Arrows
                    ctx.beginPath()
                    ctx.moveTo(5.5*f, 4*f); ctx.lineTo(5.5*f, 12*f)
                    ctx.moveTo(3.5*f, 6*f); ctx.lineTo(5.5*f, 4*f); ctx.lineTo(7.5*f, 6*f)
                    ctx.moveTo(10.5*f, 4*f); ctx.lineTo(10.5*f, 12*f)
                    ctx.moveTo(8.5*f, 10*f); ctx.lineTo(10.5*f, 12*f); ctx.lineTo(12.5*f, 10*f)
                    ctx.stroke()
                    break

                case "check_circle":
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 6.0*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(5*f, 8*f); ctx.lineTo(7*f, 10.5*f); ctx.lineTo(11.5*f, 5.5*f)
                    ctx.stroke()
                    break

                case "chevron_right":
                    ctx.beginPath()
                    ctx.moveTo(6*f, 4*f); ctx.lineTo(10*f, 8*f); ctx.lineTo(6*f, 12*f)
                    ctx.stroke()
                    break

                case "drone":
                    // Quadcopter arms & rotors
                    ctx.beginPath()
                    ctx.moveTo(4.2*f, 4.2*f); ctx.lineTo(11.8*f, 11.8*f)
                    ctx.moveTo(11.8*f, 4.2*f); ctx.lineTo(4.2*f, 11.8*f)
                    ctx.stroke()
                    // 4 rotor rings
                    ctx.beginPath()
                    ctx.arc(3.5*f, 3.5*f, 2.0*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(12.5*f, 3.5*f, 2.0*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(3.5*f, 12.5*f, 2.0*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(12.5*f, 12.5*f, 2.0*f, 0, 2*Math.PI)
                    ctx.stroke()
                    // Center body
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 2.2*f, 0, 2*Math.PI)
                    ctx.fill()
                    break

                case "pilot":
                    // Man / Operator silhouette
                    ctx.beginPath()
                    ctx.arc(8*f, 4.8*f, 2.4*f, 0, 2*Math.PI)
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(3.2*f, 13.5*f)
                    ctx.bezierCurveTo(3.2*f, 10.0*f, 5.2*f, 8.8*f, 8*f, 8.8*f)
                    ctx.bezierCurveTo(10.8*f, 8.8*f, 12.8*f, 10.0*f, 12.8*f, 13.5*f)
                    ctx.stroke()
                    break

                case "edit":
                    // Pencil icon
                    ctx.beginPath()
                    ctx.moveTo(10.8*f, 2.8*f); ctx.lineTo(13.2*f, 5.2*f); ctx.lineTo(5.6*f, 12.8*f); ctx.lineTo(2.8*f, 13.2*f); ctx.lineTo(3.2*f, 10.4*f); ctx.closePath()
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(9.4*f, 4.2*f); ctx.lineTo(11.8*f, 6.6*f)
                    ctx.stroke()
                    break

                case "delete":
                    // Trash can icon
                    ctx.beginPath()
                    ctx.moveTo(3.2*f, 4.5*f); ctx.lineTo(12.8*f, 4.5*f)
                    ctx.moveTo(6.2*f, 4.5*f); ctx.lineTo(6.6*f, 2.8*f); ctx.lineTo(9.4*f, 2.8*f); ctx.lineTo(9.8*f, 4.5*f)
                    ctx.moveTo(4.4*f, 4.5*f); ctx.lineTo(5.0*f, 13.2*f); ctx.lineTo(11.0*f, 13.2*f); ctx.lineTo(11.6*f, 4.5*f)
                    ctx.moveTo(6.8*f, 6.8*f); ctx.lineTo(6.8*f, 11.2*f)
                    ctx.moveTo(9.2*f, 6.8*f); ctx.lineTo(9.2*f, 11.2*f)
                    ctx.stroke()
                    break

                default:
                    ctx.beginPath()
                    ctx.arc(8*f, 8*f, 4*f, 0, 2*Math.PI)
                    ctx.stroke()
                    break
            }
        }
    }

    onColorChanged: canvas.requestPaint()
    onNameChanged: canvas.requestPaint()
    onSizeChanged: canvas.requestPaint()
    onLevelChanged: canvas.requestPaint()
}
