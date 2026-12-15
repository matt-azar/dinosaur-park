# Living Paleoart interface icons (codex-9)
Status: open

## Done
- `ef03bc3` claimed the HUD icon work.
- `7115ac0` recorded the baseline and set up a local offscreen comparison.
- Added the 24 line icons, button state colors and badge layout. Documented the drawing grid and HUD checks.

## Measured
- Budget for all presets before changing code. No work on the tick or in the frame loop, under 0.1 ms added to mean HUD time, at most one extra quad and draw per new dock symbol (13 in a park). No world geometry changes.
- On dellpc with isolated user folders, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --preset=1 --window=dinos --framecost=1200` gave COST ui 0.55 ms (hud 0.47). Afterward COST ui was 0.54 ms (hud 0.46). Quick tests ran alongside both samples. No HUD entry in the five slowest frames of either run.
- The offscreen comparison is in `~/.cache/dinopark-agents/shots/codex-9/`. In `states-before-after.png` the old set is above the new one, scales 85%, 100%, 115% and 130% from left to right. Dock pairs show normal and pressed, small controls add disabled. The reserve leaf is shown alone below Close. The old reserve dock had text only.

## Choices made
- Codex, 2026-12-14, pending Matt's review. Keep the dock footprint and use the same line weight for the dock and small controls. Capture in software OpenGL under Xvfb. No fal spend.
- Use the window keys for the dock. Reuse the fossil for Paula. Cache each 36 px mask on first use, tint through the theme and let Button position the art. The first pass grew the dock 5 px. Narrower margins keep the existing label size and give the badge space over the corner.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- `godot --headless --path . --import` clean. Quick tier 17/17. `tools/test/run_all.sh -k 'menutest|scrolltest|hovertest|keytest|maptest' -j 4` passed 5/5 including hotkeytest. Scroll drift 0 px, zero missed hover frames.
- The local screenshot script first ran before the HUD loaded. Fixed it to wait. A grid capture overlapped the native rebuild and failed to load the library, then passed on retry.

## Left
- Finish the offscreen measurements and full suite.
- The rotating compass has a pale rim and south needle on paper. It lives in the separate, unclaimed `scripts/ui/compass_button.gd`. Painted portraits remain for later.
