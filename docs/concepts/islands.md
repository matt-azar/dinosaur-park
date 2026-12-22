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

## Fixed ground for tests

Tests and scenario scripts build on fixed cells, so four islands are frozen in `data/islands/fixtures/`: 12345/128 generated and leveled, and 987/128 and 1002/128 leveled. `fixtureGround` in [island.zig](../../src/world/island.zig) loads them for exactly that seed, size and layout. After a generator change, leave them alone. A new test on another seed freezes its own island there or searches for suitable ground.

The `leveled` layout, with a flat landing, is only for tests, scripts and missions without stored ground.

A player who enters seed 12345 at Tiny gets the frozen island without erosion, while the title preview shows the eroded one. The chance is one in a billion for a random seed, so this was left.

Check a change with `zig build test` and `tests/island.sh`.

## Waiting on Matt

- How much the mountains are lifted back after the rain. Eroded islands have not been looked at in Godot on Matt's machines.
