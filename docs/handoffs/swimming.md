# Swimming, field views and the ocean boundary
Status: open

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

## Left

Verify the final Linux archive, optimized suite and independent review.
