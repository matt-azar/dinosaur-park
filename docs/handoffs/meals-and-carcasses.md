# Longer meals and drinks, and carcasses that spoil

Status: open

Matt, 2026-12-22: "Make eating and drinking take longer. An herbivore should have to take more of a risk to drink." and "Make carcasses spoil after a while so carnivores are forced to hunt more often".

## Done

Item-245.

- **Drinks and meals** (commit "Make drinks and meals last long enough to be a risk"). `needs.zig` holds the seconds from empty to full for the AI and the player in every mode. A dinosaur's typical drink went from about 1.4 s to 14 s and a carnivore's typical meal from about 2 s to 13 s.
- **Played animals** drink on after one press until full or until they walk off, instead of filling up in 1.2 s.
- **Carcasses** (commit "Spoil carcasses in one to two days in a reserve"). In a reserve a dinosaur's carcass lasted 0.75 to 3 days and aged at a quarter of that speed with animals around it. Now it lasts one to two days, longer for a heavier animal, whoever is near. Goats and pigs keep half a day, park dinosaurs three quarters. A played hunter that inspects old meat reads "Meat, soon spoiled".
- A visit to a park feeder lasts until the animal is full. It would have ended after 8 s of a 12 s meal.

## Measured

`tools/balance/reserve.py`, 24 islands played twice for 12.5 days, mean per reserve. Before is 3227d8c4. Meals alone is e5877dd9, both is d839becb and spoiling alone is d839becb without the first change (local builds). The feeder fix came after and touches only parks.

| | Before | Meals alone | Spoiling alone | Both | Both against before |
| --- | --- | --- | --- | --- | --- |
| Killed by predators | 46.9 | 44.4 | 52.5 | 51.1 | maybe |
| Killed within 20 s of drinking | 5.3 | 8.9 | 6.0 | 10.2 | changed |
| Hunts | 102 | 97 | 118 | 114 | changed |
| Died of thirst | 0.35 | 0.50 | 0.48 | 0.46 | chance |
| Starved | 0.31 | 0.38 | 0.25 | 0.42 | chance |
| Herbivores left | 102.1 | 99.1 | 94.6 | 91.3 | changed |
| Carnivores left | 39.7 | 38.9 | 39.4 | 38.4 | chance |
| Goats and pigs left | 25.9 | 22.6 | 21.4 | 20.4 | maybe |

Meals alone changed only the kills at water for certain among these rows. Spoiling alone changed kills, hunts and herbivores left.

30 days, 12 islands, one run each, mean left (herbivores, carnivores, goats and pigs). One run each, so small differences mean nothing.

| | Herbivores | Carnivores | Goats and pigs | Species lost |
| --- | --- | --- | --- | --- |
| Before | 108.1 | 67.3 | 15.2 | none |
| Meals alone | 89.7 | 65.7 | 14.3 | Ankylosaurus on 1 island, Quetzalcoatlus on 1 |
| Both, spoiling in 0.5 to 0.75 days | 51.2 | 52.5 | 5.3 | goats on 2, pigs on 3, Deinonychus on 1 |
| Both, 0.75 to 1.5 days | 66.8 | 61.0 | 6.8 | pigs on 1 |
| Both, 1 to 2 days (chosen) | 67.2 | 59.1 | 8.3 | none |

The 14 s and 13 s typical visits are scaled from 9 s and 12 s measured on 6 islands with a 30 s full drink. The Showcase park over 3 days with an earlier version: no deaths of hunger or thirst before or after.

## Choices made

None confirmed by Matt: every duration above, that parks change in the same way, that goats and pigs graze no slower (a full meal already took 120 s), and that a goat or pig at the water still finishes its drink with a calm carnivore near.

## Tests

- `tests/unit.py herd needs wildlife cropping carrion carcass played stalk`
- `tests/run_all.sh -q` passed (1517 unit tests and every scenario), and so did `tests/changed.py`, both before the rebase onto the charge dodge (18c92450). After it: `tests/unit.py behavior hunting wary herd stalking carrion`.
- One against four threads with a restart halfway, 9,000 ticks, sandbox and reserve: identical saves.
- The balance runs were made before the last two fixes, the feeder visit and old saves. Neither touches a new reserve.
- Not seen in first person, as a played animal on screen, or on a GPU.

## Workarounds

`Stock_DRINK_TIME` is still in the saved tuning table but no longer read, because an old save would bring back its 8 s.

## Left

- Herbivores fall by about a third over 30 days against before. If Matt minds, slower spoiling or shorter drinks is the lever.
- Matt's look at it in play.
- Big animals' heads stop above the water when they drink (item-218, [models](../models.md)). Drinks now last long enough for that to show, and nothing makes a drinker lift its head and look about.
