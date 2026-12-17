# Living Paleoart graphics and animation review

Status: done

Codex@dellpc · item-116 · Dinosaur Park v0.4.0-beta.1+g29deff62, compared with v0.4.0-beta.1+g3f5ce8d1 and the art and shaders in Godot 0.3.1 (shipping/godot).

## Done

- `e1bff847`, `0b9378c9` added a batch camera survey and local wipe comparison. Each frame must match a second paused readback and leave the world unchanged. The survey fails on missing models.
- `0856697a` restored the path and terrain paint, filtered shorelines, lifted cloud banks, depth haze and sun shadow filtering.
- `2eeadb5f` corrects the bend direction on both sides, folds lifted legs and sets the sole against sloped ground. It also distinguishes actual swimming depth from a return route at water level.
- `45ad1448` restored material tags, herd colors, directional detail, fine hide painting, tree motion, contacts and visible fish. Goats and pigs now flex below the belly and interpolate their stride between ticks.
- `a41ed330` uses the existing reduced skin stream for distant animals in dense herds. The transition varies continuously from 192 to 960 live dinosaurs. Screen coverage and the previous detail level decide the mesh, independent of frame rate. Nearby animals retain full detail.
- `ca8cbad8` draws the road and track bends, fillets and diagonal tracks described by the ground kernel. It also drops duplicate triangles introduced by vertex clustering on distant skins.
- `7f1186dd` layers weight transfer, spine rotation, counter-motion of the head and tail follow-through over the gait. Goats and pigs progress from a four-beat walk to a diagonal trot. In a collapse the legs buckle and the head and flank take the weight.
- `29deff62` keeps previously fallen animals settled on camera reentry, including livestock on slopes. This resolves both findings of the independent review by Codex@dellpc-final-review, who rechecked the fixes. The earlier review at `a41ed330` identified the missing broad turns and remaining bank errors.

## Measured

### Earlier source comparison

The Day 13 showcase at tick 90226 has 30 dinosaurs, 11 livestock and 215 guests. The source builds used ReleaseSafe, four workers and the same complete pack. Dellpc ran on AC with the GTX 1660 Ti, driver 620.85.02 and immediate presentation. The compositor gave the 1920×1080 request a 932×1005 window. Each route ran for 10 seconds at normal speed after three seconds of warm-up. No frame exceeded 33 ms. No ticks were dropped.

| Showcase | Preset | Before fps | After fps | After 1% low | After p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| Walk | High | 208.0 | 171.2 | 81.51 | 12.02 ms |
| Walk | Ultra | 171.1 | 154.6 | 75.37 | 12.26 ms |
| Overview | High | 119.4 | 99.8 | 58.15 | 16.77 ms |
| Overview | Ultra | 94.0 | 84.3 | 52.48 | 18.46 ms |

The after survey used `45ad1448`, before the last animation, bend and distant-detail work. The additional rendering at that point cost 0.62–1.64 ms per frame across these routes. Peak process RSS reached 1.16 GiB. Captured 17 matched views at 1440×810, two additional storm and full-reserve pairs and a 22-frame stride at 1280×720. In the Ultra street image at x=480–1009, y=600–807, the number of pixels at least 16 grayscale levels darker than all four neighbors fell from 89 to 1. No asset loads failed.

At `a41ed330` in a fixed full-reserve overview the number of submitted model triangles fell from 18.25 to 8.24 million on High and from 26.45 to 10.22 million on Ultra. Compared with full-quality settings before the herd optimization, the root mean square RGB change across the frame was 0.48% of the channel range on High and 0.33% on Ultra. In the High on-foot view it was 0.044%. The same 1,104 dinosaurs and 396 livestock remained in the world.

### Packaged measurements

The extracted Linux package at `29deff62` used four workers at 932×1005 on the same GTX 1660 Ti. The normal-speed showcase ran for ten seconds per route after a three-second warm-up. Frame times exclude the initial load. The reported 1% low is in fps. All twelve routes below ran without a dropped tick or a frame over 33 ms.

