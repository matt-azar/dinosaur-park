# Living Paleoart roster performance (codex-8)
Status: open

## Done
- `89b3a5d` claimed the Dinosaurs window, shared controls and notes.
- Reproduced the timer spike and isolated the cost with temporary timers around clearing the window, building the hatchery and grouping the roster.

## Measured
- Budget before changing code, all presets. Aim for under 5 ms per steady showcase window refresh, no extra geometry or draw calls. The inspector keeps its own timer.
- On dellpc with isolated user folders, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --select=dino --framecost=1500`. 30 living dinosaurs. COST ui 1.64 ms (hud 1.56). The five slowest frames took 86.1–92.2 ms, all on the 60-frame timer, 56.3–70.2 ms in ui.hud.
- A separate 900-frame run timed 15 refreshes after opening. Typical costs in ms were 2 clearing, 15 building the hatchery, 1.7 grouping and 37 building tables.

## Choices made
- Codex, 2026-12-14. Keep the existing update intervals. Reuse controls when the data their callbacks depend on stays the same. Compare software OpenGL in Xvfb with isolated user folders. No fal spend.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left
- Implement, compare and test the refresh.
