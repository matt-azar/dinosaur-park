# Deinonychus rides larger prey

Status: open

item-281. How it works: [Attacks and defense](../concepts/animals.md#attacks-and-defense).

## Done

- One mechanism for wild and played Deinonychus in every mode: `riding.zig`. The hunter's pose is in `dino_grapple.zig`.
- Saves: `ride` is a new value at the end of `Manual.action`. There is no new section, and older saves open as before. An older build can't open a save made during a ride.
- `tools/film.sh deinonychus --reserve --when ride`.

## Measured

12 hunts a row on a flat field, two minutes each, same seeds without and with riding:

| Pack and prey | Killed without | Killed with | Ride |
| --- | --- | --- | --- |
| 1 on grown Edmontosaurus | 0 | 0, health left 67% | 5.5 s |
| 3 on grown Edmontosaurus | 3 | 11 | 6.1 s |
| 5 on grown Edmontosaurus | 11 | 12 | 6.8 s |
| 1 on grown Triceratops | 0 | 0 | 5.9 s |
| 3 on grown Triceratops | 0, 19 hunters lost | 0, 14 lost | 7.2 s |
| 5 on grown Triceratops | 0, 38 lost | 0, 39 lost | 5.8 s |
| 1, 3 or 5 on Thescelosaurus | 12 | 12 | 1.8 to 4.1 s, until it dies |

These rows are from before the review fixes, which don't touch an ordinary ride. In the first version holding on was free and ridden prey sprinted. One hunter then killed every Edmontosaurus, on rides of 20 s.

## Choices made, not confirmed by Matt

- 4 to 7 s, and the stamina figures: bucking costs the prey 1/30 a second plus its load, holding on costs the hunter 1/12.
- "Can still run" is health of 30% or more, some stamina, not too sleepy.
- Heavier than itself, so not goats and hogs, which weigh less than a grown Deinonychus. Not a grown Brachiosaurus (back over 4.5 m). Not the player on foot.
- Up to two riders on a long back, at most 60% of the prey's weight.

## Tests

- `tests/unit.py riding:`, `tests/changed.py`. The full suite passed at `d1f20b53`.
- One reserve of 256 cells for 24,000 ticks: one thread, and two threads with a restart halfway, gave the same bytes. So did 6,000 ticks from eight rides in progress, restarted in the middle of them.
- Stills of all eight larger species with a rider, on a software renderer.
- Independent review: four faults, all reproduced and fixed with tests. A rider followed prey that was airlifted, could come ashore across a fence, hung in the air when it starved, and jumped onto a played animal that struck it.

## Left

- Not seen on a graphics card.
- The trained packs' pilot (`tools/training`) doesn't leap.
