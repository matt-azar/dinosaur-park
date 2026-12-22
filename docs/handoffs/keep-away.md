# Herbivores keep away from carnivores (item-231)

Status: done

Matt (2026-12-22): "Herbivores should be more avoidant of predators. They currently will allow predators to be right next to them". Follows [prey-senses.md](../concepts/animals.md#senses).

Overlap: item-142 claims `src/`. This item edits there under rule 13. Item-226 keeps the hunters' side.

## Cause

`herd.alert` feared a carnivore only while it hunted, raided a nest or patrolled. One that rested, ate, walked past or was played by Matt was ignored. Goats and pigs noticed only hunts.

## Done

Commits `e0006f7c`, then `de6aa708` with the fixes from the second review.

`src/game/dinosaurs/wary.zig`, asked by `herd.alert` when nothing alarms the animal:

- A herbivore lets a calm carnivore be far off, walks away once it comes within 30 m (armed species 20 m), and an unarmed one runs from 8 m. An exhibit halves the distances and there it only walks.
- It lets one nearer that sleeps or eats, or while it eats or drinks itself (70%), and nearer still when it badly needs food or water (50%).
- It ignores a carnivore it could trample. A grown healthy Brachiosaurus gives way to nobody. A mother stays at her clutch for a calm one, but still flees one on patrol, as before.
- A played carnivore counts by how it moves: at a run it is fled from like a hunter, at a walk it is given way to, and standing still or among trees it shows less. A played Deinosuchus keeps its own rules (`lurker.zig`).
- A creeping hunter stays as hidden as before, and so does a Spinosaurus waiting at a drinking place (`stalking.keepWatch`).
- Goats and pigs walk off from 15 m, run from 6 m in a reserve and run from a charging played carnivore (`stock_day.giveWay`, `RF_CALM`).

## Measured

24 reserves of 256 cells, 90,000 ticks (12.5 game days), same seeds, ReleaseSafe in the cloud. Before is dev `790ee5c0`, with item-226. After is that plus this item. The first three rows sample every awake carnivore that is not hunting, every 10 s, against the nearest grown herbivore dinosaur that is neither a Brachiosaurus nor able to trample it.

| | Before | After |
| --- | --- | --- |
| Herbivore within 5 m | 3.9% | 1.3% |
| Within 10 m | 9.5% | 4.3% |
| Within 20 m | 21.4% | 17.4% |
| Kills by stalking hunters | 819 | 803 |
| Starved, died of thirst | 43, 75 | 31, 47 |
| Born | 2636 | 2277 |
| Carnivores, herbivores, livestock left | 849, 2719, 972 | 830, 2545, 889 |
| Tyrannosaurus, Allosaurus stalks that end close | 77%, 52% | 83%, 51% |

Births fell 14% (standard error about 4 points), mostly Edmontosaurus, Thescelosaurus and pigs, because herds spread more and lose more eggs. Tick cost: 45,000 ticks of one reserve on one thread took 2.45 to 2.48 s before and 2.66 to 2.70 s after, about 8% more.

Again on dev `4644f137`, which has item-228's grazing, against that plus the final version:

| | Before | After |
| --- | --- | --- |
| Herbivore within 5 m, 10 m | 4.0%, 9.6% | 1.2%, 4.3% |
| Kills by stalking hunters | 809 | 825 |
| Starved, died of thirst | 44, 64 | 30, 53 |
| Born | 2517 | 2182 |
| Carnivores, herbivores, livestock left | 840, 2831, 822 | 833, 2605, 698 |

So births are 13% lower, herbivores 8% and livestock 15%. The tick cost of the final version is not settled: three pairs on a busier machine gave 4.05 to 4.40 s before and 4.20 to 4.91 s after.

## Review

- First version: animals stopped again half way when the carnivore was on patrol, walked past a carnivore to a goal behind it, could not sleep when cornered, livestock walked off from a stalking hunter, and young of armed species left their guards. Fixed.
- `e0006f7c`: cornered livestock stopped eating, steps between grass canceled the nearer distance allowed at a meal, a way out could lead up to a second carnivore, a mother ran from her clutch, a Spinosaurus was given away between two watches, livestock drank in sips, and a charging played Deinosuchus lost its cover toward livestock. All fixed in `de6aa708`, since read by a third reviewer at `8503baf5`: all seven hold, nothing that must be fixed, the rest is under Left. Tests cover all but the Spinosaurus pause and the Deinosuchus.

## Choices made

Not confirmed by Matt: all distances above, the lower birth rate, and that exhibits halve the distances.

## Tests

- `src/game/dinosaurs/wary_test.zig`. Changed tests: `routine_test.zig` (a Triceratops walks off from a passing Tyrannosaurus), `lurker_test.zig` and `habitat_test.zig` (animals moved apart so that they do not give way to each other).
- `tests/run_all.sh -q`. The same 9,000 ticks on one thread and on four with a save and reload halfway end in the same bytes.
- Not looked at on screen, and not on a GPU.

## Left

- An animal that runs from a carnivore within 8 m does not look for a second one behind it (`herd.fleeFrom`), so it can run toward that one. Should be fixed next.
- Directly between two carnivores an animal changes its mind more often, since `retreat` checks only the end of a way and `leaving` all of it.
- A played Deinosuchus charging on land shows itself to livestock a little less than another carnivore, and a Spinosaurus idling by the water in an exhibit is noticed late.
- Births are lower than before, and goats and pigs end up fewer. If Matt minds, keep herds closer together while they walk off.
- Livestock do not move their herd's grazing ground when a carnivore settles there, so they may come back and walk off again.
