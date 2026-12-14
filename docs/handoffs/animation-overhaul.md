# Animation overhaul

2026-12-14 · `dev` · Review from `26f1f07` through `457f624`. The concept notes are in [Movement](../concepts/movement.md) and [Dinosaur models](../models.md).

## Collision work interrupted on December 14

**Resume here.** The collision results below come from progress reports in this thread. The code and new tests were missing from the checkout available when work resumed. The cause is unknown. The animation review fixes are in `a47825f`.

**Recovery check, December 14, through `ef294f8`.** Neither accessible checkout contained a stash or unreferenced file contents. Searches of Git history, remote refs, archives and saved files found no collision patch. No tests were rerun during recovery. If the original diff surfaces, preserve it before testing. Otherwise start with the long-dinosaur regression below. Commit and push each working stage before starting the long balance runs, and record the commit IDs here.

| Step | Failure to reproduce | Result in the interrupted checkout |
|---|---|---|
| Long dinosaur against a fence | The center stayed inside while the Brachiosaurus nose crossed by 10.82 m and the tail swung through by 4.37 m. | After capsule checks, both measured 0.000 m. Keep both measurements in the regression test. |
| 1. Vehicle rectangles | A bus corner could cross a fence. The fallback path on a bend could also cross it. | Checked the footprint and braked when the fallback was unsafe. Bend checks passed. |
| 2. Dinosaur capsules | A center check missed the ends of a long animal. | Containment passed. Check that an animal can still escape a corner and reach food and water. |
| 3. Swept checks | Both end poses could be clear even when a bus passed through a fence or a turning nose crossed it mid-step. | Checked the entire straight path in both directions and intermediate poses during turns. The new crossing cases passed. |

Keep one implementation across modes. Reuse the Zig spatial index and existing fence subdivision. Leave guest behavior and dinosaur temperament unchanged.

### Where verification stopped

The quick suite passed 17/17 after all three steps. The full run then exposed an Edmontosaurus starving and two swimmer pond failures. The session reported fixes and two revised test assumptions. Corner escape, swimming and fishing checks passed on recheck. Review those test edits if recovered. There was no confirmed final full-suite pass. The 115/115 results below cover the earlier animation work only.

