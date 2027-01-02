# Mapping mode

`MappingController` decides when a still photo is due and `MappingPanel.qml` is the "Photos" row in
the flight task panel of the mission planning page. The map and camera screens show only its warnings.

- **Modes:** distance (spacing from height, reported field of view and overlap), time, and survey, which follows the photo
  points the drone reports (`CAMERA_FEEDBACK` / `CAMERA_IMAGE_CAPTURED`) while it flies a mission.
- **With the mission:** switched on while planning (off at every program start), it starts once the drone flies the mission
  above 3 m, pauses while the mission is held or left, and stops after disarming. Stopping by hand lasts for that flight.
  "Start now" works without a mission.
- **Starting** points the camera straight down (within 3 degrees) before the first photo. It never commands flight.
- **Pauses** if the camera is more than 6 degrees off, disconnects, or, except in time mode, position or link is lost.
  It continues by itself when the problem is gone; the camera is only moved again on request.
- **One photo per point:** the app triggers the payload camera itself and never starts the drone's own distance trigger,
  which would double the photos. The drone is told once per photo so its log has the position, except in survey mode,
  where it already recorded the point. The older auto-trigger page follows the same rule.
- **Without a payload camera** photos are left to a camera attached to the drone, and are not confirmed.
- **Files:** a `Mapping_*` folder with the PC copies and `camera_photos.csv`: time, position, height, tilt and whether the
  camera confirmed each photo. Photos on the camera's SD card are not geotagged; match them by order and time.
- **Assumption:** the camera needs 2 s between photos (adjustable). Not measured on the real camera.
