# Overlap 5: infrastructure, economy and construction (engine/ vs the shipped game)

Read-only review of `dev` at `76cb6c79` (2026-12-16). "Game" means what ships: GDScript plus `native/src` built as the GDExtension. "Engine" means `engine/*.zig`. I checked every claim below against the code. `python3 engine/data/export.py --check` (read-only) passes today.

## Summary

| # | Mechanic | Engine copy | Game copy | Port or new design | Keep |
|---|---|---|---|---|---|
| 1 | Tick pacing (clock) | `engine/clock.zig` | `scripts/sim.gd:66-69,460-500` | Port, integer accumulator | Both, as host code. Share HZ and MAX_TICKS |
| 2 | Tick order (scheduler) | `engine/simulation.zig:169-202` | `Sim.ORDER` `sim.gd:74` | Independent | Game's order |
| 3 | Entity handles and free rows | `engine/entities.zig:115-260` | `native/src/rows.zig:40-75` plus GDScript nodes and `Game.live` | New design over the same rows | Merge: generations into `rows.zig` |
| 4 | Worker pool | `native/src/jobs.zig` `Workers` | `jobs.zig` `Pool` | One implementation, two backends | Keep as is |
| 5 | RNG | `native/src/rng.zig` only | `rng.zig` (kernels), `Sim.rng` (GDScript) | Shared | Keep |
| 6 | World lifetime | `world.zig`, `storage.zig`, `owned.zig`, `standalone.zig` | the same files | Shared | Keep |
| 7 | Saves | DPSAVE01/02/03 binary (`save.zig`, `format.zig`) | JSON v10 (`save_system.gd`) | Independent, incompatible | Game's for players |
| 8 | Game data | `engine/data/game.json`, generated | `scripts/game.gd` tables | Generated from the game | Game is the source. Gate the drift check and widen the export |
| 9 | Ledger and categories | `engine/finance.zig`, `economy.zig` | `Game.spend/charge/earn` `game.gd:1446-1471` | Port plus additions | Game's behavior |
| 10 | Day close: upkeep, payroll, housing | `economy.zig:77`, `economy_payroll.zig` | `Game._end_of_day` `game.gd:1520`, `staff.gd:227-357` | Port | Game's |
| 11 | Prices and ticket discounts | `engine/prices.zig` | `game.gd:1013-1023,1179-1220` | Port | Game's |
| 12 | Credit line, 1% a day | `finance.zig:7,142`, `economy.zig:48-60` | none | New | **Matt's pick** |
| 13 | Landscape costs | `engine/economy_land.zig` | per stroke in `build_tool.gd` | Port with different terrain pricing | Game's |
| 14 | Placement validation | `engine/building_site.zig:160-240` | `BuildTool.site_problem` `build_tool.gd:1170`, `ParkMap.footprint_*` `park_map.gd:3113-3192` | Port | Game's. Engine's as a native kernel only if it matches |
| 15 | Opening, entrances, demolition, moves | `engine/construction.zig:42-170` | `build_tool.gd:1060-1100,1253-1300,1427-1500` | Port with different rules | Game's rules |
| 16 | Construction time | `building_records.zig:39-43` | none | New | **Matt's pick** |
| 17 | Eggs and incubation | `construction.zig:155`, `building_records.zig:45` | `research.gd:19,124-131,476-501` | Independent | Game's |
| 18 | Dinosaur sale price | `economy.zig:152-166` | `Game.sale_price` `game.gd:91`, `research.gd:525-572` | Port of the price, narrower rule | Game's |

---

## (a) Infrastructure

### 1. Tick pacing (`engine/clock.zig` vs `scripts/sim.gd`)

