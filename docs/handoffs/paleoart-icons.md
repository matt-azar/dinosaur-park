# Living Paleoart interface icons (codex-9)
Status: done

## Done
- `ef03bc3` claimed the HUD icon work.
- `7115ac0` recorded the baseline and set up a local offscreen comparison.
- `a8fc6a7` added the 24 line icons, button state colors and badge layout. Documented the drawing grid and HUD checks.

## Measured
- Budget for all presets before changing code. No work on the tick or in the frame loop, under 0.1 ms added to mean HUD time, at most one extra quad and draw per new dock symbol (13 in a park). No world geometry changes.
- On dellpc with isolated user folders, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --framecost=1200` gave COST ui 0.55 ms (hud 0.47). Afterward COST ui was 0.54 ms (hud 0.46). Quick tests ran alongside both samples. No HUD entry in the five slowest frames of either run.
- The offscreen comparison is in `~/.cache/dinopark-agents/shots/codex-9/`. In `states-before-after.png` the old set is above the new one, scales 85%, 100%, 115% and 130% from left to right. Dock pairs show normal and pressed, small controls add disabled. The reserve leaf is shown alone below Close. The old reserve dock had text only.

- `dock-before-after.png` and `controls-before-after.png` follow the same order. Xvfb, llvmpipe, 1440×900, fixed 15 fps, `--demo --preset=1 --window=research --speed=2`. Local `probe.gd` held Manager disabled and Park hovered with 3 and 12 on Dinosaurs and Paleontology (12 displays as 9). All four sizes kept the 134×430 logical dock and 8 px window gap. Each view gained three draws and lost 234 primitives with that window open.
- Same renderer and size, `--rendercount --rcquick --preset=1`. Draws / thousands of triangles before and after. The counter reported some drift, up to five draws, so small differences are within noise.

| View | Before | After |
|---|---|---|
| Overview | 359 / 1238 | 355 / 1238 |
| Exhibit | 443 / 2393 | 439 / 2392 |
| Sweep | 468 / 2112 | 464 / 2111 |
| Low camera | 475 / 1859 | 471 / 1858 |
| Horizon | 392 / 1117 | 388 / 1117 |
| Walk | 358 / 1691 | 341 / 1690 |

## Choices made
- Codex, 2026-12-14, pending Matt's review. Keep the dock footprint and use the same line weight for the dock and small controls. Capture in software OpenGL under Xvfb. No fal spend.
- Use the window keys for the dock. Reuse the fossil for Paula. Cache each 36 px mask on first use, tint through the theme and let Button position the art. The first pass grew the dock 5 px. Narrower margins keep the existing label size and give the badge space over the corner.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- `godot --headless --path . --import` clean. Quick tier 17/17. `tools/test/run_all.sh -k 'menutest|scrolltest|hovertest|keytest|maptest' -j 4` passed 5/5 including hotkeytest. Scroll drift 0 px, zero missed hover frames.
- The local screenshot script first ran before the HUD loaded. Fixed it to wait. A grid capture overlapped the native rebuild and failed to load the library, then passed on retry. An interrupted render count was rerun separately through all six views.
- Full suite `tools/test/run_all.sh -j 4` passed 117/117 in 9 min 58 s.

## Left
- Both completed render counts reported the existing three leaked ObjectDB instances and one resource in use on exit. No GPU benchmark.
- The rotating compass has a pale rim and south needle on paper. It lives in the separate, unclaimed `scripts/ui/compass_button.gd`. Queued the compass and minimap together for codex-10. Painted portraits remain for later.
