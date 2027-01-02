# Telemetry CSV format

`CompanyCsvLogger` writes one file per connection to `Documents/IZIGCS Daily/Telemetry`: a row of kind `TELEMETRY` per
sample (10 per second by default), and rows `SNAPSHOT`, `RECORD_START` and `RECORD_STOP` in between. New columns are only
added at the end. `tools/check_telemetry_csv.py` shows how much of a file holds real values for each required parameter.

- `N/A` means not known. Gimbal angles, turn rates and the laser distance become `N/A` when nothing newer than 3 seconds
  has arrived, and are never taken from a simulated camera.
- Autopilot values stay in place while the drone is silent; `DroneDataAge_ms` tells how old they are.
- `GimbalDataAge_ms` is the time since the gimbal last reported its angles, through the drone or its own network.
- `Zoom_x` follows from the field of view the camera reported; `N/A` while it is not connected. The field of view columns
  hold an estimate if the camera has not reported one.
- `AltAMSL_m` is `N/A` without a GPS fix. `AltRel_m` is the autopilot's combined height above home. `PressureAlt_m` is
  the standard-atmosphere height for the measured pressure; it moves with the weather.
- `LRF_Distance_m` is the laser along the camera's view. Height sensors go to `DownwardDistance_m`. A forward distance
  from a component that also reports sideways distances is an obstacle sensor and is left out.
- `TargetLat_deg`, `TargetLon_deg` need the camera's angles, and are `N/A` without them.
- `GimbalError`, `GimbalTemp_C`, `GimbalMotorStatus` are filled if the camera reports them; commas become semicolons.

The same rules apply to the values copied into the drone's own log.
