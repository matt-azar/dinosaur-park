# Showcase Park shoreline and park controls
Status: open

## Done

Dinosaur Park v0.4.0-beta.1+g8a45ef6b on dev. Compared with Godot 0.3.1 on shipping/godot at 0ac406c5, including water_habitat.gd, interior_guests.gd, camera_rig.gd, menu.gd and save_system.gd.

- dc1018a2 preserves the view across terrain, construction and inspection. Changes to the ground under the focus still adjust its height.
- 7472c257 adds a separate confirmation for manual overwrite and keeps a verified backup with the old park identity. e2313f97 releases the save store to item-125.
- bf796c8c matches indoor strides to the walking speed and blends the turn and seat transition.
- 8a45ef6b restores an exit search over connected water, shares collision checks with normal swims, and saves the way through a turn.

## Measured

- The previous development Showcase save held animals 9, 10 and 28 in exactly the same positions for 3,200 ticks. From the same save the two Spinosaurus came ashore at ticks 132 and 63 and the Deinosuchus at tick 105. Animal 28 also got out at tick 63 from the prior packaged park. In three traces of 7,200 ticks each, including a freshly generated park, the longest stationary return was two ticks. No body crossed a fence during a return. The 30 other projected overlaps in the old starting state were a flying Quetzalcoatlus.
- In a controlled lobby sequence a 1.2 m/s adult covered 3.04 m over the same 20 frames. Cadence changed from 58.7 to 112.4 steps per minute. The swing fell from 0.75 to 0.364 radians, below the run blend. The restaurant sequence included a seated pause and a return to the aisle.
- A 1,152 by 260 crop of the visible park was identical on switching from Operations to Terrain on High at 1280 by 720 on the GTX 1660 Ti. An interactive path placement and the same command through the simulator produced identical saves.
- Restarted the old and fresh Showcase starts after 29 of 602 ticks, and two reserves after 29 of 150 ticks. One thread and a switch from four to eight produced identical saves and event logs. The small runs used no worker chunks. The full reserve ran 1,104 dinosaurs and 396 livestock with 303 and 1,815 helper chunks in the two segments.

## Choices made

- A drinking place faces into the pond. An exit needs room facing out. Try the existing pool path if there is room, then look for another landing from the animal’s actual side of a wall. Prefer a forward exit and allow backing out of a channel. Stay in the home region. A completely sealed pond forces a wait and a retry.
- Keep normal Save tied to the active park. Save As can replace another compatible manual slot after confirmation. The old click position cannot confirm, and reusing a typed name also offers a numbered copy. One previous version rotates on the next save to that slot. Quick, automatic and exit slots stay protected.
- Keep real-time walking indoors, including at accelerated park speeds. The controlled render used a staged arrival with fixed time steps. Changing speed in a live crowd was not part of that capture.
- Keep the current wheel bindings. A palette click freezes the present view and releases tracking. The player can still pan, change the brush size or use Ctrl and the wheel to zoom.

## Tests

- Run `zig build test -j3 --summary all` for the 618 passing Debug tests. The new shore cases include a turn restored mid-route, a blocked pond and a reopened exit. Save tests use real files in temporary profiles, stale writers, cancellation, matching names, backup ownership and verified bytes.
- Run `tools/run.sh showcase --save showcase.save` and `tools/run.sh new 5804 384 --mode reserve --stock full --save dense.save`. Compare `run` with `--save` and `events` over the segments above, using `--threads` and `--stats` for worker counts on run.
- Use `--ui-test` on Showcase, `--play-test`, and `--edit-test` and `--build-test` on sandbox seed 12345 at 128 cells. The four Linux checks passed. The camera checks compare the projection from actual palette clicks.
- The WASI test wrote a primary and backup through the web file layer and reopened both with a fresh module and exact bytes. This smoke used an in-memory store.
- Local evidence is under `~/.cache/dinopark-agents/shots/item-124/`. See `indoor/cases.md`, `camera/cases.md`, `overwrite/cases.md`, `recap.log`, `race.log`, `reserve.log`, `dense.log` and `air/start.log`.

## Left

Finish the optimized suite and verify the packaged builds.
