# The native map (workstream F)

The park's map as the native library holds it: the ground, what lies on each cell, the fences and the regions. It is part of the one native `World` (`native/src/world.zig`), so a kernel asks it in Zig and never through the script.

| File | What |
|---|---|
| `native/src/map.zig` | `Map`: the grids and every question, plain Zig over them |
| `native/src/height_field.zig` | `HeightField`: `Terrain.height_at` |
| `native/src/map_kernel.zig` | `MapKernel` (version 3): the script's side, which writes the map and asks one question at a time |
| `scripts/world/park_map.gd`, `terrain.gd` | the writers: every write is told to the library as it is made |
| `scripts/native_test.gd` | `--nativetest`: every answer against its GDScript, to the bit |

## For a kernel: how to ask

```zig
const world = @import("world.zig");
const map_zig = @import("map.zig");

const m = &world.get().map;          // *Map, the running park's
if (m.canStep(ax, az, bx, bz)) ...   // any function below
const y = m.groundY(x, z);
```

The rules:

- **It is always current.** The script tells the map of every write when it makes it, so at any moment a kernel can run the map is what the script's own arrays are. There is nothing to sync and nothing to hand over. Only the regions are worked out late: the first question about them after a change floods them again (about 0.7 ms on a 256-cell park).
- **Threads.** Every function that takes `*const Map` only reads, and may be called from any chunk of a job. The region functions that take `*Map` may flood first. A kernel that asks about regions inside a job calls `m.settle()` once on the calling thread before `jobs.each`, and inside the job asks `regionAt` (which takes `*const Map`) and reads `regionInfo`'s slices it fetched before. Nothing else in the map is written while a job runs: the script writes only between kernel calls.
- **Answers are the script's to the bit.** Each function follows the GDScript it stands in for step for step, in doubles as GDScript computes, 32-bit where the script's `Vector3` is. So a kernel that asks here moves an animal exactly where the script would have.
- **Cells are `(cx, cz)` as `i64`**, world points `(x, z)` as `f64` in meters, and a cell's index is `cz * n + cx` (`m.index`). Off the map every cell question answers "no" (`flagsAt` 0, `regionOf` -1) and the ground questions clamp, as the script's do. A position that is not a number is off the map, never a crash.
- **Change counters** tell a kernel when to throw away something it worked out from the map: `m.rev` (any change), `ground_rev` (heights), `cells_rev` (what lies on cells, bridges, decks), `tree_rev`, `fence_rev`, `region_rev` (a new flood). Remember the value, compare later.
- **Do not write the map from a kernel.** Writes come from the script (`ParkMap`, `Terrain`). A kernel that must change the map (an animal batters a fence down) reports it to its script, which calls `ParkMap.damage_fence` as today.

## The function list

All are methods of `Map` (`native/src/map.zig`). "Reads" = takes `*const Map`.

### The ground (reads)

| Zig | Stands in for | Notes |
|---|---|---|
| `heightAt(x, z) f64` | `Terrain.height_at` | the surface under a world point, clamped to the map |
| `cornerHeight(x, z) f64` | `Terrain.vh` | corner `(x, z)`, clamped |
| `cellHeight(cx, cz) f64` | `Terrain.cell_height` | mean of the four corners |
| `cellSlope(cx, cz) f64` | `Terrain.cell_slope` | highest corner less lowest |
| `groundY(x, z) f64` | `ParkMap.ground_y` | what people stand on: a bridge deck (sloping to the banks, stairs of a footbridge over a road) or the ground |
| `roadY(x, z) f64` | `ParkMap.road_y` | what a vehicle stands on: the road itself under a footbridge |
| `cellCenter(cx, cz) Point` | `ParkMap.cell_center` | `Point{x, y, z}` in doubles |
| `raycast(from, dir, max_dist) ?gd.Vector3` | `Terrain.raycast` | null for no hit |
| `cellOf(x, z) Cell` | `ParkMap.world_to_cell` | may be off the map |
| `inBounds(cx, cz) bool`, `index(cx, cz) usize` | `in_bounds`, `idx` | |
| `cellSize() f64` | `Game.CELL` | 2 m |
| field `water_level: f64` | `Game.WATER_LEVEL` | depth of water at a point = `water_level - heightAt(x, z)` |
| field `n: i64` | `ParkMap.n` | cells a side |

### What lies on a cell (reads)

