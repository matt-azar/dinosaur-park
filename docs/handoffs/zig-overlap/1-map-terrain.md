# Map, terrain, islands, scenery and live editing: engine/ vs the shipped game

Read-only comparison on `dev` (2026-12-16). Everything below was checked in the code. "Game" means the GDScript plus `native/src`, and "engine" means `engine/`.

## What is already one implementation (no overlap)

The engine imports `native/src/standalone.zig` (`engine/build.zig:6-10`). So these already run the same code on both sides:

- **The native map's queries and derived data.** `native/src/map.zig` covers heights (`HeightField`), `groundY`/`roadY`, raycast, walkable and visitor/staff cells, fences and gate traversal, and the region/sea flood (`settle`, `regionAt`, `sea`). The engine fills it through the same bulk setters the game uses after a load (`engine/world.zig:172-190` calls `setHeights`, `setCells`, `setFences`, `setGates`, `regionsStale`, `settle`). `scripts/map_ref.gd` and `--nativetest` hold those queries to the GDScript reference, and the engine shares that guarantee.
- **The ground mesh.** `native/src/ground.zig` `build`/`surface` is called by `Terrain._build_chunk` (`scripts/world/terrain.gd:465-494`) and by the engine viewer (`engine/viewer/terrain.zig:195`). The viewer only swaps the FastNoiseLite tint for a sin/cos field (`engine/viewer/terrain.zig:180-186`), which is display-only.
- **Upkeep grids** (`native/src/upkeep.zig`). The MAP1 header's copies of the `Grounds` constants match `grounds.gd:14-19`.

The overlaps are therefore all on the **writer** side: generating an island, scattering scenery, validating and applying edits, pricing them, and rebuilding the native map after an edit. In the game these are GDScript (`Terrain`, `ParkMap`, `BuildTool`, `main.gd`). In the engine they are Zig.

## Summary table

