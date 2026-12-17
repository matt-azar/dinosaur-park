# Showcase Park shoreline and park controls
Status: done

## Done

Dinosaur Park v0.4.0-beta.1+geac98a89 on dev. Compared with Godot 0.3.1 on shipping/godot at 0ac406c5, including water_habitat.gd, interior_guests.gd, camera_rig.gd, menu.gd and save_system.gd.

- dc1018a2 preserves the view across terrain, construction and inspection. Changes to the ground under the focus still adjust its height.
- 7472c257 adds a separate confirmation for manual overwrite and keeps a verified backup with the old park identity. e2313f97 releases the save store to item-125.
- bf796c8c matches indoor strides to the walking speed and blends the turn and seat transition.
- 8a45ef6b restores an exit search over connected water, shares collision checks with normal swims, and saves the way through a turn.
- eac98a89 prefers paths clear of nearby swimmers, including after loading a park with several animals already crowded against the same fence. Integrated with item-125 at d635a751.

## Measured

- The previous development Showcase save held animals 9, 10 and 28 in exactly the same positions for 3,200 ticks. From the same save the two Spinosaurus came ashore after 107 and 63 ticks and the Deinosuchus at tick 105. Animal 28 also got out at tick 93 from the prior packaged park. In three traces of 7,200 ticks each, including a freshly generated park, the longest stationary return was two ticks. No body crossed a fence during a return. The 26 other projected overlaps were a flying Quetzalcoatlus. Animals 9 and 10 stayed at least 6.10 m apart over the first 135 ticks, up from 1.82 m on the initial fix.
- In a controlled lobby sequence a 1.2 m/s adult covered 3.04 m over the same 20 frames. Cadence changed from 58.7 to 112.4 steps per minute. The swing fell from 0.75 to 0.364 radians, below the run blend. The restaurant sequence included a seated pause and a return to the aisle.
- A 1,152 by 260 crop of the visible park was identical on switching from Operations to Terrain on High at 1280 by 720 on the GTX 1660 Ti. An interactive path placement and the same command through the simulator produced identical saves.
- Restarted the old and fresh Showcase starts after 29 of 602 ticks, and two reserves after 29 of 150 ticks. One thread and a switch from four to eight produced identical saves and event logs. The small runs used no worker chunks. The full reserve ran 1,104 dinosaurs and 396 livestock with 296 and 1,815 helper chunks in the two segments.

## Choices made

- A drinking place faces into the pond. An exit needs room facing out. Try the existing pool path if there is room, then look for another landing from the animal’s actual side of a wall. Prefer a forward exit and allow backing out of a channel. Stay in the home region. Try up to 256 cells while leaving space for neighbors. If that fails, search up to 20,000 without treating other swimmers as obstacles. A completely sealed pond forces a wait and a retry.
- Keep normal Save tied to the active park. Save As can replace another compatible manual slot after confirmation. The old click position cannot confirm, and reusing a typed name also offers a numbered copy. One previous version rotates on the next save to that slot. Quick, automatic and exit slots stay protected.
- Keep real-time walking indoors, including at accelerated park speeds. The controlled render used a staged arrival with fixed time steps. Changing speed in a live crowd was not part of that capture.
- Keep the current wheel bindings. A palette click freezes the present view and releases tracking. The player can still pan, change the brush size or use Ctrl and the wheel to zoom.

## Tests

- Run `zig build test -j3 --summary all` for the 621 passing Debug tests. The new shore cases include a turn restored mid-route, a shared narrow exit, a blocked pond and a reopened exit. Save tests use real files in temporary profiles, stale writers, cancellation, matching names, backup ownership and verified bytes.
- Run `tools/run.sh showcase --save showcase.save` and `tools/run.sh new 5804 384 --mode reserve --stock full --save dense.save`. Compare `run` with `--save` and `events` over the segments above, using `--threads` and `--stats` for worker counts on run.
- Use `--ui-test` on Showcase, `--play-test`, and `--edit-test` and `--build-test` on sandbox seed 12345 at 128 cells. The four Linux checks passed. The camera checks compare the projection from actual palette clicks.
- The WASI test wrote a primary and backup through the web file layer and reopened both with a fresh module and exact bytes. This smoke used an in-memory store. A second test ran the final web archive in headless Chromium with Vulkan. It created a manual slot, canceled with a repeated click, confirmed an overwrite and verified the slot and its backup in IndexedDB after reload. The package check also passed a quick save, Continue and backup after reload. An earlier software-rendered run timed out on a framebuffer read during concurrent builds. No timeouts or assertions were changed.
- Codex@dellpc-parity-review independently checked the integrated changes, worker comparisons, menu hit positions, stale writers and prior park ownership, winged animal contacts and fallback at a single exit. No outstanding findings.
- Local evidence is under `~/.cache/dinopark-agents/shots/item-124/`. See `indoor/cases.md`, `camera/cases.md`, `overwrite/cases.md`, `recap2.log`, `validated/`, `check*-final.log`, `finalrace/`, `manual-browser.log` and `integrated.log`.

- `tests/run_all.sh` passed the 621 ReleaseSafe tests and finished with ENGINE PASS. The ReleaseFast Linux package passed `tools/desktop.sh check`, then `--ui-test`, `--title-test`, `--play-test`, `--edit-test` and `--build-test` in its installed directory. Use the default offscreen resolution for edit and build. The same 299,520 pixels matched between palettes and the interactive path matched the simulation save byte for byte.

## Left

Windows and macOS were not exercised. Heads and tails may still overlap when animals pass one another in a tight group.
