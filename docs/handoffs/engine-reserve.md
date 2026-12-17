# Nature Reserve in the standalone engine · item 83
Status: done

## Implementation

* The live wildlife is shared with parks, survival and missions. See [engine-wildlife.md](engine-wildlife.md) for movement, packs, families, needs, flight and water. Standard stocking uses the shipping groups of 94 adult dinosaurs and 36 goats and pigs. Filling an island tops it up to 1,500, counting eggs. Releases are free.
* The reserve clock runs through 480 seconds of daylight and 240 of night. Each day starts at 06:00. Season day, pasture growth and history use that clock, including after loading a save at night.
* `reserve_records.zig` saves today's counters separately from the last 120 completed days. Each row carries the resident count by species, herbivores, carnivores, eggs, births, causes of death, lost trees and both sides of the food web. The weekly figures combine the previous seven days and the running count for today. Restoring rejects invented species, inconsistent totals and discontinuous history.
* `reserve.zig` reads the live population for herd size and sex, notables and six generations of descendants. `park reserve FILE` reports that data and the full day history. `park new 1002 256 --mode reserve --stock normal --save FILE` makes the standard island.
* The window follows the shipping Animals and Ecosystem tabs. The first has Stock the island, the season, release and follow by species, the week's food web and the notable animals. The Ecosystem tab lets the player combine species, births and deaths on the same scale. The graph has a day cursor and a readout when the pointer is over it. A small window scrolls the ledger and pages through the graph labels.

## Checks and limitations

A 256-cell island created at seed 1002 ran for 226,800 ticks. Saves made on days 1, 5, 10, 15 and 21 all verified. All twelve dinosaur species and both livestock species survived. The first 21-day observation ended with 869 herbivores, 88 carnivores, 39 livestock and 220 eggs. Thescelosaurus grew unusually quickly. A route scheduling correction eliminated the observed hunger and thirst losses in a replay of the next day, while the same 55 animals died of old age. See [the wildlife handoff](engine-wildlife.md#measured). Long-term species balance still deserves observation. A separate full-capacity day and night is recorded in the wildlife handoff.

Both tabs were captured in the shipping game and the standalone viewer at 932 by 1005. The comparison sheet is in `~/.cache/dinopark-agents/shots/item-83/contact.png`. The viewer capture used a private build with the HUD shown in screenshot mode. Its upper clock predates the reserve clock hook. The focused wildlife checks passed with the game and ledger code included.

No change to native RNG, Zig, module imports or production dependencies.

## Full seasonal cycle

A second single-thread run with the revised route scheduler and tree cycle used `park new 1002 256 --mode reserve --stock normal` and advanced 259,200 ticks. Each of the six checkpoints passed a save and reload check. The figures below use the living census in `park reserve`. The general run counts include carcasses.

| Completed day | Herbivores | Carnivores | Livestock | Eggs | Free places |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 72 | 19 | 33 | 0 | 1,376 |
| 6 | 165 | 47 | 79 | 29 | 1,180 |
| 12 | 265 | 87 | 87 | 39 | 1,022 |
| 18 | 432 | 97 | 49 | 87 | 835 |
| 21 | 620 | 117 | 34 | 66 | 663 |
| 24 | 895 | 152 | 27 | 139 | 287 |

All fourteen species survived. The ledger recorded 1,366 births, 422 deaths and 12 trees lost. Deaths included 225 from age, 134 from predation, 60 from starvation and three from thirst.

The last three days had 1,388 meat meals and no new hunts. One tick after reloading day 24 there were 84 dinosaur carcasses holding 92,752 kg of meat. Of 152 carnivores, 125 had a carcass among their immediate choices and none was hungry enough to pursue live prey. The shipping rule in `scripts/entities/dinosaur.gd` gives carcasses first priority.

One year on one island does not establish long-term balance. Thescelosaurus reached 600 living animals and 113 of the 139 eggs. Two Ankylosaurus and four pigs remained. A useful follow-up would compare breeding and replacement rates across seeds before changing the shipping rules. The local checkpoints, history and one-tick food-choice measurements are under `~/.cache/dinopark/agent-user/codex/tmp/item92/annual20261217/`.
