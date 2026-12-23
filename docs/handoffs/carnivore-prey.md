# Large carnivores hunt smaller carnivores (item-247)

Status: open

Matt (2026-12-22): "Large carnivores should eat smaller carnivores if they get hungry enough. Small carnivores should be afraid of large carnivores." On reserve numbers, later that day: "Don't add superficial fixes. Any solutions should add realism." So no rule spares a carnivore for being rare.

## Before

A starving reserve hunter could take a much smaller carnivore, but almost none did. In parks none could. A grown small carnivore ignored a large one, even one hunting it.

## Done

On dev up to `afa95fb1`. [outsized.zig](../../src/game/dinosaurs/outsized.zig) holds the one rule, by body mass, for parks and reserves. A carnivore of another kind up to 55% of the hunter's mass is prey to it and fears it. Young ones count at their own mass.

- **Hunting** (`hunting_select.takes`): the smaller the prey, the sooner. A Deinonychus tempts a Tyrannosaurus at 55% hunger, an Allosaurus at 82%. Easier prey comes first (`outsized.trouble`), and one that is faster is left alone unless it is near, asleep or badly hurt.
- **Fear** (`herd.alert`, `wary.giveWay`): it flees a hunter after it or its kind, and a played one at a run. It walks off from a calm, patrolling or creeping one within 30 m and runs from one within 8 m. The 30 m shrinks to as little as half when it easily outruns the other or can fly. An exhibit halves it again. A parched one drinks regardless.
- **Senses** (`Profile.keen`): Deinonychus and Quetzalcoatlus see farther than other animals.
- **Flight** (`wild_flight.route`): a fleeing Quetzalcoatlus takes off, from any danger. Just brought down, it runs for 20 s first.
- **At the water** (`herd.startled`, `07b386c5`): one fishing from the bank or walking to a swim looks up twice a second and sees to a hunter like any other. Before, it noticed nothing. It keeps its errand if its way already leads clear. This holds for every dinosaur on its way to a swim.
- At a carcass the old ranking still decides (`carcass_rank`), and a small carnivore on its own hunt breaks off only when hunted.

## Measured

`tools/balance/reserve.py 9511e6e2 afa95fb1 --first-island 25 --ticks 216000`: 48 reserves over 30 days, a mean of one reserve. The build before has longer meals (item-245), the better Deinonychus breeding (item-246) and the dodge.

| | Before | After | Chance |
| --- | --- | --- | --- |
| Carnivores killed by hunters | 1.3 | 5.5 | |
| Deinonychus killed by hunters | 1.3 | 4.1 | ±0.8 |
| Deinonychus left | 24.7 | 14.7 | ±2.7 |
| Quetzalcoatlus left | 7.5 | 4.8 | ±0.8 |
| Carnivores left | 72.3 | 60.4 | ±3.1 |
| Herbivores left | 69.2 | 78.1 | ±3.8 |
| Triceratops left | 13.3 | 16.6 | ±1.8 |
| Reserves without Deinonychus, Quetzalcoatlus | 0, 0 of 48 | 3, 3 of 48 | |

The other carnivores and starvation stay within chance. Small carnivores also eat fewer meals, because they keep away.

Seeing hunters at the water, `reserve.py 50ff0668 07b386c5` (48 reserves, 12.5 days): no row beyond chance. Quetzalcoatlus left 4.67 to 4.81, ±0.58.

### Over 60 days the small kinds nearly die out

The 30-day figures understate this. `reserve.py --islands 8 --ticks 432000`, 16 reserves, a mean of one reserve. The first two columns differ only by this change. The last, `2145f0a0`, also has hunters' own ground (item-246) and smaller pond stocks (item-248).

| | Before `9511e6e2` | This change `afa95fb1` | dev `2145f0a0` |
| --- | --- | --- | --- |
| Deinonychus left | 9.4 | 1.4 | 2.9 |
| Quetzalcoatlus left | 7.4 | 0.9 | 1.1 |

Births and deaths over the 60 days, first and last column (`--probe`, script and full table in project files `balance/probes/`):

| | Before | dev |
| --- | --- | --- |
| Deinonychus born | 29.8 | 17.7 |
| Deinonychus killed by an Allosaurus | 13.1 | 10.9 |
| Quetzalcoatlus born | 6.5 | 3.6 |
| Quetzalcoatlus killed by an Allosaurus | 0.1 | 3.3 |
| Quetzalcoatlus killed by a Deinosuchus | 0.1 | 0.8 |

Deinonychus loses births, not more animals to hunters. Whether that is fear keeping pairs from mating and nesting, or fewer grown animals, is not known. Quetzalcoatlus loses both: it breeds so slowly that about four more kills in 60 days are too many.

## Review

Two independent reviewers. Fixed: raptors died of thirst beside a sleeping Tyrannosaurus, a hunter creeping after other prey was ignored, a fleeing Quetzalcoatlus came down again at once, and natural sleep did not count as asleep. Both rechecked their findings, the last at `47942095`. `afa95fb1` adds the one line the second reviewer proposed after that. A third checked the change at the water, had two faults fixed and rechecked `07b386c5`.

## Choices made

Not confirmed by Matt: 55% of the mass, the hunger at which each is hunted, the distances, the sharper senses, and that this also happens in exhibits.

## Tests

- `tests/unit.py outsized wary`, and `tests/run_all.sh -q` at `47942095`. `tests/changed.py` at `afa95fb1`.
- `tests/unit.py outsized` and `tests/run_all.sh -q` at `07b386c5`. No test covers the three-tick pace of a reserve at the water.
- Filmed: an Allosaurus runs down a grown Deinonychus on island 4 (project files, `agent-shots/2026-12-23-carnivore-hunt/`). A fishing Quetzalcoatlus taking off has not been filmed.

## Left

- **First: keep the small kinds alive over 60 days, through behavior.** Matt ruled out superficial fixes, so no protected minimum and no birth rate tied to a count. Find out why fewer Deinonychus hatch (count courtships, clutches laid, clutches left or eaten), and where Allosaurus catches Quetzalcoatlus (state, light, tree cover, distance noticed). Leads, all untested: nesting and resting away from large hunters' ground, a pack that guards its clutch together, a Quetzalcoatlus that rests and nests where hunters can't walk, and a large hunter that gives up on small prey sooner. Judge it over 60 days.
- Hunters still spare any herbivore species with fewer than ten left until they are 85% hungry (`hunting_select.takes`). That is a hidden protection of the kind Matt does not want.
