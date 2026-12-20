# Console diagnostics (item-172)

Status: done (Claude@cloud-diag, 2026-12-20)

Matt (2026-12-20 01:31 UTC): the 0.5.0 (Godot frontend) console no longer gives useful diagnostic info. The SDL viewer's `[frames]` and notice lines were gone, failed commands said only a number and an error name, and a `PARK ...` line repeated on every terrain edit.

## What the console prints now (Godot frontend, `./play`)

- At start: `[system]` (game, Godot, OS, CPU and threads, RAM, simulation threads) and `[graphics]` (adapter, driver, renderer, window and screen, refresh, vsync, fps cap, preset and view). `[graphics]` prints again when the preset, the view (map, foot, drive, ...) or the window size changes.
- `PARK ...` once per park with `built_ms`, then `[loaded]` and `[loading]` (cells, frames, ms, the longest stage).
- Every 10 s in a park (the first after 3 s): `[frames]` (fps, average, 1% low, longest, hitches by cause, tick, speed, guests, dinosaurs) and `[cost]` (main-thread ms split into simulation with ticks a second, Zig drawing, input, park mesh rebuilds and each part of feeding Godot; Godot's render CPU, the GPU when the driver gives a timer, the unexplained wait; what bounds the frame; Godot draws and triangles, Zig draws and instances; memory and video memory).
- `[hitch]` when a frame takes over 50 ms and 2.5 times the running average: its slowest parts in ms, ticks stepped and whether the park mesh was rebuilt. One line per cause every 10 s, the rest counted in `[frames]`.
- `[rebuild]` the first static park mesh rebuild after an edit with its ms, then a count and the longest every 10 s (this replaced the repeating `PARK` lines).
- The park's notices as `[info]`, `[warning]`, `[good]` ..., survival and owner events, `[herd]` (the longest wait at a fence).
- `[refused] <command> <request> by <animal>: <reason>` for a command the simulation refused, for example `[refused] animal interact by Tyrannosaurus #3: AnimalBusy`. AnimalBusy is the played animal's attack key pressed while it is still busy (item-167's strike), NoFoodOrWater its eat or drink key with nothing in reach.
- Where the camera is (Matt, 2026-12-20), at the end of `[frames]`, `[hitch]` and `[stall]`: `camera map view at 312.4, 58.0, 240.1 m (cell 156, 120) facing 045 NE, 38° down`: the view (map, foot, drive, ..., `, first person` when it is), the eye in meters and cells, the compass heading (north is +Z, east is -X, as the measure tool) and the tilt. In the map view `[frames]` adds the orbit as `--camera X,Y,Z,D,YAW,PITCH`: `./play --showcase --camera ...` (or the same save) opens that view again, fixed. The orbit comes from `camera_report()` in `src/godot.zig`; the eye and heading from Godot's camera, so every mode has them.
- Any identical line within 10 s is printed once and then summed up: `... (repeated 11 more times, last at tick 86415)`.
- `PARK_CONSOLE=0` turns all of it off.

## Done

- `godot/scripts/diagnostics.gd` (new, 28b34112): the frame figures. `host.gd` creates it after boot and marks laps in `_render_current` and `_step` (`_lap`).
- `src/godot.zig`: times input, simulation and drawing a frame; `frame_report()` and `frame_label()` for the script; turns the Zig console on.
- `src/presentation/dev_console.zig`: collapsing, `refused`, `parkBuilt`, `periodic` (the SDL viewer's `frame` calls it too).
- `src/game/simulation/events.zig` and `command.zig`: a ring of the last eight refused commands' kinds (`Stream.refusals`), not saved and never read by the simulation. `command_test.zig` checks it.
- `src/view.zig`: `load` and `observe` print through the console (small edits inside item-142's paths, rule 13).

## Measured

Cloud container, software rendering (llvmpipe), Showcase, Medium, 1280x720: `[frames]` 1.8 to 2.9 fps, `[cost]` main thread 12 to 19 ms (simulation 3, Zig drawing 6, feeding Godot 3.5), render CPU and GPU 330 to 540 ms. The GPU timer works on Mesa there. Nothing measured on `mjapc` or `dellpc` yet.

## Tests

`zig build test`, `zig build godot`, then `tools/godot.sh --xvfb --showcase --mute` and read the console. `cd godot && godot --headless --path . --check-only --script res://scripts/diagnostics.gd`.

## Left

- On Intel GL the render CPU figure may include waiting on the driver. Check the `[cost]` bound label against a real `mjapc` run.
- The SDL viewer keeps its own `[frames]` line (unchanged).
