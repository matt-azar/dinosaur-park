# Living Paleoart roster performance (codex-8)
Status: done

## Done
- `89b3a5d` claimed the Dinosaurs window, shared controls and notes.
- `062ee77` reproduced the timer spike and isolated the cost with temporary timers around clearing the window, building the hatchery and grouping the roster.
- `d6e40dd` updated the Dinosaurs window to keep unchanged tables and refresh readings in place. Documented the data that must trigger new controls.

## Measured
- Budget before changing code, all presets. Aim for under 5 ms per steady showcase window refresh, no extra geometry or draw calls. The inspector keeps its own timer.
- On dellpc with isolated user folders, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --select=dino --framecost=1500`. 30 living dinosaurs. COST ui 1.64 ms (hud 1.56). The five slowest frames took 86.1–92.2 ms, all on the 60-frame timer, 56.3–70.2 ms in ui.hud.
- A separate 900-frame run timed 15 refreshes after opening. Typical costs in ms were 2 clearing, 15 building the hatchery, 1.7 grouping and 37 building tables.
- Median of those 15 window updates went from 57.44 to 2.53 ms. Range 51.17–68.93 to 2.45–4.98 ms. The longer 1,500-frame run now reports COST ui 0.64 ms (hud 0.57), with the five slowest frames at 19.8–24.7 ms, none at a refresh. Background load varies. Whole-frame median 6.66 to 5.51 ms.
- Offscreen pictures with llvmpipe in Xvfb, 1440×900, fixed 15 fps, same showcase flags through `--select=dino`, plus `--mute --winscroll=N --frames=22 --screenshot=PATH`. The Dinosaurs window and inspector matched pixel for pixel at scroll 0, 700 and 99999 (bottom). Image differences confined to the world above the window. RENDER identical at each position, respectively 517 draws / 1394k triangles, 676 / 1407k, 625 / 1403k. See `~/.cache/dinopark-agents/shots/codex-8/roster-before-after.jpg`, earlier on the left.
- Same offscreen setup with `--rendercount --rcquick --preset=1`. Overview 360 draws / 1239k triangles to 361 / 1239k. Sweep 469 / 2113k to 468 / 2112k. The other four matched exactly. Exhibit 443 / 2393k, low 475 / 1859k, horizon 392 / 1117k and walk 358 / 1691k.

## Choices made
- Codex, 2026-12-14. Keep the existing update intervals. Reuse controls when the data their callbacks depend on stays the same. Compare software OpenGL in Xvfb with isolated user folders. No fal spend.
- Keep a table per exhibit and one for the hatchery. Recompute the display data every refresh and reuse each exhibit name within that refresh. Rebuild a table when the targets, actions or nest text change. Check nest dictionary identity because two equal dictionaries can require different callbacks. Rebuild all sections when their order or office navigation changes.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Clean `godot --headless --path . --import`. Quick tier passed 17/17. `tools/test/run_all.sh -k 'menutest|scrolltest|hovertest' -j 4` passed both tests with zero missed hover frames and 0 px scroll drift.
- A local cache probe (`probe.gd`, headless `--showcase`) compared updated controls with fresh ones in 16 states, including name, health, hunger, confirmation and expiry, spaying, carrying, loose animals, hatchlings, eggs, nests and switching windows. All matched. Also checked 700 px scroll retention and replacement by an equal nest dictionary.
- A temporary timing probe initially referenced a removed timing point. Corrected and reran it. The first after picture launch overlapped the test runner rebuilding the native library and could not load it. Repeated with the library in place.
- `tools/test/run_all.sh -j 4` passed 117/117 in 8 min 44 s, including `breedtest` for the hatchery, spay, nest and sale actions.

## Left
- The first opening still builds all controls (37 ms in the timed run). Section changes can incur that cost as well. The steady one-second refresh was the target.
- Both render counts finished with the existing three leaked ObjectDB instances and one resource still in use at exit. No GPU benchmark run.