- **Engine:** HZ 15, MAX_TICKS 8 (`clock.zig:5-7`). It accumulates integer billionths of a tick. `frame()` (`clock.zig:47-55`) drops whole ticks above 8 and keeps the fraction. Speed must be 1, 2 or 4 (`checkSpeed`, `:24`). Pause is a flag that keeps the phase.
- **Game:** `TICK := 1/15` and `MAX_TICKS := 8` (`sim.gd:66,69`). A float accumulator (`:471`) drops the backlog but keeps `fmod(_acc, TICK)` (`:475`). The game also has what the engine lacks: any float speed (`--speed=N`), the mission speed lock (`game.gd:1406`), the sleep speed, `Game.hold` and `Sim.hold`, the locked `--ticks`/`--deterministic` mode, settle and spread, and cost measurement.
- **Differences:** Within the supported speeds the semantics match: at most 8 ticks a frame, and both pause and the backlog drop keep the fraction. The engine is exact at any frame rate. The game is exact only in locked mode, and that is how its tests run.
- **Tests:** Engine: `clock_test.zig`, `check.sh` `pace`. Game: `tickrates`, `tickreserve`, `tickrest`, `tickguests`.
- **Keep:** Pacing is host code, like the two jobs backends. Keep `sim.gd` for Godot and `clock.zig` for the CLI and viewer. Have the library export HZ and MAX_TICKS, with a `--nativetest` check that Sim agrees. Adopting integer phase in Sim is optional, and players would not see it.

### 2. Tick order

- **Engine:** `Simulation.step` (`simulation.zig:169-202`) is hard-coded. It flushes commands, then runs guests, animals, sync, construction, and `books.advance` (day close) last.
- **Game:** The day closes in the `clock` slot, which runs first (`Sim.ORDER`, `sim.gd:74`; `Game.sim_tick`, `game.gd:1331`). It is followed by guests, parties and arrivals, animals, then staff, vehicles, research and the rest.
- **Day boundaries differ:**
  - The game starts at `day_time = 0.3` (`game.gd:919`), so day 1 closes after 336 s. Its float clock adds `dt/DAY_LENGTH` and has reserve nights.
  - The engine closes at `tick % 7200 == 0` (`economy.zig:180`), so day 1 lasts the full 480 s.
- **Keep:** The game's. When engine/ merges, its systems should be functions that Sim calls from its slots, not a second step order.

### 3. Entity handles and lifetimes

- **Game:** Guests and animals are rows in `rows.zig`. `Table.add` takes the lowest free id (`rows.zig:40-65`) and `remove` frees it (`:67`). There are no generations. Lifetime belongs to GDScript nodes: `Game.live(x)`, `is_instance_valid`. Staff and vehicles are nodes only.
- **Engine:** `Registry` (`entities.zig:148-260`) adds generational handles over the same row indices for guest, dinosaur, staff and vehicle kinds. A second ascending free list in `Pool` (`:115-146`) copies the "lowest free row" rule. It also has typed links (leader, standby, vehicle, target), link detaching on removal, `Role` mirroring `park_entities.gd`, and traffic records.
- **New design.** `remove` (`:199-215`) scans every slot of every pool to detach links. That is O(all entities) per removal. When gates close on thousands of guests, it costs about 10^8 steps.
- **Saves:** ENT1 is engine-only. Game saves hold per-entity dicts and rebuild rows on load.
- **Keep:** Merge. Put the generation counter in `rows.zig` `Table`, so there is one free list. Keep the engine's `Handle` encoding and link checks as the native layer staff and vehicles use once they become rows (item-73). Fix the detach scan with back-links or a per-kind link index. The game has no behavior here to preserve.

### 4. Worker pool (`native/src/jobs.zig`)

I confirmed one implementation with two backends.
- **Shared:** `CHUNK` = 256, `Slot` (`:135`) with the chunk counter and boundaries, the body rules, and in-order merging by the caller.
- **Backends:** Godot wakes `WorkerThreadPool` helpers (`Pool`, `:308`). The caller does not wait for helpers to wake. Standalone runs persistent `std.Thread` workers (`Workers`, `:259`; `start`, `:246`). Each worker gets a pre-reserved first chunk, and the caller waits for every helper (`dispatch`, `:289`).
- **Godot path after 861381a2:** Only one thing changed. `in_job` is now also set while a job runs serially. A nested `each` inside a one-chunk job would now run in order. No kernel nests `each` (I grepped all 11 call sites), so results are unchanged.
- **Tests:** Godot: `threadguests`, `threadreserve`, `jobtest`, `nativetest`. Standalone: three tests in `jobs.zig` and `check.sh` at 1, 4 and 8 threads. Neither CI nor `run_all.sh` runs those.
- **Keep:** As is. Add `zig build test` for `native/src/standalone.zig` to CI.

### 5. RNG

- **Engine:** Every simulation draw goes through `rng.at` or `world.random`:
  - `behavior.zig:97`, `hunting.zig:234,359`
  - `visitor_*.zig`, `guest_routes.zig:67`, `hatch.zig:112`
  - `generation/forest.zig:14`
  
  The one exception is the island generator's own `mix64` (`generation/terrain.zig:7`), which belongs to another agent.