1. Run `tools/test/run_all.sh -k 'animaltest|drivetest|dinotest|movetest|swimpreyres'` before and after. The animal case uses `--reserve --stock --animaltest`. Rerun the 1,000-livestock stress case alone on an idle machine. It exceeded 20 ms with every animal updating each frame. The cause is open. Finish with `tools/test/run_all.sh`.
2. Compare `python3 tools/test/reserve_runs.py --days 40 --seeds 1-4` on the baseline and patched revisions. Baseline seed 3 stopped logging on day 18 and was restarted separately. Confirm it reaches day 40. Record kills before and after and the difference for each seed here. No complete paired results survived. See [the reserve protocol](../perf/animals.md#balance-after-the-change-40-day-reserve-runs) for the setup.

   **Baseline done (2026-12-14, cloud, on `a47825f`, the same code as `5f2ff18`).** All four seeds reached day 40, so only the patched runs are left. The runs repeat exactly: two starts of each seed gave the same figures on days 9 and 14. One pass a seed is enough after the patch, and any difference is the patch's. Seed 1 is the slowest (about 65 minutes with three or four running on four cores, 934 herbivores by day 40). Logs and the full summary are in the project files, `collision-review/`. `animaltest` passed on the same revision.

   | Seed | Day 40 herbivores / carnivores / livestock | Kills (all 40 days) | Kills by hunter |
   |---|---|---:|---|
   | 1 | 934 / 114 / 95 | 794 | Deinosuchus 673, Allosaurus 47, Deinonychus 27, Tyrannosaurus 24, Quetzalcoatlus 14, Spinosaurus 9 |
   | 2 | 353 / 59 / 199 | 757 | Deinosuchus 629, Allosaurus 69, Deinonychus 25, Quetzalcoatlus 15, Tyrannosaurus 14, Spinosaurus 5 |
   | 3 | 315 / 164 / 207 | 555 | Deinosuchus 386, Allosaurus 55, Deinonychus 51, Tyrannosaurus 27, Spinosaurus 20, Quetzalcoatlus 13, Triceratops 2, Ankylosaurus 1 |
   | 4 | 142 / 97 / 231 | 333 | Deinosuchus 183, Allosaurus 49, Deinonychus 44, Tyrannosaurus 28, Quetzalcoatlus 18, Spinosaurus 10, Stegosaurus 1 |

   Died out: Thescelosaurus in seed 3 (day 23), Stegosaurus in seed 4 (day 32). Deinosuchus makes three kills in four. Collision should not move that much, because a capsule changes where a body may stand, not how a hunt is decided. A large shift in its count would point at the water's edge (swimmers and waders against fences in ponds).

3. With the reserve runs and tests stopped, repeat the [showcase benchmark](#showcase-frame-cost-in-milliseconds) on both revisions. Record the added frame time against the **0.5 ms collision budget**. This comparison was deferred. The animation timings below cannot establish collision cost.

## Animation work completed

- `c47cb5d` Added a world-space ankle drift test before touching the stride limit.
- `b2ea445` Removed the 2.2× cap on leg cadence while keeping the bound on body motion.
- `6702f3e` Fitted rotating wheel faces to all seven ground vehicles, driven by signed distance.
- `3e24134` Added neck and tail lag during turns, acceleration and braking, with head compensation to preserve gaze.
- `49416c4` Moved the owner's two-bone solver and its rotation helpers into `BoneIK` for both rigs.
- `ab5816f` Added terrain contact and gait settings for T. rex and Edmontosaurus, then extended the same path to the other ten rigs. Corrected cadence below half adult size and expanded the tests.
- `457f624` Faded the last stance correction as a dinosaur stops and limited how far a tight turn can pull the foot. Added the `STOP` regression test.

## Measured

### Foot drift in millimeters

Each entry is the largest horizontal displacement of any ankle from its first planted sample during one complete stance. The test moves the model at the species' listed speed at 120 Hz. Walk and run are comparable before and after. “Uncapped” isolates the cadence change. “All flat” and “Grades” are worst cases after the complete change. Values below the printed resolution are marked <0.1 mm.

| Species | Walk before | Walk after | Run before | Run uncapped | Run after | All flat | Grades |
|---|---:|---:|---:|---:|---:|---:|---:|
| Tyrannosaurus | 198.1 | <0.1 | 1243.6 | 363.7 | <0.1 | 4.0 | <0.1 |
| Edmontosaurus | 229.2 | 3.8 | 1169.1 | 524.1 | <0.1 | 14.4 | 0.6 |
| Deinonychus | 62.4 | <0.1 | 699.8 | 98.8 | 0.8 | 1.8 | 0.9 |
| Thescelosaurus | 72.0 | <0.1 | 885.9 | 100.5 | <0.1 | 2.1 | <0.1 |
| Deinosuchus | 158.9 | 2.0 | 1128.6 | 251.5 | 1.7 | 3.3 | 3.0 |
| Stegosaurus | 173.2 | 1.4 | 804.2 | 489.4 | <0.1 | 10.4 | <0.1 |
| Allosaurus | 110.8 | <0.1 | 1044.7 | 176.2 | <0.1 | 2.0 | <0.1 |
| Ankylosaurus | 153.5 | 2.3 | 507.2 | 313.8 | <0.1 | 4.9 | 0.5 |
| Triceratops | 206.7 | 3.9 | 1054.7 | 404.9 | 0.1 | 4.4 | 0.1 |
| Quetzalcoatlus | 151.9 | 2.3 | 708.1 | 261.0 | 2.4 | 2.4 | <0.1 |
| Brachiosaurus | 270.7 | 6.2 | 437.7 | 437.7 | 2.7 | 6.7 | 6.1 |
| Spinosaurus | 122.9 | 2.2 | 853.4 | 270.0 | <0.1 | 3.0 | <0.1 |

The first test failed 154 of 244 flat cases. Uncapping alone left 116 failures, including speeds below the cap. Brachiosaurus never reached it. The final check covers 340 flat cases in tenths of walk speed from 0.1× to the exact top speed. It also covers 72 slope cases at half walk, walk and top speed, uphill and downhill on a 10% grade (6% across and 8% along the path). The final test covers the full blended stance, including the extra time beyond the overlap of the two clips used in the first test.

The largest final horizontal drift across all 412 cases was 14.4 mm for Edmontosaurus at 3.52 m/s during the walk/run blend. Its peak vertical error was 22.2 mm. The worst top-speed result on level ground fell from 1,243.6 mm (Tyrannosaurus) to 2.7 mm (Brachiosaurus). These are close-range ankle measurements on straight, steady runs. They do not measure toe rotation or transient movement.

A separate 60 Hz trial drove each adult around bends on undulating ground, then decelerated to rest. The worst single-frame ankle movement below 0.1 m/s dropped from 50.4% to 8.1% of hip height after smoothing the release. The permanent `STOP` test resets the animation clock for each species and peaked at 8.2% (Stegosaurus) against a 12% limit.

### Showcase frame cost in milliseconds

Godot 4.7 stable on the same Linux worker, three separate runs per revision. Each run had 30 dinosaurs, 27 livestock and 1,002 guests. The benchmark reports 1,199 measured frames after warm-up.

```sh
godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --framecost=1500
```

| Revision | Mean times | Median times | Max times | Animal draw means | Vehicle draw means |
|---|---|---|---|---|---|
| Before | 5.77, 4.92, 5.78 | 4.78, 4.04, 4.95 | 41.7, 14.1, 19.2 | 0.74, 0.61, 0.78 | 0.04, 0.03, 0.04 |
| After | 5.42, 5.47, 5.16 | 4.43, 4.33, 4.18 | 29.5, 78.5, 16.0 | 0.70, 0.69, 0.67 | 0.05, 0.04, 0.04 |

The median of the three means moved from 5.77 to 5.42 ms. The overlapping ranges show no clear CPU regression on this camera and too much variation to claim a speedup. One final run peaked at 78.5 ms. Its largest logged spike involved world, engine, UI and animal drawing together. The cause is unconfirmed. Headless timing leaves GPU cost and the target PCs' frame rates unverified.

## Choices to review

- **Contact.** Use the existing near range of 70 m for awake dinosaurs on land. Farther away the unmodified clips retain their baked stride. The skeleton follows the interpolated position. No changes to navigation, speed decisions, simulation RNG, save state or native code.
- **Foot placement.** Blend stance from 63% of a walk cycle to 44% of a run. Scale the horizontal correction by the eased stride. Release it over 0.25 cycles or as the stride fades on stopping. Blend toe lift and tilt over 0.15 cycles. Limit the horizontal correction to 38% of hip height so a tight turn can slip gradually. On grades, sample a shared normal over half hip height per side (0.2–1.5 m), cap grade at 30%, drop hips by 0.9 times grade up to 12% of hip height, and limit terrain offsets to 28%. Allow up to 12% extra leg extension over the sampled clip, aiming just inside full reach (99.8%).
- **Gait.** The table records `DinoModel.GAITS`. Stride multiplies the clip distance per cycle under foot placement. Stance adds width on each side. Stance and sway are fractions of hip height. Shorter steps let the front legs reach without large stretches. The first Edmontosaurus trial still slipped 124 mm at a run. A 0.88 stride multiplier brought that below the measurement resolution.

| Species | Stride | Stance per side | Sway |
|---|---:|---:|---:|
| Tyrannosaurus | 1.00 | 0.015 | 0.023 |
| Edmontosaurus | 0.88 | 0.012 | 0.014 |
| Deinonychus | 1.01 | 0.0 | 0.012 |
| Thescelosaurus | 0.98 | 0.005 | 0.016 |
| Deinosuchus | 0.84 | 0.025 | 0.025 |
| Stegosaurus | 0.78 | 0.018 | 0.016 |
| Allosaurus | 0.99 | 0.010 | 0.018 |
| Ankylosaurus | 0.86 | 0.022 | 0.018 |
| Triceratops | 0.90 | 0.016 | 0.013 |
| Quetzalcoatlus | 0.92 | 0.008 | 0.014 |
| Brachiosaurus | 0.87 | 0.014 | 0.012 |
| Spinosaurus | 0.98 | 0.012 | 0.021 |

- **Neck and tail.** Exponential response rates per second are 5 for pace, 11 for neck, 5 for tail. Pitch responds by at most 0.055 radians. Turn lag is 0.08 times the turn rate, capped at 0.12 radians. Each tail segment receives 65% of yaw and 40% of pitch. Sleep and swimming damp the response.
- **Wheels.** Imported tires share triangles with each vehicle body. One MultiMesh per vehicle draws moving sidewalls, rims, five spokes and hubs over the fixed tires within 85 m. Radii in meters are 0.45 ranger, 0.44 maintenance, 0.48 safari, 0.47 bus, 0.42 old truck, 0.31 medical and 0.33 security. Axle offsets in `WheelSet.FIT` follow each mesh's asymmetry. Interpolate signed `Drive.traveled` in meters before rotation. Manual driving updates immediately. The molded tread and front steering angle are unchanged.
- **Test limits.** The original test used 12% of hip height horizontally. Final limits are 2% horizontally and 2.5% vertically. A separate cadence check covers both distance levels so IK cannot hide the original cap.

## Tests

- Ran the quick tier after the individual changes. Final `tools/test/run_all.sh -q` passed 17/17.
- The combined focused run passed 12/12 with `-k 'rigtest|animaltest|dinotest|walktest|titantest|securitytest|drivetest|seattest|garagetest|movetest'`. This includes all three movement speeds, gait symmetry, lag and braking at 30/60 Hz, and the 412 placement cases. After the braking change `rigtest|dinotest|animaltest` passed 3/3.
- Additional local checks at 30 and 60 Hz passed half walk, walk and run on flat ground and both grades for every species. In side projection, all 14,112 rim and spoke samples across the 28 wheels cleared the imported shells (seven radii and 72 angles per wheel). The headless renderer discards MultiMesh transforms, so the movement test checks the rotation supplied to it.
- Full `tools/test/run_all.sh` passed 115/115 before the braking fix and 115/115 again after it (3 min 23 s). The final run included the frame-rate and thread-count comparisons. No failing tests remain.

## Review fixes (2026-12-14, after Matt's "Do it")

A review found three gaps: the frame-cost run above used the overview camera, where few dinosaurs are inside 70 m; the wheels' draw calls were not counted; and the feet and hips could jump in one frame when stopping and at the 70 m switch.

- **Cost.** Posing a dinosaur with foot placement measured 42.5 µs against 17.5 µs without (36 models of all twelve species at 1.5x walk on a slope, 300 frames, cloud CPU): about 0.9 ms a frame with 36 dinosaurs inside 70 m. Foot placement is now off at Low Model detail (`Settings.models` 0, the Low preset), the setting that already decides how near a thing must be to be drawn whole. Matt approved "Surface detail"; Model detail was chosen because Surface detail is textures and bump maps. Both are off on Low.
- **The 70 m switch and lying down.** Foot placement fades in and out over `DinoModel.CONTACT_FADE` (0.4 s, `_planted`), keeping the last ground (`_floor`) while it fades out. `DinoFeet.plant` takes the fade and scales the hip drop, the ankle target and the sole tilt by it. The leg clock still switches to the baked stride at once (a change of cadence, not a jump, and `DRIFT` checks it). New `SWITCH` check in `rigtest`: walking up a 10% grade, the ground taken away halfway. Hips at most 2.5% of hip height a frame (worst now 1.2%, Deinonychus; an instant switch measured 8.8 to 9.7%), feet no faster than while walking.
- **Stopping.** The last stride now settles at half the rate it starts at (`_stride` in `DinoModel.animate`). The clips alone moved an ankle 2 to 5% of hip height a frame there, before any foot placement. `STOP` worst fell from 8.2% to 4.2% (Stegosaurus), and its limit from 12% to 6%.
- **Wheels.** `--rendercount` has a `vehicle wheels` kind. On the showcase they cost 2 to 4 draw calls and 2k to 4k triangles a shot with shadows. The overlay now casts none (the molded tires under it already do): 1 or 2 draw calls and 1k to 2k triangles a shot, against 247 to 363 for the whole picture.

Tests: quick tier and the animation tests (`rigtest|animaltest|dinotest|walktest|titantest|securitytest|drivetest|seattest|garagetest|movetest|hittest|rifletest`) pass.

## Left

- Review live in walk mode. Watch Edmontosaurus at the walk/run transition, Stegosaurus downhill, tight turns, stops, and the switch at 70 m. Check all wheels from oblique angles and while reversing. The worker had no usable display.
- Benchmark a close herd and moving vehicles on the target hardware: Medium on the mid-range laptop (60 fps), Low on the old laptop (30 fps, no foot placement there now).
- Authored activity clips, motion-captured guests, predictive crowd avoidance and vehicle recovery changes remain deferred as requested.
