# Clutches, hatching and what limits a reserve

Status: open

Matt (2026-12-22): "Remove the requirement for only the oldest female in a deinonychus pack to breed. Make thescelosaurus have 2-4 eggs per clutch. For all species, make eggs take 2-3 days to hatch." Then "Make deinonychus have 2-3 eggs per clutch now". The same thread is asked for natural ways to stop reserve populations from exploding, and why Deinonychus dies out.

## Done

- `Profile.one_mother` replaces the rule "a hunter with a herd of 4 or more". Only Quetzalcoatlus has it.
- `ecology.incubation` is 2 to 3 days for every species, rolled when the clutch is laid. The per-species `incubate` is gone. The loader accepts nests up to 3 days, and older saves keep the time their nests had left.
- A day here is the ecology day of 480 s that lifespans and breeding intervals use, not the reserve's 720 s day and night.

## Why Deinonychus dies out

Lab runs (cloud, dev `e6128d8a`, 256-cell islands 1 to 7, stock normal, 30 days of 720 s, nobody playing, a scratch build that logs every death):

| Per island | As it was | Herbivore blows do Deinonychus no harm |
| --- | --- | --- |
| Deinonychus deaths | 13.0 | 2.0 |
| of them by big herbivores | 12.6 | 0 |
| by other carnivores | 0.4 | 0 |
| starved | 0 | 0 |
| alive on day 29 | 0.6 | 29.9 |

Letting every female lay with the old clutches gave 1.1 alive on day 29, keeping other carnivores off 0.6 and keeping them fed 0.3. A herbivore of a tonne or more charges any carnivore a quarter its size within 8 to 12 m (`herd.undersized`, item-167), and the Deinonychus does not react to the charge. Most were walking to water, following the pack or resting.

## Before and after the clutch changes

12 islands (7 before), same settings, mean alive on day 29:

| | Before | After |
| --- | --- | --- |
| Deinonychus | 0.6 (gone on 6 of 7) | 1.9 (gone on 8 of 12) |
| Thescelosaurus | 27.9 | 17.0 |
| Herbivores | 160 | 128 |
| Carnivores | 77 | 73 |

## Charges

Matt (2026-12-22): "Make big herbivores charge less often. The deinonychus should have to get closer than 8-12 meters." Built in `herd.zig`: `confrontRange` is 5 to 7 m for a carnivore that only passes, and `provoked` lets it pass in one of three one-minute spells. A carnivore hunting the animal or its kind within 24 m is charged as before, and so is one at a nest.

12 islands, 30 days of 720 s, on top of the clutch changes. Means a reserve:

| Charge | Deinonychus on day 29 (most) | Gone on | Deinonychus deaths | Thescelosaurus on day 29 |
| --- | --- | --- | --- | --- |
| 8-12 m, always | 1.9 (13) | 8 of 12 | 25 | 17.0 |
| 5-7 m, always | 7.4 (17) | 3 of 12 | 24 | 9.8 |
| 5-7 m, two spells in three (built) | 21.9 (55) | 0 | 21 | 9.5 |
| 5-7 m, every second spell | 28.9 (51) | 0 | 18 | 7.6 |
| 5-7 m, one spell in three | 33.9 (50) | 0 | 8 | 7.4 |
| 8-12 m, always, and Deinonychus dodges a charge | 36.9 (59) | 0 | 9 | 7.5 |

The table is from before the dodge below.

## Dodge

Matt (2026-12-22): "Deinonychus should dodge charging threats if it isn't already. Don't leave things that obviously make no sense." `herd.dodge`: any carnivore small enough to be charged leaps aside 1.5 m before a blow could reach it and runs, then leaves hunting for 25 s (8 s if starving) and nests for 60 s. Asleep, down, cornered or taken from behind it can still be hit.

## Hunters hold ground (built)

The coordinator's call on 2026-12-23, not confirmed by Matt. A grown hunter drives rivals of its kind off its band's ground, and a female does not lay while one is near. See [animals](../concepts/animals.md). It replaces the rule that stopped hunters breeding when the island held little meat.

8 islands of 256 cells, 60 days of 720 s, one run each, against 50ff0668. Mean (most) alive:

