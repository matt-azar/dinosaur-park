# Stamina apart from Rest, and a sprint (item-225)

Status: done

Matt (2026-12-22): "It makes no sense to combine rest with energy in this way. There needs to be a second meter, like stamina or something." Then: "There should be a normal run speed (keep it the same as it is now) and a sprint which uses stamina, which is faster than the current running speed. Sprinting should be activated by holding shift."

It builds on [item-215](dinosaur-rest.md) and replaces what that note says about energy. item-142 claims `src/`, so the edits there are under rule 13.

## Done

- **Two figures** in `src/game/dinosaurs/rest.zig` that never add up. Rest (`Plan.fatigue`) is only the need for sleep: from 85% tired an animal cannot run or take off. Stamina (`Plan.spent`) is only short effort. At zero an animal cannot sprint or take off until 30% is back (`DF_BLOWN`). It still runs. Tired wings fade by stamina alone.
- **Meters.** The played plate shows Health, Food, Water, Stamina and Rest. A mission's rex shows Stamina and no Rest. The inspector's Rested bar is sleep only.
- **Sprint.** Hold Shift (`sprint` in the bindings, listed on the key card and in Controls). 1.4 times the run (`animals.SPRINT`), which is unchanged and uses no stamina. The played row keeps the key in `DF_SPRINT`, so saves need no new field. A sprinting animal steers for a point up to 30 m ahead instead of 10, or braking for it held heavy ones to 1.34 times.
- **Every dinosaur.** One fleeing for its life, and a hunter in its final chase of another dinosaur, sprint by the same rule. Livestock and people have no sprint, so a hunter runs them down at its old pace.
- **Deinosuchus.** Hauled out on land in a reserve, a played one cannot sprint, and its slow run still wears it out in about 12 s, after which it walks. In the water it sprints like the rest.

## Measured

- Reserve, 256-cell islands, 30 days, 6 paired seeds, `dev` with item-223 and item-224 (`800c3eb2`) against the same plus this work: dinosaurs 2,345 to 2,108 (-10%), 1,251 to 1,202 at day 15 (-4%), hunters 514 to 487, Thescelosaurus 967 to 684, all others 1,378 to 1,424. Species left over the six seeds 65 and 65.
- The same runs before item-223 and item-224 and this work's last fixes gave 3,165 to 2,176. Those two changes had already lowered the total, so do not compare across them.

## Choices made (not confirmed by Matt)

- 1.4 times the run. 25 s of sprinting from full. 30 s standing restores it, 60 s walking, 2 minutes running.
- A mission's flyer still flaps for free, as Ridge Lift was tuned, and has no stamina meter.
- Goats and pigs have no sprint.

## Tests

- `zig build test`: `rest_test.zig` ("a sprint is faster than the run", "every build of dinosaur reaches its full sprint", "a dinosaur sprints for its life"), `key_hints.zig` (every key on the card works), `lurker_test.zig` ("sprints in the water, and on land its slow run soon drops to a walk").
- `tests/run_all.sh -q`.

## Left

- Not seen on a GPU.
- The Deinosuchus survival script (item-221) has not been rerun with this. Its thread has been told.
- The review read the first commit. Its fixes and the 30 m steering point are covered by tests, not by a second review.
