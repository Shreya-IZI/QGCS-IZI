# Choosing what is displayed, absolute pointing, thermal zoom (approved 2026-12-30)

**Display.** `ReadingsLayout` stores which values the tiles, lists and bottom strip show, and the colour limits. The
panel, `ReadingsEditor` and the strip read only from it; names are in `ReadingsCatalog`, live values in `ReadingSource`.
Limits only change colours and never replace the app's own warnings. Battery, GPS and link problems whose values are
hidden show as badges (`ReadingsWarnings`). Values of a drone whose link is lost show "--".

**Pointing.** The operator enters a compass direction and tilt. Gimbals behind the autopilot hold it themselves
(`sendPitchAbsoluteYaw`). The Gremsy VIO only takes speeds and reports yaw from the nose, so the adapter corrects it
continuously (`holdDirection`). Any other gimbal move ends the hold; so does a missing heading or gimbal angle, with a
message. The gimbal goes 15 degrees past straight behind before turning round the other way.

**Thermal zoom in picture-in-picture.** `MAV_CMD_SET_CAMERA_ZOOM` only zooms the main picture there. After the operator
zooms, `C_T_ZOOM` follows the daylight factor in whole steps from 1x to 8x.

Not verified on the real camera: holding a direction and `C_T_ZOOM`.
