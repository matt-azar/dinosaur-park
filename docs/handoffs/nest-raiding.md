# Pigs raid nests (item-222)

Status: done

Matt (2026-12-21) said yes to pigs raiding nests, "for both the pigs you play and the others", "but keep in mind the following: A problem that was occurring previously (and may still be occurring) is that some species would rapidly go extinct because their eggs would always be eaten."

## Done

- Reserve pigs raid (`stock_routine.raid`, after carrion): half grown, hunger over 0.5, a nest within 12 m on the same ground, no grown parent watching (`brood.guarded`, now shared with the dinosaurs). An egg takes 3 s and fills half a pig (4 of 8 kg), so one raid is usually one egg.
- A played pig eats eggs with the eat key in reserves and parks (`animal_control.feedStock`). An awake parent of any kind within reach strikes it (`brood.strikeThief`). `strike.foe` no longer lets that blow land on the parent's own mate or young. Inspecting a nest says "Good to eat".
- `herd.rare`: no wild raider, pig or dinosaur, touches the nests of a species with fewer than ten living animals. The player may. A dinosaur already under way when a species turns rare still takes one egg.

## Measured

Eight islands (`park new 1..8 --mode reserve --stock normal`), 40 days each (`park run FILE 432000 --seed 1..8 --threads 1`), ReleaseFast. A temporary print in `breeding.lay`, `hatchClutch` and `herd.loseEgg` counted eggs. "Losses" counts species of the twelve gone by day 40, summed over the eight islands.

On dev `3bc88239`, with rest, stalking, habitat preference and the Deinosuchus lunge. "After" is this work at `7dbb3559`, before the last one-line fix to whom a parent's blow lands on.

| | No raiding | Before | After |
| --- | ---: | ---: | ---: |
| Eggs laid | 7,727 | 6,599 | 5,355 |
| Eaten by pigs | 0 | 0 | 552 (10%) |
| Eaten by dinosaurs | 0 | 178 (3%) | 176 (3%) |
| **Losses, all species** | 13 | 13 | 7 |
| Deinonychus | 4 | 4 | 1 |
| Brachiosaurus | 4 | 4 | 3 |
| Ankylosaurus | 2 | 1 | 1 |
| Stegosaurus | 1 | 1 | 1 |
| Quetzalcoatlus | 1 | 2 | 1 |
| Triceratops | 1 | 1 | 0 |
| Thescelosaurus, mean at day 40 | 192 | 177 | 97 |
| Edmontosaurus, mean at day 40 | 46 | 34 | 28 |

One run a seed, so differences of a few losses are noise, and raiding is not shown to prevent any. What is solid: species die out as often with no egg ever eaten, so eggs are not the cause now. Thescelosaurus, the commonest species, is the one that pays (15% of its eggs).

The same three versions on dev with rest and stalking but before habitat preference lost 15, 14 and 16.

Tuning runs, before rest and stalking (losses with no raiding 14, before 15):

| Pigs | Eaten by pigs | Losses | Thescelosaurus mean |
| --- | ---: | ---: | ---: |
| 32 m, hunger 0.3, no rare rule | 27% | 7 | 71 |
| Same with the rare rule | 24% | 10 | 75 |
| 20 m, hunger 0.4 | 13% | 11 | 182 |
| **Shipped: 12 m, hunger 0.5** | 9% | 13 | 234 |

## Choices made (not confirmed by Matt)

- 12 m, hunger 0.5, one egg a raid, ten living animals for the rare rule (the hunters' own number in `hunting_select.takes`). The hunger limit is there to keep egg losses low, not to match other animals. AI pigs in parks do not raid, as AI dinosaurs do not.

## Tests

- `stock_day_test.zig` "a hungry pig eats one egg" and "a pig's egg meal goes on the same after a save", `played_animal_test.zig` "a pig eats eggs" (the blow lands on the pig with a mate nearer), `routine_test.zig` (a rare clutch is spared).
- A reserve run of 54,000 ticks gave the same bytes on one thread and on four with a save and reload halfway, `park verify` passed.
- `tests/run_all.sh`: ENGINE PASS, 1382 of 1382 unit tests, on this work over dev `b375fe3e`. After the rebase onto `85d16b98` only the related tests ran again.

## Left

- Species that still die out within 40 days for reasons other than eggs: Brachiosaurus on 3 or 4 of 8 islands (starts with few, lays few), Deinonychus on 1 to 4 (mostly killed by other hunters), and Ankylosaurus, Stegosaurus, Triceratops and Quetzalcoatlus on one or two. Pigs themselves on 1 to 3. The same with raiding off. Not touched here.
- A mother does not come from a distance for a played pig, only strikes one beside her. One basking beside the nest strikes from where she lies.
- A nest a pig cannot reach by a short way round a fence is tried again every half second while it is hungry, as carcasses already are.
- A parent fighting a rival of its own kind at the nest hits the rival, not the pig (`strike.foe`, low).
- Not watched in the running game.
