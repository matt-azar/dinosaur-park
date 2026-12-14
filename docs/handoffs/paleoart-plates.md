# Living Paleoart museum plates (codex-7)
Status: done

## Done
- `afcdfff` claimed the shared theme, panels, type and notes.
- `d7754b8` brings in the unmodified variable fonts and each project's OFL.
- `97d9e2c` adds the shared plate style, type and button variations, ink colors, distinct meter tracks, chart and inspector changes, and room for the dock on shorter screens.
- `39e3a90` keeps transient notices off panel text, scrolls the inspector above the normal map and clears the corner controls at Larger.

## Measured
- Budget before styling, all presets. No new processing per frame, under 0.1 ms added mean HUD logic, no 3D passes or geometry, at most 30 extra canvas draws and 5k triangles for an open window. Existing controls draw flat fills and rules. Check the window with RENDER as well as the six render counts.
- Baseline under load, Medium showcase, 1,000 guests with Dinosaurs open and an animal selected. Headless `--fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --select=dino --framecost=1500` reported COST ui 1.68 ms (hud 1.59). A refresh already spiked to 73.7 ms of HUD time. Headless wall times vary with concurrent jobs.
- First after run under different load was 2.54 ms HUD with the whole frame's median up from 6.94 to 12.08 ms. Repeated the command above in alternating order A B B A A B with A from `git archive 97d9e2c^` using the same assets, import cache and binary. HUD A 1.56, 1.61, 1.51 ms and B 1.64, 1.52, 1.54 ms. Median 1.56 to 1.54 ms, within variation. Total COST ui median 1.65 to 1.62 ms.
- Calculated sRGB contrast of ink on paper 12.57 to 1. Teal button text on paper and the inverse 8.04, hover 6.87 and disabled 6.27 to 1.
- The first rounded outlines added 10k triangles in the menu. Two segments per corner brought the menu from 336 draws and 825k triangles before styling to 335 and 823k. Dinosaurs went from 411 and 833k to 410 and 828k.
- Inspector 367/828k to 353/822k, Manager 354/774k to 354/770k, Controls 383/830k to 380/826k. Same 1440×900 Medium demo with `--fixed-fps 15 -- --mute --preset=1 --demo --frames=12 --screenshot=PATH` plus the flags in `docs/concepts/advisers-ui.md`.
- Xvfb llvmpipe `--rendercount --rcquick --preset=1` at that resolution and fixed rate, HUD visible. Draws and triangles from the all lines. Overview 354/1241k to 352/1236k, exhibit 438/2396k to 437/2392k, sweep 463/2115k to 464/2113k, low 470/1862k to 470/1859k, horizon 387/1120k to 387/1117k, walk 351/1693k to 351/1691k. Minor scene drift on overview. No GPU benchmark.

- Final layout on `39e3a90` compared to that same revision with only `scripts/ui` from before the theme. Same six alternating headless runs, ui.hud A 1.66, 1.91, 2.20 ms and B 1.64, 1.62, 2.34 ms. Load rose substantially as the runs went on. No consistent increase or reliable speedup. Final render count (`final/render.log`) in the same order 354/1238k, 438/2393k, 464/2113k, 470/1859k, 387/1117k and 353/1691k.

## Choices made
- Codex, 2026-12-14. Use the mock-up families. Source Sans 3 upright and Fraunces Italic from Google Fonts, in `ofl/sourcesans3` and `ofl/fraunces` respectively. Preserve upstream font and license contents. No fal calls. Running total stays $19.30.
- Software OpenGL only in Xvfb. Use isolated user folders and store the pictures in `~/.cache/dinopark-agents/shots/codex-7/`.
- Use 500 weight body and 600 italic titles. Use flat paper with two one-pixel rules, outline secondary actions, fill selected toggles and primary actions. Separate meter lettering from the moving fill and use the same danger, warning and good bands across panels. No change to simulation thresholds.
- Tighten the dock vertically and keep its top at least 64 logical pixels below the top edge. Larger previously put the dock at y=26 on a 900 px display. Keep the Esc menu at its existing independent size.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Both fonts imported with `godot --headless --path . --import`.
- Font import also passed the quick tier, 17/17. In Godot at size 15, five copies of each digit measured 38 px across for every digit.
- Theme import clean. Quick tier 17/17 and `tools/test/run_all.sh -k "menutest|scrolltest" -j 4` 2/2. HOVERTEST had zero missed frames in all three parts and SCROLLTEST moved 0 px.
- Local cache probes `layout.gd` and `short.gd` loaded the demo headlessly, selected an animal, opened all 13 dock windows and seven Esc tabs at each of 0.85, 1, 1.15 and 1.3. No scroll body exceeded its viewport width at 1440×900 or 1280×720. The dock now starts at y=64 on Larger at both resolutions.
- Contact sheets `plates-before-after.jpg` (Game, Controls, Dinosaurs, Manager, dinosaur inspector), `cameras-before-after.jpg` and `golden-before-after.jpg` (the five `tools/store/art_direction.json` cameras at 10:48 and 19:36). Left is before. Medium, 0.3 s settling and four frames a view. The earlier morning set also shows an achievement toast because the isolated profile was new. The golden-hour pair shares the same earned state.
- First full suite on `97d9e2c` passed 117/117 with four workers in 11 min 42 s. An additional 1280×720 visual check found overlaps even though scroll widths fit. After fitting, `scales-before.jpg` and `scales.jpg` show all four sizes, Manager, inspector and Paleontology left to right. `larger-before-after.jpg` compares the largest setting with the original HUD, earlier above.
- Final layout import clean. The quick run was interrupted after the last test printed, then passed 17/17 on repeat. Targeted menu and scroll with hover passed 2/2.

- Final layout `39e3a90` passed `tools/test/run_all.sh -j 4` 117/117 in 11 min 44 s. No missed hover frames or scroll drift.

## Left
- Very crowded displays can still hide temporary notices behind panels. They remain in Notifications. The enlarged map can reach behind the inspector, which keeps a minimum of 110 logical pixels of scroll space.
- The Dinosaurs window still spikes every second on the showcase. For example, at frame 1140 the third comparison runs spent 57.5 ms before and 68.1 ms after in ui.hud. Queued as codex-8. Icons and portraits remain separate art work.
- Both render counts ended with the existing warning about three leaked ObjectDB instances and one resource in use. See `after/render.log` and `final/render.log` for completed counts. GPU rates await permission for benchmarks.
- Include both OFL notices in distributed builds. The export presets have no filter for license text. Packaging is outside this assignment.
