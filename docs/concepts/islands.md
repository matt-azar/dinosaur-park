# Islands

How a new island gets its ground. The code is in [terrain.zig](../../src/world/generation/terrain.zig), with plants in [forest.zig](../../src/world/generation/forest.zig) and climate in [climate.zig](../../src/world/generation/climate.zig). Built-in parks load [stored ground](../../data/islands/README.md) instead, so the generator can change without moving their roads. Saves keep their own heights.

## Order of the steps

`generateLayout` depends on this order:

1. Noise lays out the mountain range, basin and coast.
2. `erode` wears the whole island with rain.
3. `beaches` lays sand along parts of the coast.
4. `finish` smooths the ground, lifts the summits back, then raises low peaks on islands of 256 cells and up.
5. `keepWaterline` undoes any cell the sand drained or flooded.
6. `ponds` hollows a few more ponds and small lakes out of low ground. Nothing else moves.

The same seed and size must always give the same island. The rain draws from its own stream (`rng.at(seed, 0, 0, 0xE705)`).

## Rain erosion

Matt, 2026-12-20, approved bringing back the erosion of 2026-12-11, evenly over the whole island (item-187). There is no flat landing on new islands (Matt, 2026-12-13).

- [erosion.zig](../../src/kernels/erosion.zig) runs one drop per 6 cells, starting on ground at least 8 m above the sea.
- Rain alone takes 3 to 12 m off the crests, so `finish` lifts the high ground back toward its old summit, by at most 30% of the worn height. A larger lift makes Tiny islands steeper than the terrain test allows.
- Peaks stayed within about 1.5 m of their old height, and the share of gentle land (under 0.75 m a cell) rose at every size tried.

Generator alone at `23543711`, before beaches were added, ReleaseFast, cloud VM (four cores): 128 cells 2.3 to 6 ms, 256 cells 9 to 30 ms, 384 cells 21 to 80 ms, 768 cells 90 to 375 ms. No repeat command was kept.

## Ponds and small lakes

Matt, 2026-12-22: "Since the initial water level is the highest it will ever be on an island, can we modify the island generator to generate slightly more lakes and ponds?" (item-235 made [reserve lakes fall and refill](../handoffs/lake-levels.md)). Parks and reserves share the one generator, so both get them. Existing islands and built-in parks keep their ground.

One pond or small lake is added per 32,768 cells, every third a lake. Each goes where the walk to fresh water is longest, on low ground, away from the sea, other water and the landing. Averages before and after, 60 seeds a size (24 at 384, 8 at 768):

| Cells | Lakes and ponds | Fresh water, share of land | Average walk to fresh water | Left 1.5 m down |
| --- | --- | --- | --- | --- |
| 128 | 2.5 to 3.1 | 8.1 to 8.7% | 47 to 43 m | 2.3 to 2.9 |
| 192 | 2.8 to 4.0 | 7.8 to 8.4% | 69 to 55 m | 2.5 to 3.6 |
| 256 | 3.6 to 5.6 | 7.8 to 8.8% | 87 to 64 m | 2.5 to 4.5 |
| 384 | 5.7 to 10.4 | 7.0 to 7.9% | 122 to 73 m | 2.6 to 7.3 |
| 768 | 36 to 54 | 7.7 to 8.5% | 136 to 76 m | 8 to 26 |

Over a third of the islands of 128 cells have no room for one. Banks slope at most 0.85 m a cell and only ground up to about 6 m is touched.

In 24 reserves of 256 cells over a full year, animals that died of thirst fell from 691 to 269 (544 before lakes moved at all) and herbivores left rose from 2,534 to 3,396.

Gentle building ground (under 0.75 m a cell) falls by 1.6% at 128 cells, 2.6% at 256 and 1.9% at 384. The worst of 40 seeds lost 13% of it near the start. A player can fill a pond with the terrain tools. Generation takes about as long as before.

## Fixed ground for tests

Tests and scenario scripts build on fixed cells, so four islands are frozen in `data/islands/fixtures/`: 12345/128 generated and leveled, and 987/128 and 1002/128 leveled. `fixtureGround` in [island.zig](../../src/world/island.zig) loads them for exactly that seed, size and layout. After a generator change, leave them alone. A new test on another seed freezes its own island there or searches for suitable ground.

The `leveled` layout, with a flat landing, is only for tests, scripts and missions without stored ground.

A player who enters seed 12345 at Tiny gets the frozen island without erosion, while the title preview shows the eroded one. The chance is one in a billion for a random seed, so this was left.

Check a change with `zig build test` and `tests/island.sh`.

## Waiting on Matt

- The number and size of the added ponds.
- How much the mountains are lifted back after the rain. Eroded islands have not been looked at in Godot on Matt's machines.
