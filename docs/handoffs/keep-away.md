# Herbivores keep away from carnivores (item-231)

Status: done

Matt (2026-12-22): "Herbivores should be more avoidant of predators. They currently will allow predators to be right next to them". Follows [prey-senses.md](prey-senses.md).

Overlap: item-142 claims `src/`. This item edits there under rule 13. Item-226 keeps the hunters' side.

## Cause

`herd.alert` feared a carnivore only while it hunted, raided a nest or patrolled. One that rested, ate, walked past or was played by Matt was ignored. Goats and pigs noticed only hunts.

## Done

Commit `e0006f7c`.

`src/game/dinosaurs/wary.zig`, asked by `herd.alert` when nothing alarms the animal:

- A herbivore lets a calm carnivore be far off, walks away once it comes within 30 m (armed species 20 m), and an unarmed one runs from 8 m. An exhibit halves the distances and there it only walks.
- It lets one nearer that sleeps or eats, or while it eats or drinks itself (70%), and nearer still when it badly needs food or water (50%).
- It ignores a carnivore it could trample. A grown healthy Brachiosaurus gives way to nobody. A mother stays at her clutch.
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

Again on dev `4644f137`, which has item-228's grazing (before, after): within 5 m 4.0%, 1.2%. Within 10 m 9.6%, 4.1%. Stalk kills 809, 833. Starved 44, 31. Thirst 64, 42. Born 2517, 2217 (-12%). Carnivores 840, 809, herbivores 2831, 2597 (-8%), livestock 822, 763. The tick cost was not measured again there.

## Review

An independent review of the first version found that animals stopped again half way when the carnivore was on patrol, walked past a carnivore to a goal behind it, could not sleep when cornered, that livestock walked off from a stalking hunter, and that young of armed species left their guards. All are fixed. The fixes were checked by tests, paired reserves and an identical replay, not read again by the reviewer.

## Choices made

Not confirmed by Matt: all distances above, the lower birth rate, and that exhibits halve the distances.

## Tests

- `src/game/dinosaurs/wary_test.zig`. Changed tests: `routine_test.zig` (a Triceratops walks off from a passing Tyrannosaurus), `lurker_test.zig` and `habitat_test.zig` (animals moved apart so that they do not give way to each other).
- `tests/run_all.sh -q`. The same 9,000 ticks on one thread and on four with a save and reload halfway end in the same bytes.
- Not looked at on screen, and not on a GPU.

## Left

- Births are lower than before. If Matt minds, keep herds closer together while they walk off.
- Review of the fixes by someone who did not write them.
- Livestock do not move their herd's grazing ground when a carnivore settles there, so they may come back and walk off again.
