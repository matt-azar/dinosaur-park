# Helicopter controls in flight

Status: done

## Done

- 062307a5 uses the camera ray to select the cabin or tail above terrain. The same aircraft can be selected when the ground behind it is outside the island. The existing vehicle card and staff roster offer **Fly it yourself**.
- The helicopter keeps its position, velocity, passengers or sling and active assignment. **H** returns the active call to the pilot. Control comes back when the call ends.
- The same handback code rechecks a queued entrance edit before a vehicle crew resumes work at a building.

## Measured

All 44 focused tests passed. The loaded medical flight kept both people through a takeover, a manual climb, a save and a handoff. Treatment counted once. The loaded sling test used a deadline one tick away. The animal reached home once.

A second replay used the sandbox operations park, added a helipad at (45, 6), removed the clinic and requested a medical call at tick 2060. The owner took the controls at 2380 with two aboard, climbed for 18 ticks from 2381 and handed back at 2415. The pilot finished the rescue once at tick 2512. The single-thread run through tick 3300 and the eight-thread run saved and restarted at tick 2391 produced byte-identical event logs and final checkpoints. The checkpoint SHA-256 was `a4804ddb374dba39fec8f4946932fcc4e5d40987544ad09856983d19713e439c`.

## Choices made

Keep boarding on foot limited to the pad. In park view, test the aircraft at the same interpolated position used for drawing. A nearer terrain hit blocks selection. An active flight skips rotor startup. The safety check for stepping out still requires landing.

## Workarounds

None.

## Tests

- `zig build test --summary all -j3` passed all nine steps with 725 tests in the main suite.
- Filtered `zig test` on `src/unit.zig` with the helicopter, airborne takeover, air rescue, airlift, staff panel, cursor, owner handback and passenger tests.
- `zig build -j2` and CLI `commands` from tick 1100 with `--threads 1` for 2200 ticks. Repeat with `--threads 8` for 1291 ticks, `verify`, then `events` for 909 ticks. Check both pairs using `cmp`.
- Browser compilation of `src/web.zig` for `wasm32-wasi` with `-fno-emit-bin`.
- `zig fmt --check` and `git diff --check`.

## Left

No outstanding changes. Manual verification in the graphical viewer remains untested.
