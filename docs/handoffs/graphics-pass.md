# Living Paleoart graphics and animation review

Status: open

Codex@dellpc · item-116 · Dinosaur Park v0.4.0-beta.1, compared with the code at 3f5ce8d1 and the art and shaders in Godot 0.3.1 (shipping/godot).

## Done

- `e1bff847`, `0b9378c9` added a batch camera survey and local wipe comparison. Each frame must match a second paused readback and leave the world unchanged. The survey fails on missing models.

- `0856697a` restored the path and terrain paint, filtered shorelines, lifted cloud banks, depth haze and sun shadow filtering.
- `2eeadb5f` corrects the bend direction on both sides, folds lifted legs and sets the sole against sloped ground. It also distinguishes actual swimming depth from a return route at water level.
- Restored material tags, herd colors, directional detail, fine hide painting, tree motion, contacts and visible fish. Goats and pigs now flex below the belly and interpolate their stride between ticks.

## Measured

The Day 13 showcase at tick 90226 has 30 dinosaurs, 11 livestock and 215 guests. On the GTX 1660 Ti at 932×1005, four workers and normal speed, the original walk averaged 208 fps on High and 171 on Ultra. Overview averaged 119 and 94 respectively. Offscreen comparison images are 1440×810.

The original gait keys crossed straight on nine of the twelve imported rigs. The checks use the final skin palette for all 38 limb chains. The 484 level and slope trials measured maximum drift of 5.08 mm horizontally and 8.03 mm vertically. The separate live-park check measures each planted sole against the actual ground over eight seconds at 60 Hz. Errors over 10 cm fell from 3,206 of 32,295 contacts (9.93%) to 214 of 34,112 (0.63%). Mean absolute gap fell from 4.46 to 1.64 cm. The count changes because sleeping animals now plant and the diagnostic uses the viewer’s water and activity inputs. The largest remaining gap was 45.85 cm on a steep bank. All 67 opening contacts were within 5.23 cm.

## Choices made

Keep the same saved park, eye, lens, light and preset for each pair. Reuse uploaded assets but reset the pose and detail history for each new camera. For an animation, set `advance_ticks` to 1–15 to advance from the previous frame and retain pose history. The default of zero resets the poses at the current tick. Keep the photos and the offline report outside the repository.

The standalone desktop viewer keeps the original 1536-pixel dinosaur albedo. The browser and auxiliary maps retain the 1024-pixel cap. Local material details use the original masks, filtered at a distance. One fish mesh serves all visible stock, capped at 600 fish. Neither the asset pack nor the simulation random streams changed.

## Tests

Run from the root with the isolated profile, GPU lock and model pack described in [testing flags](../testing-flags.md). Choose new output paths for each build.

```sh
python3 -B tools/standalone/art/review.py views.json
./play --shot-list "$PARK_SHOWCASE" --views views.json --threads 4 --size 1440x810 --frames 2 --output after --mute
python3 -B tools/standalone/art/review.py compare.html --compare before after
python3 -B tools/standalone/art/review.py gait.json --gait
./play --shot-list "$PARK_SHOWCASE" --views gait.json --threads 4 --size 1280x720 --output stride --mute
python3 -B tools/standalone/art/review.py walk.html --gait --compare old-stride stride
```

## Left

Finish the rendering and limb pass and repeat the survey and benchmarks.