| Route | Quality | FPS | 1% low | p99 | Worst | Frames over 33 ms | Dropped ticks |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Walk | High | 160.7 | 83.16 | 11.66 ms | 13.34 ms | 0 | 0 |
| Walk | Ultra | 152.8 | 75.75 | 12.24 ms | 14.93 ms | 0 | 0 |
| Overview | High | 99.2 | 58.95 | 16.53 ms | 17.46 ms | 0 | 0 |
| Overview | Ultra | 84.0 | 57.82 | 16.96 ms | 17.49 ms | 0 | 0 |

The two populated islands ran at 4× for twelve seconds per route after four seconds of warm-up. The park started with 1,000 guests, 174 dinosaurs and 47 livestock. The reserve started with 1,104 dinosaurs and 396 livestock.

| Island | Route | Quality | FPS | 1% low | p99 | Worst | Frames over 33 ms | Dropped ticks |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Park | overview | High | 91.2 | 56.50 | 17.13 ms | 18.36 ms | 0 | 0 |
| Park | walk | High | 136.6 | 65.88 | 13.88 ms | 18.80 ms | 0 | 0 |
| Reserve | overview | High | 59.4 | 46.19 | 20.69 ms | 23.15 ms | 0 | 0 |
| Reserve | walk | High | 160.8 | 70.17 | 12.35 ms | 18.41 ms | 0 | 0 |
| Park | overview | Ultra | 73.3 | 50.85 | 19.51 ms | 20.20 ms | 0 | 0 |
| Park | walk | Ultra | 107.1 | 58.15 | 16.31 ms | 19.37 ms | 0 | 0 |
| Reserve | overview | Ultra | 42.3 | 34.40 | 28.80 ms | 29.50 ms | 0 | 0 |
| Reserve | walk | Ultra | 141.8 | 67.58 | 13.20 ms | 20.30 ms | 0 | 0 |

In the reserve overview at 4×, High rose from 36.4 fps at `45ad1448` to 59.4 fps, and Ultra rose from 23.3 to 42.3. In the separate fixed overview at 1440×810 the final package submitted 7.90 million model triangles on High and 9.92 million on Ultra. The number of visible instances stayed at 2,545 in both views. The changed stride and posture affect the final images, so use the earlier comparison above to isolate the difference from distant detail alone.

### Animal motion

The original gait keys crossed straight on nine of the twelve imported rigs. The checks use the final skin palette for all 38 limb chains. In 484 controlled stance trials, maximum planted ankle drift rounded to 0.000 mm in both directions. Additional checks cover 24 cross-slope cases, 24 hill transitions and the falling posture on level ground and two opposing slopes for every species. These checks include joint direction, final flexion, cheek and tail clearance, stillness and exact agreement with a newly seen carcass.

The separate live-park check samples each planted sole against the actual ground over eight seconds at 60 Hz. This catches terrain variation across the feet that a single ankle target misses.

| Build | Opening worst | Contacts over 10 cm | Mean absolute gap | Worst |
| --- | ---: | ---: | ---: | ---: |
| `3f5ce8d1` | 58.88 cm | 3,206 / 32,295 (9.93%) | 4.46 cm | 60.52 cm |
| `a41ed330` | 5.23 cm | 214 / 34,112 (0.63%) | 1.64 cm | 45.85 cm |
| `29deff62` | 4.48 cm | 142 / 34,112 (0.42%) | 1.56 cm | 23.69 cm |

The counts differ because sleeping animals now plant and the diagnostic uses the viewer’s water and activity inputs. Among the two largest earlier errors on steep banks, hadrosaur slot 5 fell from 45.85 to 14.78 cm and theropod slot 15 from 35.96 to 18.86 cm.

## Choices made

Keep the same saved park, eye, lens, light and preset for each pair. Reuse uploaded assets but reset the pose and detail history for each new camera. For an animation, set `advance_ticks` to 1–15 to advance from the previous frame and retain pose history. The default of zero resets the poses at the current tick. Keep the photos and the offline report outside the repository.

The standalone desktop viewer keeps the original 1536-pixel dinosaur albedo. The browser and auxiliary maps retain the 1024-pixel cap. Local material details use the original masks, filtered at a distance. One fish mesh serves all visible stock, capped at 600 fish. Neither the asset pack nor the simulation random streams changed.