| # | Mechanic | Game copy | Engine copy | Engine is | Recommendation |
|---|---|---|---|---|---|
| 1 | Island heightfield | `scripts/world/terrain.gd:114-221` (FastNoiseLite ×6, then erosion, then masked smoothing) | `engine/generation/terrain.zig:58-163` | Independent design | **Keep the game's.** Port it into Zig (a FastNoiseLite port plus a Godot-RNG port), held bit-exact by `--terraintest` |
| 2 | Erosion | `scripts/world/erosion.gd:33-50` → `native/src/erosion.zig` (via `MapKernel.erode`, `map_kernel.zig:547`) | none | n/a | Game only. Moves over once the RNG picks are drawn in Zig |
| 3 | Water mask from heights | `ParkMap` `water_from_heights` (`park_map.gd:275`, `map_kernel.zig:524-540`), `_on_heights_changed` (`park_map.gd:3426`) | `engine/world_grid.zig:122-131` | Port, same rule | Keep the native `waterFromHeights`. Delete the engine copy |
| 4 | Forest and rock scatter | `scripts/main.gd:3997-4030` `_scatter_trees` | `engine/generation/forest.zig:132-195` | Independent design with the game's numbers | **Keep the game's rules. Matt's pick:** use per-cell seeded streams instead of global `randf()` |
| 5 | Tree look per cell (kind, variant, size, offset) | `scripts/world/park_visuals.gd:957-1001` (`Terrain._hash01`, not stored) | `forest.zig:82-103` `treeRow` (its own RNG, stored in SCN1) | Port of the thresholds, different random source | Keep the game's hash so a park looks the same in both |
| 6 | Map source layers and their format | `ParkMap` arrays plus `to_dict`/`load_dict` (`park_map.gd:44-100, 341-437`) | `engine/world_grid.zig:8-163` `Grid`, MAP1 (`engine/world.zig`) | Subset of the game's layers | Keep the game's layer set. Merge idea: Zig-owned source layers in native (the engine's `Grid` shape) would end the drift between `ParkMap` and the native map |
| 7 | Terrain brush | `terrain.gd:339-372` `apply_brush`, `build_tool.gd:599-622` | `engine/edit_ground.zig:11-91` | Independent design | **Keep the game's.** Matt's pick: the engine's border guard and Smooth tool |
| 8 | Paths, roads, tracks, bollards | `park_map.gd:2255-2345, 2588-2780, 1372-1395` | `engine/edit_transport.zig:37-218` | Port of constants, own rules | Keep the game's |
| 9 | Bridges and overpasses | `park_map.gd:658-1092, 1301` | `edit_transport.zig:220-397` | Port of the deck formula, simplified | Keep the game's |
| 10 | Fences and gates | `park_map.gd:1634-1810`, `build_tool.gd:984-1008` | `engine/edit_fence.zig:61-214` | Port of constants, own rules | Keep the game's |
| 11 | Tree, giant and rock placement and clearing | `build_tool.gd:410-441, 1012-1044`, `park_map.gd:2986-3030` | `engine/edit_scenery.zig:18-104` | Independent design | Keep the game's |
| 12 | Land cost of an edit | `build_tool.gd:359-367, 599-622, 900-911, 984-1008` | `engine/economy_land.zig:76-134` | Same unit prices, different terrain model | Keep the game's prices and terrain model. The engine's "bill the net diff once" suits batches only |
| 13 | Rebuild after an edit | Incremental: `_push`/`setCell`, `patchHeights` of the rectangle, `_refresh_*_graph(cells)`, dirty chunks, drift check (`park_map.gd:451-550`, `terrain.gd:452-456`) | Full: `Grid.restore` → `bake` a new `Map` → whole `settle`, scenery rebuild, all revisions bumped (`engine/edit.zig:94-169`) | Independent design over shared setters | Keep the game's incremental path. Keep the engine's transaction only for scripted batches |

## Notes per overlap

### 1. Island heightfield

**What each does.** The game uses six FastNoiseLite fields (simplex-smooth, fractal and ridged, one domain-warped), seeded `seed+31/57/83/131/157`. On top of those come hills, a mountain core (`MOUNTAIN` 35 + `MOUNTAIN_CRAG` 12, `MOUNTAIN_FROM` 55 or `n*0.3`), lake basins from low relief, and a superellipse coast (p=3) with bays. Erosion runs on `n²/6` drops, weighted to zero near the landing. A final smoothing pass applies only where erosion is allowed (`k*0.6`), and everything is clamped to −6…72 (`terrain.gd:63-67, 158-216`). The engine is its own design. It uses a splitmix hash, its own gradient noise, a range ellipse at a random strike, a **guaranteed freshwater lake** basin, a p=4 superellipse coast, a forced gentle **dry** approach at z 7–24, and one 5-point smoothing pass over the whole interior. It has no erosion, and the same clamp (`engine/generation/terrain.zig:86-162`).

**Differences that matter.**
- The same seed gives a different island, always. The game's seed is a Godot int fed to int32 noise seeds. The engine's is a full u64.
- Some constants are shared by intent: landing `(n/2, 7)`, home `(n/2, 22)`, reach `min(55, 0.3n)`, −6…72.
- Matt's 2026-12-13 rule ("no flat square", sea may cover the landing, `Terrain.shore_landing`, `terrain.gd:90-107`) is not followed. The engine's survey test requires a dry landing strip with slope < 0.5 (`terrain.zig:230-231`), and `island.create` fails with `UnusableLanding` if a tree is on the landing (`engine/island.zig:62-64`).
- The engine has no erosion, so it lacks the gullies, valleys and fans Matt asked for on 2026-12-11 ("more realistic").

**Tests.** The game has `--terraintest`: same and different seed, limits, sea at the edge, no mountain near the landing, mountains on a large island, `level_landing`, and native erosion matching the GDScript to the bit on three sizes and two seeds (`scripts/terrain_test.gd`). The engine has `terrain.zig:167-268` (bounds, seed bits, a 17-check survey on 5 sizes and 3 seeds), `island_test.zig` and `engine/island.sh` (4 sizes, byte-identical saves, a split-thread resume). None of the engine tests are in `tools/test/run_all.sh` or CI.

**Speed.** GDScript loops over C++ noise with native erosion, on a loading-screen worker, against pure Zig. Both are one-off costs.

**Recommendation.** Keep the game's, because it is what Matt tuned. To share it, port Godot's FastNoiseLite (OpenSimplex2S, FBm and ridged, domain warp) and Godot's `RandomNumberGenerator` (PCG32, `randi`/`randf`) to Zig. `--terraintest` then compares the Zig generator with the GDScript one to the bit, as it already does for erosion. After that, delete `engine/generation/terrain.zig`. The engine's guaranteed lake could be offered to Matt as a separate idea. It is not a reason to keep its generator.

### 2. Erosion (game only)

`native/src/erosion.zig` is already pure Zig. The only Godot dependency is the RNG: `Erosion.run` draws the picks and jitter with `RandomNumberGenerator` seeded `seed*7349+11` (`erosion.gd:33-50`). With a Zig PCG32 matching Godot's, the whole call moves into native and the engine gets it for free.

### 3. Water mask

The game computes `sum of 4 corners < 4*level` (`map_kernel.zig:524-540`), or `cell_height < WATER_LEVEL` after edits. The engine computes `sum*0.25 < level` (`world_grid.zig:122-131`). Multiplying by 0.25 is exact, so the two rules are identical. Keep the native function and have `Grid` call it.

### 4. Forest and rock scatter

**Game** (`main.gd:4001-4030`):
- A FastNoiseLite forest field (`seed+101`, f 0.06). A cell gets a tree if `forest > 0.2 and randf() < 0.5`, or if `randf() < 0.015`.
- Trees need slope ≤ 2.5, height ≥ 0.4 and `can_place_tree`.
- Tree line 30 m + 12 m × `_hash01`.
- Giants where `_hash01 < 0.012` with no giant within 2 cells.
- No clearing at the landing on a new island (Matt, 2026-12-13). A clearing is made only for scripted layouts (`_levels_landing`).
- **No natural rocks.** Rocks come only from the player.

**Engine** (`forest.zig:132-195`):
- Per-cell streams `rng.at(seed, x, z, stream)` with lattice "patch" noise.
- The same numbers: 0.4 m, slope 2.5, tree line 30 + 12, 0.015 lone trees, about 0.5 in groves, giant share 0.012 with gap 2.
- The landing gets a feathered clearing around `(n/2, ≤19)` (`forest.zig:140-144`), which contradicts Matt's 2026-12-13 rule.
- Trees are refused on any cell with a corner at or below sea level (stricter on shores).
- It adds **natural rocks** (about 295 at seed 12345 on 256 cells), which exist only in SCN1, so their cells stay walkable.

**Determinism.** The game's scatter draws from the global `randf()`, seeded with the run seed (`main.gd:2365`, `_run_seed` 3078-3090). A player's run seed is randomized, so the same island seed gives a different forest in each new game. This also breaks principle 5 ("never the global `randf()`"). The engine's per-cell streams give the same forest for the same seed in any visiting order.

**Tests.** The engine has `forest.zig:199-311` (deterministic, grounded, bare peaks, SCN1 coverage). The game has nothing direct: `--treetest` covers tree drawing, and `--brushtest` covers the player's brush.

**Recommendation.** Keep the game's rules: noise forest, no landing clearing, no natural rocks. Matt's pick: replace `randf()` with a per-cell seeded stream, which is the engine's idea and the shared `native/src/rng.zig`. This changes every new island's forest. Natural rocks on new islands are an engine-only feature, also Matt's pick.

### 5. Tree look per cell

The engine's `treeRow` copies `ParkVisuals`' thresholds exactly (cycad if r > 0.82, broadleaf if < 0.15 + 0.6 × a 9-cell stand, grow 0.8 + 0.6r or 0.92 + 0.2r for giants, y − 0.1, about ±0.5 m jitter). But it draws from `rng.at(seed…)` instead of `Terrain._hash01`, so the same tree grid looks different in the two clients. Keep the game's cell hash. The engine can derive SCN1 rows from it, or stop storing tree rows and draw from the grid, as the game does.

### 6. Source layers and format

The engine's MAP1 `Grid` has no **rock plane** (rocks live only in SCN1, matched back by size in `economy_land.zig:56-73`). It also has no **building IDs** (`built` is 0/1/2 only, so "fences between two built cells are conservatively forbidden") and no `broken`/`damaged` fence state. It does store a manual **`opened` gate set**, which the game never saves: gates start shut and open on the tick (`docs/concepts/map.md` Gates). The game keeps its layers twice, in the `ParkMap` arrays and the native map, guarded by `drift()`/`MAP FAIL` (`park_map.gd:509-550`). Keep the game's layer set. The useful merge is the engine's *shape*: the source layers owned in Zig, which `ParkMap` would read through the kernel. That removes the second copy, and the engine would gain rocks and building IDs.

### 7. Terrain brush

| | Game | Engine |
|---|---|---|
| Shape | Circle, radius 1 + 0.75 × size corners, smoothstep falloff | Rectangle of corners, uniform |
| Tools | raise/lower 0.35 m a step, flatten toward a sampled target, pond (flatten to −1.6) | raise/lower by N m, level to an absolute height, smooth (strength 0–1) |
| Locked corners (building or bridge) | Skipped (`vertex_locked`) | Whole edit refused (`TerrainLocked`) |
| Out of range | Clamped to −6…72 | Refused |
| Flooding paths, roads, tracks, trees | Allowed: drowns them, bridges kept (`park_map.gd:3426-3463`) | Refused (`WouldFloodInfrastructure`), fences and entrance too |
| Fence in water | Allowed (posts on piers) | Refused when flooded, yet a new fence can be placed in water |
| Map border raised above the sea | Allowed | Refused (`IslandBorder`), which keeps the sea connected for the flood |
| Visible guest, animal or staff on a changed cell | Allowed | Refused (`OccupiedByResident`, `edit.zig:172-201`) |

Keep the game's. **Matt's pick:** the `IslandBorder` guard (it stops a player from turning the sea into fresh water by walling the rim) and a Smooth tool. The game's tests are `--brushtest`, `--maptest` and `--nativetest`. The engine's are `edit_ground.zig:112-251` and `edit_test.zig`.

### 8–11. Ways, bridges, fences, scenery: shared constants, different rules

The engine copies the game's numbers (`ROAD_WIDTH` 4, track 2, `FOOT_WIDTH_MAX` 4, `BRIDGE_MAX` 60, `OVER_STAIRS` 2, `OVER_MAX` 9, `OVER_CLEAR` 3.8, `OVER_CAMBER` 0.2, `DECK_CLEARANCE` 1.3, `DECK_RISE` 0.5, fence health 400/2400, gate width 2). It also copies `_shape_bridge`'s deck formula step for step (`edit_transport.zig:299-332` vs `park_map.gd:894-932`), the gate rules (`edit_fence.zig:166-178` vs `park_map.gd:1634-1652`) and piece-wise road removal. Its rules still differ from the game's:

- **All or nothing.** One blocked cell or edge fails the whole action. The game skips it: it paves the cells it can, and builds the valid fence sections while upgrading and mending the rest in the same drag (`build_tool.gd:984-1008`).
- **Stricter than the game.** The engine refuses:
  - a path on both sides of a fence (`FenceAcrossPath`, `edit_fence.zig:87`)
  - a fence between *any* two built cells (the game: only within one building)
  - a road over a bollard
  - a rock on a tree or in water (the game allows rocks in water)
  - a tree on slope > 2.5 (the game's tree tool has no slope limit)
  - a bridge whose banks are not all pavable
- **Looser than the game.** The engine allows a fence at a road or track bridge's end. The game refuses any fence next to a bridge (`park_map.gd:1684-1693`).
- **Missing.** The engine has no bank leveling (`_level_banks`, `BANK_LEAST`), no `bridge_plan` problem text, no widen, square or restair migrations, no tree-brush density or `GIANT_PATCH_GAP`, and it takes rectangles instead of drags (a road must be exactly 4 wide).

Keep the game's for all four. The game's tests are `--roadtest`, `--bollardtest`, `--bridgetest`, `--fencetest`, `--busfencetest`, `--fencestucktest`, `--maptest` and `--relocatetest`. The engine's are `edit_transport.zig:413-563`, `edit_fence.zig:217-387` and `edit_scenery.zig:106-122`.

### 12. Land cost

The unit prices match the game's: fence 60, high 180, upgrade +120, gate 400/1200, bollard 150, rock 20 × (size + 1), path, road and track 15/25/30, decks 120/200/160, trees 25/150. However:
- `bollard`, `rock_step`, `gate_rate` and `high_ratio` are hard-coded in `economy_land.zig:15-18`, not exported from the game. That is a drift risk.
- Terrain is $10 **per changed corner per batch**, against the game's ~$10 **per brush application**, scaled by area (`brush_cost`).
- The engine also charges for paving bridge banks.

Keep the game's. Its test is `--simtest` `LEDGER`. The engine's are `economy_land.zig:148-268`.

### 13. Rebuild after an edit

The engine restores a full `Grid` from MAP1 bytes, bakes a new native `Map` (a full region flood), compares the whole section for `NoChange`, rebuilds every scenery row, and swaps the map in place, bumping all revisions (`edit.zig:94-169`). Its own docs say each stroke copies the map and re-uploads the static mesh. That is O(n²) per stroke, about 2 MB on 256 cells. The game updates only the cells that changed, keeping the native map and the path graphs in step, and re-meshes only dirty chunks. Keep the game's for play. The engine's all-or-nothing transaction (`StaleEdit`, rollback) is worth keeping for scripted command batches.

## Engine commits that changed native/src in this area

| Commit | Item | Files | Can it change the shipped game? |
|---|---|---|---|
| `91cab819` | 56 | new `storage.zig`, `owned.zig`. `map.zig` and `upkeep.zig` switch `gd` from `gdext.zig` to `storage.host`, plus comments. `main.zig` adds `park_host = gd` | **No.** In the extension `storage.host` is `root.park_host`, which is `gdext`, so the types are identical. The handoff (`zig-world.md`) reports 18/18 quick, 128/128 full and identical `TICKS` lines |
| `0bfb64dc` | 56 | `standalone.zig` test. `jobs.zig` serial fallback gated `comptime !storage.is_godot` | No (comptime-gated) |
| `c4636d6b` | 60 | `standalone.zig` exports | No |
| `3b189ff2` | 64 | `ground.zig` import switch, `standalone.zig` exports `ground` | No |

Items 67 (islands) and 68 (editing) changed no file in `native/src` or `scripts/`. `b0396aac` (MapKernel 14 upkeep) is the game's own performance work (Codex@dellpc), not engine work.

## Only one side has it (moves over cleanly)

**Engine only:** `island.create` (an empty park at tick 0, a land, fresh water and sea census, the `UnusableLanding` check); the guaranteed lake; natural rocks; Smooth and absolute-level tools; the `IslandBorder`, `WouldFloodInfrastructure` and `OccupiedByResident` guards; transactional batches (`Draft`, `StaleEdit`, `NoChange`); saved manual gate state; the MAP1, SCN1 and CAT1 sections with probes (`world.zig:55-202`); owned storage (`owned.zig`, `storage.zig`).

**Game only:** erosion; `shore_landing` and `level_landing`; the rock plane and rocks in water; per-cell building IDs, `footprint_fenced` and vertex locks; broken and damaged fences with mending; gates that open on the tick (`Gates`); bridge planning, bank leveling and migrations; road bends and markings; flooding that drowns ways and trees; the pond tool; tree-brush scatter; incremental chunk meshing; `MAP FAIL` drift checks and the `MapRef` references.