| | Before, day 20 | Built, day 20 | Before, day 59 | Built, day 59 |
| --- | --- | --- | --- | --- |
| Herbivores | 83 (99) | 97 (135) | 40 (56) | 61 (167) |
| Carnivores | 58 (73) | 45 (54) | 46 (56) | 32 (49) |
| Allosaurus | 16 | 11 | 15 | 8 |
| Edmontosaurus | 17 | 24 | 6 | 22 (119) |
| Deinonychus | 12 | 10 | 0, gone on 8 | 2.8, gone on 7 |
| Quetzalcoatlus | 3.8 | 3.8 | 0, gone on 8 | 1.0, gone on 6 |
| Goats and pigs | 8.5 | 11 | 0.8, gone on 7 | 0, gone on 8 |

Without the meat rule and without this one, carnivores averaged 157 on day 59.

## Population pressure (earlier trials)

Matt (2026-12-22): "Don't add superficial fixes. Any solutions should add realism. The true fix is making animal behavior and the environment realistic enough that overpopulation naturally fixes itself." So no caps and no birth rates tied to a count.

6 islands of 256 cells, 60 days of 720 s, on d46a0f09 with test switches. Mean (most) alive:

| Trial | Herbivores day 20 | Herbivores day 59 | Carnivores day 59 | Deinonychus day 59 |
| --- | --- | --- | --- | --- |
| dev | 68 (82) | 26 (38) | 60 (70) | 3.8 |
| A hunter nests only with no grown rival of another band within 1.5 territories | 87 (113) | 51 (99) | 36 (41) | 7.5 |
| The same within 3 territories | 85 (107) | 72 (161) | 19 (22) | 2.8 |
| 1.5 territories, and hungry mothers lay later and fewer, without the meat check and livestock pace | 56 (68) | 24 (38) | 30 (41) | 3.8 |
| Hungry mothers and hunters eating 5 times as much | 45 (50) | 6 (12) | 17 (27) | 0 |

- Before carcasses spoiled (8 islands, 18c92450 with an earlier dodge): 110 herbivores on day 20, 53 on day 59, 95 carnivores.
- With the meat check gone and nothing in its place, carnivores reached 500 on one island. A carcass holds half the body mass and a hunter eats well under 1% of its mass a day, so meat almost never limits hunters.
- Disease among neighbors of one kind lowered the mean a little and let some booms grow larger.
- Goats and pigs die out on most islands in every trial.
- Hidden rules left: `stock_birth.pace`, and fewer than ten spared in `hunting_select.takes` and `herd.rare`.

## Choices made

- Two spells in three, the rarest charge cut that keeps Deinonychus alive on every island without the largest numbers.

- Quetzalcoatlus keeps the oldest-female rule, because Matt named only Deinonychus.
- Ground reaches 1.5 territories, a rival is spotted from 60 m and gives way 6 m short of a bite. The bigger band stays, then the older. A band with a clutch is left alone. A played animal is neither driven off nor counted.
- The new hatching time applies to nests in every mode, not to eggs bought at a hatchery.

## Tests

- `tests/changed.py`: 437 unit tests and the construction, park and year scenarios pass.
- `tests/unit.py "herd life" "herd UI" nest`
- `tests/run_all.sh -q` passes with all of it.
- One thread against four with a restart halfway, 40,000 ticks of a reserve: identical saves.
- `tools/film.sh allosaurus --save FILE --when defend --angle above`: the owner turns on a rival and it leaves. Not seen at normal play distance or on a GPU.
- The faults the review of the ground rule found are fixed and tested, but were not reviewed again.

## Left

1. `brood.tend` stops at a father's first nest that another parent guards and never looks at his later ones. An old limit, commoner now that several Deinonychus mothers share a male. Found by reading in review.
2. Goats and pigs die out in reserves within 40 to 60 days, and Deinonychus and Quetzalcoatlus on most islands since large carnivores hunt them (item-247). Edmontosaurus still boomed to 119 on one island of 8.
3. Fold the clutch rules into [animals](../concepts/animals.md#nests-and-eggs) once item-243 releases that file.