- **Game:** Kernels use `rng.zig`. GDScript systems use Godot PCG streams (`Sim.rng`, `sim.gd:292`).
- **Effect on ports:** Moving any GDScript decision into Zig draws different numbers. The `TICKS` checksum will change once per port, by design, and must be accepted as a new baseline.
- **Keep:** `rng.zig`.

### 6. World lifetime

`world.zig`, `storage.zig`, `owned.zig` and `standalone.zig` are already one implementation. `storage.host` picks Godot packed arrays when the root declares `park_host` (`main.zig`) and otherwise uses `owned.zig`. The engine's `loadMap` (`simulation.zig:43`) uses the same `world.get()` singleton.
- **Keep.**

### 7. Saves

- **Game:** JSON, `SaveSystem.VERSION = 10` (`save_system.gd:14`), migrations from v2 up, slots, export and import, and browser and desktop parity. Writes go through a tmp file plus rename (`:181-196`).
- **Engine:** Binary DPSAVE01, 02 and 03 (`format.zig:9-12`, `save.zig:28-63`). Sections are MAP1, CLK1, SCN1, ENT1, GST1, DIN1, then CMD1, CAT1, BLD1, FIN1 and VIS1, with a SHA-256 trailer. Writes are atomic and never replace an existing file (`save.zig:69`).
- **Compatibility:** Neither side reads the other's files. Game-to-engine conversion runs only through the Godot capture tool (`tools/engine-experiment/capture_park.gd`, DPARK002).
- **Tests:** Game: `savetest`, `stagedsave`, `migratetest`, `slottest`. Engine: `save_test.zig`, `check.sh`.
- **Keep:** The game's JSON for players. DPSAVE stays a developer checkpoint format, or goes when engine/ merges. Native state that becomes authoritative gets serialized into the JSON, the way `terrain` already is as base64.

### 8. Game data (`engine/data/game.json`)

- **How it is made:** `export.py` parses constants out of `game.gd`:
  - Tables: SPECIES, BUILDINGS, DIG_SITES, PALEO, TECH, OBJECTIVES, RULES.
  - 43 settings.
  
  It is in step today (`--check` exits 0).
- **Gap 1:** The only gate is `engine/resources.sh:26`, plus `test_export.py`. Neither `run_all.sh` nor CI runs them, so an edit to `game.gd` can silently leave the JSON stale.
- **Gap 2:** The engine hand-copies constants the exporter does not reach:

  | Engine location | Copied from |
  |---|---|
  | `economy_payroll.zig:10-12,37-55` | Staff `LODGE_RENT`, `STAFF_PER_ROOM`, `COMMUTE_COST`, `CREW` and `WALKERS` sizes, `WAGES` |
  | `prices.zig:121-127` | `Party.KINDS` age weights (696/1500/279 of 2475, which match today) |
  | `economy_land.zig:13-18` | `Bollards.COST`, `Rocks.COST`, `Gates.COST` and `COST_HIGH` |
  | `hatch.zig:22-38` | `Wildlife.ECO` lifespans, `DinoModel.BODY` |
  | `population.zig:23-80` | Stock, livestock and dinosaur tuning |
  | `building_feed.zig:15` | `Livestock.FIRST` |

- **Keep:** `game.gd` stays the source. Add `export.py --check` to the quick tier. Extend the exporter to the constants above so no Zig copies them.

### Commands, events, resources and packs: no overlap

- **Commands and events:** The command queue (`command_queue.zig`), dispatcher (`command.zig`) and event ring (`events.zig`) have no counterpart in the game. The game applies player actions at once from input handlers and posts text with `Game.post`.
- **Resources and packs:** DPASSET1 (`pack.zig`, `resources.zig`) and Godot's `.pck`/`res://` share no logic.

---

## (b) Economy

### 9. Ledger and categories

- **Game:**
  - `spend` refuses when `amount > money`. `charge` may go into debt. `earn` (`game.gd:1446-1471`).
  - Categories are free-form strings, including Research, Theft, Rewards, Medical and Grants, which the engine lacks. "Dinosaurs" and "Dinosaur sales" are `incubation` and `sales` there.
  - Operating profit uses `INCOME_CATEGORIES` and `RUNNING_CATEGORIES` (`:821-823`).
  - `finance_today` and `finance_yesterday`, plus a 60-day `history` with rating, guests, profit, money and fee.
  - Checked by `LEDGER PASS` in `simtest` and `scratch` (`main.gd:3559,5036`).
