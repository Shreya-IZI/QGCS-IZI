# UDP telemetry format (IZI_TEST_TELEMETRY_V2)

One UDP datagram per sample, UTF-8 JSON, about 1 KB, at the rate set in the app. Not confirmed and not encrypted. This is a
test format until the DRDO interface document is available. `tools/udp_telemetry_receiver.py` shows and saves it.

- `header`: `protocol`, `icd_status`, `timestamp_utc` (when the packet was sent), `sequence_number` (gaps are lost
  packets; restarts at 0 with the app), `system_id`.
- Groups `gps`, `autopilot`, `gimbal`, `lrf`, `barometer`, `magnetometer` each have `status` (`live`, `old` after 3 s
  without new data, `none` if never received) and `age_ms`. An `old` group still carries its last values.
- Values that are not known are `null`, never 0.
- `gps`: `valid`, `fix_type`, `latitude_deg`, `longitude_deg`, `alt_amsl_m`, `alt_rel_m`, `satellites`, `hdop`, `vdop`.
  Position is null without a 2D fix or better.
- `autopilot`: `pitch_deg`, `roll_deg`, `yaw_deg` (compass), `flight_mode`, `armed`.
- `gimbal`: `pitch_deg`, `roll_deg`, `yaw_deg` (compass). `lrf`: `distance_m`.
- `barometer`: `pressure_hpa`; `altitude_m`, the autopilot's combined height above home; `pressure_altitude_m`, the
  standard-atmosphere height for that pressure (1013.25 hPa at 0 m). The latter moves with the weather and is not height
  above ground; differences between two readings are.
- `magnetometer`: `mag_x_mg`, `mag_y_mg`, `mag_z_mg`, from the autopilot only.

V2 differs from V1 in the `status`, `age_ms`, `fix_type` and `pressure_altitude_m` fields and in null for unknown values.