| Zig | Stands in for | Notes |
|---|---|---|
| `flagsAt(cx, cz) u8` | the byte arrays | bits `WATER 1, PATH 2, ROAD 4, TRACK 8, BUILT 16, BOLLARD 32, TRACK_MID 64, WALK 128`; 0 off the map |
| `isWalkable(cx, cz)` | `ParkMap.is_walkable` | a dinosaur can stand here (the `WALK` bit) |
| `isWater`, `isRoad`, `isTrack`, `isPath`, `isBuilt` | `is_water`, `is_road`, `is_track`, `path[i] == 1`, `building_at(c) != null` | |
| `isVisitorCell(cx, cz)` | `ParkMap.is_visitor_cell` | a path cell guests may use |
| `isStaffCell(cx, cz)` | `ParkMap.is_staff_cell` | a path cell staff may use (bollards too) |
| `hasBollard(cx, cz)` | `ParkMap.has_bollard` | |
| `isDrivable(cx, cz)` | `ParkMap.is_drivable` | open land, or a road or track bridge |
| `bridgeAt(cx, cz) u8` | `bridge[i]` | kind in the low two bits (`BRIDGE_FOOT 1, BRIDGE_ROAD 2, BRIDGE_TRACK 3`), `BRIDGE_ALONG_Z 4`, `BRIDGE_OVER 8` |
| `isBridge`, `isOver` | `is_bridge`, `is_over` | |
| `treeAt(cx, cz) u8` | `tree[i]` | 0, `TREE 1`, `TREE_GIANT 2` |
| `isGiant(cx, cz)` | `ParkMap.is_giant` | |
| `nearestWalkable(cx, cz, radius) Cell` | `ParkMap.nearest_walkable` | `NO_CELL` (-1, -1) for none |
| `treeFraction(cx, cz, r) f64` | `ParkMap.tree_fraction` | share of the land cells within `r` that hold a tree |
| `giantNear(cx, cz, r) bool` | `ParkMap.giant_near` | |
| fields `flags`, `bridge`, `tree: []u8`, `deck: []f32` | the arrays themselves | `n * n` each, for a kernel's own loop over cells |

### Fences and steps (reads)

| Zig | Stands in for | Notes |
|---|---|---|
| `canStep(ax, az, bx, bz) bool` | `ParkMap.can_step` | one step of a dinosaur between neighbors (a diagonal needs both side routes open). False for cells further apart |
| `canStepOrtho(ax, az, bx, bz)` | `ParkMap.can_step_ortho` | |
| `fenced(ax, az, bx, bz) bool` | `ParkMap.fenced` | a fence between neighbors whatever the ground. True for cells further apart |
| `mayStep(ax, az, bx, bz) bool` | `Dinosaur._may_step` | a stride: an animal standing where it cannot may walk off, but never through a fence |
| `fenceBetween(ax, az, bx, bz) u8` | `ParkMap.fence_between` | the fence on the shared edge as a state: `FENCE_NONE 0`, `FENCE_BASIC 1`, `FENCE_HIGH 2`. Only for neighbors |
| fields `fence_h`, `fence_v: []u8` | `fence_h`, `fence_v` with `fence_kind_*` | the same states, indexed as the script's (`z * n + x`, `z * (n + 1) + x`) |

A fence's health is not here (only whether it stands and its kind). Damage goes through the script.

### Sight (reads)

| Zig | Stands in for | Notes |
|---|---|---|
| `sight(eye, target) f64` | `ParkMap.sight` | 0..1, `gd.Vector3` points. The line is walked every time: nothing is remembered, so it is safe on any thread and exact. (The script's kept answers for two game-seconds by cell pair and height in whole meters: its answer for a pair it had kept could be the one for a head half a meter lower.) About 0.4 µs for a 10 to 80 m line |

### Regions (take `*Map`: may flood first)

| Zig | Stands in for | Notes |
|---|---|---|
| `settle()` | `ParkMap.ensure_regions` | floods if stale. Call before a job |
| `regionOf(cx, cz) i32` | `ParkMap.region_of` | -1 off the map or where nothing can stand |
| `regionAt(cx, cz) i32` (reads) | the same, after `settle()` | for inside a job |
| `regionCount() usize` | `region_cells.size()` | ids run from 0 |
| `regionInfo(r) ?Region` | `region_cells[r]`, `region_shore[r]`, `fresh_shore[r]`, `region_public[r]`, `region_weak[r]` | `Region{ cells, shore, fresh: []const i32, public, weak: bool }`. `cells` are in the order the script's flood reaches them. `shore` are the cells beside water (`ParkMap.drink_shore` in a park), `fresh` those beside water that is not sea (in a reserve). The slices hold until the next flood (`region_rev`) |
| `regionLargest() i32` | `region_largest` | the open land outside the enclosures |
| `isExhibit(r) bool` | `ParkMap.is_exhibit` | |
| `isSea(cx, cz)`, `isFresh(cx, cz)` | `is_sea`, `is_fresh` | |

Path finding stays the engine's `AStar2D` (the map's graphs), asked from the script.

### Not in the library (ask F if a kernel needs one)

`rock`, `litter` (and `litter_near`), which building stands on a cell (only that one does: `BUILT`), `viewing_bonus`, fence health, `hand_gates`, bends of roads (`bend_code`), the tour route, `region_tree_share`. Adding a grid is cheap: say what the kernel asks and how often.

## For the script: `MapKernel`

