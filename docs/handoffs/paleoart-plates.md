# Living Paleoart museum plates (codex-7)
Status: open

## Done
- `afcdfff` claimed the shared theme, panels, type and notes.
- Font stage brings in the unmodified variable fonts and each project's OFL.

## Measured
- Budget before styling, all presets. No new processing per frame, under 0.1 ms added mean HUD logic, no 3D passes or geometry, at most 30 extra canvas draws and 5k triangles for an open window. Existing controls draw flat fills and rules. Check the window with RENDER as well as the six render counts.
- Baseline under load, Medium showcase, 1,000 guests with Dinosaurs open and an animal selected. Headless `--fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --select=dino --framecost=1500` reported COST ui 1.68 ms (hud 1.59). A refresh already spiked to 73.7 ms of HUD time. Headless wall times vary with concurrent jobs.

## Choices made
- Codex, 2026-12-14. Use the mock-up families. Source Sans 3 upright and Fraunces Italic from Google Fonts, in `ofl/sourcesans3` and `ofl/fraunces` respectively. Preserve upstream font and license contents. No fal calls.
- Software OpenGL only in Xvfb. Use isolated user folders and store the pictures in `~/.cache/dinopark-agents/shots/codex-7/`.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Both fonts imported with `godot --headless --path . --import`.
- Font import also passed the quick tier, 17/17. In Godot at size 15, five copies of each digit measured 38 px across for every digit.

## Left
- Apply the theme, compare the pictures and costs and run the UI and full tests.
- Include both OFL notices in distributed builds. The export presets have no filter for license text. Packaging is outside this assignment.
