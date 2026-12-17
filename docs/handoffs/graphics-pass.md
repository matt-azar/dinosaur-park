# Living Paleoart graphics and animation review

Status: open

Codex@dellpc · item-116 · Dinosaur Park v0.4.0-beta.1+ga41ed330, compared with v0.4.0-beta.1+g3f5ce8d1 and the art and shaders in Godot 0.3.1 (shipping/godot).

## Done

- `e1bff847`, `0b9378c9` added a batch camera survey and local wipe comparison. Each frame must match a second paused readback and leave the world unchanged. The survey fails on missing models.
- `0856697a` restored the path and terrain paint, filtered shorelines, lifted cloud banks, depth haze and sun shadow filtering.
- `2eeadb5f` corrects the bend direction on both sides, folds lifted legs and sets the sole against sloped ground. It also distinguishes actual swimming depth from a return route at water level.
- `45ad1448` restored material tags, herd colors, directional detail, fine hide painting, tree motion, contacts and visible fish. Goats and pigs now flex below the belly and interpolate their stride between ticks.
- `a41ed330` uses the existing reduced skin stream for distant animals in dense herds. The transition varies continuously from 192 to 960 live dinosaurs. Screen coverage and the previous detail level decide the mesh, independent of frame rate. Nearby animals retain full detail.

## Measured

The Day 13 showcase at tick 90226 has 30 dinosaurs, 11 livestock and 215 guests. The source builds used ReleaseSafe, four workers and the same complete pack. Dellpc ran on AC with the GTX 1660 Ti, driver 620.85.02 and immediate presentation. The compositor gave the 1920×1080 request a 932×1005 window. Each route ran for 10 seconds at normal speed after three seconds of warm-up. No frame exceeded 33 ms. No ticks were dropped.

| Showcase | Preset | Before fps | After fps | After 1% low | After p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| Walk | High | 208.0 | 171.2 | 81.51 | 12.02 ms |
| Walk | Ultra | 171.1 | 154.6 | 75.37 | 12.26 ms |
| Overview | High | 119.4 | 99.8 | 58.15 | 16.77 ms |
| Overview | Ultra | 94.0 | 84.3 | 52.48 | 18.46 ms |

The after survey used 45ad1448. The final change only adjusts distant animals above 192 dinosaurs. The additional rendering costs 0.62–1.64 ms per frame across these routes. Peak process RSS reached 1.16 GiB. Captured 14 matched views at 1440×810, two additional storm and full-reserve pairs and a 22-frame stride at 1280×720. In the Ultra street image at x=480–1009, y=600–807, the number of pixels at least 16 grayscale levels darker than all four neighbors fell from 89 to 1. No asset loads failed.

In a fixed full-reserve overview the number of submitted model triangles fell from 18.25 to 8.24 million on High and from 26.45 to 10.22 million on Ultra. Compared with full-quality settings before the herd optimization, the root mean square RGB change across the frame was 0.48% of the channel range on High and 0.33% on Ultra. In the High on-foot view it was 0.044%. The same 1,104 dinosaurs and 396 livestock remained in the world.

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

The gallery compares against the standalone build before this pass. The shipping reference informed the materials, lighting, poses and color choices. The earlier animation binary adds the capture command to the previous viewer to record consecutive ticks.

## Left

Check the packaged build with both populated fixtures and record the independent review.
