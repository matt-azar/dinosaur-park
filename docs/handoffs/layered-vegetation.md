# Layered vegetation placement

Status: open (queued, nothing built)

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

## What exists today (dev 49409c5a)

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

Nothing yet.

## Tests

`zig build test` (forest tests), `tests/run_all.sh -q`, before and after shots in the Godot frontend on Low and High.

## Left

Everything, starting with the cheapest test above.
