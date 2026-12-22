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

## Choices made

- Two spells in three, the rarest charge cut that keeps Deinonychus alive on every island without the largest numbers.

- Quetzalcoatlus keeps the oldest-female rule, because Matt named only Deinonychus.
- The new hatching time applies to nests in every mode, not to eggs bought at a hatchery.

## Tests

- `tests/changed.py`: 437 unit tests and the construction, park and year scenarios pass.
- `tests/unit.py "herd life" "herd UI" nest`
- `tests/run_all.sh -q` passes.

## Left

1. `brood.tend` stops at a father's first nest that another parent guards and never looks at his later ones. An old limit, commoner now that several Deinonychus mothers share a male. Found by reading in review.
2. Fold the clutch rules into [animals](../concepts/animals.md#nests-and-eggs) once item-243 releases that file.
