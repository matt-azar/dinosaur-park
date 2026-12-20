# Measuring every area against 0.3.1 (parity program)

Status: open (paused 2026-12-18 23:35 UTC at Matt's request, plan written, nothing built yet)

## What Matt asked

Matt (2026-12-18 23:10 UTC): a comprehensive check for regressed animal and crowd behaviors, "mostly invisible", and "this really needs to be done for every aspect of the game". He expects many regressions and some improvements from 0.3.1 to 0.4.0. The coordinator asked for: an inventory of every area from 0.3.1's code, how to measure each area the same way in both games with a cost, one shared harness, and a split into parallel threads with an order. No fixes in this thread.

Baseline: **0.3.1** (Godot, `0ac406c5`, tag `v0.3.1`). Compared: the Zig game on dev (**0.5.0-dev+g1c50a66c** when written). The Godot frontend does not change the simulation (G2b in [godot-return.md](godot-return.md)), so results hold for 0.5.0. This program is the method for milestone M6 there.

## Why earlier work missed regressions

- The item-142 ledger ([parity-inventory.md](../parity-inventory.md), 647 cases) listed features from code and docs and staged one observation per case. It says whether a behavior happens, not how often, how fast or how much. 180 cases are still partial.
- Most park behavior is random. One run of each game cannot tell a regression from luck, and no case ran several seeds of both games.
- Keys ([input-diff.md](input-diff.md)) and the interface (thread "Build the interface comparison with 0.3.1", `tools/uidiff`, plan in godot-return.md "Interface comparison") fixed this by enumerating mechanically and diffing numbers. This program does the same for everything else.

Covered elsewhere, not repeated here: keys (done, item-150 left items 3 and 4 fold into piece PD-24 below), the interface, animals and crowds (thread "Find regressed animal and crowd behaviors": dinosaurs, livestock, wild herds, fish, birds, the reserve census, guests' walking, queuing motion and panic), look and frame rate (godot-return.md G1, G3, G4).

## Done

- Inventory: [tests/fixtures/paritydiff/mechanics.tsv](../../tests/fixtures/paritydiff/mechanics.tsv), 1,015 mechanics read from 0.3.1's `scripts/` and `native/src/` by six readers. Columns: `id area mechanic ref031 zig observable probe`. Each row names the 0.3.1 function with its constants, the Zig function found by grep, what to record in both games and the probe kind. It is a first pass: the `zig` column is a lead (20 of 1,220 named paths do not exist, 21 rows unlocated, 17 unchecked) and the story and sound rows were checked least. Each area thread corrects its rows first.
- Timings and a smoke run (below). A 0.3.1 worktree with `tools/setup.sh` took 70 s with the shared tool cache.

| Area | Rows | static | enum | scenario | trace | still | listen | unlocated |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| guests | 117 | 6 | 15 | 44 | 52 | 0 | 0 | 1 |
| marketing | 26 | 3 | 3 | 12 | 8 | 0 | 0 | 0 |
| economy | 36 | 6 | 8 | 14 | 8 | 0 | 0 | 0 |
| buildings | 38 | 3 | 6 | 22 | 7 | 0 | 0 | 2 |
| staff | 61 | 4 | 7 | 29 | 21 | 0 | 0 | 1 |
| vehicles | 48 | 3 | 2 | 33 | 10 | 0 | 0 | 1 |
| emergencies | 22 | 1 | 4 | 12 | 5 | 0 | 0 | 0 |
| upkeep | 17 | 2 | 1 | 4 | 9 | 1 | 0 | 1 |
| construction | 67 | 4 | 41 | 22 | 0 | 0 | 0 | 0 |
| terrain | 26 | 2 | 11 | 3 | 10 | 0 | 0 | 0 |
| map-rules | 32 | 2 | 23 | 7 | 0 | 0 | 0 | 2 |
| player | 40 | 1 | 9 | 19 | 11 | 0 | 0 | 0 |
| camera | 23 | 4 | 0 | 9 | 9 | 1 | 0 | 1 |
| driving | 25 | 0 | 1 | 14 | 10 | 0 | 0 | 0 |
| saves | 21 | 2 | 6 | 13 | 0 | 0 | 0 | 0 |
| settings | 23 | 9 | 8 | 4 | 1 | 1 | 0 | 0 |
| research | 44 | 5 | 9 | 26 | 4 | 0 | 0 | 0 |
| advisers | 86 | 1 | 18 | 63 | 4 | 0 | 0 | 11 |
| notifications | 47 | 1 | 3 | 26 | 17 | 0 | 0 | 0 |
| story | 39 | 1 | 10 | 16 | 11 | 0 | 1 | 0 |
| sound | 25 | 5 | 1 | 0 | 0 | 0 | 19 | 1 |
| survival | 63 | 1 | 13 | 37 | 12 | 0 | 0 | 0 |
| reserve | 28 | 1 | 10 | 7 | 10 | 0 | 0 | 0 |
| missions | 25 | 2 | 6 | 15 | 2 | 0 | 0 | 0 |
| weather | 21 | 2 | 0 | 3 | 14 | 2 | 0 | 0 |
| moby | 15 | 1 | 0 | 7 | 7 | 0 | 0 | 0 |
| **total** | **1,015** | 72 | 215 | 461 | 242 | 5 | 20 | 21 |

Probe kinds: **static** compares constants or tables from source, **enum** runs every case of a set once and compares exactly, **scenario** stages a small situation and compares events, timings and end state, **trace** runs game-days on several seeds and compares distributions, **still** needs a picture, **listen** needs audio.

## Measured (cloud container, 4 cores, 2026-12-18)

- 0.3.1 headless, `--showcase --speed=4 --simtest=14400`: 2 game days in 105 s, 53 s a game day, one core a process. `--demo` (5 dinosaurs, about 25 guests): 18 s a game day.
- Zig CLI, the converted 0.3.1 showcase: 2 game days in 2.7 s (1.4 s a game day), 1 or 4 threads alike. Conversion with `tools/import_park.py`: 3.3 s ("Imported v10 day 13, 161 buildings, 30 dinosaurs, 25 livestock").
- So 0.3.1 sets the budget: a showcase trace of 8 seeds x 3 game days is about 21 CPU minutes, 6 minutes on 4 cores. The reserve in 0.3.1 is slower: measure it first.
- **Smoke run, one seed each, not a verdict.** Day 14, the first full day after loading the showcase: 0.3.1 profit $147,932, peak 405 guests, tickets $90,300, food and drink $53,688, hotel $48,250. Zig: profit $71,317, peak 318, tickets $71,850, food $41,244, hotel $7,500. 0.3.1 kept 107 guests through the load and the conversion starts with none, so day 13 is not comparable. The hotel gap (one sixth) is larger than seed noise is likely to explain: first lead for PD-5/PD-6.

Commands: `godot --headless --path ../ref031 --fixed-fps 60 -- --showcase --speed=4 --simtest=14400 --fin`; `zig build importer --prefix $w && python3 tools/import_park.py --helper $w/bin/import-park ../ref031/assets/parks/showcase.json $w/show.save && tools/run.sh run $w/show.save 14400 --threads 4 --save $w/out.save && tools/run.sh finance $w/out.save`.

## Wave 0 results (2026-12-19)

Harness built in item-155 ([paritydiff-wave0.md](paritydiff-wave0.md)); the G6 audit in [paritydiff-g6.md](paritydiff-g6.md). Zig 0.5.0-dev+g1b62ed01 against 0.3.1 `0ac406c5`.

- **A/A calibration, 16 seeds of 0.3.1 split 8 and 8:** `reserve_trace` 0 noisy (`f9ddb2e5`), `showcase_trace` 0 noisy (largest median shift between halves: souvenirs +39%, inside the other half's range). Recording 0.3.1 again with the same seeds gives byte-identical summaries. 8 seeds a side and the 5% default tolerance hold for both traces.
- **`showcase_trace`, 8 seeds:** 36 MATCH, 9 DIFF, logged in `known.tsv` as `regression`: concurrent guests −19%, food −21 to −26%, hotel p50 −83%, cash −7 to −9%. Visitors, rating, tickets, dinosaurs and livestock match. With only 8 seeds the 0.3.1 range is wide for hotel, souvenirs, rides and profit, so −30 to −80% effects there still read MATCH.
- **`reserve_trace`, 8 seeds, one day:** 18/18 MATCH.
- **Reserve census, seeds 987, 718, 12345, 24 days:** Large gap against 0.3.1 (no release bar: Matt set none, 2026-12-20). Hunting never stops in 0.3.1 (6–32 kills every day, Days 16–24); every Zig run has zero-kill days and 5 of 6 end with fewer carnivores than any 0.3.1 seed.
- **Cost measured here:** 0.3.1 showcase trace about 2 min a seed; 0.3.1 reserve 36 to 57 s a game day with `--nodraw --speed=8` on a shared 4-core container (14.5 to 22.8 min for 24 days); Zig showcase trace 2 s a seed, Zig reserve 24 days in 29 s.

## The shared harness: `tools/paritydiff/`

Same conventions as `tools/inputdiff`. The animal and crowd thread was sent this shape at 23:25 UTC so its runner becomes part of it, not a second one. Check its handoff before building.

1. **Start states** (`tests/fixtures/paritydiff/parks/`): 0.3.1 saves converted with `tools/import_park.py`, so both games load the same island, buildings and animals. Never generate from a seed in each game: Zig's terrain noise differs, so the same seed is a different island (terrain compares statistics only). Parks: `showcase` (0.3.1 `assets/parks/showcase.json`), `starter` (a 0.3.1 `--scratch` park saved on its first morning, the park 0.3.1's economy was tuned on), `reserve` (0.3.1 `--reserve --stock` at start), `lab` (a fixed 0.3.1 seed with a lake, road, building, fence, gate, bollard and bridge, for construction and map rules). Missions and exercises do not convert: each game starts the mission by id and the modes piece first checks the two start states match. The conversion restarts guests, staff jobs, vehicles and the owner, so the 0.3.1 recorder does the same at load (op `restart_transients`) and traces discard the first game day.
2. **Scenario file** (`tests/fixtures/paritydiff/<area>/scenarios/*.json`), read by both sides: `id`, `mechanics` (ids from mechanics.tsv), `park`, `ops` (timeline in game seconds, written as Zig command JSON from `src/game/simulation/command.zig`: build, edit, bulldoze, price, staff, dispatch, hatch, expedition, study, marketing, owner, survival, scenario and more), `seconds`, `warmup`, `seeds` (8 by default), `every` (sample interval), `metrics`, `stats` (mean, p10, p50, p90, total, final). Enumerations use `cases` (a list or a cross product, each run from the start state) instead of a timeline. The 0.3.1 recorder maps each op to the call the player's click makes. An op one side cannot do fails the scenario.
3. **Metric registry** (`tools/paritydiff/metrics.tsv`): name (dotted by area), unit, sample or event, the 0.3.1 getter, the Zig getter, default tolerance (relative and absolute), mechanics ids. Area threads add metrics here, never a private list.
4. **Recorders.** 0.3.1: `tools/paritydiff/godot.py` copies the 0.3.1 checkout to a scratch folder (move the copy code of `tools/comparison/reference.py` and `tools/inputdiff/godot.py` into one module), puts the park's 0.3.1 JSON in the scratch profile, adds `tools/paritydiff/godot/recorder.gd` as an autoload configured by an environment variable, runs `--deterministic --rng=SEED --speed=4`, one process per seed. Events 0.3.1 does not expose come from logging-only patches, and the runner checks a patched copy gives the same tick checksum as the original. Zig: `park trace SAVE SCENARIO.json --seed N` in `src/integration/paritydiff/`, reading state only, events from the stream `park events` already prints. The Zig CLI has no reseed today: add one that changes the run's random stream without touching the island.
5. **Record format**, both sides, TSV: `t kind name value fields`, t in game seconds since load (both tick at 15 Hz), kind `sample`, `event` or `case`, fields as `key=value`. Dollars, meters, game seconds, shares 0 to 1. Raw records go to `.zig-cache/paritydiff/`. The committed 0.3.1 fixture is the per-seed summary (`tests/fixtures/paritydiff/<area>/godot-0.3.1/`).
6. **Comparer** (`tools/paritydiff/compare.py`, same rules in the Zig test). Static, enum and deterministic scenarios: exact per case. Random ones: per statistic, DIFF when the Zig median over its seeds is outside the 0.3.1 seeds' range and differs from the 0.3.1 median by more than the metric's tolerance (default 5% plus an absolute floor). Every line carries the effect in % for ranking. Within-run distributions compare as per-seed p10, p50, p90. **A/A calibration first**: 16 seeds of one game split 8 and 8; a statistic that differs against itself is NOISY (lengthen, add seeds or widen with a note) and never reaches a verdict.
7. **Lists**, as inputdiff: `known.tsv` (open differences, each classed regression, improvement or question for Matt), `accepted.tsv` (only what Matt approved, naming its `docs/engine-changes.md` line), statuses DIFF, FIXED, STALE, UNSTABLE, NOISY.
8. **Coverage report** (`tools/paritydiff/report.py`): every mechanics.tsv id with its scenarios and verdict (MATCH, DIFF, KNOWN, ACCEPTED, NOISY, UNCOVERED), ranked differences, an HTML page in project files `paritydiff/<date>/`. An area is done when nothing is UNCOVERED (or marked not measurable with a reason) and every difference is listed.
9. **Tests**: `zig build test-paritydiff` runs the exact probes against the committed 0.3.1 recordings inside `zig build test`. Traces run with `tools/paritydiff/run.sh --area X`; the Zig side takes seconds, so it can run nightly. Recording 0.3.1 again is manual.
10. **Proof it catches regressions**: on a scratch copy of dev, revert three fixes that restored 0.3.1 behavior and check each shows as DIFF: `a987c702` (cleanable litter, upkeep trace), `5d90bf00` (companions waiting on partial sales, guests scenario), `f2597e0e` (the eleven grade prices, construction enum).

## How each area is measured

The `observable` and `probe` columns of mechanics.tsv say what to record per mechanic. Start parks and leads from the readers (unverified until measured):

- **guests**: showcase traces (arrivals per minute, needs, need stops, purchases and refusals, time in park, spending, happiness parts at exit, hotel nights, rating). One-shop scenarios for price judgment. 0.3.1 prints `--feedback`, `--guesttrace=roster` with `--showcase --deterministic`, `--tastetest`, `--shoptest`, `--tickettest`. Leads: overnight excitement decay (x0.7 a day) not found in Zig. Zig shops have capacity and a 30 s queue, 0.3.1 served any shop in 4 s. Hotel income one sixth in the smoke run.
- **economy and marketing**: starter park, books by category per day (0.3.1 `--fin`, Zig `park finance`), cost and refund tables (enum). Zig adds loans and categories (eggs to `incubation`, duplicate fossils to `fossil_sales`): map categories first.
- **buildings**: breakdowns per day, exhibit marks and their four scores per region, service times, ride departures. 0.3.1's interior guests and seating are cosmetic.
- **staff, vehicles, emergencies, upkeep**: showcase, `park operations`. 0.3.1 flags `--stafftest`, `--garagetest`, `--buslinetest`, `--medtest`, `--securitytest`, `--cleantest`, `--grasstest`, `--disperse`. Leads: Zig refuses a layoff while a post is busy (0.3.1 waits), orders expire after a game day (never in 0.3.1), dispatch once a second (0.5 s), no step-aside (`make_way`), litter capped at 1,024 tiles.
- **construction and map rules**: enum on `lab`, every tool x lot x rotation: accepted or refused, reason, quote, price, cells. Reachability and routes exact. Leads: Zig construction delay (0.3.1 instant), road over a bollard and fence between adjacent buildings refused in Zig, dome needs an exhibit in Zig, gate-run midpoint and `viewing_bonus` not found.
- **terrain**: 20 seeds x 3 sizes per game, statistics only (height range, land and water shares, peak, landing relief, trees and rocks near the landing), brush prices exact (0.3.1 `--terraintest`). Leads: Zig may not erode when generating, scatters rocks, clears the landing.
- **player, camera, driving**: held-input scenarios with `--inputbot` and 0.3.1's input bot, position and speed per tick, wheel notches to distance, 12 s full-throttle runs, helicopter series. Leads: use cone 0.3 against 0.15, orbit FOV 50 against 48, zoom 8 to 260 against 3.5 to max(20, 2 x extent), look sensitivity 0.0035 against 0.0031 and 0.0027, boom 2 to 14 against 2 to 11, no easing on orbit and follow in Zig.
- **saves and settings**: round trips in each game, sections and values, autosave times, the settings and preset tables (Zig has no `models` setting, UI scale in four steps). Zig also writes an exit save.
- **research**: starter park, expeditions from day 1 (0.3.1 `--paleotest`). Tables match. Zig adds a sponsored Tyrannosaurus study.
- **advisers**: each advice condition staged one at a time; Dave's answers to the 445 stored questions exact (the classifier weights are byte-identical). Leads: about 11 advice kinds have no Zig emitter (start:fence, start:loose, start:egg, research tips, feeder capacity, Guest Services, security, play areas, cleaner hiring, Paula's stray fish, gates).
- **notifications, goals, achievements**: every 0.3.1 `Game.post` line against Zig `park events` and `park goals` over 10-day runs.
- **story and Moby**: stage per day, journal, night incidents, Chase health floors (8,000, 4,000), casting rules (`--plottest`, `--titantest`). Rows are a first pass.
- **sound**: instrument both (0.3.1 `Audio.stats` keeps counts only: add a logging patch; Zig has a mixer capture, 77912590), then Matt listens to pairs. Leads: engine and rotor gains, crowd and fountain ambience, and the wind formula differ.
- **survival, reserve, missions, weather**: reserve park and mission ids (0.3.1 `--survivalprobe`, `--reservetest`, `--missionbot`, `--seasontest`). Leads: hip-spread bloom after a shot not seen in Zig; Zig weather is a pure function of seed and tick, so only distributions compare; exercises are lowest priority (Matt, 2026-12-13).

## Split and order (not started)

Each piece is one thread of a few hours, or a self-contained brief for Codex or Grok Build. Each piece creates its own work item with its paths, corrects its mechanics.tsv rows, measures with 8 seeds a side after A/A, classifies every difference and writes `docs/handoffs/paritydiff-<area>.md`. Measurement pieces do not change game code (read-only recorder hooks are fine): fixes start per area once its list exists, grouped by owning `src/` directory so fix threads never share files.

- **Wave 0, now, in parallel**: PD-1 harness Zig side, comparer and report; PD-2 harness 0.3.1 side, start parks, A/A calibration and the three revert checks (with PD-1); PD-3 constants and tables sweep (every numeric constant and data table in 0.3.1 against Zig and `data/source.json`; covers the static rows and feeds every area).
- **Wave 1, batch A** (when PD-1 and PD-2 post "harness ready"): PD-4 guest arrivals, rating and leaving; PD-5 guest needs, choice, spending and shops; PD-6 economy and marketing; PD-7 staff; PD-8 vehicles; PD-9 construction.
- **Batch B**: PD-10 parties, hotel stays, buildings and exhibits; PD-11 emergencies and upkeep; PD-12 research; PD-13 advisers; PD-14 survival; PD-15 reserve rules and missions.
- **Batch C**: PD-16 terrain and map rules; PD-17 player on foot; PD-18 camera and driving; PD-19 saves, settings and startup; PD-20 notifications, goals, rating, achievements; PD-21 story, interiors, Moby; PD-22 weather, seasons, day; PD-23 sound; PD-24 keys in reserve, survival and missions, mouse and held keys.
- **Wave 2**: PD-25 one ranked list for Matt from every `known.tsv`: regressions, improvements to keep (to `engine-changes.md` and `accepted.tsv` with his yes), questions. Then fixes per owner directory.

Cost: about 26 to 30 thread sessions to the full list (wave 0 two to three sessions each for PD-1 and PD-2), and 10 to 40 minutes of 0.3.1 runs per area. With six threads at once, about 4 to 5 days to the full list. Fix work is unknown until the lists exist.

## Choices made (mine, not confirmed by Matt)

- Measurement threads do not fix, so parallel threads do not collide and the baseline does not move under them.
- 8 seeds a side and the 5% default tolerance, to be checked by the A/A calibration.
- Release bar: none. Matt (2026-12-20) never set one. Differences are reported to him as gaps against 0.3.1.
- The guests rows split across PD-4, PD-5 and PD-10 by topic. They are one area in mechanics.tsv.

## Tests

Documentation and a fixture only. The mechanics file was checked for 7 tab-separated fields per row and unique ids. The timing commands above ran on this container.

## Left

1. Ask the coordinator to start wave 0 (PD-1, PD-2, PD-3) and tell the animal and crowd thread which piece owns the harness.
2. PD-1 and PD-2 build the harness as above, then wave 1 batches in order.
