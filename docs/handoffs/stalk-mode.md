# Stalk mode for played predators

Status: open

Matt (2026-12-22): "Stalking predators should have a stalk mode toggle button C like deinosuchus. Create appropriate stalking animations. Sprint immediately deactivates stalk mode."

## Done

- **C** toggles a stalk for a played Allosaurus, Tyrannosaurus, Deinonychus, Spinosaurus and Quetzalcoatlus (on the ground, since C descends in the air). Deinosuchus keeps its sink. The toggle is the same `ecology.crouched`, saved as before.
- A sprint ends it on the step it starts (`played_animal.steer`). It does not come back when the sprint ends.
- One mechanic with the AI: the row's `STALKING` flag (`stalking.prowls`, `animals.creeping`) feeds `stalking.shows`, so dinosaurs, goats and pigs judge the player as they judge an AI stalker.
- Five stalking animations in `motion.prowl`, `tread`, `fold` and `caught` (`dino_motion.zig`), used by AI stalkers too. Allosaurus goes low like a big cat, Deinonychus is quick and nods, Tyrannosaurus rolls its weight, Spinosaurus sweeps a low neck, Quetzalcoatlus stays upright with its bill ready. Standing still, they freeze in mid step.
- The eye goes down with the head in first person and half as far in third. The status line says "Stalking". The key card and the Controls page name the key.

An independent review of 6e24a083 found four faults, all fixed: goats bolted from a stalker behind a fence, a sprint tapped within one step could leave the flag set until the next, C pressed while swimming took effect on the bank, and the Ridge Lift card left the key out.

## Measured

- A 256-cell reserve without a player, seed 12345, 4,500 ticks: the save is byte for byte the one from before the change, on one and four threads and across a restart. So the balance is untouched and no balance run was needed.
- No knee moves faster than 0.11 hip heights in 1/120 s (a plain walk reaches 0.09). A higher step for Deinonychus made its knee snap, so its step stays low.

## Choices made, not confirmed by Matt

- The stalk moves at 85% of a walk, as the AI's does.
- The walk or run key also ends it, at a run.
- It lasts through bites, meals and drinks, until C or a sprint.
- Prey that makes out a stalking player runs. From a calm one it walks off.
- No stalk while swimming, and swimming ends one.
- AI stalkers got the same new animations.

## Tests

- `tests/unit.py "played animal" stalk lurker "key hints" herd controls`
- `tools/models.sh --check` for the rigs, with the test "dinosaur rigs stalk low"
- `tools/film.sh allosaurus --reserve --play third --keys "0.5 +W; 1.5 C; 5 -W; 6 +W; 7 +Shift; 9 -Shift"`

## Left

- Matt's look in the game. Not seen on a real GPU.
- `tests/run_all.sh -q` passed on 6f671288. The review fixes were checked by tests, not by a second review.
- item-246 then edited `herd.zig` (charge distance, temper and dodge): see [reserve breeding](reserve-breeding.md).
