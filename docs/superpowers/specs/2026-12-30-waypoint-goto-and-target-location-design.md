# Go to a waypoint, and locating off-centre targets

## Go to a waypoint (approved 2026-12-30)

Waypoints of the mission **stored on the drone** are numbered on the flight map while it flies. Clicking one offers:

- **Continue mission from here**: make it the current waypoint, and switch to mission mode only once the drone accepts.
- **Fly here and hold**: fly straight there at the present height and wait, within the app's go-to distance limit.

Both need the slide confirmation and are checked again when it completes. Nothing here arms or takes off.

Decisions (`WaypointGoTo`):

- Takeoff, landing and return items are not offered.
- If the pilot or a failsafe changes the flight mode while the command is under way, the app stops and leaves it alone.
- ArduPilot with `MIS_RESTART = 1` restarts from the beginning on entering mission mode, so "continue" is blocked
  unless the drone is already in it.
- Success is reported only after the drone itself reports the waypoint as its target.
- Firmware that does not know the command gets the older message, and must report the waypoint before the mode changes.

Not included: flying to any clicked point on the map, obstacle avoidance.

## Locating off-centre targets

A pinhole camera model (with lens correction, where a calibration is loaded) already placed splashes and changes.
`CameraGeometry::locateDirection` now also accounts for camera roll, and right-click or long press on the video pins
that point on the map without moving the camera.

- The ground is taken as level: at the laser spot's height if there is a laser reading and the camera looks at least 5
  degrees down, otherwise at the takeoff height.
- No location within 3 degrees of the horizon or beyond 3 km, where small angle errors become very large.
- The "Target" reading and the CSV target columns still describe the picture's centre.

## Camera view on the map

The outline of the ground in view, on the flight map and the small map beside the video, comes from the same model as
the pins (`CameraGeometry::footprint`). It is cut off at 1.8 km or near the horizon. Nothing is drawn when the camera
angle is unknown, the camera sees no ground, or the drone is on the ground; earlier versions drew an assumed area.

## Measuring on the video (approved 2026-12-30)

The Measure button (M) in the camera toolbar puts a crosshair over the picture (`MeasureOverlay.qml`).

- The scale marks are ground distances from the crosshair, in the chosen units. Tilted, they bunch up towards the
  horizon.
- Two clicks measure the length and true bearing between two points; a third starts over, Esc clears.
- Both ends are located again at the second click, so they come from the same moment.
- The line is cleared once the picture has moved by more than 3% of its width on the ground, and at least 0.5 m, which
  allows for what a hovering drone reports.
- "~" marks lengths measured with an assumed field of view.
- Not available while two camera pictures share one stream. In split view and picture-in-picture it measures in the
  daylight picture.
- Level ground is assumed, so it cannot measure the height of upright objects.
