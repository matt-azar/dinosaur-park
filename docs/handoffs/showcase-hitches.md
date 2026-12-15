# Showcase hitches (grok-11)
Status: open

## Done

- 89cff6e claimed the showcase hitches.
- The livestock tick is Quetzalcoatlus #18 taking off for the first time. Its saved bed is 64 m away, past `Flight.FLY_FROM` (50 m), so the tick after it decides to rest calls `Flight._show`, which loaded `pterosaur_flight.res` and added the mesh. That is inside `Dinosaur.Herd.sim_tick`. The herd is registered from `livestock.gd`, so the cost line names it `[livestock (inner) tick]`. The old showcase has no quetzal, so the tick is not there. Headless skips `_show`, which is why a headless benchmark never printed it.
- The glide mesh is now built in `BuildTool.spawn_dino` (`Flight.prepare`), and one speck of it is drawn under the loading screen (`ShaderWarm`, Low included) and again on the frame a benchmark applies its preset, so the shader compiles before the shots are measured.
- `tools/setup.sh` accepts any Godot 4.7 patch (`4.7.stable` and `4.7.2.stable`) and, when `~/.local/bin/godot` is already a good 4.7, puts that directory first on `PATH`.

## Measured

dellpc, GTX 1660 Ti, Low, window 932×1005, UI scale 1.0. Own folders `~/.cache/dinopark-agents/grok-11`. `./play --benchmark=0` twice before the fix (shader cache cold, then warm). Reports:

- `.../benchmarks/2026-12-15T00-45-34.txt` (cold)
- `.../benchmarks/2026-12-15T00-47-36.txt` (warm)

The herd tick, from the run logs, both times one animal:

- cold: `HERD tick 26498 us at sim 702 day 0.396`, `25552 quet#18 Returning to its resting spot`, cost `spike 36.1 ms frame 6981 (animals.animals tick 26.6, [livestock (inner) tick] 26.6, engine 4.4)`
- warm: `HERD tick 20395 us at sim 408 day 0.355`, `19637 quet#18`, cost `spike 41.4 ms frame 3914 (animals tick 20.5, [livestock (inner) tick] 20.5, engine 13.5)`

The state name stays "Returning to its resting spot" while it is airborne: `state_name` only says "Flying" when `foray` is set. A forced route to that bed, same machine, is 37 cells, 132 expanded, 25 µs search and 52 µs to build the waypoints. The path is not the cost. The bed route is the reason it flies, and the first flight loads the mesh.

Tick 1 of a loaded showcase is a separate 12–17 ms herd tick, several animals "Wading to the bank" at about 1–2 ms each (`WaterHabitat.survey`). It is before `cost_reset`, and the old park's waders do the same kind of work. It is not the 45 ms tick.

Exhibit and sweep on this GPU do not hold a stable 105–180 ms engine frame. Cold maxes: exhibit 21.2 ms, sweep 19.1. Warm: exhibit 30.3, sweep 19.2. Each run also has one engine frame near a second (cold 910.9 ms in the low shot at 5.36 s, warm 1144.9 ms in the horizon shot at 10.50 s). It moves, so it is not the assigned hitch. The flight shader is the engine cost that sits on the takeoff (4–14 ms here, in the same spike). On the Intel UHD that compile is the likely 105–180 ms frame, landing in whichever shot the takeoff falls in. It is drawn once before measuring now.

After the fix: not run yet.

## Choices made

- Accept any 4.7.x whose version string is `4.7.stable` or `4.7.<n>.stable`, and prefer `~/.local/bin/godot` when that binary already passes. A machine whose only Godot is Arch's 4.7.2 uses it and does not download the official build. A machine that already has setup's install uses that one even if `/usr/bin` comes first.
- The glide is created for every flyer at spawn, including one the player releases during play. That frame does the work the first takeoff used to do. Headless tests still create no mesh.
- The compile draws a 1 mm speck 12 m in front of the camera for one frame (under the loading screen, and again when a benchmark changes preset). Not a second mesh and not a change to flight.

## Tests

- `godot --headless --path . --import` (no script errors).
- `TMPDIR=~/.cache/dinopark-agents/tmp/grok-11 tools/test/run_all.sh -q`: 17 of 17 passed.
- Version check, not the whole of setup: `4.7.stable`, `4.7.2.stable` and `4.7.10.stable` pass; `4.6.stable`, `4.8.0.stable`, `4.70.stable`, `4.7.2` and `4.7` fail.

## Left

- The after benchmark on dellpc, same window, then the locked full suite.
- mjapc's Low numbers stay Matt's.
- The moving ~1 s engine frame was not fixed. It is not in the same shot twice.
- Tick 1's wading surveys were left. They are not the hitch that is new with this showcase.
