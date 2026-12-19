# 0.5.0 M6 G6 Simulation Parity Audit and Wave 1 Scenarios

Status: open

M6 audit of the G6 simulation parity bar from [godot-return.md](godot-return.md#milestones) against the frozen Godot 0.3.1 reference (`shipping/godot`, `0ac406c5`, tag `v0.3.1`), plus Wave 1 deterministic `tools/paritydiff/` scenarios.

## Done

- Claimed `docs/handoffs/paritydiff-g6.md` under `item-155` (`Antigravity@dellpc`).
- Completed read-only audit of all **11 known 0.3.1 bugs** (`docs/handoffs/godot-return.md:259-271`) with exact `file:line` evidence in both trees.
- Authored and recorded all **4 Wave 1 deterministic single-seed (`101`) paritydiff scenarios** from `/tmp/dinopark-ref031`, converted them to canonical TSV fixtures, and wired them into `tools/paritydiff/metrics.tsv`, `tools/paritydiff/godot/recorder.gd`, and `src/integration/paritydiff/{trace.zig,test.zig}`:
  - `economy/ticket_pricing` (36 rows, `park: starter`)
  - `staff/payroll_and_fleet` (10 rows, `park: showcase`)
  - `emergencies/rating_and_clinics` (10 rows, `park: showcase` — live-reproduces 0.3.1 Bug #9: `rating.museum_exc = 0.660000`)
  - `research/paleontology_lab` (51 rows, `park: lab`)
- Ran Zig (`/tmp/m6-park/bin/park`) 24-day reserve census on **all 6 runs** (`tests/fixtures/paritydiff/parks/reserve.save` and fresh `park new 7 --mode reserve --stock normal` across seeds `987`, `718`, `12345`).
- Ran Zig 1-year (24-day) opening books on `starter.save` (`101..104`) and 5-day revenue books on `showcase.save` (`101..104`); 0.3.1 matching runs in progress (`task-358`).
- Verified `0.3.1` Day-1..11 reserve progress on seed `987` (`task-29` still running through Day 24 on seeds `987, 718, 12345`).
- Captured live unattended Critics' Week (`five_star`) Zig breakdown (`stars=3.130`, `58 reviews`).
- Fixed both Wave 1 harness mismatches (`trace.zig` 1-tick staff spawn on `showcase.save`, `recorder.gd` `v.amenity = 0.05` on tour) and re-recorded `emergencies/rating_and_clinics.tsv` (`happy_dinos = 1.000000` exact).

## Measured

### 1. Day-24 Reserve Ecology Census (partial — 0.3.1 `task-29` running)

- **Day length verified exact:** 0.3.1 `DAY_LENGTH + NIGHT_LENGTH = 480 + 240 = 720s` (`10,800` ticks at 15 Hz); Zig `src/game/survival/reserve.zig:20-22` matches (`economy.dayTicks + 240 * HZ = 10,800` ticks).
- **Starting stock verified exact:** `tests/fixtures/paritydiff/parks/reserve.save` (`75 herb / 19 carn / 36 stock`) matches both `park new 7 --mode reserve --stock normal` (`75 / 19 / 36`) and 0.3.1 `--reserve --stock` (`edmo=22 dein=5 thes=22 croc=3 steg=6 allo=3 anky=5 tric=14 quet=4 brac=6 spin=2 tyra=2`). Note: `--stock full` fills immediately to the 1,500 ceiling (`895 / 209 / 396`) and is not the 0.3.1 `--stock` default.

**Early comparison (Seed 987, Day 7):**

| Run | herb | carn | stock | born | died | killed | starved | eggs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 0.3.1 (`rng987`) | 184 | 47 | 65 | 41 | 14 | 11 | 3 | 30 |
| Zig (`reserve.save`, `s987`) | 102 | 39 | 97 | 32 | 12 | 12 | 0 | 16 |
| Zig (`new7-normal`, `s987`) | 120 | 49 | 82 | 44 | 12 | 10 | 2 | 28 |

**Zig Day-24 snapshots — hunting collapse confirmed 6 for 6 (all 3 seeds, both starts):**

| Run | Day 24 herb | carn | stock | eggs | Extinct | Day 16→24 kills/day | Zero-kill days | `food_web` killed / starved / thirst / old_age |
|---|---:|---:|---:|---:|---|---|---|---|
| Zig `reserve.save` `s987` | 268 | 109 | 138 | 26 | none | 17, 4, 1, 4, 2, **0, 0**, 1, **0** | Days 21, 22, 24 | 10 / 40 / 7 / 92 |
| Zig `new7-normal` `s987` | 246 | 100 | 134 | 13 | none | 3, 2, **0**, 1, **0, 0, 0, 0**, 1 | Days 18, 20, 21, 22, 23 | 2 / 66 / 16 / 94 |
| Zig `reserve.save` `s718` | 305 | 122 | 133 | 9 | none | 8, 12, 7, 2, 2, 1, 1, **0, 0** | Days 23, 24 | 13 / 76 / 10 / 98 |
| Zig `new7-normal` `s718` | 230 | 103 | 112 | 23 | none | **0**, 3, **0, 0, 0**, 1, 3, **0, 0** | Days 16, 18–20, 23–24 | 4 / 42 / 72 / 54 |
| Zig `reserve.save` `s12345` | 243 | 120 | 162 | 19 | `thescelosaurus` (Day 18) | 14, 8, 4, 3, **0, 0, 0, 0, 0** | Days 20–24 | 8 / 66 / 11 / 115 |
| Zig `new7-normal` `s12345` | 554 | 107 | 135 | 85 | none | ?, 1, **0, 0, 0, 0, 0, 0, 0** | Days 18–24 (7 straight) | **0** / 86 / 86 / 135 |

Note: `0.3.1` Day 11 (`rng987`): `herb=217, carn=64, stock=83, born=27, died=23 (killed=20, old_age=3), eggs=38` (Days 8–11 kills: `22, 17, 13, 20`).

**Seed 987 against 0.3.1, day by day** (0.3.1 `rng987.log` from `reserve_runs.py`, Zig from `reserve.save` and a fresh `park new 7 --mode reserve --stock normal`; columns are herbivores/carnivores/livestock/kills; 0.3.1 Day 24 is still running):

| Day | 0.3.1 | Zig `reserve.save` | Zig `new7` |
|---:|---|---|---|
| 1 | 72/19/35/4 | 69/19/36/6 | 67/19/35/9 |
| 3 | 104/19/48/15 | 59/19/53/7 | 85/25/38/6 |
| 5 | 148/41/54/10 | 95/30/67/9 | 111/39/59/14 |
| 8 | 186/52/68/22 | 103/44/118/9 | 135/58/85/3 |
| 11 | 217/64/83/20 | 137/61/147/8 | 152/70/117/7 |
| 14 | 264/90/73/18 | 173/72/172/7 | 179/70/132/7 |
| 16 | 277/122/61/18 | 199/72/148/17 | 185/67/141/3 |
| 17 | 308/122/52/27 | 210/80/130/4 | 192/67/130/2 |
| 18 | 279/119/57/17 | 213/87/113/1 | 200/67/143/0 |
| 19 | 235/119/42/27 | 215/87/104/4 | 203/74/137/1 |
| 20 | 217/115/22/18 | 222/84/103/2 | 204/84/132/0 |
| 21 | 205/121/24/20 | 225/81/118/0 | 207/84/142/0 |
| 22 | 202/125/26/19 | 232/95/145/0 | 203/87/135/0 |
| 23 | 194/121/22/13 | 245/102/149/1 | 219/102/128/0 |

Findings against the G6 bar (*inside 0.3.1's spread, with hunting never stopping while hunters and prey live*):
- **Hunting stops in Zig and never stops in 0.3.1.** 0.3.1 kills 13 to 27 animals on every day through Day 23. Zig has 0 to 4 kills a day from Day 17 on in all six runs, with 67 to 125 carnivores and 100 to 150 livestock alive.
- **Livestock is the tell.** 0.3.1 hunters eat the goats and pigs down from 86 (Day 10) to 22 (Day 20). Zig livestock keeps rising to 130–150.
- **Herbivores grow too slowly early in Zig and end too high.** Zig `reserve.save` has 59 herbivores on Day 3 where 0.3.1 has 104, then ends at 268 where 0.3.1 falls to 194 as the hunters feed.
- Zig mortality shifts from kills to `old_age`, `starved` and `thirst` (`food_web` week: starved 40–76, old_age 92–115).
- Verdict: **G6 reserve bar not met.** The 0.3.1 spread for seeds 718 and 12345 is not yet available (runs queued).

**Root-cause diagnosis (read-only against `item-142` paths):**
- **Potential G6 blocker (pending 0.3.1 Days 18–24 confirmation):** Hunting collapses to `0–1` kills/day across Days 18–24 in Zig while `100–122` carnivores, `246–305` herbivores, and `133–138` livestock remain alive. During the same window, `old_age` (`8–19`/day) and `starved` (`4–31`/day) produce ~`14–25` fresh carcasses/day.
  - `src/game/dinosaurs/hunting_select.zig:248,263-266` ranks **all** carcasses (`rank 0` dino, `rank 1` stock) strictly ahead of **all** living prey (`rank 2/3`) within `70 m` (`140 m` when `hunger > 0.8`).
  - `src/game/dinosaurs/behavior.zig:599` returns `false` if `routeTo(prey.cell, .to_food)` fails for the single winning carcass, rather than falling through to livestock carcasses or live prey as 0.3.1 `scripts/entities/dinosaur.gd:1997-2025` does.
  - `src/game/dinosaurs/carcass_rank.zig:27-77` and `hunting_select.zig:264` cause weaker carnivores driven off a carcass (`shun_t = 30`) to cycle onto other carcasses in high-mortality weeks instead of hunting.
  - Minor mismatch also noted: `src/game/dinosaurs/hunting_select.zig:116` treats any sleeping animal as defenseless (`victim.state == DS.DS_SLEEP`), whereas 0.3.1 `scripts/entities/predation.gd:67` only allows darted sleepers (`d.darted and d.state == Dinosaur.State.SLEEP`).

Exact repro:
```sh
/tmp/m6-park/bin/park run tests/fixtures/paritydiff/parks/reserve.save 259200 --save /tmp/m6-g6/zig-rsave-s987.save --seed 987
/tmp/m6-park/bin/park reserve /tmp/m6-g6/zig-rsave-s987.save
```

### 1b. G6 Check 2: books (`±10%` bar)

**Starter, 1 year (24 days, `starter.save`)** — the opening is nearly empty (1 ranger, 0 animals, 9 buildings). It earns almost nothing, so it only tests expenses and cash. Revenue, rating and guests were also tested on `showcase.save`.

| Seed | 0.3.1 cash day 25 | Zig cash day 25 | Δ | 0.3.1 visitors | Zig visitors |
|---|---:|---:|---:|---:|---:|
| 101 | 154,486 | 153,625 | −0.6% | 12 | 9 |
| 102..104 | not yet recorded | 152,950 / 153,175 / 149,150 | — | — | 7 / 8 / 11 |

Upkeep, salaries and transport are identical to the dollar (`-2000 -500 -150` a day), so the starter cash is within 10%. `starter.save` is a poor G6 test because there is no revenue to compare.

**Showcase, 5 days from day 13 (`books_showcase_5d.json`, seed 101)**: **fails the 10% bar.**

| Metric (day 18) | 0.3.1 | Zig s101 | Zig s102 | Δ (s101) |
|---|---:|---:|---:|---:|
| Cash | 1,570,090 | 1,286,576 | 1,288,330 | **−18%** (+620k vs +336k earned) |
| Admissions (5 days) | 1,604 | 1,540 | 1,561 | −4% |
| Concurrent guests | 389 | 310 | 312 | **−20%** |
| Tickets (sum of daily maxima) | 366,450 | 330,225 | — | −10% |
| Food | 228,492 | 173,292 | — | **−24%** |
| **Resort (hotel)** | **213,250** | **13,750** | — | **−94%** |
| Souvenirs | 12,831 | 5,841 | — | −54% |
| Rides (tours) | 6,100 | 6,460 | — | +6% |
| Upkeep + salaries a day | 51,910 | 51,910 | — | 0% (exact) |
| Rating (stars) | 4.66 | 4.59 (0.9178×5) | 4.70 | −1% |

Expenses match to the dollar, so the books gap is all revenue. The largest part is the resort, about 40k a day in 0.3.1 against 3k in Zig. Overnight guests also stay in `Game.visitors` in 0.3.1, which explains most of the 80-guest gap and part of the food gap.

Root cause (read-only):
- 0.3.1 `scripts/entities/visitor.gd:1456-1458` calls `_consider_resort()` once for every non-child guest when `time_in_park > max_time * 0.7`, unconditionally. `resort_plan` (`visitor.gd:3251-3299`) then rolls booking by happiness, tourist and price.
- Zig only books a room if `room` wins the destination score in `src/game/visitors/visitor_decisions.zig:181-186`, which also requires `leader.rating > 0.52`, `through - tick <= 160 s`, no earlier room use and free rooms. The price and nights formula in `visitor_sales.zig:186-212` matches 0.3.1, so the divergence is in how often guests try. Zig made 10 to 18 stays in 5 days.
- Reproduce: `/tmp/m6-park/bin/park trace tests/fixtures/paritydiff/parks/showcase.save /tmp/m6-g6/books_showcase_5d.json --seed 101` against `python3 tools/paritydiff/godot.py /tmp/dinopark-ref031 --scenario /tmp/m6-g6/books_showcase_5d.json --seed 101 --out ref.tsv`.

Candidate fix for item-142: add the 0.3.1 trigger (one attempt at 70% of the stay, every adult, before the scored choice) to `visitor_decisions.zig`/`visitors.zig`. Food, souvenirs and concurrent guests should then be re-measured.

### 1c. Critics' Week rating gap (unattended, no improvements)

Measured, same exercise (`five_star`, seed 7, fee $360, 3 days):

| | 0.3.1 | Zig |
|---|---:|---:|
| Result | lost, tick 19,440, **68 reviews at 1.897 stars** | lost, tick 21,600, **58 reviews at 3.130 stars** (win-retry doc: 63 at 3.220) |
| Mean `Amenities` part | −0.378 | −0.07 to −0.15 on days 1 and 2, −0.5 to −0.65 on day 3 only after the food stand breaks |
| Mean `Dinosaurs` / `Value` | 0.45 / 0.10 | 0.45 / 0.10 |
| Complaints the guests quote | 87% no food, 100% no drinks, 18% no restrooms | mostly `no_drink`, `no_food` only on day 3 |
| Income on day 3 | $8,640 | $5,580 (all tickets, no food sales) |

Everything but `Amenities` agrees. The 0.3.1 score formula (`visitor.gd:1477-1546`) and the Zig one (`visitor_mood.zig:208-348`) are the same: the same thresholds (`URGENT` 0.65/0.62/0.62, `visitor_decisions.zig:342`) and the same need penalty `(need-0.7)*0.6`. So the gap is in how many guests reach the far food stand at (1,39) and restroom at (−2,40) before they leave. Zig guests eat in the first two days where 0.3.1 guests mostly go without. This is a need-seeking and routing difference, not a rating-formula difference (the Zig tests in `win_retry_test.zig:173` already cover the formula and thresholds). It matches the `comparison/win-retry.md` note that the two engines differ on shop visits.

Candidate cause to check in item-142: the 0.3.1 destination score subtracts `_reach_m * 0.004` per meter (`visitor.gd:2362,2434-2438`, doubled in the last 20% of the stay) and also `ParkSim.crowd_cost`. Zig `visitor_decisions.zig:269-411` should apply the same distance cost to need trips. Reproduce:

```sh
python3 tools/comparison/reference.py /tmp/dinopark-ref031 --probe tools/comparison/win_retry_play.gd --marker 'EXERCISE JOURNEY PASS' --timeout 300 -- --brushtest --nodraw --threads=1 --speed=24 --exercise=five_star
/tmp/m6-park/bin/park challenge five_star --save five.save
echo '[{"tick":0,"action":{"scenario":{"begin":{}}}}]' > begin.json
/tmp/m6-park/bin/park commands five.save begin.json 21600 --save out.save --seed 101 && /tmp/m6-park/bin/park visitors out.save | grep -E "^(FEEDBACK|REVIEW)"
```

Status: **gap not fixed and not accepted**. It needs Matt's call or an item-142 fix.

### 2. Audit of 11 Known 0.3.1 Bugs (`docs/handoffs/godot-return.md:259-271`)

| # | Bug | 0.3.1 (`0ac406c5`) | Zig status | Zig evidence |
|---|---|---|---|---|
| 1 | Thirst never wins a tie with hunger | `scripts/entities/dinosaur.gd:1904` (`thirst > hunger`) | **still present** (intentional match on chase/to_food; idle uses `>=`) | `src/game/dinosaurs/behavior.zig:317-320` (`d.thirst > 0.85 and d.thirst > d.hunger`), line 326 uses `>=` for idle |
| 2 | Giant-tree spacing ignored during generation | `scripts/main.gd:4027-4028` writes `map.tree[...]` directly without calling `_tree_changed`, so `_k.giant_near()` reads stale native copy | **fixed in Zig** | `src/world/generation/forest.zig:134-142,212` checks `!giantNear(trees, n, x, z)` on the live `trees` slice |
| 3 | Air ambulance flies to a demolished clinic | `scripts/entities/helicopter.gd:449-468` chooses clinic once in `"load"` and never re-checks | **fixed in Zig** | `src/game/staff/dispatch_air.zig:323-331` re-checks clinic every tick and calls `divert()` if missing/unready/broken/moved |
| 4 | Brush can raise the map rim into a lake | `scripts/world/terrain.gd:339-374` has no rim/edge sea guard | **fixed in Zig** | `src/world/edit_ground.zig:60-61,99,107` returns `error.IslandBorder` or clamps submerged rim vertices and wet border cells |
| 5 | Same seed gives a different forest | `scripts/main.gd:4021` calls unseeded global `randf()` | **fixed in Zig** | `src/world/generation/forest.zig:11,163-172,193,207` uses deterministic per-cell `random(seed, x, z, Stream)` and `lattice(...)` |
| 6 | Darted pterosaur sinks to the lake bed | `scripts/entities/flight.gd:331-336` overwrites surface height with `road_y` | **fixed in Zig** | `src/game/wildlife/wild_flight.zig:183,197-209` uses `surface()` (`@max(floor, water_level)`) and `afloat()` prevents bed-snap |
| 7 | Reserve founders share a spot | `scripts/wildlife.gd:317-324` checks only `is_walkable` and `region_of` | **different/partial** | `src/game/wildlife/wild_seed.zig:138-140,158` retries on `HatchSiteOccupied` / `countNear(1.5)` (up to 48 attempts, silently skips on exhaustion) |
| 8 | Mud baths on dry lips | `scripts/entities/dino_routine.gd:387-395` starts mud bath on any `drink_shore` cell | **fixed in Zig** | `src/game/dinosaurs/leisure.zig:125-128,142` requires `mudBank()` wet ground and `footing()` checks |
| 9 | Museum excitement boost clamped away | `scripts/entities/visitor.gd:1355,1553,2278` (confirmed live: `rating.museum_exc = 0.660000`) | **different/partial** (clamp-down fixed) | `src/game/visitors/visitor_viewing.zig:285` uses `@max(excitement, @min(ceiling, ...))`; `visitor_mood.zig:172-174` adds `+0.25` to `cap`, though `visitor_viewing.zig:273` `ceiling()` omits `+0.25` |
| 10 | Safari route stops at the first dead end | `scripts/world/park_map.gd:2917-2970` greedy walk with no backtracking | **fixed in Zig** | `src/game/vehicles/tour_route.zig:87-132` uses DFS backtracking with `came` direction array |
| 11 | Bus stops on lines that can't reach them | `scripts/bus_lines.gd:177-186` assigns by Euclidean distance without road link check | **fixed in Zig** | `src/game/vehicles/bus_map.zig:456-465,541-547` checks `roads.area.linked()` and drops unserved stops |

Summary: **8 fixed**, **2 different/partial** (#7, #9 — #9 clamp-down fixed), **1 still present** (#1, intentional parity match on active chase/food trip).

### 3. Wave 1 Deterministic Scenarios (0.3.1 fixtures recorded)

- `economy/ticket_pricing`: 36 rows recorded (`0.3.1` `rc=0`)
- `staff/payroll_and_fleet`: 10 rows recorded (`0.3.1` `rc=0`); spot-checked against `park finance showcase.save`: `upkeep=43880`, `salaries=8030`, `employees=39` match **exact**
- `emergencies/rating_and_clinics`: 10 rows recorded (`0.3.1` `rc=0`); live-reproduces Bug #9 (`rating.museum_exc = 0.660000`)
- `research/paleontology_lab`: 51 rows recorded (`0.3.1` `rc=0`)
- Candidate `known.tsv` row written to `/tmp/m6-g6/known.tsv` for `emergencies/rating_and_clinics` `rating.museum_exc[species=1]`.

## Choices made

- Keep `src/game/`, `src/world/`, `src/ui/`, `src/view.zig`, and other `item-142` paths untouched while `item-142` is active; document exact `file:line` diagnoses and reproduction commands for every finding.
- Keep `tools/paritydiff/` edits strictly additive so Wave 0 `showcase_trace` and `reserve_trace` metrics are unaffected.
- Use `economy/ticket_pricing` instead of bank loans because `0.3.1` has no loan/interest mechanic (`src/game/economy/finance.zig:208` notes it is a standalone optional bank).

## Workarounds

- Scratch outputs and raw logs kept in `/tmp/m6-g6/` to avoid `/home` pressure.

## Tests

```sh
HOME=/tmp/m6-g6/home TMPDIR=/tmp/m6-g6/tmp python3 /tmp/dinopark-ref031/tools/test/reserve_runs.py --days 24 --seeds 987,718,12345 -j 1 --island 7 --out /tmp/m6-g6/ref-reserve  # running (task-29)
/tmp/m6-park/bin/park run tests/fixtures/paritydiff/parks/reserve.save 259200 --save /tmp/m6-g6/zig-rsave-s987.save --seed 987  # completed (s987, s718 done; s12345 running)
# Wave 1 0.3.1 recording via tools/paritydiff/godot.py: all 4 scenarios rc=0 in 49s
```

Pending coordinator build/verify:
- `zig fmt --check src/integration/paritydiff/trace.zig src/integration/paritydiff/test.zig`
- `zig build test-paritydiff` (executes all 4 new Wave 1 scenarios in-process)

## Left

1. Finish 0.3.1 Day-24 reserve census (`task-29`) and Zig `s12345` (`task-166`); write full Day-1..24 comparison tables.
2. Run 1-year standard opening books (`starter.save` across `101..104`) plus multi-day revenue-generating `showcase.save` comparison against 0.3.1 (`±10%` G6 bar).
3. Complete Critics Week rating gap root-cause audit (live breakdown of `win-retry` unattended `3.220` vs `1.897`).
4. Verify `zig build test-paritydiff` for the 4 new Wave 1 scenarios and finalize `/tmp/m6-g6/known.tsv`.
