# Routes and pathfinding: `engine/` against the shipped game

Area: routes for every mover (guests and parties, staff on foot, dinosaurs, livestock, vehicles, buses, tour track) and route invalidation after map edits. Read-only review of `dev` at `76cb6c79` (2026-12-16).

## The short version

Most of the route *search* is already one implementation. `engine/routes.zig` is a thin wrapper (`Search.find`, routes.zig:22-35) over the game's `native/src/route.zig` `find` (route.zig:420), and the engine calls it for dinosaurs, livestock and its route tests. It has no vehicle or bus controller yet. The engine's guests step their routes on the game's `GuestKernel` route cursor (`setRouteCells`, guest_kernel.zig:302; `REROUTE`/`ARRIVED` in guests.zig:440-441). Their foot links come from the game's own `Map.graphLinks` (map.zig:1499), which also builds the game's AStar2D graphs through `GraphSink` (map_kernel.zig:25-66). So bollards, fences, gates and "a bridge is entered only at its ends" (`Map.deckOpen`) follow one set of rules on both sides. Neither side has one-way bridges.

The two copies differ in the navigation policy above the search:

1. the guests' foot-graph search (AStar2D in the game, a BFS graph in Zig in the engine)
2. distances to doors and gates
3. what happens to routes after an edit
4. stroll and wander target choice
5. the small route-request wrappers for dinosaurs and livestock
6. the staff graph, which the engine has only prepared (item-73 is claimed, but no staff, vehicle, bus or tour files exist yet)

None of the engine work changed the behavior of the game's route code (see "Commits").

## Overlaps

### 1. Point-to-point search on the guests' foot graph

