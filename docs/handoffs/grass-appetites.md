# Realistic grass and appetites

Status: open

Matt (2026-12-23): "Make grass and appetites more realistic". Then, about a trial with 40-day grass: "Go back to the old rule of grass growing back every 12 days but make only rainy season days count". Also "Don't worry about tuning things to meet artificial metrics like ensuring species survive", and he does not care much about goats and pigs in reserves.

## Done

- Grass grows only on rainy season days, 12 of them from bare to full. Goats and pigs eat realistic amounts. Rules, figures and sources are in [animals](../concepts/animals.md#grazing).
- Saves: the livestock block is now `LIV2` and holds the grass clock. A `LIV1` save starts it from the old clock, so its grass keeps what has grown.
- A played pig's mouthful of fruit takes fruit in proportion to its smaller stomach.
- The season notices, the forecast, the Reserve window, Dave and the game guide say that grass waits for the rains.

## Triceratops in the dry season

Triceratops now strips leaves once the grass around it is gone (Matt, 2026-12-23). The rule is in [animals](../concepts/animals.md#grazing). No saved data was added and nothing was tuned.

One run each on 3 islands of 256 cells, no player, living Triceratops at the last days of the dry season (before is `74c37d11`):

| Island | Day 18 before | Day 18 now | Day 27 before | Day 27 now |
| --- | ---: | ---: | ---: | ---: |
| 7 | 51 | 50 | 16 | 36 |
| 42 | 27 | 32 | 1 | 14 |
| 2024 | 38 | 34 | 6 | 21 |

They still get thin and some still starve. Trees lost stayed about the same. My choices, not confirmed by Matt: one spot in ten, 20 m, and that a Triceratops can reach as much of a tree as the other browsers can.

An independent review found no serious fault. Its four small findings are fixed (after the runs above): a feeder comes before trees, a played one eats the grass under it first, its hint, and a test of that.

Test: `tests/unit.py Triceratops`.

## Why the birth rule stays

`stock_birth.pace` slows goat and pig births as their number grows. With realistic appetites the grass feeds even more of them, so removing it does the opposite of what was hoped. In one trial (3 islands, 60 days, no such rule, slower grass than now) goats and pigs passed 1,100 on average. With the dinosaurs that is near the limit of 1,500 animals, and at the limit no dinosaur can lay. So it was put back.

## Choices made (Matt has not confirmed them)

- An even pace, as in the old rule. Grass under trees keeps its faster growth, in the rains only.
- Leaves, fruit, trees and fish still recover in the dry season.
- 5.3 and 8 kg a day for goats and pigs.

## Tried and dropped

- Grass over 40 or 60 days on an S-curve with a stubble, leaves over 40 days and fruit over 24. Matt preferred 12 days.

## Measured

One short run to see that it works: 3 islands of 256 cells, 30 days of 720 s, one run each. Few animals starve in the rainy season and more in the dry one (1, 22 and 52 an island in the first, second and third ten days). Triceratops, which eats only grass, fell from about 30 to 2 an island by the end of the first dry season. Browsers held up. This is the rule at work, not a fault, and nothing was tuned for it.

## Tests

- `tests/changed.py` passed (1,547 unit tests and all scenarios).
- `tests/unit.py "rainy season" "own clock" "played pig"` covers the season rule in parks and reserves, older saves and the pig's fruit.
- `tests/run_all.sh -q` passed on 135de5e1. 10,800 ticks of a reserve give the same bytes on one thread and on four with a restart halfway, and a save from before this work loads and plays on.
- An independent review of 135de5e1 found no defect in the clock or the saves. Its small findings (season texts, comments, the pig's dry season ration) are fixed.
- Not run: `dellpc`, a real GPU, play by hand.

## Left

- Matt's look at a reserve through a dry season.
- Mown lawns in parks (`services.growingClock`) still grow slowly in the dry season. Only eaten grass waits for the rains.
