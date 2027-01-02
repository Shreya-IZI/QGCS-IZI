# Coordinate systems on screen (approved 2026-12-31)

**Goal:** positions can be read and waypoints typed in latitude/longitude (default), UTM (WGS 84) or Kalianpur Zone IIB.

- One setting per computer: Settings > Map overlays > Positions (`CoordinateDisplay`, `Company_Coordinates/system`).
- Every position on screen follows it and carries the name of a grid ("UTM 45N", "IIB"), so numbers cannot be mixed up.
- Zone IIB is EPSG:24380: Kalianpur 1975, metres, with EPSG's shift from WGS 84 (295, 736, 257 m), good to about 22 m.
  EPSG's area only: 21 to 29.47 N, 82 to 97.42 E. Elsewhere "Outside Zone IIB".
- Waypoint editor: easting and northing, plus the zone for UTM. A position saved without being edited stays exactly as it
  was. Waypoints outside the grid are entered in latitude/longitude.
- Unchanged: drone, mission files, logs, data output, STATUSTEXT and text burnt into photos.
- Offline map areas are still entered in latitude/longitude. The inherited position dialog keeps its own choice.

**Approaches.** Written on GeographicLib, which the app already contains. Linking PROJ would add a dependency and its
database for one projection. The tests compare with values from PROJ 9.5.1.

## Plan
1. `QGCGeo::convertGeoToKalianpurIIb` / `convertKalianpurIIbToGeo`, tested in `GeoTest`.
2. `CoordinateDisplay`: setting, text, parsing of typed values, tested in `CoordinateDisplayTest`.
3. `CompanyTelemetry.positionText` in every view, the setting card and the waypoint editor.
