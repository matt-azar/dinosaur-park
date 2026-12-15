# Living Paleoart compass and minimap (codex-10)
Status: done

## Done
- `712f3dd` claimed the compass and minimap.
- `44a4cc5` recorded the baseline with eight headings, four UI sizes, both map sizes and five overlays.
- `c70638f` restyled the compass and map, kept the original cell priority, legends, controls and refresh cadence, and documented the palette and checks.

## Measured
- Budget on every preset, before editing scripts. Keep the existing texture and row limits. Allow 0.1 ms extra per frame for the map, up to four extra canvas draws and 300 triangles for the dial and camera together. No new world geometry or tick work.
- Local files on dellpc in `~/.cache/dinopark-agents/shots/codex-10/`. The `run` script uses isolated user folders, headless timing and offscreen software OpenGL at 1440×900 for pictures and draw counts.
- `compass.png` shows the original in the top two rows and the new dial below, north through northwest in 45° steps. Each row goes from 85% to 130% UI scale. `overlays.png` and `large.png` show before above after. The local `probe.gd` used the showcase, 1,000 guests, Medium, fixed 15 fps. Matched overlays drew 33 guest blocks, 4 sample needs, 318 viewing cells, 28 priced buildings and 8 staff circles both times.
- The first pass added seven draws. Dropping extra antialiasing on the paper fill, pivot and dark backing of the camera fan brought that to three draws and 62–184 primitives across all eight captures. The rim and cream fan line keep their smooth edges.
- `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --map=guests --framecost=1200` gave COST ui 0.54 → 0.43 ms. The five slowest frames had no UI entry. Local `timing.gd` timed 21 passes of six-row slices over the 192-cell showcase. Median 45.56 → 32.53 ms per pass (1.42 → 1.02 ms per six rows). Other machine load varied. The first revision with the same row code measured 36.78 ms.
- `--rendercount --rcquick --preset=1` on llvmpipe. Draws and thousands of triangles below. The counter saw drift of up to two draws on overview and exhibit.

| View | Before | After |
|---|---|---|
| Overview | 355 / 1237 | 358 / 1238 |
| Exhibit | 439 / 2392 | 442 / 2392 |
| Sweep | 464 / 2111 | 467 / 2111 |
| Low camera | 471 / 1858 | 474 / 1858 |
| Horizon | 388 / 1117 | 391 / 1117 |
| Walk | 341 / 1690 | 344 / 1690 |

## Choices made
- Codex, 2026-12-14, pending Matt's review. Keep the legend hues, use the world swatches for the terrain and give the compass its own paper face so the pressed button stays legible. No fal spend.
- Make the tail shorter than the north point so direction also reads by shape. Keep overlay colors brighter than world colors. The first sheet showed green path cells blending into the ground, so the final pass strengthened green and increased the ink wash over terrain from 28% to 37% with overlays active.

## Tests
- Ran `tools/setup.sh` after pulling the native changes.
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. The initial offscreen probe captured an empty crowd. A direct reference to ParkSim in the external script compiled before the autoloads and crashed Godot. Loading it after startup and waiting for guests gave 33 crowd blocks and four sample need marks.
- `godot --headless --path . --import` clean. `tools/test/run_all.sh -k 'maptest|measuretest|menutest|keytest' -j 4` passed 5/5 including hotkeytest.
- Local `controls.gd` passed pointer-centered zoom in and out, click and drag positioning and a held compass press (`after/pressed.png`).
- Final `tools/test/run_all.sh -q -j 4` passed 17/17. Full suite `tools/test/run_all.sh -j 4` passed 117/117 in 8 min 40 s at `c70638f`, before the runner change in `222896b`.

## Left
- Both render counts finished with the existing three ObjectDB leaks and one resource still in use on exit. No real GPU benchmark or mjapc run.