`Terrain._kernel` (`ParkMap._k` is the same object) is the park's `MapKernel`, which reads and writes the world's map after `Terrain.join_world()`. A terrain outside the park (a preview, a test) has a map of its own. Methods, all snake case: the questions above one at a time (`height_at`, `heights_at` for a batch, `ground_y`, `road_y`, `cell_center`, `raycast` (x is not a number for no hit), `flags_at`, `walkable`, `can_step`, `fenced`, `may_step`, `nearest_walkable` (the cell's index or -1), `tree_fraction`, `giant_near`, `sight`, `region_at`), the regions whole (`region_grid`, `region_info`, `sea_grid`), the counters (`rev`, `ground_rev`, `cells_rev`, `tree_rev`, `fence_rev`, `region_rev`), the writers (`set_heights`, `patch_heights`, `set_water_level`, `set_cells`, `set_fences`, `set_cell`, `set_edge`, `set_trees`, `regions_stale`) and the checks (`cells_drift`, `fences_drift`, `heights_drift`). A call from GDScript costs about 0.12 to 0.15 µs whatever it asks.

### Writing the map from GDScript

`ParkMap` and `Terrain` tell the library themselves: every function of theirs that changes a cell, a fence or a height ends by telling it (`_push(i)`, `_push_edge(e)`, `_after_edit`). Use those functions.

Code that writes `ParkMap`'s arrays directly (tests do, and the island's first planting) must say so afterward, or the library answers from the old map:

- after writing `tree`: `map._tree_changed(c)` for a cell, or `map.trees_changed.emit()` for many;
- after writing `bridge` or `deck`: `map.bridge_rev += 1`;
- after anything else (or to be sure): `map.touch()`, which hands everything over again (about 0.5 ms).

The safety net: every 32 ticks `ParkMap` compares one of the three parts (cells, fences, heights) with the library's copy, and all three when the park is left. A difference prints `MAP FAIL: the library's map was behind the script's (tree at cell (112, 30)) ...` and hands everything over again. `run_all.sh` fails a test on that line, so a write that went round the hooks shows up in the suite. `map.drift()` is the same check on demand ("" if all is the same) and `map.drifts` counts the failures.

## Tests

- `--nativetest` (a new 256-cell island) and `--showcase --nativetest` (the showcase park: 164 buildings, 765 fence sections, 227 bridge cells, 16 regions) compare about 4.5 million answers each with the script's: every cell's bits, `can_step` / `fenced` / `may_step` from every cell to its neighbors, the ground under thousands of points and over every bridge cell, cell centers, trees, sight lines, rays and the regions' every list. Then the test makes every kind of edit on a block of open ground (leveling, paths, a gate, bollards, an exhibit of fence with a divider, fences upgraded, battered down, mended and removed, trees, giants, rocks, a road, two footbridges over it, tour track, a canal dug across all of them, four bridges over the canal, three buildings, a demolition, the terrain brushes, removals, a bus line, the old-park migrations, a save and load) and compares again after each. Both must print `NATIVETEST PASS` with no line `FAILED`.
- A reference in GDScript stays for each question: the functions of `ParkMap` and `Terrain` themselves, `ParkMap.sight_gd` (the line walked with nothing remembered) and `Terrain.height_at_gd`.

## Measured

Cloud container, headless, `--showcase --nativetest`, the `NATIVE map speed` lines (2026-12-12). One question at a time as the script asks it; inside a kernel the call's 0.12 µs is not paid either.

| Question | GDScript | Library, called from GDScript |
|---|---|---|
| `ground_y` | 570 ns | 140 ns |
| `is_walkable` | 606 ns | 118 ns |
| `can_step` (diagonal) | 4,790 ns | 144 ns |
| `fenced` | 510 ns | 135 ns |
| `tree_fraction` (6 cells round) | 13,188 ns | 272 ns |
| `sight` (10 to 80 m, walked) | 7,627 ns | 375 ns |
| `raycast` (60 m up, 400 m) | 35,860 ns | 2,345 ns |
| the regions flooded (256 cells, 16 regions) | 43.1 ms | 0.65 ms |

The upkeep: telling the library of one cell 0.15 µs, comparing everything (`drift`) 0.2 ms on 256 cells (cells 0.04, fences 0.14, heights 0.02), handing everything over again (`touch`) 0.45 ms.

Before the port (dev cd07f9b, instrumented profile, wrappers inflate small functions about twofold): the showcase with 1,000 guests asked `ground_y` 388 times a frame (1.24 ms with what it calls), `height_at` 590, `sight` 46 (0.74 ms), `road_y` 82, `cell_center` 56. The full reserve at 4x (376 dinosaurs, 1,040 livestock) asked `is_walkable` 938 times a frame, `region_of` 584, `ground_y` 678, `can_step` 260 (3.5 ms with what it calls), `can_step_ortho` 342, `fence_between` 489. `--bench` (frame 10): the showcase's regions 43.1 ms, graphs (`rebuild_all`) 213.7 ms. Reserve of 384 cells: regions 84.7 ms, graphs 417.8 ms.

## Choices made here (F's, not asked of Matt)

- The library keeps its own copy of the grids, told of each write, instead of sharing the script's arrays and syncing before use: a kernel never has to wonder whether the map is current.
- `sight` remembers nothing natively (see above). Seeded runs shift a little when the script's `sight` moves onto it.
- `MAP FAIL` fails a test: a stale native map is a wrong answer waiting to happen.