- **Engine:**
  - A fixed enum of 20 categories (`finance.zig:12-33`). It drops Research, Theft, Rewards, Medical and Grants, and adds interest, borrowed and repaid.
  - Lifetime totals, a 60-day history without rating, and cash and principal recomputed and reconciled backward on load (`History.validate`, `finance.zig:190-208`; `Economy.restore`, `economy.zig:107-125`).
- **Port.** The income and running sets match the game's exactly, and the egg category ("Dinosaurs" vs `incubation`) is left out of operating profit in both.
- **Keep:** The game's. The engine's lifetime reconciliation is the stronger invariant. Port it as a test check that extends LEDGER, not as runtime code. Per `principles.md` §4, a once-a-day system has no frame-time reason to be in Zig.

### 10. Day close: upkeep, payroll, housing

Each figure below matches on both sides. The engine test at `economy_payroll.zig:165-180` confirms the wages.
- Dino upkeep $240 per dinosaur.
- Second entrance upkeep $2,000.
- Building salaries for non-crew buildings.
- Crew sizes ranger 2, maintenance 2, tour 1, bus 2, cleaning 2, landscaping 2, guest services 2, security 3, hq 1, lab 1 (one per park).
- Wages: Dave $500, Paula $300, rangers $200, mechanics $150, tour and bus drivers $120, guest services $100, cleaners and landscapers $80, security $120.
- Lodges first at $20 a day, then 2 staff to a free hotel room, then $150 commute.

The engine (`economy.zig:77-92`, `economy_payroll.zig:81-128`) differs from the game (`game.gd:1520-1574`, `staff.gd:227-357`) in four ways:
- **Unfilled posts:** The engine ignores them. `projected()` calls `estimate`, so every post is always filled. The game charges `employed = capacity - unfilled` (`staff.gd:245-250`).
- **Meat rebate:** The engine has no `kitchen_rebate` (`game.gd:1500`), the $100 per goat or pig shot.
- **Rounding:** Wages round `(s + size/2)/size` in the engine and `roundi(s/size)` in the game. The results are the same for current data. Upkeep for buildings still under construction is not charged, which matters only with item 16 below.
- **Second entrance:** The engine picks it by order in its table. The game picks it by `entrance2_cell`.

Shared parts of the port are lodges filled in build order, hotel rooms limited to unbooked rooms, and a stand-alone commute charge.

- **Keep:** The game's, for its once-a-day timing, `unfilled` posts and the rebate.

### 11. Prices and ticket discounts

- **Ports that match:** `ticket = round(fee × share)` matches `Game.ticket_for`. The mean ticket weights match `Party.age_share`. The fee cap of 1,000, the $5 step and the 4× fair price cap mirror the HUD clamps (`hud.gd:123-124,1979`).
- **Differences:**
  - The engine allows only the listed `CONCESSION_SHARES`. The game's `set_concession` clamps to [0, 1].
  - The engine keeps a row even at the fair price.
  - The engine refuses a whole-shop key. The game moves that value onto the shop's items (`ShopItems.migrate`, `game.gd:1208-1220`).
- **Keep:** The game's.

### 12. Credit line: **Matt's pick**

`borrow` and `repay` commands, a $250,000 ceiling, 1% a day rounded up (`finance.zig:7,142-145`; `economy.zig:52-58`). The game has no loans (a grep for loan, credit and interest finds nothing). This is a new feature, not a merge.

### 13. Landscape costs

- **Same rates:** Path $15, track $30, road $25, footbridge $120, fence $60, a high fence at 3×, the $120 upgrade, gates $400 and $1,200, bollard $150, rock $20, trees $25 and $150.
- **Terrain differs:** The engine charges `cost_terrain` once per changed vertex in the final draft (`economy_land.zig:91`). The game charges per brush dab, `max(2, round(10·r²/R²))` (`build_tool.gd:364-366`). The amounts differ for any stroke.
- **Keep:** The game's prices.

---

## (c) Buildings and construction

### 14. Placement validation

`building_site.zig:1-3` says it ports `Building.front_cell` and `BuildTool.site_problem`.

