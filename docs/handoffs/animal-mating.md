# Mating when playing as an animal (item-166)

Status: in progress

Matt (2026-12-20): "If you're playing as a fertile adult male animal there should be an action for mating with adult female fertile animals when you approach them."

Overlap: item-142 claims `src/game/`, `src/presentation/`, `src/ui/`. As item-165 did, this item edits there under rule 13 and claims only this handoff. Items 167 (every animal attacks), 170 (played Quetzalcoatlus flight) and 171 (key hints) work near the same code.

## Done

- One breeding mechanic. No second version: the action only makes the female ready, and the usual census lays.
  - Dinosaurs, `src/game/dinosaurs/breeding.zig`: `canSire`, `receptive`, `canCourt`, `court`. `lay` takes the played male (a park or reserve takeover, not a mission) as the father of any female of his species within 14 m on his side of the fence (`suitorFor`), in place of `sire`.
  - Goats and pigs, `src/game/wildlife/stock_birth.zig`: `receptive`, `canCourt`, `court`. A courted female (breed days at 3) bears her litter at her next look about even if no male of her herd is near.
  - `src/game/player/played_animal.zig`: `partner` (the nearest female he may court, 6 m for dinosaurs, 4 m for livestock), `partnerName`, command `.animal = .mate`, `Act.mate`.
  - UI: `E: mate with <name>` above the leave hint on the animal plate (`mission_hud.animalOnly`), E sends it (`presentation/mission.zig` Controls, beside G/X/F), and "Mated with <name>." shows.
- Test: `src/game/player/played_animal_test.zig`, two new tests (park and reserve dinosaur clutch fathered by the player, not offered when unready or neutered or young, goat litter).

## Choices made (not confirmed by Matt)

- He must be grown, unneutered and not just beaten in a rivalry. She must be grown, unspayed, awake, and at the last census held back only by the wait or by having no male (blocks `ready`, `unmated`, `mate_far`, `neutered`).
- To stop it being repeated at will: she must have rested half her breeding interval, or, with no male about, have no eggs of hers still in a nest. Goats and pigs: half their 3-day interval, or no young of hers still growing.
- Mating does not skip the other rules: if the exhibit has no room, she is too hungry or uncomfortable, or the reserve's hunters are short of prey, no eggs come and her card says why.
- Nothing is shown of the act itself: a short message only. The key is E, fixed like the plate's other animal keys (G, X, F).
- Not in the rex and pig missions.

## Tests

- `zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "played animal" --cache-dir .zig-cache`
- `zig build test`, `tests/run_all.sh -q`.
