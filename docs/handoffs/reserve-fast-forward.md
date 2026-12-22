# Fast forward days in reserves

Status: open

Matt, 2026-12-22: "In reserve mode, from the reserve tab, give the player the ability to fast forward a specified number of days (run the sim headless for the specificied duration)". Item-239.

## Done

- The Reserve window has a day picker (1 to 100) and **Fast forward** on both tabs (`skipRow` in `src/presentation/reserve.zig`).
- `src/presentation/fast_forward.zig` runs the ordinary `Simulation.step` in slices of 80 ms a frame. `Scene.advance` and `Scene.draw` hand over to it while `Scene.skip` is set, so all three hosts share it. The loading screen shows the day, the animals and **Stop here** (also Esc).
- The run ends with a notice of the days passed, births and deaths. Notices from the skipped days stay in the notices window and do not flood the screen.

## Measured

Island 12345, 256 cells, ReleaseSafe `park run` in a 4-core cloud container: one day (10,800 ticks) took 1.4 s with the normal stock (91 dinosaurs) and 20 s with a full island (1,060 dinosaurs, 381 goats and pigs). In the game add about a fifth for drawing the progress screen (estimated, not measured).

## Choices made

Not yet confirmed by Matt.

- Reserves only. Survival and missions are left out because the player is on the island. On foot or as a played animal the button is disabled.
- A day is a full day and night, so the clock shows the same hour afterward.
- The park autosaves before the run, if autosave is on, and not during it. That autosave is the way back until the next day ends.

## Tests

- `tests/unit.py "fast forward"`: 40 s of park time across midnight, skipped and played, give identical checkpoints apart from the rifle's sway, which follows real seconds.
- `tests/changed.py` (283 unit tests), `zig build test-uidiff` (diff=0) and `tests/run_all.sh -q` all passed.
- Looked at in the Godot frontend with software rendering at 1280x720: 3 days, then a run stopped partway. Not checked: the SDL3 viewer, the browser build, a GPU.

## Left

Matt's try in the game.
