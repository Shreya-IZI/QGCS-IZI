# Drone time on the video

**Goal:** every picture of the live video and of PC recordings carries the drone's UTC time as `hh:mm:ss:ms`.

## Clock (`CompanyCsvLogger`)
- Source: `SYSTEM_TIME`, or `GPS_RAW_INT.time_usec` when it holds a UTC time, from the autopilot only.
- Kept as an offset to the PC clock. The fastest of the last 30 messages counts, so late messages do not move it.
- A step of the drone's clock is followed: forward at once, backward after 20 consistent messages.
- `DRONE`: a time arrived within 10 s. `DRONE (held)`: runs on from the last one, also after a disconnect, until another
  drone connects. `PC`: no time received yet.

## Time of a picture
- `GstVideoReceiver` notes when each frame arrived, without the time it waited in the jitter buffer. Decoding does not count.
- Shown time = arrival - video delay (setting, 0 to 5000 ms) + clock offset.

## Where it appears
- Live: `VideoTimeLabel.qml` in the camera views and the map's video window. It lies outside the area photos are taken of.
- Beside a recording `X.mp4`:
  - `X.ass`: subtitles that change with every frame (start rounded down to 10 ms, the limit of the format)
  - `X_frames.csv`: `Frame,Position_ms,DroneDate,DroneTime_UTC,TimeSource`
  - `X_time.mp4`: copy with date, time and source printed into every picture, made in the background at low priority
    (`StampedVideo`). `X_time.mp4.part` marks an unfinished copy, which is made again at the next start of the app.
- The original recording is not changed.

## Limits
- Recordings on the camera's own card are not stamped.
- Without a measured delay, the time is that of the arrival.
- Copies need an H.264 encoder on the computer and take about as much space as the original.
- Copies count towards the video storage limit, if that is switched on.
