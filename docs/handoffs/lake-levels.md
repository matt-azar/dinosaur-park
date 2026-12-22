# Reserve lakes rise and fall

Status: open

Matt (2026-12-22): "How hard would it be to make the water level fluctuate with rain/droughts", then "Let's try it. Make it only apply to reserves".

## Done

- `src/world/lakes.zig` is the model. `Map.lake_drop` is how far every lake stands below its full shore, in meters. Shallow ponds dry up and deep lakes draw back. Water never spreads past the generated shore and the sea never moves.
- **Nothing new is saved.** The level follows from the seed and the clock, as the weather does. A loaded reserve replays it. A reserve from before this change has full lakes and settles to its level on the first tick.
- `Map.levelAt` and `Map.waterY` give the water's height at a place. Use them instead of `water_level`, which is the sea and a full lake.
- A step is an ordinary map edit (`Draft.level`). Only animals whose route the shoreline crossed plan again (`Shoreline` in `edit_routes.zig`), and swimmers stay in the water.
- Goats and pigs that a rising lake reaches step ashore. Before that fix the land herd removed them.
- No nests or camp huts on a lake bed. A pond dug at low water fills to the lakes' level.
- The season notices, the Reserve window and `park reserve` report it.
- A lake step keeps the known sea (`movesSea` in `world_patch.zig`), which also speeds up digging a pond inland.

## Measured

Headless on a cloud machine, dev 2a2f330a against the same with this change. 24 reserves of 256 cells, a full year (259,200 ticks, 24 days).

| | Before | After |
| --- | --- | --- |
| Died of thirst | 532 | 650 |
| Starved | 391 | 411 |
| Killed | 3,234 | 3,136 |
| Born | 5,555 | 5,340 |
| Herbivores left | 2,733 | 2,509 |
| Carnivores left | 1,507 | 1,474 |
| Goats and pigs left | 207 | 198 |

- Every island kept fresh water. Levels ran from full to 1.5 m down and differ by seed and year.
- The worst day was on seed 7, where a pond dried and 36 animals, mostly Thescelosaurus, died in a day. The way to the next lake ran past carnivores.
- One step on a Huge island takes 33 ms (44 ms before the sea was kept), at most once per 15 seconds. It is about a ninth of the cells on a 256-cell island. Not measured on `dellpc`.

## Choices made

Unconfirmed by Matt: survival has moving lakes and missions do not. A day without rain takes 1 to 19 cm by season, an ordinary storm brings about half a meter, 4% of the missing water seeps back each day, and the lowest level is 1.5 m down. Steps are 5 cm.

## Tests

TESTS

## Left

- A look on `dellpc`, and the hitch of a step on a Huge island there.
- If droughts prove too harsh, lower `loss_m` or `lowest_m`.
