# Living Paleoart interface icons (codex-9)
Status: open

## Done
- `ef03bc3` claimed the HUD icon work.
- Recorded the baseline and set up a local offscreen comparison.

## Measured
- Budget for all presets before changing code. No work on the tick or in the frame loop, under 0.1 ms added to mean HUD time, at most one extra quad and draw per new dock symbol (13 in a park). No world geometry changes.
- On dellpc with isolated user folders, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --framecost=1200` gave COST ui 0.55 ms (hud 0.47). Quick tests were running too.

## Choices made
- Codex, 2026-12-14, pending Matt's review. Keep the dock footprint and use the same line weight for the dock and small controls. Capture in software OpenGL under Xvfb. No fal spend.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.

## Left
- Draw the icons, compare all four scales and states, check costs and run the tests.
