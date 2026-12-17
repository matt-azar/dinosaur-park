# The native map (workstream F)

The [standalone executable](../zig-engine.md) can now rebuild the map and run new dinosaur, vehicle and bus searches from a park capture. The search scratch and returned path belong to one search object per map and worker. Dispose of that object before replacing the map.

The park's map as the native library holds it: the ground, what lies on each cell, the fences and the regions. It is part of the one native `World` (`native/src/world.zig`), so a kernel asks it in Zig and never through the script.

| File | What |
|---|---|
| `native/src/map.zig` | `Map`: the grids and every question, plain Zig over them |
| `native/src/height_field.zig` | `HeightField`: `Terrain.height_at` |
| `native/src/map_kernel.zig` | `MapKernel` (version 16, matching `Terrain.KERNEL`): the script's side, which writes the map, asks one question at a time and has the graphs built. 13 adds tour-track bends at span 4 (whole codes 401 + quadrant * 16 + iu * 4 + iv, fillets from 601) and diagonal ribbons on the same finder. 12 is the four-cell road: bend codes are 1 + quadrant * 36 + iu * 6 + iv (fillets from 201) and lane marks follow the measured width, a line on the shared edge when the width is even |
| `scripts/world/park_map.gd`, `terrain.gd` | the writers: every write is told to the library as it is made. Their own questions (`ground_y`, `can_step`, `sight`, the regions ...) are the library's answers since 2026-12-13 |
| `scripts/map_ref.gd` | `MapRef`: the same questions in GDScript as they were, for the test only |
| `native/src/body_route.zig` | Swept poses for dinosaur steps and vehicle turns, including turns beside building walls |
| `native/src/route.zig` | routes for dinosaurs and vehicles, searched on the map itself (no graph) |
| `native/src/ground.zig` | the ground's mesh, `Terrain._build_chunk` (2026-12-13), with what lies on a cell (`surface`) and the bends of roads and tour track (`bendCode`) |
| `native/src/erosion.zig` | the rain on a new island (`Erosion.run` in `scripts/world/erosion.gd`, B's file, calls it through `MapKernel.erode`) |
| `scripts/terrain_test.gd` | `--terraintest`: the island generator, and the library's rain against the GDScript's |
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

### Litter and grass (MapKernel 14)

Matt approved the port on 2026-12-15. In `native/src/upkeep.zig`, read `m.upkeep.litterNear(m, x, z)` and `m.upkeep.untidyAt(x, z, clock)` from guest jobs. Pass `Grounds.clock()` once per batch. It measures seasonal growth in days. The grass thresholds and block size come from `Grounds.set_cuts`.

Codex@dellpc chose one packed grid per quantity, with a read slice refreshed on each write. `ParkMap.litter` and `Grounds.cut_at` return copy-on-write snapshots. Replace a grid with `set_litter` or `set_cuts` after loading or seeding a test. In play use `add_litter`, `sweep`, `remove_path` and `Grounds.cut`. Only litter changes advance `litter_version`. Neither grid invalidates routes or regions. Cleaner targets retain staff graph order and the one-second refresh. `--nativetest` checks the reference formulas, edits, snapshot isolation and reload.

**Cost and parity.** On December 16, 2026, Codex@dellpc compared 20,000 queries in `nativeshow` for item-23 (`b0396aa`, `00212b8`). Litter took 2,466 / 264 / 144 ns per call for the script reference, wrapper and direct kernel respectively. Grass took 964 / 781 / 165 ns with the clock supplied to the kernel. In `--showcase --preset=1 --crowd=350 --framecost=1500` at 60 fixed fps, guest time stayed at 1.13 ms and the frame mean moved from 3.63 to 3.77 ms. The Medium GTX 1660 Ti run at 932 × 1005 measured 137.4 → 136.9 fps and 61.7 → 62.6 at the 1% low. No clear overall change. The second headless pair after `eac0a68` slowed across several systems under load (4.84 → 5.59 ms).

Keep the save’s two packed float arrays. Garden dates and old-save conversion remain in script. A standalone `Grounds` test uses a private map. `tools/test/run_all.sh -k 'nativeshow|cleantest|grasstest|tickrest|tickguests'` cleared all 19 scraps and mowed 38 blocks with zero query differences. The demo at 4,000 ticks and the showcase at `--speed=4 --ticks=1500` with and without `--rowsum` matched across the port. The integrated suite passed 128/128 at `07d34067`.

### Fences and steps (reads)

| Zig | Stands in for | Notes |
|---|---|---|
| `canStep(ax, az, bx, bz) bool` | `ParkMap.can_step` | one step of a dinosaur between neighbors (a diagonal needs both side routes open). False for cells further apart |
| `canStepOrtho(ax, az, bx, bz)` | `ParkMap.can_step_ortho` | |
| `fenced(ax, az, bx, bz) bool` | `ParkMap.fenced` | a fence between neighbors whatever the ground. True for cells further apart |
| `mayStep(ax, az, bx, bz) bool` | `ParkMap.may_step` | Walking and nudges may take an animal off invalid ground. Each step must stay on the map and clear fences. |
| `fenceBetween(ax, az, bx, bz) u8` | `ParkMap.fence_between` | the fence on the shared edge as a state: `FENCE_NONE 0`, `FENCE_BASIC 1`, `FENCE_HIGH 2`. Only for neighbors |
| fields `fence_h`, `fence_v: []u8` | `fence_h`, `fence_v` with `fence_kind_*` | the same states, indexed as the script's (`z * n + x`, `z * (n + 1) + x`) |
| `gateBetween(ax, az, bx, bz) bool` | `ParkMap.gate_between` | the edge between neighbors is a gate if a fence stands there: built as one (fields `gate_h`, `gate_v`, written whole by `setGates`) or road on both sides or tour track on both sides (2026-12-13, see Gates in `docs/concepts/map.md`) |
| `vehicleFenced(ax, az, bx, bz, gates) bool` | `ParkMap.vehicle_fenced` | a vehicle's step crosses a fence (`gates`: a gate is open ground). A diagonal is open when the four edges round its corner are, so a vehicle can pass the post-less middle of a gate run |
| `setGates(edges)` | `ParkMap._push_gates` | the gates built by hand, `x \| z << 12 \| dir << 24` each; bumps `rev` and `fence_rev` |
| `gateEdges(out)` | `ParkMap.gate_edges` | every standing gate, built or made by a crossing, as `fenceEdges` lists them |
| `setGateOpen(dir, at, open)` | `ParkMap.set_gate_open` (from `Gates`) | whether the gate on an edge stands open now, which the body checks read (since 2026-12-14) |
| `bodyFence`, `bodySweep` | `ParkMap.body_fence`, `ParkMap.body_sweep` | how far fences and building edges reach into a body where it stands, and the share of a move its rigid shapes make (`sweepAmong`): the vehicles' checks (`Drive`, 2026-12-14) |
| `bodyWalls` | `ParkMap.body_walls` | add the building outlines to a body mode, with an optional rectangle of cells left open for a garage |
| `driveWay` | `ParkMap.drive_way` | up to 32 swept forward and reverse moves to rejoin a vehicle route or reach its end, each packed as x, heading, z |
| `bodyBend`, `bodyFits` | `ParkMap.body_bend`, `ParkMap.body_fits` | a clear angle for a neck or tail, and whether the body fits with them bent (a dinosaur's drawn bends, `WaterHabitat._lands`) |
| `gatherFences`, `bodyStep` | (Zig only) | the fence edges near a move, gathered once (the broad phase), and a dinosaur's step among them, its neck and tail bending as they need (`Animals.bodyTo`: its walk and `Dinosaur.body_move`) |

A body is up to three `Shape`s (a rectangle each, a neck or tail hinged at its joint), swept in samples so that no point of it moves more than `BODY_STEP` 0.4 m, and stopped where a fence would reach further into it than where it set out. `BODY_ALL` includes every fence and gate (animals, buses), `BODY_GATES` ignores gates, and `BODY_OPEN` ignores only open gates (crews and the owner at the wheel). `BODY_FENCES` masks these two bits. Both set skips fences for a walls-only check. `BODY_WALLS` adds the outline of built cells to that same sweep. The optional open box in bits 8–55 excludes the vehicle's own garage from those cells. An edge marked as a wall in bit 26 has half-thickness 0.02 m. The broad phase holds at most `BODY_SEGS` (512) fence edges, about a 28 m square's worth: beyond it a body counts as blocked. What the bodies are for: Dinosaur and vehicle bodies in `docs/concepts/movement.md`.

`DriveWay.find` in `body_route.zig` searches up to 384 poses. It uses the walker's pose sweep for each straight or turning move, with both forward and reverse travel and the vehicle's own minimum turning radius. Rejoining a route requires a compatible heading within 2 m of the target. A positive stop radius allows any heading at the destination. The search is local to the call. An empty way leaves the original route with the driver.

A sweep permits the starting depth of contact so a vehicle can move out of an obstacle. Run the fence check and the wall check independently in `Drive._sweep`, even after a vehicle has regained its normal width. In the showcase a truck retreating from a fence could turn 0.7913 m into a viewing platform. The [vehicle probe](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#vehicle-overlap-checks) replays the first contact at the start of each showcase run.

The library tracks standing fences, their kinds and gate state. Fence health stays in GDScript. Damage goes through the script.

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

### Routes (`native/src/route.zig`, 2026-12-13)

Dinosaurs, stock and landscapers off the paths, and vehicles, get their routes from a search over the map itself. There is no graph: the search asks `Map` what is open as it goes, so it is right the moment an edit is made, nothing is built on a load and nothing relinked on an edit. (Until then the dinosaurs had the engine's `AStar2D` with a point a cell and about four links a cell, and vehicles the engine's `AStarGrid2D`. The plan's contract was changed for this with workstream A's agreement.) Guests and staff on paths keep the engine's two small path graphs.

```zig
const route = @import("route.zig");
var scratch: route.Scratch = .{};        // one a thread, kept between searches, freed with scratch.free()
var way: map_zig.List(i32) = .{};
m.settle();                              // once, before a job: lets "no way" be answered without a search
route.find(m, &scratch, .dinosaur, from, to, 1, &way);   // way.items(): cells from..to, empty if there is no way
route.find(m, &scratch, .vehicle, from, to, 12, &way);   // 12 = ParkMap.OFFROAD_WEIGHT
route.find(m, &scratch, .bus, from, to, 12, &way);       // a vehicle's rules, never across a fence
```

| Zig | Stands in for | Notes |
|---|---|---|
| `route.find(m, scratch, kind, from, to, off_road, out)` | the old engine graphs' `get_id_path` (`dino_graph`, `vehicle_grid`, both gone) | cell indices in, the cells of the cheapest way out, both ends included. Reads the map only (`*const Map`): safe in a job with a scratch of the thread's own |
| `route.dinosaurSteps(m, x, z) u8` | the links of a cell in the dinosaurs' graph | a bit a neighbor: `EAST 1, WEST 2, SOUTH 4, NORTH 8, SOUTH_EAST 16, SOUTH_WEST 32, NORTH_EAST 64, NORTH_WEST 128` = `canStep` to each |
| `route.vehicleSteps(m, x, z) u8` | the vehicles' old grid | onto a drivable neighbor, diagonally only past two drivable cells, and since 2026-12-13 across a fence only straight through a standing gate (`Map.gateBetween`); a diagonal needs the four edges round its corner fence-free (Matt: "No vehicles driving through fences anymore") |
| `route.busSteps(m, x, z) u8` | (new, 2026-12-13) | a vehicle's steps minus any across a fence, gates included: a straight step needs its edge clear, a diagonal the four edges round its corner (as `Map.fenced`). The bus's routes (Matt: "Bus can drive through fences"). `MapRef.can_drive(a, b, bus)` is the reference |
| `route.zoneOf(m: *Map, i) i32` | (new, 2026-12-13) | the vehicle zone of cell `i`: cells `vehicleSteps` join, flooded again (`floodZones`, field `zone`) when `rev` has moved; -1 for a cell no vehicle stands on. Whether a ranger can drive to an animal (`ParkMap.drive_zone`) |
| `route.cost(m, kind, cells, off_road) f64` | | what a route costs, for tests |

The rules are the engine graphs', so a route costs what theirs did: a dinosaur's straight step 1 and diagonal step the square root of 2 wherever `canStep` allows. A vehicle's step costs its length times the weight of the cell it drives onto, 1 on a road and `off_road` (12) elsewhere, and `BESIDE_BUILT` (2) times that off the road when a building stands on an orthogonal neighbor, which is also what a one-cell gap between two buildings costs (`BETWEEN_BUILT` 2). Only an orthogonal neighbor counts, not the cell itself and not a diagonal touch. No corner is cut past water or a building. The way found is always a cheapest one. Where several are equally cheap it is not always the one the engine picked: ties go to the cell nearest the goal, then nearest the straight line from start to goal (so a route over open ground runs straight), then the lower cell. That rule is the same on every thread and machine. **Seeded runs shifted with it** (2026-12-13): an animal's way round an obstacle can be another of the same length.

How it is fast: A* with the octile distance (tighter than the engine's straight line). Each cell holds one unsigned 64-bit Pell key. For straight and diagonal weight totals a and b, 3,166,815,962a + 4,478,554,083b orders a + b√2 exactly, including ties (see [the bounds](route-keys/Proof.md)). Only the public cost diagnostic converts to a double. A dinosaur's search between two regions, or to a cell nothing can stand on, answers at once from the regions (the engine flooded everything reachable first: 5 to 7 ms). A vehicle's search knows each cell's distance to the nearest road (two sweeps over the map when a road changes, kept in the scratch): a way that uses a road must drive to one and from one off the road, which is counted before the search finds it out, and cuts the cells looked at about three times.

From GDScript: `map.dino_path(from_id, to_id) -> PackedInt64Array` (what `dino_graph.get_id_path` gave: both ends, empty for no way, one cell for the same cell), `map.vehicle_path(from_id, to_id, bus := false)`, `map.vehicle_route(from, to, bus := false)` as before (world points; `bus` true for a bus's way, `bus_path`; a staff vehicle's goes through gates only, its points moved to the middle of each gate run), `map.vehicle_zone(c)`, `map.drive_zone(c)` (the nearest cell a vehicle stands on), `map.vehicle_reaches(a, b)`, `map.dino_steps(c)`. Nothing keeps a graph for dinosaurs or vehicles: `dino_graph` (the shim that answered `get_id_path` by `dino_path`) and the vehicles' `AStarGrid2D` (`vehicle_grid`, which only `Drive._solid` still read: it asks `map.is_drivable` now) went on 2026-12-13.

**Checking route keys.** Matt asked to land the integer search on December 15, 2026. Codex@cloud-c847 kept the base weight cap at 1,000 and accounted for a doubled building penalty of 2,000 in the [bounds](route-keys/Proof.md). The largest key fits unsigned 64 bits. The proof uses 128-bit products. In `7b89263a` the heap compares two pairs of children and then the winners, keeping the leftmost on a tie. Scan a partial group normally. The ReleaseSafe check drained all 87,380 sequences of length 1–8 over four values, including the unsigned high bit, in order.

Run `python3 docs/perf/route-keys/bounds.py` and `godot --headless --path . --fixed-fps 60 -- --showcase --threads=1 --nativetest --routefingerprint`. The original, Pell (`255a4cc6` and `87714a0f`) and Pell plus heap each matched all five digests. Each covers 300 routes, including lengths, expansion counts and cell indices. The last two groups use the weight cap. The same builds agreed at `--showcase --threads=1 --ticks=661`. Single headless `--framecost=661` sums of 2.20, 2.05 and 2.43 ms were too noisy to show a game-wide gain. The full suite at `685ace3a` compared 12,546,780 native map answers on a new island and 8,234,770 in the showcase.

### The path graphs (reads, main thread: they call the engine)

| Zig | Stands in for | Notes |
|---|---|---|
| `graphPoints(sink, from, to)` | the first loop of `ParkMap.rebuild_all` | rows `from` to `to` of cells: a point of the staff's and the guests' graph for path cells. `sink` makes the engine's calls (`GraphSink` in `map_kernel.zig`: `AStar2D.add_point`) |
| `graphLinks(sink, from, to)` | its second loop | the links of those rows, in the script's order (`connect_points`) |
| `fenceEdges(out)` | `ParkMap.all_fence_edges` | every fenced edge as `x | z << 12 | dir << 24`, in the script's order |

### The ground's mesh (`native/src/ground.zig`, 2026-12-13)

| Zig | Stands in for | Notes |
|---|---|---|
| `ground.surface(m, cx, cz) u8` | `ParkMap._cell_surface` | what lies on a cell, a `Terrain.SURFACE_*` value: a footbridge's stairs or the road under it, a bridge, a road or a crossing, a path, track, worn ground under a building or a hole where its stairs go down (`Map.hole`), the forest floor, or nothing. Reads |
| `ground.bendCode(m, x, z) i64` | `ParkMap.bend_code` | the bend or fillet of a road or a tour track a cell is part of (the code in park_map.gd's "Bends"). Roads stay span 6 (codes 1 and 201). Track is span 4 (codes 401 and 601). A straight diagonal is a ribbon (`other` 3 or 12), not a second curve. A road answer is never replaced by a track answer. Worked out every time from `ROAD`, `PATH`, `TRACK` and `bridge`. Reads |
| `ground.build(m, scratch, n, cell, x0, z0, w, d, tint, water_level, options, out) bool` | `Terrain._build_chunk` | the five arrays of a chunk's mesh (vertices, normals, colors, UV, UV2): two triangles a cell, six vertices each, as the script made them. Reads the map only and writes `out` and its scratch: safe on any thread |
| field `hole: []u8` of `Map` | `Building.opens_ground` | 1 where a building opens the ground for stairs going down (the Dome Entrance, the Viewing Dome's tunnel). The script's `built` is 2 there (`ParkMap._built_code`), and the drift check compares it |

What the shader is told is the GDScript's to the bit: the smooth normal (`Vector3.normalized` in 32-bit floats), the tint (the engine's `Color.lerp` with a 32-bit weight, then the corner's hash), the rock and sand weights (`smoothstep` as the engine has it), the way codes, lane markings and bends. The one thing not worked out here is the tint's noise: the engine's `FastNoiseLite` (seed 5, the same on every island) is asked once a corner by `Terrain.tint_grid`, a chunk's corners the first time it is meshed (5.6 ms for a whole 256-cell map), and the grid is passed in. It never changes with the ground, so an edit asks nothing of it. `options`: 1 the map says what lies on cells (the script's `cell_surface` is set), 2 roads bend (`cell_bend`); a terrain with neither (an island preview) is bare ground.

From GDScript: `terrain._build_chunk(c)` as before. Inside it is one call, `_kernel.ground_chunk(n, cell, x0, z0, w, d, tint_grid(c), Game.WATER_LEVEL, options)` (the vertex count, 0 if the sizes do not fit), then `ground_verts()`, `ground_normals()`, `ground_colors()`, `ground_uv()`, `ground_uv2()` hand over the five arrays, and the mesh is made from them as it was. `map._cell_surface(x, z)` and `map.bend_code(x, z)` are `surface_at` and `bend_code` (the script's bend cache `_bends` is gone: the library's answer is never stale).

### Not in the library (ask F if a kernel needs one)

`rock`, which building stands on a cell (only that one does: `BUILT`, and `hole` where it opens the ground), `viewing_bonus`, fence health, the tour route, `region_tree_share`. Adding a grid is cheap: say what the kernel asks and how often.

## For the script: `MapKernel`

`Terrain._kernel` (`ParkMap._k` is the same object) is the park's `MapKernel`, which reads and writes the world's map after `Terrain.join_world()`. A preview or test terrain starts with a private map. `Terrain.join_world()` calls `use_world()` to switch to the shared map. `in_world()` returns 1 after the switch. Methods, all snake case: the questions above one at a time (`height_at`, `heights_at` for a batch, `ground_y`, `road_y`, `cell_center`, `raycast` (x is not a number for no hit), `flags_at`, `walkable`, `visitor_cell`, `staff_cell`, `drivable`, `can_step`, `can_step_ortho`, `fenced`, `may_step`, `nearest_walkable` (the cell's index or -1), `tree_fraction`, `giant_near`, `sight`, `region_at`), the regions whole (`region_grid`, `region_info`, `sea_grid`), the counters (`rev`, `ground_rev`, `cells_rev`, `tree_rev`, `fence_rev`, `region_rev`, `layout_rev` = cells + fences), the writers (`set_heights`, `patch_heights`, `set_water_level`, `set_cells`, `set_fences`, `set_cell`, `set_edge`, `set_trees`, `regions_stale`), the rebuild (`water_from_heights`, `graph_points`, `graph_links`, `fence_edges`), the ground's mesh (`ground_chunk`, `ground_verts`, `ground_normals`, `ground_colors`, `ground_uv`, `ground_uv2`, `surface_at`, `bend_code`), the routes (`dino_path`, `vehicle_path`, `bus_path`, `dino_steps`, `vehicle_steps`, `bus_steps`, `route_cost`, `route_expanded`), the gates (`set_gates`, `gate_between`, `vehicle_fenced`, `vehicle_zone`, `gate_edges`, 2026-12-13), gate state and body collisions (`set_gate_open`, `body_fence`, `body_sweep`, `body_bend`, `body_fits`, `body_walls`, `drive_way`), the rain (`erode`) and the checks (`cells_drift`, `fences_drift`, `heights_drift`). A call from GDScript costs about 0.12 to 0.15 µs whatever it asks.

### The script's own questions (since 2026-12-13)

Nothing changes for a GDScript caller: `map.ground_y(x, z)`, `map.can_step(a, b)`, `map.sight(eye, target)`, `map.region_of(c)`, `terrain.raycast(...)` and the rest keep their names, arguments and answers. Inside, each is now one call into the library:

- `ground_y`, `road_y`, `cell_center`, `is_walkable`, `is_visitor_cell`, `is_staff_cell`, `is_drivable`, `nearest_walkable`, `can_step`, `can_step_ortho`, `fenced`, `giant_near`, `tree_fraction`, `sight`, `_cell_surface`, `bend_code`, `Terrain.height_at`, `Terrain.raycast`, and `Terrain._build_chunk`'s arrays: the library's answer.
- The regions: `ensure_regions()` fetches the library's flood (`region_grid`, `sea_grid`, `region_info`) into the script's `region`, `sea`, `region_cells`, `region_shore`, `fresh_shore`, `region_public`, `region_weak`, `region_largest`. So the ids are the same on both sides, always: `set_cell` and `set_edge` answer 1 when the write made the library's regions stale, and the script marks its own stale with it. A kernel's `regionOf` and the script's `region_of` never disagree.
- `access_cells(b, kind)` is remembered a building (`_access`), until a cell or a fence changes (`layout_rev`) or the building moves. It was the costliest map question a guest asked (27 µs), asked again on every choice of somewhere to go.
- `all_fence_edges()` comes from the library.
- Still GDScript, because they are asked seldom or read things the library does not hold: `fence_between` (fence kinds as the script's enum), `_deck_open`, `_visitor_reachable`, `is_fresh`, `is_sea`, `drink_shore`, the bridge planners, the fence health.
- The script's `sight` keeps nothing (the cache is gone: `map._sight_cache.clear()` is a harmless leftover for the tests that call it).

**Whoever changes a rule of the map changes it in `native/src/map.zig` and in `scripts/map_ref.gd`**, and `--nativetest` says whether the two agree. The GDScript in `park_map.gd` is no longer where the rule lives.

### The rebuild

`map.rebuild_all()` (a load, a migration, the tests) rebuilds the water flags and the two path graphs (guests, staff). (Until 2026-12-13 also the vehicles' engine grid.) The library makes every point and link from its own copy of the cells, through the engine's own `add_point` and `connect_points`, in the order the script made them, so the graphs are the same to the link (`--nativetest` compares them, order and all).

It was the longest single stall of a load: 214 ms on the showcase and 418 ms on a 384-cell reserve, nearly all of it the engine's bookkeeping for the dinosaurs' graph (a point a cell, several links a cell: `add_point` about 0.2 µs, `connect_points` about 0.4 µs each, and 14 ms to empty a full graph). Building that graph from the library instead of GDScript only took it to 135 ms. Without that graph (see Routes) it is 14 ms and 26 ms.

It can still be taken in steps with a frame between them, as the loading screen does: `map.rebuild_begin()`, then `map.rebuild_step()` until it answers false (`map.rebuild_progress()` is 0 to 1, `map.rebuild_steps()` how many there will be), or `await map.rebuild_staged(from_part)`, which `main` calls when a park starts. A step is `REBUILD_CELLS` = 8,192 cells' links or twice as many cells' points, a millisecond or two. The graphs are whole only after the last step: nothing may ask for a route in between.

### Threads and the terrain (contract with workstream B)

`Terrain.new()` and `Terrain.generate(cells, seed)` are safe on a worker thread: they touch no node in the tree and make no rendering-server call, and a terrain that has not joined the world (`join_world()`) has a `MapKernel` and a map of its own, so nothing it writes is the running park's. B's island worker relies on it and `--cells=128 --staged --loadtest` checks it. Keep it so: no mesh, material or scene-tree call in `_init` or `generate`, and nothing in them that reads `Game.map` or `world.get().map`. `join_world()`, `_build_chunk` and everything of `ParkMap` are main thread only.

### Writing the map from GDScript

`ParkMap` and `Terrain` tell the library themselves: every function of theirs that changes a cell, a fence or a height ends by telling it (`_push(i)`, `_push_edge(e)`, `_after_edit`). Use those functions.

Code that writes `ParkMap`'s arrays directly (tests do, and the island's first planting) must say so afterward, or the library answers from the old map:

- after writing `tree`: `map._tree_changed(c)` for a cell, or `map.trees_changed.emit()` for many;
- after writing `bridge` or `deck`: `map.bridge_rev += 1`;
- after anything else (or to be sure): `map.touch()`, which hands everything over again (about 0.5 ms).

The safety net: every 32 ticks `ParkMap` compares one of the three parts (cells, fences, heights) with the library's copy, and all three when the park is left. A difference prints `MAP FAIL: the library's map was behind the script's (tree at cell (112, 30)) ...` and hands everything over again. `run_all.sh` fails a test on that line, so a write that went round the hooks shows up in the suite. `map.drift()` is the same check on demand ("" if all is the same) and `map.drifts` counts the failures.

### A new island's rain (2026-12-13)

`Terrain.generate` ends with rain wearing valleys into the high ground (`Erosion.run`, 10,922 drops of 48 steps on 256 cells). The drops now run in the library (`native/src/erosion.zig`): a pure function over a height field, no map and no engine call, so it is safe on the loading screen's worker thread. `Erosion.run` (B's file, changed with B's agreement) draws the random numbers, three a drop in the old order, and hands them over, so the engine's generator stays the one source of them. The GDScript loop stays as `Erosion.run_gd`, the reference: `terrain.erode_gd = true` makes `generate` use it, and `--terraintest` compares whole islands both ways on three sizes and two seeds, and the rain alone on fields of noise. The islands are the same to the bit (the test's `heights hash` lines did not change). A change to the method is made in `erosion.zig` and in `run_gd`.

## Tests

- `--nativetest` (a new 256-cell island) and `--showcase --nativetest` (the showcase park: 164 buildings, 765 fence sections, 227 bridge cells, 16 regions) compare about 7 million answers each with the GDScript reference (`MapRef`): every cell's bits, `can_step` / `fenced` / `may_step` from every cell to its neighbors, the ground under thousands of points and over every bridge cell, cell centers, trees, sight lines, rays, the regions' every list, every building's `access_cells`, the fence edges, and the three graphs and the vehicles' grid point for point and link for link (in the script's order after a rebuild, as sets where the game kept them up edit by edit). The game's own functions are what is compared, so the test holds the whole road from `map.can_step(a, b)` to the library. Then the test makes every kind of edit on a block of open ground (leveling, paths, a gate, bollards, an exhibit of fence with a divider, fences upgraded, battered down, mended and removed, trees, giants, rocks, a road, two footbridges over it, tour track, a canal dug across all of them, four bridges over the canal, three buildings, a demolition, the terrain brushes, removals, a bus line, the old-park migrations, a save and load) and compares again after each. Then `rebuild_all()` and the rebuild in steps (the same graphs, the step count, the progress rising from 0 to 1, no drift). Both must print `NATIVETEST PASS` with no line `FAILED`.
- The reference in GDScript for each question is `scripts/map_ref.gd` (`MapRef.new(map)`: the functions as `ParkMap` had them, reading the script's own arrays, with `flood()` for the regions and `rebuild(...)` for the graphs) and `Terrain.height_at_gd`. The game never calls them.

## Measured

Cloud container (about 1.6 times the laptop `mjapc`), headless, 2026-12-12 and 13. Nothing here has been measured on Matt's machines.

**A question at a time**, `--showcase --nativetest`, the `NATIVE map speed` lines. "Before" is the script's own function on dev cd07f9b (the first part's run), "now" the same call in the game today, "in a kernel" the library asked straight from GDScript (a kernel in Zig does not pay the 0.12 µs of the call either).

| Question | Before | Now | In a kernel, at most |
|---|---|---|---|
| `ground_y` | 570 ns | 221 ns | 121 ns |
| `is_walkable` | 606 ns | 191 ns | 108 ns |
| `can_step` (diagonal) | 4,790 ns | 252 ns | 138 ns |
| `fenced` | 510 ns | 223 ns | 149 ns |
| `nearest_walkable` (radius 6) | about 14,800 ns | 334 ns | 166 ns |
| `tree_fraction` (6 cells round) | 13,188 ns | 352 ns | 309 ns |
| `sight` (10 to 80 m, walked) | 7,627 ns | 466 ns | 324 ns |
| `raycast` (60 m up, 400 m) | 35,860 ns | 2,440 ns | 1,995 ns |
| `access_cells` (164 buildings) | 25,220 ns | 1,140 ns remembered (20,835 the first time) | |
| the regions flooded (256 cells, 16 regions) | 43.1 to 54 ms | 0.79 ms (`ensure_regions`) | 0.68 ms |
| `rebuild_all` (showcase, `--showcase --bench`) | 213.7 ms in one frame | 13.9 ms | |
| `rebuild_all` (384-cell reserve, `--reserve --cells=384 --bench`) | 417.8 ms | 25.5 ms | |
| the regions, 384-cell reserve (same run) | 84.7 ms | 2.2 ms | |
| one fence section put up / taken down | 135 / 117 µs | 48 / 37 µs | |

**A route**, `--showcase --nativetest` and `--nativetest` (a new island), the `NATIVE route speed` lines: the engine's graph as the GDScript rebuild makes it against the library, the same pairs of cells.

| Route | Engine's graph | Library |
|---|---|---|
| a dinosaur's, cells within 40 of each other (showcase, 42 steps) | 0.50 to 0.54 ms | 0.10 ms |
| a dinosaur's across the open land (showcase, 126 steps) | 1.4 to 1.7 ms, the slowest 9 to 15 | 0.34 to 0.40 ms, the slowest 2.3 to 2.9 |
| a dinosaur's across a new island (106 steps) | 1.2 ms, the slowest 5.8 | 0.16 ms, the slowest 1.9 |
| no way for a dinosaur (water, another region) | 5.2 to 7.2 ms | 0.005 ms |
| a vehicle's, cells within 40 of each other (showcase, 68 steps) | 2.4 to 3.0 ms | 0.19 to 0.23 ms |
| a vehicle's across the open land (showcase, 168 steps) | 6.6 to 7.7 ms, the slowest 20 to 23 | 0.62 to 0.70 ms, the slowest 4.7 to 6.3 |
| a vehicle's across a new island with no road (109 steps) | 4.2 ms, the slowest 10.5 | 0.25 ms, the slowest 2.5 |

On each map 2,400 pairs for a dinosaur and 600 for a vehicle were compared: a route exactly where the engine finds one, every step open by the GDScript rules, and never a longer one (about two in three run through other cells of the same cost).

**A frame**, `godot --headless --path . --fixed-fps 60 -- <scene> --framecost=1500`, the mean frame and the system's `COST` line, dev 43b7cd6 without and with the script's questions on the library, two runs each, run in turn on the same machine (the cloud's frame time moves by 2 ms from hour to hour, so only runs side by side compare):

| Scene | Before | After |
|---|---|---|
| Showcase, 1,000 guests: `--showcase --crowd=1000` | 14.53 and 14.37 ms (guests 10.22 and 10.07) | 13.91 and 13.40 ms (guests 9.76 and 9.45) |
| Full reserve at 4x: `--reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4` | 25.39 and 27.00 ms (animals 21.88 and 23.24), worst frame 109 and 105 | 24.49 and 24.14 ms (animals 20.95 and 20.53), worst frame 96 and 82 |

So about 0.8 ms a frame on the showcase (5%) and 1.9 ms on the reserve (7%), all of it in the guests' and the animals' own lines: the map has no cost of its own to speak of (its tick, the drift check, is 0.01 ms of the `world` line). The larger gain is still to come and is not F's to make: once C's guests and D's animals are stepped by kernels, they ask in Zig at the right-hand column's cost or less, in batches, on any thread.

**A park starting**, `--showcase --loadtime --simtest=6 --staged` and `--cells=256 --loadtime --simtest=6 --staged`, the `LOADFRAMES` line: the "survey" stage was one frame of 165 to 265 ms (B's figures, `docs/perf/render-thread.md`); now no frame of it is over 100 ms (the showcase's slow frames left are "park" 142 to 147 and the park's first two frames; a new park has none over 100).

**A new island**, `--terraintest` (its `generate ... ms` figures) and `--cells=N --loadtime --simtest=6 --staged` (the `LOADWORK` line's `island`, the worker's time):

| | Before | Now |
|---|---|---|
| `Terrain.generate`, 256 cells | 593 to 666 ms | 137 ms |
| `Terrain.generate`, 384 cells | 1,570 to 1,610 ms | 300 ms |
| the rain alone, 256 cells | 473 ms | 21 ms |
| a new 384-cell park's load, the island worker | about 1.6 s | 358 ms |

What is left of `generate` is the noise: seven engine noise lookups a corner from GDScript.

**The ground's mesh** (2026-12-13), `--showcase --nativetest`, the `NATIVE ground speed` line (12 chunks of 32 cells): the GDScript as it was with the mesh made from its arrays 7.9 to 12.6 ms a chunk, `_build_chunk` now 0.40 to 0.43 ms, the library's call alone with its five arrays handed over 0.046 to 0.065 ms (the rest is the engine making the mesh). A brush stroke or a path that dirties four chunks was about 50 ms in one frame and is about 1.7. A load, `--cells=N --loadtime --simtest=6 --staged` and `--showcase ...`, the `LOADTIME` line's "ground" stage, dev 474313a against now, run in turn:

| | Before | Now |
|---|---|---|
| a new park, 256 cells | 485 to 493 ms | 39 to 60 ms |
| a new park, 384 cells | 1,040 ms | 85 ms |
| the showcase (saved, 256 cells) | 609 ms | 40 ms |

The whole staged load of a new 384-cell park went from 2.66 s to 1.65 s, of the showcase from 2.92 to 2.39 (in the cloud; textures are most of the rest).

The vehicles' grid going made no difference that measures to `rebuild_all` (`--showcase --bench`, `graphs=`: 10.2 ms before, 11.1 to 11.9 after, inside the cloud's noise): the engine's grid was cheap to fill. What it saves is the upkeep of a second copy of where vehicles can drive (set on every edit, two arrays of `n * n` in the engine) and the chance of the two disagreeing.

The upkeep: telling the library of one cell 0.15 µs, comparing everything (`drift`) 0.18 ms on 256 cells (cells 0.04, fences 0.12, heights 0.02), handing everything over again (`touch`) 0.5 ms.

Before the port (dev cd07f9b, instrumented profile, wrappers inflate small functions about twofold): the showcase with 1,000 guests asked `ground_y` 388 times a frame (1.24 ms with what it calls), `height_at` 590, `sight` 46 (0.74 ms), `road_y` 82, `cell_center` 56. The full reserve at 4x (376 dinosaurs, 1,040 livestock) asked `is_walkable` 938 times a frame, `region_of` 584, `ground_y` 678, `can_step` 260 (3.5 ms with what it calls), `can_step_ortho` 342, `fence_between` 489. `--bench` (frame 10): the showcase's regions 43.1 ms, graphs (`rebuild_all`) 213.7 ms. Reserve of 384 cells: regions 84.7 ms, graphs 417.8 ms.

## Choices made here (F's, not asked of Matt)

- The library keeps its own copy of the grids, told of each write, instead of sharing the script's arrays and syncing before use: a kernel never has to wonder whether the map is current.
- `sight` remembers nothing (see above), in the library and since 2026-12-13 in the script. Seeded runs shifted a little with it: a guest's look is now the true line every time.
- `MAP FAIL` fails a test: a stale native map is a wrong answer waiting to happen.
- The GDScript originals moved out of `park_map.gd` into a test-only file (`map_ref.gd`) instead of staying beside the live code as `*_gd` twins: one place where the rule lives, and the plan's "no GDScript twins except as test references".
- No batch forms beyond `heights_at`: the GDScript callers left ask one question here and one there, not runs of them (the profile above), and those that ask in bulk (guests, animals) are moving into kernels that ask in Zig. A batch form is cheap to add when a caller shows up that needs one.
- Route ties go to the straight line (see Routes). Any rule would do for the cost, this one makes routes over open ground look deliberate.
- The ground's mesh is the GDScript's to the byte, not a cleaner mesh (it could share vertices: 6 a cell today, about 1 with an index). Sharing them would change what the shader is given at the edges of roads and holes, which wants an eye on the picture, so it was left for E.
- The tint's noise stays the engine's (asked once a corner, kept), rather than FastNoiseLite ported to Zig: 5.6 ms a map, and an exact port would need the noise's own source and tests of its own.
- `bend_code` lost its cache: the library works it out every time (a fraction of a microsecond), so it is never stale after an edit that went round `_surface_dirty`.
- A hole under a building is mirrored as `built` = 2 (`Map.hole`) instead of asking the script for it while meshing, so the mesher reads only the map and can run on any thread.

## Done on A's go-ahead (2026-12-13), was "recommended"

- **Dinosaurs' routes without the engine's graph**, and vehicles' with them: see Routes. A, who owns the plan, agreed to change its contract ("path finding stays the engine's") and set the conditions: one method with the old result, no route costlier than the engine's (tested on 3,000 pairs a map), ties the same on any thread, the search a plain function over `Map` with its scratch passed in.

## Recommended, not done

- **Skip porting `Terrain.generate`'s noise** (what was item 4 below). It runs only on worker threads, the loading screen's island worker and the title's island preview (`island_preview.gd`, `WorkerThreadPool`), and a new park's island (about 100 ms on that worker, `LOADWORK island`) is done long before the textures it runs beside (830 ms). Porting it exactly means FastNoiseLite's OpenSimplex2S, both fractal kinds and its domain warp in Zig, bit for bit, for no time a player sees.
- **Share the ground's vertices** (E's call, see "Choices"): a chunk's upload is now most of its cost (0.36 of 0.43 ms).
- **Routes on a worker.** A long route is now 0.3 to 0.7 ms and the slowest seen 6 ms (a vehicle across the whole showcase). If that still shows, `route.find` can run inside a job: H's call.

## Where this stopped (2026-12-13 05:30 UTC) and what is next

Done and on dev: the native map and its function list, the script's questions on the library, the regions, the rebuild, erosion, routes for dinosaurs, vehicles and buses, and (second session, 2026-12-13) the dinosaurs' route shim gone with D's two lines, the ground's mesh in the library, and the vehicles' engine grid gone. Left:

1. `route.find` inside jobs when H starts threading (it is a plain function over `*const Map` with its scratch passed in; regions settled first). The ground's mesh could move to a worker the same way (`ground.build` reads only the map), but at 0.07 ms a chunk there is nothing to gain yet.
2. These map timings came from the development container. See `rendering.md` for the whole-game runs on both laptops later on 2026-12-13.
3. Not recommended: the noise of `Terrain.generate` (see "Recommended, not done").
