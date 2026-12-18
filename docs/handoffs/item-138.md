# Helicopter controls in flight

Status: open

## Done

- 062307a5 uses the camera ray to select the cabin or tail above terrain. The same aircraft can be selected when the ground behind it is outside the island. The existing vehicle card and staff roster offer **Fly it yourself**.
- The helicopter keeps its position, velocity, passengers or sling and active assignment. **H** returns the active call to the pilot. Control comes back when the call ends.
- The same handback code rechecks a queued entrance edit before a vehicle crew resumes work at a building.

## Measured

All 44 focused tests passed. The loaded medical flight kept both people through a takeover, a manual climb, a save and a handoff. Treatment counted once. The loaded sling test used a deadline one tick away. The animal reached home once.

## Choices made

Keep boarding on foot limited to the pad. In park view, test the aircraft at the same interpolated position used for drawing. A nearer terrain hit blocks selection. An active flight skips rotor startup. The safety check for stepping out still requires landing.

## Workarounds

None.

## Tests

- Filtered `zig test` on `src/unit.zig` with the helicopter, airborne takeover, air rescue, airlift, staff panel, cursor, owner handback and passenger tests.
- Browser compilation of `src/web.zig` for `wasm32-wasi` with `-fno-emit-bin`.
- `zig fmt --check` and `git diff --check`.

## Left

Full test suite and closure. Live graphical input was not exercised.
