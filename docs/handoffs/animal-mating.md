# Mating when playing as an animal (item-166)

Status: done

Matt (2026-12-20): "If you're playing as a fertile adult male animal there should be an action for mating with adult female fertile animals when you approach them."

Overlap: item-142 claims `src/game/`, `src/presentation/`, `src/ui/`. As item-165 did, this item edits there under rule 13 and claims only this handoff. Items 167 (every animal attacks), 170 (played Quetzalcoatlus flight) and 171 (key hints) work near the same code.

## Done

- One breeding mechanic. No second version: the action only makes the female ready, and the usual census lays.
  - Dinosaurs, `src/game/dinosaurs/breeding.zig`: `canSire`, `receptive`, `canCourt`, `court`. `lay` takes the played male (a park or reserve takeover, not a mission) as the father of any female of his species within 14 m on his side of the fence (`suitorFor`), in place of `sire`.
  - Goats and pigs, `src/game/wildlife/stock_birth.zig`: `receptive`, `canCourt`, `court`. A courted female (breed days at 3) bears her litter at her next look about even if no male of her herd is near.
  - `src/game/player/played_animal.zig`: `partner` (the nearest female he may court, 6 m for dinosaurs, 4 m for livestock), `partnerName`, command `.animal = .mate`, `Act.mate`.
  - UI: `E: mate with <name>` above the leave hint on the animal plate (`mission_hud.animalOnly`), E sends it (`presentation/mission.zig` Controls, beside G/X/F), and "Mated with <name>." shows.
- Independent review (subagent, at 0b65316d) found: repeat mating by walking out of reach and back (no-male females had no rest rule), courting stock at zero rest, and the partner search using the spatial index (rebuilt at other moments after a load, so a command could differ after reload). All three fixed: the half-rest rule always applies, lone rest counts up to it, and the partner search scans the saved rows. A recheck (second subagent, at cac2e177) found lone goats and pigs rested at full speed in a crowded reserve. Fixed: their rest uses the same density pace as paired females.
- Test: `src/game/player/played_animal_test.zig`, two new tests (park and reserve dinosaur clutch fathered by the player, not offered when unready or neutered or young, goat litter).

## Choices made (not confirmed by Matt)

- He must be grown, unneutered and not just beaten in a rivalry. She must be grown, unspayed, awake, and at the last census held back only by the wait or by having no male (blocks `ready`, `unmated`, `mate_far`, `neutered`).
- To stop it being repeated at will: she must have rested at least half her breeding interval since her last clutch or litter (goats and pigs: half of 3 days), so the player can at most double her rate. A female with no male about used to stop her clock. Now her rest counts up to that half (dinosaurs in `lay`, livestock in `stock_birth.advance`), so a lone female can be courted. An AI male arriving later therefore finds her a little further on than before (at most half an interval). This is the one change to AI breeding.
- A courted goat or pig skips the reserve's density pacing for that litter. Pacing at zero (a full island) still blocks it.
- Mating does not skip the other rules: if the exhibit has no room, she is too hungry or uncomfortable, or the reserve's hunters are short of prey, no eggs come and her card says why.
- Nothing is shown of the act itself: a short message only. The key is E, fixed like the plate's other animal keys (G, X, F).
- Not in the rex and pig missions.

## Tests

- `zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "played animal" --cache-dir .zig-cache`
- `zig build test`, `tests/run_all.sh -q`.
