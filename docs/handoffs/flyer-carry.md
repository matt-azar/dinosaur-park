# Quetzalcoatlus carries off small prey

Status: open

item-279. How it works: [Carrying prey](../concepts/animals.md#flying-as-a-quetzalcoatlus).

## Done

- One record of a flyer's catch for wild and played ones, living and dead, goats, hogs and dinosaurs: `flyer_load.zig`. It replaces `air.carry` and `social.carrier`, which stay in the save format and are converted on load.
- Hunting from the air and the refuge: `flyer_hunt.zig`.
- The grab kills whatever it can lift, wild or played (Matt, 2026-12-24, second pass). The 40 m drop, holding prey down and `fall_damage.zig` are gone.
- The played swoop takes carcasses and small dinosaurs, with "Too heavy to lift" over half its weight.
- Saves: optional section `has_loads` (65536) at the end of the animal section. `Stray` and `Held` have new values at the end.
- `tools/film.sh --when swooping,carrying`.

- The ground attack is a stab with a shut beak: `pose.stab`, `Profile.stabs`. Its `bill` is now the real tip, so drinking and feeding meet the water and the meat with it too.

## Choices made, not confirmed by Matt

- Lifts up to half its own weight (125 kg). No published figure was found. It is an analogy to large eagles.
- People a played one grabs always die. Guests leave no body, so the death counts when they come down.
- Grown Thescelosaurus (300 kg) and hatchlings of the giants are too heavy to lift whole.
- Wild ones never take people or a player's animal.

## Tests

- `tests/unit.py "flyer hunt" "played flight" "safe prey" "herd habitat"`, `tests/changed.py`, `tests/run_all.sh -q`.
- Independent reviews: five findings on the first version, all fixed. On the grab: a played one's kill could go uncounted across a save on that very tick, fixed with a test. Left: a played one can't swoop again while a guest it dropped waits for their party to leave a building or ride.
- Full suite passed 2026-12-24. Four islands over three reserve days: no figure changed beyond chance.
- Stills of a reserve on a software renderer: a hog taken and carried. A carcass taken to a nest was seen only in tests.
- Godot gates (`tests/godot_host.sh`) in a cloud container: input parity and the interactive flow (same checkpoint before and after) hold. The flow gate still exits 1, for its missing sound device. The SDL comparison could not run, because its package download is blocked there.
- Not tested: storms, or building on the landing spot during a flight.

## Left

- Matt's look on a real GPU. No other work is planned.
