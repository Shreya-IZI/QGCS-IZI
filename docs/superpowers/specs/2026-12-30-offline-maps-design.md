# Offline maps and the internet lock

**Goal:** the ground station works with maps while no connection of it to the internet is allowed.

## Approaches
- *Ask every feature to check a switch*: was there before; many features did not check it.
- *One block for all sockets* (chosen): the application's proxy factory in `QGCNetworkHelper` sends every connection to a
  host outside the local network to a proxy that does not exist. Names are not looked up either.
- *Firewall of the system*: strongest, but needs administrator rights and is outside this app.

## Internet lock
- On by default, setting `Company_OfflineMode/internetLock`. The older `offlineOnlyMode` is not read: it did not block
  everything and was off on some computers. `loadOfflineOnlyMode()` runs before anything connects.
- Local: this computer, private, link-local and multicast addresses, networks of the interfaces, names without a dot,
  `.local`.
- Not covered by Qt's proxies, so they call `isBlocked()`: UDP links and forwarding, UDP telemetry output, corrections
  forwarding, video addresses, the ping of the address test. On Linux the position service of the system is not used.
- Other programs and the operating system are not covered.

## Maps
- `OfflineMapsSettings.qml`: import (`.qgctiledb`, archives, `.mbtiles` with PNG or JPEG pictures), export, saving an area
  while the internet is allowed, outlines of saved areas. MBTiles become part of a map that the operator chooses.
- Clearing all maps at once is not offered any more: it removed imported maps too.
- While locked, a missing picture is cut out of a saved one up to 6 levels above and enlarged.
- `OfflineMaps` looks up in the background if the drone and the mission (every 500 m of the way) have maps from level 15
  on. `MapCoverageNotice.qml` shows the result on the flight map and in the planner.
- GeoTIFF: `GeoTiff` cuts the picture into map squares in the background, then the MBTiles import takes over. 8 bits per
  colour, up to 500 million points; WGS 84, UTM, Web Mercator or Kalianpur 1975 zone IIb. Squares that the picture covers
  only in part keep the saved map around it.
