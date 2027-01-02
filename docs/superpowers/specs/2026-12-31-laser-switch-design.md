# Laser rangefinder switch (approved 2026-12-31)

**Goal:** the operator can switch the VIO's built-in laser rangefinder on and off. Until now the app only read the
distance; this changes that rule on the user's decision.

- Camera setting `LRF_MODE` (Gremsy PayloadSdk, `vio_sdk.h`): 0 = 1 Hz, 1 = 4 Hz, 2 = 10 Hz, 3 = off.
- Off / 1 / 4 / 10 Hz in the gimbal control panel, and a bar with "Turn off" on the video while the laser may be on.
- Only an operator's press switches it on: never at start, on reconnecting, or from a saved setting.
- Only the station that has the camera can change it. It is switched off when that station gives the camera up or closes
  the app, if it was switched on from there.
- It goes off 5 minutes after the last press, with a warning and "Keep on" 30 seconds before.
- "Off" is shown only when the camera confirmed it. Without an answer the state is unknown and the bar stays.
- Distance: unchanged, `LRF_RANGE` at 10 Hz.

**Approaches.** A plain on/off switch would hide the rate the camera offers. Switching on for one reading at a time was
left out: the camera has no such mode.