The simulation supplies the positions, speeds and current behavior. A draw-only layer uses each species’ own hip height and stride phase. Keep existing saved pose state. Fit folded legs from bone lengths once per rig. Use the painted mesh to find the points on the jaw and tail that reach the ground first. Load a carcass at rest, since its decay clock can advance at quarter speed. The fall itself plays on a live-to-dead transition.

## Workarounds

The first Linux package job stopped before linking. The retry kept the already validated assets and used the Linux build, archive and inspection functions from `tools/desktop/package.py` with the same compiler settings. The separate archive check passed. The game and benchmark runs use the extracted executable. One earlier browser reload timed out under compiler load and passed on a separate run.

## Tests

Run from the root with the isolated profile, GPU lock and model pack described in [testing flags](../testing-flags.md). Choose new output paths for each build.

```sh
zig build test-core
zig build test --summary all
flock "$HOME/.cache/dinopark-agents/suite.lock" tests/run_all.sh -q
PARK_TEST_MODELS="$PARK_MODELS" zig test --dep park --dep content -Mroot=src/model_test.zig -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig --test-filter 'dinosaur rigs' --test-filter 'every exported material'
tools/models.sh --footing "$PARK_SHOWCASE"
python3 -B tools/standalone/art/review.py views.json
./play --shot-list "$PARK_SHOWCASE" --views views.json --threads 4 --size 1440x810 --frames 2 --output after --mute
python3 -B tools/standalone/art/review.py compare.html --compare before after
python3 -B tools/standalone/art/review.py gait.json --gait
./play --shot-list "$PARK_SHOWCASE" --views gait.json --threads 4 --size 1280x720 --output stride --mute
python3 -B tools/standalone/art/review.py walk.html --gait --compare old-stride stride
```

For the packaged checks, set `game` to the directory extracted from the Linux archive and `scenes` to the folder with the two population saves. Run the browser and title checks individually under the GPU lock. The measurement script takes the lock itself.

```sh
tools/desktop.sh check DinosaurPark-linux.zip
tools/web.sh check DinosaurPark-web.zip --play
"$game/DinosaurPark.sh" --title-test --quality high --size 1280x720 --threads 4 --output visit --mute
for quality in high ultra; do
    python3 -B tools/standalone/measure.py "$game" "$scenes" "packed-$quality" --quality "$quality" --size 932x1005
done
```

The main Zig test run passed 512 checks and the headless suite reported `ENGINE PASS`. All 12 focused model tests passed. The nine rig-related tests passed again after the camera return fix. The final contact run was identical to the one before that fix.

The gallery compares against the standalone build before this pass. The shipping reference informed the materials, lighting, poses and color choices. The earlier animation binary adds the capture command to the previous viewer to record consecutive ticks.

The clip comparison uses a disposable copy of the showcase. In the fixture, a Triceratops, a goat and a pig reach the ends of their lifespans within the first six ticks. It exercises the normal game transition. A separate saved state checks animals that are already dead on first sight. The comparison for these transitions starts from `a41ed330`. No fixture is installed as a player save.

Compiled the desktop shaders, validated the SPIR-V, generated Metal source and checked its bindings, and linked five pairs of generated WebGL shaders. The model pack check covered 136 GLBs and 167 images. The browser check with `tools/web.sh check DinosaurPark-web.zip --play` rendered an example park, saved, reloaded, continued and created a backup in isolated Chromium.

The Linux title run passed all six checks, including first-person walking, entering HQ, reserve continuation and recovery of a damaged save. The 17 park pairs and the 22-frame stride report use the final Linux executable. The additional sequences cover walking, running and wading in the showcase, three live collapses and 39 views of animals already at rest.

## Left

The dense reserve overview at 4× remains below the 60 fps target, especially on Ultra. The overview 1% lows can also dip below 60 even in ordinary parks. The measurements reflect the actual window size and do not establish full-screen 1080p performance.

Some planted soles still miss steep or rapidly varying ground. Hadrosaur slot 3 had the largest remaining error and tyrannosaur slot 13 accounted for 61 samples over 10 cm. Check future solver changes against both whole-body smoothness and the live sole test.

The source and art on `shipping/godot` inform the comparison. The matched images compare standalone builds. Native Windows and macOS, a live Godot frame match, and Low performance on mjapc remain unverified.
