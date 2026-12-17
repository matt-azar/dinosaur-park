# Swimming, field views and the ocean boundary
Status: done

## Done

Dinosaur Park 0.4.0-beta.1 on dev at 05c486dd. Compared with Godot 0.3.1 at 0ac406c5 on shipping/godot, including the survival HUD, feedback colors, animal controls, water habitat, stock shader and dinosaur poses.

- 335b69ce keeps ammunition counts visible with a timer under the slot. Removed permanent instruction strips and redundant shot and cycle messages in missions and reserve survival.
- ed930f31 puts the live park rating and trend in one Feedback button. Released the remaining HUD files for item-127.
- 6692cd78 blends the swimmer into the water, propagates a wave along the tail, tucks the feet on recovery and draws short crests on the surface. The playable pig raises its snout and paddles. Model targets and drawing use the same dinosaur rig.
- d9f14607 covers the edge where the visible seabed extended past the last water tile in an oblique view.
- 05c486dd exercises the fallback tail motion and updates the game guide.

## Measured

- On the GTX 1660 Ti at 1564 by 1024, the pale strip crossed the sea on all four sides and made a sharp V at the southeast corner. The strip disappeared in all five matched views. The north view faces the entrance, at High, target 192, 1.5, 27 with distance 136, yaw 3.14 and pitch 0.28. The corner used Ultra, the east view Low and the others High. Static geometry increased by eight triangles.
- Two river hunters in Showcase Park at 958 and 2,845 ticks from the opening provide paired side and overhead views. Over four simulated seconds at 120 Hz the last tail joint moved about 0.38 m sideways at rest and 1.6 m at cruise. The first crocodilian stroke broke the surface at the wrists. The revised front shins stayed at least 9 cm under the surface in the 32-frame mesh probe. The source model checks include 484 land gait cases.
- Last Patrol at tick 41 had two simultaneous reload labels. Both disappeared, leaving the four rounds and reserve supply visible with a narrow progress bar. The first-person reserve and dart cycle had the same problem. The playable pig and rex no longer show key lists.
- After 64,000 ticks of Showcase Park, 2,071 departures produced nine daily ratings from 2.595 to 4.334. The current 4.6 appeared beside the amber dip and green recovery. Checked 40 layout combinations at 900 to 1,690 logical points with guests, a medal and optional FPS.

- Across 1,120 pixels of the southern sea, the adjacent row means at the exposed edge differed by 34.13 gray levels before and 0.21 after, out of 255. See seam.log. The camera looking at the entrance is north in the capture list.
- With the park paused at tick 90,226, median draw times in the paired entrance captures were 12.65 ms before and 12.8 ms after on High, 15.5 ms before and 15.65 ms after on Ultra. These are medians of four 45-frame means for each setting, waiting for the GPU every frame. A separate 30-frame run under load gave 17.3 to 18.7 ms on High and 21.2 to 21.5 ms on Ultra. Compilation was running concurrently. Use `--shot-list` with frames/repeat.json, `--size 1564x1024 --hud --threads 4 --frames 45`. These isolated views do not measure live gameplay. See frames.log and paired.log.

## Choices made

- The return route clears the fishing bank. Use activity and depth for swimming, with land animals continuing to wade until deeper water. Preserve saved pose layout, navigation and the simulation clock. Shooting can now hit the moving silhouette at a different location.
- Keep the compass, objectives, threats, hit markers, vitals and nearby interactions. Look in Controls for key lists and the inventory for supplies.
- Use up to 13 closed days and the live score. A missing day leaves a gap, a rated day with zero stars is red. Darker inks use the same thresholds as Feedback.
- Draw opaque water before the sky outside the playable grid. This uses the same world coordinates and four-meter water depth as the ocean and adds no new draw call.

## Tests

Evidence is under `~/.cache/dinopark-agents/shots/item-126` in the parent profile. Run the commands in the isolated development profile.

- `zig build test -j2 --summary all` passed 627 tests. See debug2.log. The initial integrated test build caught a stale dry call in the fallback profile test. Both the dry and swimming cases now run.
- `zig test -fno-llvm --dep content --dep park -Mroot=src/model_test.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter 'dinosaur rigs' --test-filter 'swimmers'` passed 13 checks. See swimrig/measurements.md and verify2.log.
- See fieldcases/cases.md and fieldhud/cases.md for the scenario setup, 17 repeatable save fixtures and HUD checks. Use `bash fieldcases/capture.sh /absolute/path/to/Play check cull-reload reserve-first-reload stray-darts pig rex drink` from the evidence directory with a fresh output name.
- See compare.jpg, old/ocean, checkgate/ocean and second/ocean. Run `--shot-list` on Showcase with old/sea.json, `--hud --size 1564x1024 --threads 4 --mute`. The graph appears in second/ocean from the same camera with fieldcases/ratings.save.
- `tools/web.sh check DinosaurPark-web.zip --play` passed in Chromium with Vulkan, including a quick save, reload, Continue and backup.

- `tests/run_all.sh` passed all 627 game tests, seven additional checks and the engine scenarios with ENGINE PASS. The packaged Linux and web builds contain the gameplay changes through d9f14607. The last commit 05c486dd changed tests and documents only.
- `tools/desktop.sh check DinosaurPark-linux.zip` passed. The installed Linux game captured 18 matching simulation ticks from two angles per hunter, and 16 frames of the playable pig. The directional wake and lowered crocodilian forelimbs are visible in current/crocodile and the settled sail in current/sail. The live graph fit at both 960 by 600 and 1,564 by 1,024.
- A second Chromium pass on the package created a manual slot and verified both cancellation and a confirmed overwrite. The initial probe attempted to read the old page during a reload. The rerun waited for the new page loader before checking both stored generations. See manual-browser2.log.
- Codex@dellpc-field-review independently checked 05c486dd, including shot timing, landing, evidence from the rigs, field commands, rating and ocean coverage. No outstanding findings. Checked the final close-ups after review.

- The installed package passed `--ui-test` at 1280 by 720 with 52 steps and `--challenge-test` with all six exercises and five missions. `--edit-test` and `--build-test` passed. Operations and Terrain matched over 299,520 pixels. The 16-frame shoreline replay used the original pre-recovery Showcase save. All five interactive comparisons passed frame and link checks.

## Left

Windows and macOS were not tested. The bank search still needs a connected way out. Long tails and necks can overlap in crowded groups.