| | Game | Engine |
|---|---|---|
| Graph | `ParkMap.visitor_graph` (AStar2D), park_map.gd:113. Built at load by `rebuild_step` → `_k.graph_points` / `graph_links` (park_map.gd:297-320). Patched per edit in GDScript by `_refresh_foot_graph` (park_map.gd:2107-2131) | `visitor_path.zig` `Graph` (23-231): dense `refs`/`nodes`, links from the same `Map.graphLinks`. Rebuilt whole when `cells_rev`, `fence_rev` or the graph version moves (`ensure`, 45-78) |
| Query | `get_id_path` in `Visitor._walk_route` (visitor.gd:3000-3035), `_walk_len` (2790), `BusLines._find_stops` (bus_lines.gd:577-601) | `search` (BFS from the leader's cell, 117-154), then `distance`, `path` and `walk` (156-230) |
| Cost | Cardinal links of length 1, weight 1: fewest steps | BFS: fewest steps. **Path lengths are identical** |
| Ties | AStar2D: lower f, then higher g, then heap and neighbor order. That order comes from insertion, and incremental `connect_points`/`disconnect_points` make it differ from a fresh row-order rebuild. A played park and the same park reloaded can therefore pick different equal-length paths. This is inferred from Godot's AStar internals, not measured. `--nativetest` compares edited graphs only "as sets" (docs/perf/map.md:246) | Fixed E, W, S, N discovery order, independent of edit history |
| Off the paths | `_way_to_paths` (visitor.gd:2970-2995): a BFS over open ground (no fence, water or building, at most 600 cells) back to a path, or else `get_closest_point` | None. `accepts` is false, so there is no search, `walk` fails and the party idles (visitors.zig:25-27) |
| Bus legs | `_route_to_cell` (visitor.gd:2766-2787) may swap the walk for a bus trip | None |
| Unreachable | Empty path, so the next candidate is tried | `distance` is null, so the cell is skipped |

**Origin.** The engine's version is an independent design. Only the link rules are shared.

**Tests.** Game: `bollardtest`, `walktest`, `bridgetest`, `roadtest`, `partytest`, `guesttest`, `crowdtest`, `buslinetest`, `staffbustest`, plus `nativetest` and `nativeshow`, which compare both foot graphs point for point and link for link after every kind of edit (docs/perf/map.md:246). Engine: four tests in visitor_path.zig (252-440), six in guest_route_test.zig, edit_routes.zig:136, and `engine/visitors.sh`. **No engine test is in the `run_all.sh` TESTS table or in `.github/workflows/tests.yml`.**

**Speed.** AStar2D is C++ but is driven from GDScript, one query per call. Choosing a door can cost up to four searches (visitor.gd:2715-2726). The engine answers every door with one Zig BFS. However, `detour` re-runs a BFS over the whole component every 3 s for each walking party (visitor_decisions.zig:250-255), and the origin cache (117-118) rarely hits when parties take turns. That is O(parties × path cells) every 3 s, the cost to watch at 1,500 guests.

**Recommendation: merge.** Move the foot graphs into the native library as the engine's dense `Graph`, which retires AStar2D upkeep from GDScript (`_refresh_foot_graph`, principle 4). Keep the game's behavior on top of it: off-path recovery (`_way_to_paths`, `get_closest_point`), bus legs and the `_walk_len` callers. Path lengths do not change. **Matt's pick:** take the engine's fixed tie rule, which does not depend on edit history. It changes only which of several equal-length paths a guest takes, and closes a possible gap between a continued run and a reloaded one (principle 5).

### 2. Distance to every door, and the gate on the way out

| | Game | Engine |
|---|---|---|
| Door per building | Every `access_cells(b, "visitor")`. The guest takes the one nearest in a straight line (visitor.gd:2693-2704) | One door: `construction.door` → `building_site.access`/`find` (construction.zig:225-231; building_site.zig:116-167), dropped if `m.reach` is 0. Recomputed every tick in `prepare` (visitor_decisions.zig:27-47) |
| Distance used | Squared straight-line distance (needs), or `_reach_m` (visitor.gd:2446-2450: the crow-flies distance, or less where a bus helps) | BFS steps from the leader (`venue`, visitor_decisions.zig:210). Score is `weight / (1 + 0.012·steps + 0.07·queue)` (239) |
| Reachability | Sorted by score, then up to four `_route_to_cell` tries (visitor.gd:2715-2726) | Only reachable doors are scored |
| Exit gate | `_route_out`: the nearest gate in a straight line, then the others (visitor.gd:3359-3367). With none reachable, `_exit_park()` at once | `gate`: the fewest steps, with ties going to the party's own entrance (visitor_decisions.zig:77-90). With none reachable, the party waits 15 s as stranded, then is escorted out (visitors.zig:33-54) |

**Origin.** Independent. The engine's scoring constants are its own and were never tuned by Matt.

**Tests.** Game: `venuetest`, `shoptest`, `tastetest`, `entrancetest`, `bustest`, `stopgonetest`. Engine: visitor_test.zig (6 tests), `visitors.sh`.

**Recommendation.** Keep the game's decision rules: they belong to the guests area and are tuned. **Matt's pick:** feed them the engine's walking distance from a single search in place of the straight line. Guests would stop choosing a stall across a lake or behind a fence run, and four failed A* tries would become one search. Keep `_reach_m`'s bus shortcut on top. Also keep the game's several doors per building. The engine's single door is a simplification, not an improvement.

### 3. Re-routing after a map edit

| | Game | Engine |
|---|---|---|
| Edit model | Incremental. Each writer bumps `graph_version` (park_map.gd:319, 2060, 2103, 2628, 2717, 3421 …) | The whole map is replaced (`Draft.publishWith`, edit.zig:126-169). Every revision counter advances (161-162), the version goes up by one, and `edit_routes.refresh` runs |
| Guests | The kernel answers `REROUTE` when `ROUTE_VER` differs (guests.zig:440). `_reroute` searches again to the same `_goal_cell` (visitor.gd:3056-3065). If that fails, `_arrive()` where the guest stands, or `_exit_park()` when leaving | Every route is cleared and `ROUTE_VER` set (edit_routes.zig:18-25). The party notices `changed`, searches again and **looks the door up afresh** (`refresh`, visitor_decisions.zig:68-75; visitors.zig:86-95). Unreachable means idle, then choose again |
| Dinosaurs | `_move`: when the version moved, re-route to the same `_goal_cell`, or clear (dinosaur.gd:4462-4467). The goal is kept | Every route, refusal and footwork reservation is cleared, and most states are restarted (edit_routes.zig:33-80). A herbivore at a still-valid feeder keeps its meal. Water animals re-home (`bankHome`, 107-125). Then at most 16 searches a tick (behavior.zig:60) |
| Stock | The kernel asks for a new way round when a line is shut | Goals are dropped (edit_routes.zig:81-92) |
| Staff | `_walk` searches again to `_goal`, else `_lost_way` (staff_walker.gd:202) | No staff yet |

**Origin.** Independent. The engine's version was built for its whole-map editor.

**Tests.** Game: `bollardtest` (cached walks invalidated), `fencestuck`, `dinostuck`, `nativetest` edit sequence, `devedittest`. Engine: four tests in edit_routes.zig, `edit_test.zig`, `edit.sh`.

**Recommendation: keep the game's semantics.** It keeps the same goal and finds a new route, mover by mover. Matt has played it: a chase or an errand survives a fence edit. The engine wipes every goal on every stroke. Keep the game's incremental edit model as well. **Matt's pick:** adopt the engine's door lookup on resume. A guest heading to a building that was moved or rotated goes to its new door, instead of "arriving" at the old cell. The 16-searches-a-tick budget is worth porting only if an edit in a large reserve measures as a hitch.

### 4. Stroll and wander target choice

- Game: the stroll in `_choose_destination` (visitor.gd:2343-2368). It takes 4 random `visitor_graph` points and scores each `rand·0.5 − reach_m·per_m − crowd_cost + 0.5 per dinosaur within 30 m + area pull`. An unreachable pick pauses the guest for 2 s.
- Engine, two copies:
  - `guest_routes.zig` `plan` (47-116), only for captures with no catalog. It runs a BFS in a 33 × 33 window to a random depth of 8-16, takes the farthest ring, prefers the cell with the fewest guests (`cellCount`) and never ends on a road crossing.
  - `visitor_decisions.choose` (257-291). It tries 16 reachable random cells, scored as a random value plus 5 for an unseen species plus the sight reward. It has no distance or crowd term.
- Origin: independent.
- **Recommendation: keep the game's.** Retire `guest_routes.zig` once the engine runs the game's decisions. Its one idea worth keeping is that a stroll never ends on a road crossing; that is **Matt's pick**, since the game's random point can land on one.

### 5. Dinosaur route requests (the search itself is shared)

- Game: `_route_to` (dinosaur.gd:4348-4376).
  - It starts from `nearest_walkable(cell(), 3)`.
  - It jitters inner points by ±0.4 m using `Animals.rng` and drops the first cell.
  - It keeps the planned step while the animal is turning to the same goal.
- Engine: `Routine.routeTo` (behavior.zig:237-265).
  - It starts from the current cell, with no `nearest_walkable` fallback.
  - Its jitter is `min(0.4, 0.2·cell)`, the same 0.4 m on 2 m cells, but it uses each animal's own seeded generator.
  - It has a search budget, and an 8-slot refusal list that clears after 60 s or 10 m (134-145).
- Origin: a port ("from Dinosaur._live and DinoRoutine", behavior.zig:1).
- **Recommendation: keep the game's.** When dinosaur decisions move to Zig, carry `nearest_walkable` and the turning hold over exactly. The full comparison belongs to the dinosaurs area.

### 6. Livestock "way round"

- Game: `Stock._plan` (stock.gd:937-945) calls `dino_path`, then `stock_route`, which is native `setRoute` (animals.zig:1435-1450). That gives up past `ROUTE_MOST` (160).
- Engine: `Herd.plan` (hunting.zig:267-281) makes the same search and the same `setRoute`. It also gives up when its per-tick search budget runs out (270), which the game never does.
- Origin: a port.
- **Recommendation: keep the game's.** If a budget is kept, it should defer the plan, not give the goal up.

### 7. Staff on foot (prepared on the engine side only)

> Written at `76cb6c79`. Item-73's `engine/staff_walk.zig` and the bus and tour files landed after it: see [6-staff-vehicles.md](6-staff-vehicles.md).

- Game: `StaffWalker.route_to`, `_path_way` and `path_near` (staff_walker.gd:248-330).
  - The way runs along the AStar2D `staff_graph`, which includes bollard cells.
  - A lead-in and a tail over open ground use `dino_path`.
  - The nearest path cell must be in the **same region**, searched within `PATH_NEAR` = 16.
  - Landscapers go over open ground when the path is more than 1.5 × + 8 cells longer.
- Engine: `Graph` `.staff` mode and `nearest(target, radius)` (visitor_path.zig:164-186) pick the nearest cell **reachable from the origin** by squared distance. They are used only in tests.
- **Recommendation:** item-73 should port the game's rules onto the shared Zig graph, not design new ones. Its claim covers `routes*` and `dispatch*`, so tell that thread now.

## Only one side has it

- **Game only:**
  - Vehicle routing: `vehicle_route` (park_map.gd:2141), its callers in vehicle.gd:769-775, drive.gd:282/1151/1260 and medic.gd:373, `_through_gates`, `vehicle_zone`/`zoneOf` (route.zig:373), and `DriveWay` swept turns (body_route.zig:456-528). The engine can already reach all of these through `park.route` and `park.body_route`.
  - Bus routing: the trip table (`BusLines._reckon`) and walks to stops cached by `graph_version` (bus_lines.gd:557-575).
  - The tour track route (`tour_route`, park_map.gd:2917). The engine only checks that a station touches track (`trackAccess`, building_site.zig:142).
  - The second gate opening only once a path joins it to the first (`open_gates`, park_map.gd:2682).
  - Off-path recovery for guests (`_way_to_paths`).
- **Engine only:**
  - `routes.verify`, which replays captured route answers (routes.zig:54-101).
  - Re-homing swimmers after an edit (`bankHome`).
  - The dinosaur search budget.
  - `guest_routes.zig` local walks for catalog-less captures.
  - `edit_transport.zig`. This is placement rules for paths, roads, track and bridges (the editing area), not routing; it uses `Search` only in its tests (edit_transport.zig:396-505).

## Commits

The engine items 56-73 come from agents Codex@cloud-35d9 and cloud-6d6f. Their commits that touched `native/src` in this area:

| Commit | Item | Change | Can it change the game? |
|---|---|---|---|
| `abcfa5e5` | 58 | route.zig: allocator import `gdext.zig` → `storage.zig`.host | No. In the extension, `host` is `root.park_host`, which is `gdext` (storage.zig:3-5, main.zig `park_host`). The handoff shows identical `TICKS` lines and the full suite at 128/128 |
| `91cab819` | 56 | map.zig: the same import swap and a comment | No, for the same reason |
| `0bfb64dc` | 57 | guest_kernel.zig, guests.zig, animals.zig: import swaps | No |
| `11925d9c` | 57/60 | guest_kernel.zig reads `guestViewPosition` through `@import("root")` | No. main.zig re-exports the same function |
| `c4636d6b` | 60 | standalone.zig exports `spatial` and `body_route`. `dinoAdd` sets `defaultDino()` | No. `rows.add` already zeroes the row (rows.zig:54) and the defaults are the same |
| `ba1aa664` | 60/62 | The same pattern for `defaultStock()` | No |

No engine commit touched the search in route.zig, body_route.zig, map_kernel.zig's route calls, `graphPoints`/`graphLinks` or `markReach`.

The search both sides now run was last changed just before the engine work, by Codex@cloud-c847:

- `7e69dae0`, the shared weight cap
- `255a4cc6`, the exact Pell cost key
- `7b89263a`, the four-child heap

docs/perf/map.md:170-172 reports that all five `--routefingerprint` digests matched. `nativeshow --checkroutes` holds 1,500 showcase routes to a fixture.

## Before merging

Wire the engine's Zig tests into `run_all.sh` as a `SHELL` line, so that the nightly run covers them: `engine/run.sh test`, route_test.zig, visitor_path.zig and guest_route_test.zig. Today only a manual `engine/check.sh` exercises them.
