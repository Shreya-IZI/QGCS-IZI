# Separate payload pilot (approved 2026-12-30)

Two computers run the app: the pilot flies, a payload pilot runs the camera. Set in Settings, "Crew station". The
default role, "Pilot and payload", changes nothing.

- **The payload station cannot fly.** `CrewStation::maySend` checks every message to the drone at the one place they
  all pass (`LinkInterface::sendMessageThreadSafe`). Only what `StationMessagePolicy` lists as harmless, or as camera
  control while it has the camera, is sent; anything unknown is refused. The tether winch is refused too.
- **The drone still notices a lost pilot.** The payload station uses system ID 254 and its heartbeat is not a ground
  station's, so it cannot stand in for the pilot's.
- **One station has the camera.** The pilot's station decides. A grant lasts 3 s beyond the last message known to have
  reached the pilot's station, which takes the camera back 5 s after the last one it received. So both never have it
  because of a broken connection. If the pilot takes it back while messages are being lost, the payload station may keep
  sending for up to 3 s.
- Before the camera changes hands its movement and tracking are stopped, and the new holder stops it again.
- The camera view and palette follow the holder at both stations, and pins of the payload pilot appear at the pilot's.
- The stations talk over UDP (port 14700) without encryption or passwords: this prevents mistakes, not attacks.

Not verified: whether the Gremsy VIO accepts two computers at once.
