# Where the two Zig copies overlap, and which to keep

Status: open (waiting on Matt's picks below; the merge items are written after them)

Matt asked on 2026-12-16 (16:41 UTC) whether anyone had said which copy to keep where the standalone engine (`engine/`) and the game's native library (`native/src/`) implement the same thing, and for recommendations. This is a read-only review of `dev` at `d3b3739c`. Each area has a detailed report with file:line pointers for both copies, the differences, the tests and the engine commits that touched `native/src`:

| Area | Report |
|---|---|
| Map, terrain, island generation, scenery, live editing | [1-map-terrain.md](zig-overlap/1-map-terrain.md) |
| Routes and pathfinding for every mover | [2-routes.md](zig-overlap/2-routes.md) |
| Guests and visits | [3-guests.md](zig-overlap/3-guests.md) |
| Dinosaurs and livestock | [4-animals.md](zig-overlap/4-animals.md) |
| Clock, handles, jobs, RNG, saves, game data, economy, buildings | [5-infra-economy.md](zig-overlap/5-infra-economy.md) |
| Staff and vehicles (item-73, still being written) | [6-staff-vehicles.md](zig-overlap/6-staff-vehicles.md) |

## The short answer

**Nobody said which copy to keep.** The briefs for items 56, 57, 58 and 60 told Codex to reuse the game's kernels: "Share map queries with the extension", "Reuse the game kernels", "Expose the existing native A* search", "the shared needs, steering and movement kernels". It did. The other briefs (items 59 and 61 to 73: clock, entities, saves, workers, viewer, resources, game data, islands, editing, commands, construction, economy, guest decisions, staff and vehicles) only named files under `engine/` to start in and asked for "standalone and game regression checks". None said that the game's behavior wins where the engine rewrites a mechanic the game already has, or that the engine should port the game's rules rather than design its own. The 16:39 UTC rule ("One Zig simulation, not two", `assignments.md`) stops new engine-only items, but it does not say which behavior wins either. The proposed rule below fills that gap.

**What happened as a result.** Everything below the decisions is already one copy: the engine imports `native/src` through `standalone.zig`, so the map's queries, route search, guest and animal rows, motion, the spatial index, jobs, RNG and the ground mesher are shared, and no engine commit changed the shipped game's behavior (each handoff shows identical `TICKS` lines; the six reports check every commit). The overlaps are all in the layer above: what a guest, a dinosaur, a goat, a worker or a bus decides to do, how an island is generated and edited, and the park's books. There the engine has either a port of the game's numbers with features missing, or an independent design of its own.

**Verdict.** Keep the shipped game's behavior in every overlap. The engine's Zig is useful as scaffolding (its row shapes, pure functions and codecs) for moving the game's own rules into `native/src`. About a dozen engine ideas fix real gaps in the game, mostly determinism and a few bugs; those are listed as Matt's picks.

## Proposed rule for every merge (for Matt to confirm)

1. **Below the decisions, there is already one copy.** Map queries, routes, rows, motion, the spatial index, jobs, RNG and the world stay in `native/src` as they are.
2. **Behavior: the game's rules and numbers win.** They are what Matt has played and tuned. A merge step moves the game's GDScript rule into `native/src` step for step and proves it: the same `TICKS` checksum (and `--rowsum`, `LEDGER`) before and after, or a reference test against the GDScript like `map_ref.gd` and `--nativetest`.
3. **The engine's version wins only by Matt's pick,** and only where the game's has a bug or breaks a principle (determinism above all). A picked change lands as its own commit with one new checksum baseline, never hidden inside a merge.
4. **Structure: the engine's shapes are welcome.** Its rows, pure functions (`quote`, `countExhibits`, `Plan`), generation handles and codecs are good starting points for the Zig version of a game rule.
5. **Host code stays per host.** Frame pacing (`sim.gd` against `engine/clock.zig`), the jobs' two wake backends, the SDL viewer and the save formats are host code. Players keep the game's JSON saves.
6. **Engine-only features are new features, not merge decisions** (the credit line, construction time, the guaranteed lake, natural rocks). Matt picks them like any other feature.
7. **One source for data.** `scripts/game.gd` stays the source. Nothing in Zig hand-copies a game constant: the exporter reaches it, and its drift check runs in the quick tier.
8. **An engine design that duplicates a game mechanic is deleted** once the game's rule is in `native/src`: no second implementation kept as a harness.

## Already one copy (nothing to choose)

| Shared code in `native/src` | Used by both |
|---|---|
| `map.zig`, `map_kernel.zig`: heights, walkable cells, fences, gates, regions, sea flood, foot-graph links (bollards, bridge ends) | The engine fills it with the same bulk setters the game uses after a load |
| `route.zig` (A*, exact Pell cost key), `body_route.zig` (swept turns) | `engine/routes.zig` is a thin wrapper over `route.find` |
| `guests.zig`, `guest_kernel.zig`: needs, movement, following, crowd index, per-animal sight test | The engine's guests step on the game's kernel; only the host's budget parameters differ |
| `animals.zig`, `spatial.zig`, `water_survey.zig`: needs, aging, growth, motion, bank choice, livestock senses and strides | The engine calls `dinoNeeds`, `dinoMove`, `bank` and the stock kernels |
| `jobs.zig` (one implementation, Godot and Zig-thread wake backends), `rng.zig`, `rows.zig`, `world.zig`, `storage.zig` / `owned.zig` | The engine's only extra random source is the island generator's own `mix64` |
| `ground.zig` (ground mesh), `upkeep.zig` (litter and grass grids) | The viewer swaps only the display tint |

## Every overlap and what to keep

"Port" means the engine copies the game's numbers; "own" means an independent design. "Pick" refers to the numbered list in the next section.

| Area | Mechanic | Game copy | Engine copy | Engine's is | Keep |
|---|---|---|---|---|---|
| Map | Island heightfield | `terrain.gd` (FastNoiseLite, erosion) | `generation/terrain.zig` | Own; the same seed never gives the same island; no erosion; forces a dry landing against Matt's 2026-12-13 rule | Game's. Port FastNoiseLite and Godot's PCG32 to Zig, bit-exact under `--terraintest`, then delete the engine's |
| Map | Water mask | `map_kernel.zig` `waterFromHeights` | `world_grid.zig` | Identical rule | Native; delete the engine copy |
| Map | Forest and rock scatter | `main.gd` `_scatter_trees` | `generation/forest.zig` | Port of the numbers, own noise; adds a landing clearing (against Matt's rule) and natural rocks | Game's rules; picks 3 and 16 |
| Map | Tree look per cell | `park_visuals.gd` (`_hash01`) | `forest.zig` `treeRow` | Port of thresholds, own random source | Game's hash |
| Map | Map layers | `ParkMap` arrays plus the native copy | MAP1 `Grid` | Subset: no rock plane, no building ids, no damaged fences | Game's layer set. Later: the source layers owned in Zig would end the `ParkMap` / native double copy and `MAP FAIL` checks |
| Map | Terrain brush | `terrain.gd` `apply_brush` (circle, falloff, skips locked corners, floods drown paths) | `edit_ground.zig` (rectangle, refuses instead) | Own | Game's; pick 7 |
| Map | Paths, roads, bridges, fences, gates, scenery | `park_map.gd`, `build_tool.gd` | `edit_transport.zig`, `edit_fence.zig`, `edit_scenery.zig` | Port of constants and the bridge deck formula; all-or-nothing where the game skips bad cells; stricter in six rules, looser in one, no bank leveling or fence mending | Game's |
| Map | Land cost of an edit | `build_tool.gd` (terrain per brush dab) | `economy_land.zig` (per changed corner; four prices hard-coded) | Port of unit prices | Game's |
| Map | Rebuild after an edit | Incremental (changed cells, dirty chunks) | Whole map copied and settled every stroke | Own | Game's for play; the engine's all-or-nothing transaction only for scripted batches |
| Routes | Guests' foot-graph search | Godot AStar2D `visitor_graph`, patched per edit in GDScript | `visitor_path.zig` BFS graph | Own; same path lengths, fixed tie order | Merge: the graph moves into native in the engine's form, with the game's off-path recovery and bus legs on top; pick 4 |
| Routes | Distance to doors and the exit gate | Straight line, then up to four searches; several doors a building | Walking steps to every door from one search; one door | Own | Game's scoring and doors; pick 11 |
| Routes | Re-routing after an edit | Each mover searches again for the same goal | Every plan wiped | Own | Game's; pick 6 |
| Routes | Stroll target | `visitor.gd` `_choose_destination` | `guest_routes.zig`, `visitor_decisions.choose` | Own | Game's; retire `guest_routes.zig`; pick 12 |
| Routes | Dinosaur and livestock route requests | `dinosaur.gd` `_route_to`, `stock.gd` `_plan` | `behavior.zig` `routeTo`, `hunting.zig` `Herd.plan` | Port; the engine drops `nearest_walkable` and gives a goal up when its budget runs out | Game's |
| Guests | Host budgets (`every`, budget, starts) | `park_sim.gd` | `simulation.zig`, `guests.zig` | Port with `every` fixed at 0.5 | Game's formula, one Zig host function with speed as a parameter |
| Guests | Arrivals and demand | `park_sim.gd` `report`, `_arrivals` | `visitor_arrivals.zig` | Port without the exhibit card's draw, marketing, storms or stored newborn buzz | Game's |
| Guests | Party make-up | `party.gd`, `taste.gd`, `visitor.gd` `setup` | `visitor_arrivals.zig` | Port, same numbers, keyed random numbers | Game's numbers; pick 5 |
| Guests | Happiness and feedback | `visitor.gd` `_update_happiness` | `visitor_mood.zig` | Port of a subset (no safety, weather, scenery, taste) | Game's; pick 2 |
| Guests | Park rating | `game.gd` (last 50 guests to leave) | `visitor_records.zig` (everyone in the park now) | Own | Game's |
| Guests | Viewing animals | `GuestKernel.observe` + `visitor.gd` | `visitor_viewing.zig` wrapper (one best animal, no age factor, feeds no exhibit card) | Own wrapper over the shared `look` | Game's; delete the engine wrapper |
| Guests | Where to go next | `visitor.gd` cascade (shows, buses, storms, crowd cost, area pull) | `visitor_decisions.zig` scored venues with untuned weights | Own | Game's |
| Guests | Queues and service | Queues only at rides | A queue and a capacity at every venue; safari as a timer | Port of relief and durations, own queues | Game's; pick 15 |
| Guests | Purchases and the resort | `visitor.gd` `price_limit`, `shop_items.gd`, `resort_plan` | `visitor_sales.zig` | Port of the formulas, different booking trigger, no mascot | Game's (`quote` is a good Zig shape) |
| Guests | Leaving, lost leader, litter | `visitor.gd`, `party.gd`, the map's litter grid and cleaners | `visitors.zig`, `visitor_people.zig` (no unhappy or exhausted exits, litter never swept) | Own | Game's; pick 17 |
| Animals | Dinosaur decision loop | `dinosaur.gd` `_decide` / `_act`, `dino_routine.gd` | `behavior.zig` | Port of a small subset (no time of day, beds, social routine, fear, rampages; drops Matt's MISS memory) | Game's rules in the engine's row shape; pick 13 |
| Animals | Herbivores eating | Feeders, grazing, browsing, Matt's feeder-coverage roll | Feeders only (an exhibit without one starves) | Port of `_go_feeder` only | Game's |
| Animals | Carnivores hunting and eating | `dinosaur.gd`, `predation.gd`, `carcass.gd` | `hunting.zig`, `behavior.zig` | Exact port of the ladder and numbers; applies the reserve's chase limit and rest in parks | Game's ladder; picks 1 and 10 |
| Animals | Carcasses and death | `Carcass.rot`, vultures | `hunting.zig` | Port, no vultures | Game's (one rule, `Carcass.rot`) |
| Animals | Livestock decisions | `stock.gd`, `livestock.gd` (breeding, herds, mothers, pig defense, night, storms) | `hunting.zig` `Herd` | Own stub | Game's; retire the engine's |
| Animals | Livestock Feeder release | `livestock.gd` | `hunting.zig` `supply`, `building_feed.zig` | Faithful port | Game's rules; the engine's Zig is the starting point when this moves to native |
| Animals | Hatching and release | `research.gd`, `build_tool.gd`, `dinosaur.gd` | `hatch.zig` (life, body and hip tables hand-copied) | Port of traits; own flow (one egg a hatchery, spot fixed at purchase) | Game's flow, tables from one source; pick 14 |
| Animals | Drinking and leaving the water | `dinosaur.gd` `_go_drink`, `water_habitat.gd` | `behavior.zig` | Port, no bad-water memory, straight steps out of the water | Game's |
| Infra | Tick pacing | `sim.gd` | `clock.zig` | Port (integer phase, speeds 1, 2, 4 only) | Both, as host code; the library exports `HZ` and `MAX_TICKS` and a test checks `Sim` agrees |
| Infra | Tick order and day close | `Sim.ORDER`; the day closes first in the tick; day 1 starts at 0.3 so it lasts 336 s | `Simulation.step`; closes last, at `tick % 7200` | Own | Game's; engine systems become functions `Sim` calls from its slots |
| Infra | Entity handles | `rows.zig` ids plus GDScript nodes and `Game.live` | `entities.zig` generational handles over the same rows (its `remove` scans every entity) | Own | Merge: generations into `rows.zig`, one free list; fix the removal scan |
| Infra | Saves | JSON v10 with migrations, slots, export | DPSAVE01 to 03 binary | Own, incompatible | Game's for players; DPSAVE is a developer checkpoint or goes with the merge |
| Infra | Game data | `game.gd` tables | `engine/data/game.json` (generated; `--check` passes today) plus hand-copied constants | Generated | Game is the source; widen the exporter, gate the check |
| Economy | Ledger and categories | `Game.spend/charge/earn`, `LEDGER` checks | `finance.zig`, `economy.zig` (fixed categories, missing five) | Port plus a load-time reconciliation | Game's; port the reconciliation as a test check |
| Economy | Day close: upkeep, payroll, housing | `Game._end_of_day`, `staff.gd` | `economy.zig`, `economy_payroll.zig` | Port, Matt's wages match; ignores unfilled posts and the meat rebate | Game's |
| Economy | Prices and ticket discounts | `game.gd` `type_prices`, `ticket_for` | `prices.zig` | Port | Game's |
| Buildings | Placement checks | `BuildTool.site_problem`, `ParkMap.footprint_*` | `building_site.zig` | Close port; misses destroyed fences awaiting repair and the dome's 30-tile reach | Game's |
| Buildings | Opening, entrances, moves, demolition | `build_tool.gd` | `construction.zig` | Port with different refusals and a paired dome refund | Game's |
| Buildings | Eggs and incubation; dinosaur sales | `research.gd` (two eggs a hatchery, release later, hatchlings and nests sold) | `construction.zig`, `hatch.zig`, `economy.zig` | Own flow, same sale price | Game's |
| Staff | Posts, crews, wages, housing, shift clock | `staff.gd`, `shifts.gd` | `staff_posts.zig`, `economy_payroll.zig` | Faithful port, figures hard-coded a second time; spread keyed to the post | Game's rules (crew sizes and wages from the exporter) |
| Staff | Staff walking | `staff_walker.gd` (AStar2D `staff_graph`, same-region rule within 16 cells, open-ground legs) | `staff_walk.zig` (BFS, nearest within 8, no region check: a door can attach behind a fence) | Own over shared links | Game's rules |
| Staff | Duties, dispatch, handovers, medical | `cleaner/gardener/guard/surveyor.gd`, `staff.gd` `_ranger_jobs` / `_maintenance_jobs`, `medical.gd` | `operations.zig` `request` (no callers; invented `inspect`, no fence repairs) | Own, mostly not built yet | Game's; item-73 should port these |
| Vehicles | Driving, traffic, gates | `drive.gd` (lanes, reversing, docking, `DriveWay` turns, gates) | `vehicle_motion.zig` `Motor` (loops over every entity for traffic) | Own with ported numbers | Game's (`Drive` is the one to move to native) |
| Vehicles | Vehicle and bus routes | `route.zig` `.vehicle` / `.bus` | `bus_map.zig` own Dijkstra | Re-implemented | Game's (`route.zig`) |
| Vehicles | Track centerline | `park_map.gd` `track_point` | `vehicle_motion.zig` `trackPoint` | Exact port | Merge into one native function under `--nativetest` |
| Vehicles | Tour circuit | `park_map.gd` `tour_route` (greedy, ignores fences, can reverse out of a spur) | `tour_route.zig` (depth first, closes a circuit, respects fences, gates, bridges) | Own, better | Pick 8 |
| Vehicles | Bus lines, trip planner, boarding | `bus_lines.gd`, `vehicle.gd`, `seating.gd` | `bus_map.zig`, `bus_driver.zig`, `bus_service.zig` | Port of constants; no learned leg times, no seats or doors; lines kept to one road network | Game's; pick 9 |
| Vehicles | Tour boarding | 6 guests, or 10 s after the first party, whole parties | Leaves 4 s after the first party | Port with differences | Game's |

## Choices for Matt

Numbered so they can be answered by number. Every one changes seeded outcomes, so each lands in its own commit with a new `TICKS` baseline.

**A. Fixes I recommend: bugs or determinism gaps in the shipped game that the engine's version avoids**

1. **A hungry hunter can no longer stop to drink.** `dinosaur.gd:1904` breaks off a hunt to drink only when `thirst > 0.85 and thirst > hunger`. Hunger is capped at 1.0 (`animals.zig:2163`), so a starving hunter never stops to drink, even at thirst 1.0. Drop `and thirst > hunger` (the engine's rule). Whether this has killed animals in play was not measured.
2. **The museum's excitement is lost at the next sighting.** The museum lifts excitement 0.25 above the species cap, then the next glance clamps it back (`visitor.gd:1355`). The engine keeps it: `max(e, min(cap, e + gain))`. One line; guests who visit the museum rate a little higher.
3. **The same island seed gives a different forest every new game.** `main.gd:4021` scatters trees with the global `randf()` on a run seed that is random for a player's park, against principle 5. Use per-cell streams from `rng.zig` (the engine's idea, the game's rules). Every new island's forest changes once.
4. **Guests' choice between equal-length paths can depend on edit history.** Godot's AStar2D breaks ties by insertion order, which incremental edits change, so a continued park and the same park reloaded may diverge (inferred from Godot's code, not measured). Take the engine's fixed tie order when the foot graph moves into native.
5. **Keyed random numbers for decisions moved into Zig.** The engine draws each party's and each animal's numbers from seed, id, tick and purpose, so saves (`Visitor.rng` is not saved) and budget order stop shifting later decisions. Moving any decision into Zig changes its draws anyway, so adopt this at that point.
6. **A guest heading to a moved building goes to its new door.** Today the guest "arrives" at the old cell. The engine looks the door up again on resume.
7. **Raising the map's rim out of the sea.** The engine refuses it, which keeps the sea connected; in the game a player can wall the rim and turn the sea into fresh water. Add the guard.
8. **Tour circuit.** The engine's search drives the loop, respects fences, gates and bridges, and never reverses out of a dead-end spur. Existing tours would change.
9. **Bus lines only within one road network a bus can drive.** The game groups stops by distance alone.

**B. Gameplay changes, Matt's taste (my lean in brackets)**

10. **Chase limit in parks.** `hunts_give_up` is reserve and mission only (`game.gd:1116`), so a park's chase never times out; the engine found one lasting 232 s. Add parks (and exercises) to the rule. [Measure first: count long park chases and thirst deaths in a long showcase run.]
11. **Choose stalls and doors by walking distance** from one search instead of straight-line distance, so guests stop picking a stall across a lake. [Yes]
12. **A stroll never ends on a road crossing.** [Yes, small]
13. **At most 16 path searches a tick for dinosaurs** (principle 2 asks for a limit), which delays some decisions by a tick. [Yes, when the loop moves to Zig]
14. **Stricter hatchling release:** inside an exhibit, the body fits, nobody there, a 1,500-animal ceiling. [No: the game lets the player release anywhere with a warning]
15. **A queue and a capacity at every venue,** so busy stands matter. [No, not now]
16. **Natural rocks, a Smooth terrain tool, a guaranteed lake on new islands.** [No, unless wanted]
17. **A party cut off from every exit waits 15 s for a repair before it is escorted out** (the game exits it at once). [No]

**C. New features, not part of the merge**

18. A credit line ($250,000, 1% a day). The game has no loans. [No, unless wanted]
19. Construction time (1 to 10 s a building). The game builds instantly. [No, unless wanted]

## Before any merge step: test gaps

- **None of the engine's 277 tests run in `tools/test/run_all.sh` or the nightly CI.** Only `engine/run.sh test` and `engine/check.sh` run them, by hand. Add `engine/run.sh test` as a line in the `TESTS` table (about 2 min 45 s cold on 4 cores, almost all of it compiling; 1 s to run).
- **The game-data drift check (`python3 engine/data/export.py --check`) runs only in `engine/resources.sh`.** Put it in the quick tier.
- **Constants copied by hand** into Zig: staff wages, crews, rent and commute (`economy_payroll.zig`, `staff_posts.zig`), the party age mix (`prices.zig`), gate, bollard and rock prices (`economy_land.zig`), lifespans, bodies and hip heights (`hatch.zig`), animal tuning (`population.zig`), `Livestock.FIRST` (`building_feed.zig`). They match today. Extend the exporter so none is copied.
- **No test compares the two sides.** Each merge step needs one: the Zig rule against the GDScript rule it replaces, or `TICKS` unchanged.

## Item-73 (staff and vehicles), being written now

Item-73 (Codex@cloud-6d6f) has added about 3,900 lines in 11 new files since this review started, and it is the one overlap still growing. On `d3b3739c` only buses and safari tours move; staff stand at their posts, work vehicles stay parked, and dispatch has no callers. Steps that would stop the overlap growing, from [6-staff-vehicles.md](zig-overlap/6-staff-vehicles.md):

1. Port named game rules, design none: handovers (`Shifts._run_post`, `_hand_over`), commuters at 1.8 m/s (not 1.6), outings.
2. Replace `operations.request` with the game's jobs (`_ranger_jobs`, `_maintenance_jobs`, drive zones, the medical limits 150, 90 and 180 s). Drop `inspect` and player orders.
3. Port the walkers' duties (Cleaner, Gardener, Guard, Surveyor) or record that they stay at their posts.
4. Route jeeps, trucks and medics with `route.zig`'s `.vehicle` search, not a new Dijkstra. Give staff doors the same-region rule within 16 cells.
5. Freeze `Motor`: no reversing, docking or gate states, since `Drive` is what moves to native. Swap its all-rows traffic scan for a spatial query.
6. Put its own choices (tour circuit, road networks, the per-post spread) to Matt in its handoff, and bring tour boarding to 10 s and whole parties.
7. Move `trackPoint` (and the tour circuit if picked) into `native/src` with a `--nativetest` reference.

## Suggested merge order

Each step keeps `TICKS` unchanged unless a pick above says otherwise.

1. **Gate the tests:** `engine/run.sh test` and `export.py --check` into `run_all.sh`. Widen the exporter.
2. **Delete exact duplicates:** the water mask, `trackPoint`, the hand-copied constants.
3. **Entity generations into `rows.zig`,** one free list, and the removal scan fixed.
4. **Guest decisions** (Matt's "first" with the economy): move the game's `visitor.gd`, `party.gd` and `park_sim.gd` rules into `native/src` step for step, using the engine's `Party`, `quote` and `countExhibits` shapes, with keyed random numbers (pick 5) as one deliberate re-baseline. Then delete the engine's `visitor_*` decision layer.
5. **Animal decisions** the same way: the game's `_decide` / `_act`, `DinoRoutine`, `Predation` and `Stock` rules in the engine's `Plan` row shape.
6. **Economy:** the game's rules, with `LEDGER` plus the engine's reconciliation as the test. It runs once a game day, so it gains no frame time (principle 4); its only payoff is the one-simulation goal, so it can come after the per-tick systems even though it was named first.
7. **Staff and vehicles:** `Drive` and the staff rules into native per `docs/perf/tick-rest.md`; the engine's `Motor` and dispatch retired.
8. **Island generation last:** FastNoiseLite and PCG32 in Zig, bit-exact under `--terraintest`, then erosion's picks, then delete `generation/`.

## Done

- `docs/handoffs/zig-overlap.md` and the six area reports in `docs/handoffs/zig-overlap/` (this commit). No code changed.

## Measured

- Engine tests: `engine/run.sh test` passes 277 of 277 (7 in `native/src/standalone.zig`, 270 in `engine/`), 2 min 44 s from a cold cache on the 4-core cloud container, of which about 1 s is running them.
- `python3 engine/data/export.py --check` passes: `game.json` matches `game.gd` today.
- No head-to-head speed figures. Where the code is shared there is nothing to compare. In the decision layers the engine's copy does less (it lacks most of the game's features), so a timing would compare different work, and the plan is to put the game's rules into Zig in any case. Structural notes are in each report: the engine's `Registry.remove` and `Motor` traffic scan loop over every entity, and its editor copies and settles the whole map on every stroke.

## Choices made

Every "keep" and every bracketed lean above is mine, not yet confirmed by Matt.

## Tests

Read-only review; nothing to rerun beyond `engine/run.sh test` and `python3 engine/data/export.py --check` from the repository root.

## Left

1. Matt's answers to picks 1 to 19.
2. Before pick 10: a long showcase run counting park chases over 60 s and dinosaurs dying of thirst during a hunt.
3. Write the merge items in the backlog from the order above once the picks are in (coordinator).
4. Fold this into `docs/native.md` and `docs/zig-engine.md` once the merge is under way.
