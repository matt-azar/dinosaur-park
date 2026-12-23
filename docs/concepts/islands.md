# Islands

How a new island gets its ground. The code is in [terrain.zig](../../src/world/generation/terrain.zig), with plants in [forest.zig](../../src/world/generation/forest.zig) and climate in [climate.zig](../../src/world/generation/climate.zig). Built-in parks load [stored ground](../../data/islands/README.md) instead, so the generator can change without moving their roads. Saves keep their own heights.

## Order of the steps

`generateLayout` depends on this order:

1. Noise lays out the mountain range, basin and coast.
2. `erode` wears the whole island with rain.
3. `beaches` lays sand along parts of the coast.
4. `finish` smooths the ground, lifts the summits back, then raises low peaks on islands of 256 cells and up.
5. `keepWaterline` undoes any cell the sand drained or flooded.

The same seed and size must always give the same island. The rain draws from its own stream (`rng.at(seed, 0, 0, 0xE705)`).

## Rain erosion

Matt, 2026-12-20, approved bringing back the erosion of 2026-12-11, evenly over the whole island (item-187). There is no flat landing on new islands (Matt, 2026-12-13).

- [erosion.zig](../../src/kernels/erosion.zig) runs one drop per 6 cells, starting on ground at least 8 m above the sea.
- Rain alone takes 3 to 12 m off the crests, so `finish` lifts the high ground back toward its old summit, by at most 30% of the worn height. A larger lift makes Tiny islands steeper than the terrain test allows.
- Peaks stayed within about 1.5 m of their old height, and the share of gentle land (under 0.75 m a cell) rose at every size tried.

Generator alone at `23543711`, before beaches were added, ReleaseFast, cloud VM (four cores): 128 cells 2.3 to 6 ms, 256 cells 9 to 30 ms, 384 cells 21 to 80 ms, 768 cells 90 to 375 ms. No repeat command was kept.

## Ponds and small lakes

Matt, 2026-12-22: "Since the initial water level is the highest it will ever be on an island, can we modify the island generator to generate slightly more lakes and ponds?" A first version dug separate ponds after the island was finished. It added two to a Medium island, and they looked artificial. Later the same day: "Decrease them again to just slightly more than the original amount, and make the new ponds less artificial looking. I want a solution that makes them form naturally slightly more often, not artificially added ponds".

No step places a pond. Water stands wherever the ground dips below the sea level inland. `elevation` deepens the hollows between hills by up to 1.4 m (`hollow`), before the rain and the smoothing, so slightly more of them hold water. The deepening fades out toward the sea, so the coast stays almost the same. Lakes a seed already had can grow a little. Raise or lower `hollow` for more or fewer.

Averages of the original generator, the dug ponds and the deeper hollows, 80 seeds a size (24 at 384, 8 at 768):

| Cells | Lakes and ponds | Average walk to fresh water | Fresh water, cells | Gentle building ground against the original |
| --- | --- | --- | --- | --- |
| 128 | 2.5, 3.1, 2.6 | 47, 43, 46 m | 735, 788, 792 | -2.0%, -0.5% |
| 192 | 2.8, 3.9, 3.1 | 69, 56, 66 m | 1,627, 1,745, 1,763 | -1.8%, -1.2% |
| 256 | 3.6, 5.5, 4.1 | 88, 65, 80 m | 2,915, 3,259, 3,178 | -2.4%, -1.2% |
| 384 | 5.7, 10.4, 7.7 | 122, 73, 103 m | 6,021, 6,723, 6,698 | -2.1%, -1.2% |
| 768 | 36, 54, 42 | 136, 76, 113 m | 26,758, 29,470, 29,575 | -1.8%, -1.1% |

A year in a reserve of 256 cells (`tools/balance/reserve.py --ticks 172800`, 24 islands played twice, before item-243), original, dug ponds and deeper hollows: died of thirst 5.0, 1.5 and 3.9, starved 2.8, 1.0 and 2.3, herbivores left 143, 138 and 151, carnivores left 47, 50 and 48. The tool flags none of these between the original and the deeper hollows. The dug ponds sat where the walk to water was longest and were 2 to 3 m deep, while a natural new pond is often under 1.5 m deep and can dry out in the dry season.

## Fixed ground for tests

Tests and scenario scripts build on fixed cells, so four islands are frozen in `data/islands/fixtures/`: 12345/128 generated and leveled, and 987/128 and 1002/128 leveled. `fixtureGround` in [island.zig](../../src/world/island.zig) loads them for exactly that seed, size and layout. After a generator change, leave them alone. A new test on another seed freezes its own island there or searches for suitable ground.

The `leveled` layout, with a flat landing, is only for tests, scripts and missions without stored ground.

A player who enters seed 12345 at Tiny gets the frozen island without erosion, while the title preview shows the eroded one. The chance is one in a billion for a random seed, so this was left.

Check a change with `zig build test` and `tests/island.sh`.

## Waiting on Matt

- The look and number of ponds with the deeper hollows.
- How much the mountains are lifted back after the rain. Eroded islands have not been looked at in Godot on Matt's machines.

## Woods

Item-253. In a reserve or survival game the trees of an island come and go. [woodland.zig](../../src/game/wildlife/woodland.zig) says when they seed, grow and die, and `forest.support` how many a place can hold. Every change of a tree edits the map, so changes wait for the next step of the lakes and share its edit and its redraw. Keep new tree changes on that path (`woodland.ride`). An edit of its own costs a long frame. Rocks are not in the map: only a draft knows where they lie (`Change.existing_rock`).
