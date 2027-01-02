# Gimbal presets, click-to-center and change detection

Approved 2026-12-30. For operators who watch an area and need to re-aim quickly when something changes.

## What it does

- **Presets** (gimbal panel): pan Left 90°, Right 90°, Forward and Behind keep the tilt; tilt Level, −45° and −90° keep
  the pan. Four slots keep pan, tilt and zoom across restarts.
- **Double-click on video**: "Center" (default after every start) only aims; "Track" also has the Gremsy follow.
- **Change detection** (readings panel, off by default): boxes, announces and photographs anything that appears,
  disappears or moves. It pauses while the camera, zoom or drone moves, then relearns the scene for about 3 seconds.

Not goals: naming what changed, moving the camera by itself, comparing separate flights, sending anything to the drone
or the cloud. Splash detection stays separate.

## Approaches considered for change detection

- **Learned background with per-area flicker** (chosen): no new dependencies, runs on the ground station's CPU.
- **AI object detector**: could name objects, but needs a model, training footage and more computing power.
- **Map-aligned comparison between flights**: a much larger feature, for a different purpose.

## Decisions worth knowing

- A Gremsy slot stores the field of view, not the zoom factor, which is relative to the widest view seen so far. The
  camera only zooms in steps, so recall lands on the nearest step or one past it.
- Something that stays put for 5 seconds becomes part of the scene, so its leaving is reported as well.
- Locations assume level ground at the takeoff height. None is given in split or picture-in-picture views.
- Photos are saved in `Photo/Changes`.
- The thresholds in `ChangeFinder.cc` come from synthetic scenes and still need tuning on real footage.
