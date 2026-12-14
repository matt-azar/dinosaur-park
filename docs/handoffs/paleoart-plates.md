# Living Paleoart museum plates (codex-7)
Status: open

## Done
- `afcdfff` claimed the shared theme, panels, type and notes.
- `d7754b8` brings in the unmodified variable fonts and each project's OFL.

- Theme stage adds the shared plate style, type and button variations, ink colors, distinct meter tracks, chart and inspector changes, and room for the dock on shorter screens.

## Measured
- Budget before styling, all presets. No new processing per frame, under 0.1 ms added mean HUD logic, no 3D passes or geometry, at most 30 extra canvas draws and 5k triangles for an open window. Existing controls draw flat fills and rules. Check the window with RENDER as well as the six render counts.
- Baseline under load, Medium showcase, 1,000 guests with Dinosaurs open and an animal selected. Headless `--fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --select=dino --framecost=1500` reported COST ui 1.68 ms (hud 1.59). A refresh already spiked to 73.7 ms of HUD time. Headless wall times vary with concurrent jobs.

- Calculated sRGB contrast of ink on paper 12.57 to 1. Teal button text on paper and the inverse 8.04, hover 6.87 and disabled 6.27 to 1.
- The first rounded outlines added 10k triangles in the menu. Two segments per corner brought the menu from 336 draws and 825k triangles before styling to 335 and 823k. Dinosaurs went from 411 and 833k to 410 and 828k.

## Choices made
- Codex, 2026-12-14. Use the mock-up families. Source Sans 3 upright and Fraunces Italic from Google Fonts, in `ofl/sourcesans3` and `ofl/fraunces` respectively. Preserve upstream font and license contents. No fal calls.
- Software OpenGL only in Xvfb. Use isolated user folders and store the pictures in `~/.cache/dinopark-agents/shots/codex-7/`.

- Use 500 weight body and 600 italic titles. Use flat paper with two one-pixel rules, outline secondary actions, fill selected toggles and primary actions. Separate meter lettering from the moving fill and use the same danger, warning and good bands across panels. No change to simulation thresholds.
- Tighten the dock vertically and keep its top at least 64 logical pixels below the top edge. Larger previously put the dock at y=26 on a 900 px display. Keep the Esc menu at its existing independent size.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Both fonts imported with `godot --headless --path . --import`.
- Font import also passed the quick tier, 17/17. In Godot at size 15, five copies of each digit measured 38 px across for every digit.

- Theme import clean. Quick tier 17/17 and `tools/test/run_all.sh -k "menutest|scrolltest" -j 4` 2/2. HOVERTEST had zero missed frames in all three parts and SCROLLTEST moved 0 px.
- Local cache probes `layout.gd` and `short.gd` loaded the demo headlessly, selected an animal, opened all 13 dock windows and seven Esc tabs at each of 0.85, 1, 1.15 and 1.3. No scroll body exceeded its viewport width at 1440×900 or 1280×720. The dock now starts at y=64 on Larger at both resolutions.

## Left
- Complete the camera and cost comparison and run the full suite.
- Include both OFL notices in distributed builds. The export presets have no filter for license text. Packaging is outside this assignment.
