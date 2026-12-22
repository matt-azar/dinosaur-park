# Reserve lakes rise and fall

Status: done

Matt (2026-12-22): "How hard would it be to make the water level fluctuate with rain/droughts", then "Let's try it. Make it only apply to reserves".

## Done

- `src/world/lakes.zig` is the model. `Map.lake_drop` is how far every lake stands below its full shore, in meters. Shallow ponds dry up and deep lakes draw back. Water never spreads past the generated shore and the sea never moves.
- **Nothing new is saved.** The level follows from the seed and the clock, as the weather does. A loaded reserve replays it. A reserve from before this change loads with full lakes and settles to its level on the first tick.
- `Map.levelAt` and `Map.waterY` give the water's height at a place. Use them instead of `water_level`, which is the sea and a full lake.
- A step is an ordinary map edit (`Draft.level`). Only animals whose route the shoreline crossed plan again (`Shoreline` in `edit_routes.zig`), and swimmers stay in the water.
- Goats and pigs that a rising lake reaches step ashore. Before that fix the land herd removed them.
- No nests or camp huts on a lake bed. A pond dug at low water fills to the lakes' level.
- A truck that a rising lake caught wades out up the bed. No buildings on a dry bed.
- The season notices, the Reserve window and `park reserve` report it.
- A lake step keeps the known sea (`movesSea` in `world_patch.zig`), which also speeds up digging a pond inland.

## Measured

Headless on a cloud machine, dev b7b80077 against the same with this change. 24 reserves of 256 cells, a full year (259,200 ticks, 24 days).

| | Before | After |
| --- | --- | --- |
| Died of thirst | 544 | 691 |
| Starved | 425 | 445 |
| Killed | 3,266 | 3,199 |
| Born | 5,862 | 5,515 |
| Herbivores left | 3,012 | 2,534 |
| Carnivores left | 1,463 | 1,495 |
| Goats and pigs left | 203 | 206 |

- More than half of the missing herbivores are Thescelosaurus on two islands (seeds 3 and 31), where that species boomed before and not after. An earlier pair of runs on dev 2a2f330a gave 532 and 650 thirst deaths and 8% fewer herbivores.
- The most thirst deaths on one island in one day were 17 before and 14 after.
- The rule that keeps flyers up when the surface moves came after these runs.
- Every island kept fresh water. Levels ran from full to 1.5 m down and differ by seed and year.
- In the earlier runs one island lost 36 animals to thirst in a day. A pond dried and the way to the next lake ran past carnivores. This can happen again.
- One step on a Huge island takes 33 ms (44 ms before the sea was kept), at most once per 15 seconds. It is about a ninth of the cells on a 256-cell island. Not measured on `dellpc`.

Later the same day new islands got [more ponds](../concepts/islands.md#ponds-and-small-lakes). The same 24 seeds with them: 269 died of thirst, 252 starved, 3,856 killed, 6,655 born, 3,396 herbivores, 1,625 carnivores and 291 goats and pigs left.

## Choices made

Unconfirmed by Matt: survival has moving lakes and missions do not. A day without rain takes 1 to 19 cm by season, an ordinary storm brings about half a meter, 4% of the missing water seeps back each day, and the lowest level is 1.5 m down. Steps are 5 cm.

## Tests

- `zig build test`, filters "lakes" and "lurker", and `tests/run_all.sh -q`.
- The showcase park, 3,000 ticks: byte-identical to dev b7b80077.
- A 128-cell reserve, 60,000 ticks across the dry season: one thread in one run against four threads with eight restarts, byte-identical.
- Godot frontend, software drawing, Medium, 1280x720, cloud: a lake and a pond, full and low, from above and from the shore. Pictures in project files, `agent-shots/2026-12-22-lake-levels/`.
- Not looked at: on foot, rain, High, the minimap, a real GPU.

## Left

- A truck caught on a high point of the bed waits there until the lake falls again.
- A look on `dellpc`, and the hitch of a step on a Huge island there.
- Matt, 2026-12-22: "The lakes drying up mechanics looks good."
- If droughts prove too harsh, lower `loss_m` or `lowest_m`.
