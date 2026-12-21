# Pigs raid nests (item-222)

Status: open

Matt (2026-12-21) said yes to pigs raiding nests, "for both the pigs you play and the others", "but keep in mind the following: A problem that was occurring previously (and may still be occurring) is that some species would rapidly go extinct because their eggs would always be eaten."

## Done

- Reserve pigs raid (`stock_routine.raid`, after carrion): half grown, hunger over 0.5, a nest within 12 m on the same ground, no grown parent watching (`brood.guarded`, now shared with the dinosaurs). An egg takes 3 s and fills half a pig (4 of 8 kg), so one raid is usually one egg.
- A played pig eats eggs with the eat key in reserves and parks (`animal_control.feedStock`). A parent within reach strikes it (`brood.strikeThief`). Inspecting a nest says "Good to eat".
- `herd.rare`: no wild raider, pig or dinosaur, touches the nests of a species with fewer than ten living animals. The player may.

## Measured

Eight islands (`park new 1..8 --mode reserve --stock normal`), 40 days each (`park run FILE 432000 --seed 1..8 --threads 1`), ReleaseFast. A temporary print in `breeding.lay`, `hatchClutch` and `herd.loseEgg` counted eggs. "Losses" counts species of the twelve gone by day 40, summed over the eight islands.

| Version | Eggs laid | Eaten by pigs | Eaten by dinosaurs | Losses | Thescelosaurus, mean at day 40 |
| --- | ---: | ---: | ---: | ---: | ---: |
| No raiding at all | 7,448 | 0 | 0 | 14 | 277 |
| Before (dinosaurs raid) | 8,290 | 0 | 118 (1.4%) | 15 | 313 |
| Pigs, 32 m, hunger 0.3, no rare rule | 5,037 | 1,379 (27%) | 164 | 7 | 71 |
| Same with the rare rule | 5,054 | 1,197 (24%) | 142 | 10 | 75 |
| Pigs, 20 m, hunger 0.4 | 6,216 | 827 (13%) | 87 | 11 | 182 |
| **Shipped: 12 m, hunger 0.5** | 6,891 | 634 (9%) | 114 (2%) | 13 | 234 |

One run a seed, so differences of a few losses are noise. What is solid: extinctions are as common with no egg ever eaten, so eggs are not their cause now.

## Choices made (not confirmed by Matt)

- 12 m, hunger 0.5, one egg a raid, ten living animals for the rare rule (the hunters' own number in `hunting_select.takes`). AI pigs in parks do not raid, as AI dinosaurs do not.

## Tests

- `stock_day_test.zig` "a hungry pig eats one egg", `played_animal_test.zig` "a pig eats eggs", `routine_test.zig` (a rare clutch is spared).

## Left

- Species still die out in long reserves for other reasons, the same with raiding off: Deinonychus was gone by day 40 on 6 or 7 of 8 islands, often by day 5 to 15 (mostly killed by other hunters), Brachiosaurus on 3 to 5 (few eggs, not hunted), Ankylosaurus and Stegosaurus on some. Not touched here.
- A mother does not come from a distance for a played pig, only strikes one beside her.
- Not watched in the running game.