- **Matching rules:**
  - Clear, dry footprint.
  - Height spread under 2.5.
  - No fence between cells inside the footprint.
  - Path or road access on the front, with `any_side`, bus stop and `walks` exceptions.
  - The entrance front cell and the 10-cell entrance gap (`building_world.zig:59-60`).
  - The site is leveled to its mean height. The game does the same in `level_site`.
- **Engine additions:** The perimeter fence and gate check (`FenceAcrossPath`), and `TerrainLocked`.
- **Gaps:**
  - Fences: the engine tests `hp > 0`. The game's `has_fence` also counts destroyed sections awaiting repair (`park_map.gd:1811`).
  - The engine has no `DOME_REACH` of 30 tiles between a dome and its door (`build_tool.gd:29`).
  - The engine does not warn when a garage driveway is blocked.
- **Tests:** Game: `relocatetest`, `entrancetest`, `garagetest`, `starttest`. Engine: `building_site.zig` tests and `construction.sh`.
- **Keep:** The game's rules. If placement becomes a native kernel later, start from `building_site.zig`, but only after it matches `site_problem` cell for cell.

### 15. Opening, entrances, moves, demolition

| Rule | Game | Engine |
|---|---|---|
| Open needs HQ plus a living dinosaur in an exhibit | `opening_problem`, `build_tool.gd:1427` | `canOpen`, `construction.zig:42` (port) |
| Reopening after closing | No check, only `plot.shut()` (`game.gd:1581`) | Re-checks HQ and dinosaur (`:145`) |
| Second entrance $200,000, first free, move $1,000 | `build_tool.gd:1488-1489` | `economy.zig:128-143` (port) |
| Building move 25%, at least $250, rounded to $50 | `build_tool.gd:1253` | `economy.zig:138` (same formula) |
| Demolition refund | Building's `cost/2` only (`:1080`). The dome and its door go one at a time | `cost/2` plus the paired building's `cost/2`, removed together (`:145`) |
| Demolishing an entrance | Never (`:1076`) | Allowed, unless it is the last and guests are inside |
| Demolishing the HQ | Allowed | Refused while an entrance exists |
| Moving or demolishing a building in use | Kicks the player out. Refuses when the balloon is up | Refuses if guests are inside, or a hatchery holds an egg |

- **Keep:** The game's rules. The engine's extra refusals are design choices to offer Matt if wanted.

### 16. Construction time: **Matt's pick**

The engine has 1 to 10 s of assembly by footprint area (`building_records.zig:39-43`). Buildings do not work and pay no upkeep until done, and the first gate opens when it completes. The game builds instantly.

### 17. Eggs and incubation

- **Game:** An egg pool of 2 per hatchery (`research.gd:19`). The pool is not tied to a building. Genome and embryology gating apply (`:476-489`). The $ "Dinosaurs" category. A float countdown of 30 s (`:124-131`). The hatchling then waits, and the player releases it on any dry cell, with a "loose" warning outside a fence (`build_tool.gd:1742-1760`).
- **Engine:** One egg per hatchery building (`construction.zig:155-170`). The release cell is chosen when the egg is bought, with exhibit, occupancy and density checks (`hatch.zig:84-104`). `ceil(30×15)` = 450 ticks. It refunds the egg if spawning fails, and every species has a full genome.
- **Independent design.** Neither side reads the other's eggs. Game: `--research`, `paleotest`. Engine: `hatch.zig` tests and `construction.sh`.
- **Keep:** The game's.

### 18. Dinosaur sale

- **Same price:** `round(cost × 0.1)` on both sides.
- **The engine allows less:**
  - It sells only grown animals standing in an exhibit.
  - It identifies the species by model plus scale and fails when that is ambiguous (`economy.zig:152-166`).
  - The game also sells waiting hatchlings and nests (`research.gd:525-572`).
- **Keep:** The game's.

---

## (d) item-73 (staff and vehicles, being built now)

> Written at `76cb6c79`, before item-73's first engine files landed. The staff and vehicle files on `d3b3739c` are compared in [6-staff-vehicles.md](6-staff-vehicles.md).

No `engine/{staff,vehicle,operation,traffic,dispatch,transport,tour,bus}*.zig` exists on dev yet.

