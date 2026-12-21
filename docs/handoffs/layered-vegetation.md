# Layered vegetation placement

Status: open (built, waiting for Matt to judge the look)

Matt (2026-12-21): "Backlog it", in answer to the summary of what O3DE's vegetation system does and the offer to grow our forests that way. Item `item-207`, no owner yet.

## The idea

Borrow the techniques of O3DE's vegetation system, not the engine. Our island and trees are already generated from a seed in Zig, so O3DE itself is not wanted: no engine, no code and no data from it, only the placement rules below, written in our own generator.

- **Layers, each with its own spawner**: canopy trees, understory (small trees and shrubs), ferns, and grass. Each layer has its own density, filters and random stream.
- **Filters driven by maps**: noise, slope, altitude and moisture (distance to fresh water and the sea, low ground) decide where each layer may grow and how thickly.
- **Clustering**: trees gather into groves and thin out at their edges instead of being evenly scattered. Understory and ferns follow the canopy's shade and edges.
- **A tree line**: trees stop with altitude, with a ragged edge, and thin out on steep ground.
- **Jitter**: each instance gets a random rotation, scale and position offset within its cell, and leans with the slope.
- **Blockers with priorities**: paths, roads, buildings, fences and water keep plants off, and a higher layer keeps a lower one from overlapping it (no fern inside a trunk, no two crowns in one spot).
- **Determinism per seed and area**: the same island always grows the same way, and regrowing one area does not change any other.

## What existed before this work (dev 49409c5a)

`src/world/generation/forest.zig` already does part of this for trees and rocks only: woodland stands from two smoothed lattice noise fields (`patch` at 17 and 6 cells), gaps inside stands, no trees on cells steeper than 2.5 m, a tree line at 30 to 42 m above sea level, rocks more likely on exposed or steep ground, a random yaw, a grown scale, per-cell random streams (`park.rng.at`), and the feathered clearing at the landing on leveled layouts. There is one tree per cell at most and no understory, fern or moisture layer. Grass tufts are drawn near the camera by the clutter pass and thinned by the clutter setting. They are not part of this placement.

Read before starting: [orientation](../orientation.md) for the area guides, `docs/concepts/performance.md`, `src/presentation/scenery.zig` (the SCN1 rows), and item-183's handoff (`generated-trees.md`), which is replacing the tree models themselves. The two can go in either order but touch the same scenery rows: check that item's claim before editing.

## Cheapest test first

Before building the whole system: regrow one showcase woodland with layers, clustering and the slope and moisture filters, and compare before and after shots of it on Low and High from the same cameras (overhead and on foot). If it does not look clearly more natural, stop there.

## Things to watch

- Determinism: the island and the showcase must still be identical for a seed; the forest tests in `forest.zig` and `tests/run_all.sh -q` must pass. Changing what a seed grows changes new islands, so say so to Matt before it lands.
- Saves: trees and scenery rows are saved, so an old park keeps its trees. New layers that are saved need a save version step.
- Frame cost: more layers mean more instances. Keep them batched and chunk-culled with the far-forest path, put the new layers behind the clutter setting (or a new one), and measure draw calls and triangles on Low (mjapc, 30 fps) and High (dellpc, 60 fps) as AGENTS.md sets out.
- The SCN1 row limit (`scenery.max_rows`, 131,072): extra layers may need their own rows or a separate instanced store rather than SCN1 rows.

## Done

Built 2026-12-21 in the commits titled "(item-207)" on `dev`. Matt asked for varied tree heights and realistic spacing, forests, savannas, better beaches and mountains, and later that what counts as a biome must depend on the live land, so a mountain the player raises counts.

- `src/world/generation/climate.zig`: a dampness survey every 4 cells, made once for a generated island and stored as the optional last section `CLM1`. The driest 30% of samples are savanna and the dampest 45% forest, by rank, so every island gets both.
- `src/world/generation/forest.zig`: canopy, understory, meadow, savanna and coastal layers propose trees, then the tallest claim room first and crowded ones make way.
- `src/world/generation/terrain.zig`: beaches up to 7.5 cells wide with shallows. `keepWaterline` keeps every cell as wet or dry as it was.
- `src/presentation/soil.zig`, `terrain.zig`, `meadow.zig`: ground color, rock, leaf litter and tufts read the live heights and trees. Planting greens a savanna, felling dries it, raising a mountain bares its rock.
- Imported 0.3 parks, old saves, built-in parks and frozen test islands have no `CLM1` and keep their ground and trees.

## Measured

Medium islands (256), before to after:

| Seed | Trees | Share of land |
| --- | --- | --- |
| 7 | 4,059 to 2,634 | 11% to 7% |
| 42 | 3,808 to about 2,760 | 10% to 7% |
| 2024 | 2,622 to about 2,630 | little change |

Tree heights at the 5th, 50th and 95th percentile and the tallest: 4.0, 6.2, 8.1 and 20.9 m before, 2.0, 5.6, 9.9 and 23.7 m after. Making an island in a Debug build took 0.52 s before and 0.56 s after at 256, and 4.3 s and 5.5 s at 768 (timed before `keepWaterline`, which adds two smoothing passes). Not measured on a real GPU.

Pictures: project files `agent-shots/2026-12-21-biomes/`.

## Choices made (not confirmed by Matt)

- Shares of savanna and forest, beach width, tree heights, a tree line of about 15 to 37 m, rock from 10 m up and full at 27 m.
- Ferns and grass are not saved rows. Grass stays with the clutter pass.
- Very dry high ground on old islands is drawn slightly paler, because the ground shader has no climate flag.

## Tests

`zig build test` ("beaches move no waterline", "woods hold trees of every height...", "a raised mountain turns to rock and a planted wood greens the savanna on the next build", the climate and soil tests) and `tests/run_all.sh -q`.

## Left

- Matt's verdict on the look.
- Frame time on `dellpc` (High) and the standalone SDL viewer's look, which shares the meshes but not the paler savanna shading.
- Use the shared live tree cover from item-220 (`src/world/land.zig`) in `soil.zig` once it is on `dev`.
- Reserve balance with fewer trees. Prey now hide from hunters behind trees (item-216).
