# Fly as a played Quetzalcoatlus (item-170)

Status: done

Matt (2026-12-20): "Quetzalcoatlus should be able to fly, with similar controls as flying a helicopter."

Overlap: item-142 claims `src/game/`, `src/presentation/`, `src/ui/` and `src/view.zig`. This item edits there under rule 13 (Matt's direct ask), keeping to the played animal, the helicopter's flight and the flyer's pose.

## Done

- One free-flight model: the helicopter's `owner_motor.fly` body moved into `owner_motor.glide` (a `Craft` and its `Wings` figures). The helicopter calls it with the defaults, so its flight is unchanged (`drive_test.zig` passes as before). `src/game/player/played_flight.zig` flies a played Quetzalcoatlus with the same function and its own `Wings`.
- Controls are the helicopter's bindings: Climb (Space) takes off and climbs, Descend (C) comes down, W/S set airspeed, A/D turn and bank, and the view turns with the body as it does in the helicopter. It lands when it reaches open ground it can walk on (not water, trees, buildings or the helipad) with Descend held or no lift. Eat, drink and bite say nothing while it is in the air (`AnimalBusy`). The plate shows "Space: fly", and in the air "Space: climb, C: descend", from the active bindings.
- In the air it is `wild.airborne` like the AI's flyers, so hunters, herds, fences, escape checks and the exhibit's accounting treat it the same, and it is drawn with its one rigged model, wings spread by the `fly` clip (see one-pterosaur.md). The free flight is marked `Stray.played` (new enum value, older saves read unchanged), and `Flight` then holds its velocity (x, z), bank (y) and climb (top) in place of a route. `goal` is the cell below it and `span` ends at the ground, so the existing take-off pose lowers the legs and beats the wings near the ground. The wing pose adds a wingbeat while climbing, pitch from the climb and the bank.
- A park animal that takes off inside its own exhibit is on a foray, as the AI's hunting trips are: not loose, no alert, and landing back in its exhibit ends it.
- Handed back in the air (Tab), it glides down through the flight's own interrupted-flight fall (`wild_flight.comeDown`, which now keeps the played velocity), and the AI carries on from where it lands. Away from its exhibit it is on a foray: it hunts nearby for up to two minutes, as the AI's trips do, then flies home. A dart or a wound in the air brings it down limp and hands the player back.

## Choices made (not confirmed by Matt)

- It cannot hover: with no input it glides on at 9 m/s, full forward 24 m/s, full back slows it to 5 m/s (the helicopter: 0, 32, -12.8 reverse). Turn 1.1 rad/s (helicopter 1.5), climbs at 5 m/s and sinks at 8 m/s (helicopter 7 and 7), same ceiling (140 m above the sea), stays over the map.
- Only grown flyers (growth 0.5 and up, as the AI's flights) take off. It cannot land on water: it skims 1 m above it, as the helicopter does.
- Ctrl still toggles run and is also Descend's second key, as in the helicopter.

## Tests

- `zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "played" --cache-dir .zig-cache` (`src/game/player/played_flight_test.zig`: take off, fly, turn with the view, save and reload in the air, land and walk, hand back in the air and glide down, dart in the air).
- `zig build test` (1,268 of 1,268 when its binary is run alone), `tests/run_all.sh -q` (passed on 8b0bf252. On 8711cb98 only the UI diff failed: 48 finances-window entries listed as accepted are now fixed by other work pulled in, unrelated to this item).

## Left

- Not flown by hand on a GPU. The bank direction of the mesh and the feel of the figures above want Matt's eye.