**Engine code already touching staff and vehicles:**
- `entities.zig:9-31`: staff and vehicle kinds, `Role` mirroring `park_entities.gd`, `writeTraffic` for `ParkSim._traffic`.
- `population.zig:211-330`: a port of `Vehicle.dismiss` drop-off and `unload`.
- `economy_payroll.zig`: the unused `estimateWith(unfilled)`.
- `finance.zig`: `staff_work`.
- `edit_transport.zig`: roads, tracks and stops.
- `visitor_*`: safari and balloon trips on timers.
- `visitor_records`: litter.
- `tools/engine-experiment/park_entities.gd`.

**Game files it will overlap:**

| Area | Game files |
|---|---|
| Staff core | `scripts/staff.gd` (1,076 lines: crews, `unfilled`, payroll, housing, buses), `shifts.gd` (510), `entities/commuter.gd` |
| Staff on foot | `entities/staff_walker.gd`, `cleaner.gd`, `gardener.gd`, `guard.gd`, `surveyor.gd`, `park_manager.gd`, `employee.gd` |
| Job effects and prices | `entities/jobs.gd` (shared mechanics item 12) |
| Security and medical | `security.gd`, `entities/security_cart.gd`, `medical.gd`, `entities/medic.gd`, `helicopter.gd`, `rotorcraft.gd`, `evac_flight.gd` |
| Vehicles and passengers | `entities/vehicle.gd` (2,021), `drive.gd` (2,545), `garage.gd`, `wheel_set.gd`, `seating.gd`, `balloon.gd` |
| Buses and tours | `bus_lines.gd` (749: depots, stops, the shared trip planner), `world/tracks.gd`, `world/gates.gd` |
| Grounds and traffic | `world/grounds.gd`, the `park_sim.gd` traffic |
| Native code to reuse, not copy | `native/src/body_route.zig` (vehicle body sweeps), `route.zig` vehicle weights, `map_kernel.zig`, `upkeep.zig` (litter and grass grids) |

**Game tests that cover these:** `stafftest`, `shifttest`, `staffbustest`, `buslinetest`, `bustest`, `busfencetest`, `garagetest`, `vehiclebody`, `drivetest`, `medtest`, `securitytest`, `cleantest`, `lodgetest`, `seattest`, `jobtest`, `movetest*`, `tickrest`.

**Recommendation before more is written:** item-73 should reuse `jobs.gd`'s effects and prices, the native route, body route and upkeep kernels, and `Staff.unfilled`. It should not design new controllers.

## Native commits since 2026-12-15 that touch jobs, rows, rng, world, storage, owned, standalone or main

| Commit | What | Could change the shipped game? |
|---|---|---|
| 91cab819 (item-56) | adds `storage.zig` and `owned.zig`. `main.zig` declares `park_host` | No: import aliasing only |
| 0bfb64dc | `rows.zig`, `jobs.zig` and others import `storage.host`. Standalone-only comptime branches in `each`, `quiet`, `halt` | No |
| 11925d9c | `guestViewPosition` reached through `@import("root")`, re-exported in `main.zig` | No: same function |
| c4636d6b | `defaultDino()` factored out of `dinoAdd`. Standalone exports | No: same values, and the row is already wiped |
| 861381a2 (item-63) | the Zig `Workers` backend. Godot path reordered | No: `in_job` now set during serial runs, and no kernel nests `each` |
| 3b189ff2 | exports `ground` in `standalone.zig`. `ground.zig` import alias | No |
| 8f31af78 | native pose kernel added to `main.zig` (Codex@mjapc, animation, not items 56-73) | Yes, by design: drawn poses |

Each handoff reports the same `TICKS 4000` and 2,000-tick `--rowsum` lines before and after. Outside my file list, `ba1aa664` (`animals.zig` livestock defaults) and `abcfa5e5` (`route.zig` allocator) also came from engine work. The animals and routes reviewers should cover them.

## Only one side has

- **Engine only:**
  - Command queue and replay, and the event ring.
  - DPASSET1 packs.
  - The catalog validator (`catalog.zig`).
  - The credit line, construction time and pair-linked dome and door (items 12, 15 and 16 above).
- **Game only:**
  - Arbitrary speeds, holds, settle and spread, and cost measurement (item 1).
  - Hiring and lay-offs, and the meat rebate (item 10).
  - Rating in the daily history, and save migrations.
  - Research gating of eggs, and sales of hatchlings and nests (items 17 and 18).
  - The no-money modes (`Game.has(&"money")`). The engine's `Data.has` exists but no simulation code uses it.
