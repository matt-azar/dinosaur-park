# Historical mechanics audit

This comparison predates the current [release qualification](standalone-roadmap.md). It records observations on the two commits below. Check the [feature inventory](engine-parity.md) and [subsequent changes](engine-changes.md) before treating a finding as an open issue.

17 December 2026 · [DP-Godot v2026.12.17+g93d30d60 and DP-Zig v2026.12.17+g250add2a](versions.md). File names and line numbers refer to those snapshots. See the [current layout](zig-engine.md#standalone-source-layout) for moved code. Save migration was subsequently checked through `e063fe9b`. This review covers rules, data and selected play paths. It does not establish identical outcomes for every island or playthrough.

## What changes play most

1. **Borrowing changes the exercises.** I started a scored Red Ink run, began the exercise at tick zero and issued 25 ordinary $10,000 loans on ticks 1 through 25. At tick 26 the CLI reported $259,000 cash, $250,000 debt, zero profit and a running, non-practice exercise. The original $9,000 budget and loss below −$25,000 cash have much less force. The $5,000 operating profit target still applies. I recommend disabling new borrowing in scored exercises and keeping existing loans serviceable in ordinary parks. This audit leaves the rule unchanged.
2. **Construction changes timing and access.** The same footprint and price can yield a different opening minute. In Zig a 5×6 Welcome Center takes eight seconds to open. A completed gate can also remain closed and delay achievements (since `7ed6478e`, item-120, a completed entrance counts again during a closure).
3. **Animals can develop different routines.** The same herd, terrain and starting needs do not guarantee the same sleeping places, patrols, social contacts or later movements. Compare repeated nights in the same exhibit before treating animal behavior as equivalent. Since `0d13b371` (item-120) remembered beds and patrol posts are restored.

## Rules that differ

| Area | Archived DP-Godot | Zig and player impact | Evidence |
|---|---|---|---|
| Credit | No equivalent credit line in normal management | The panel offers $10,000 steps up to $250,000, with daily interest rounded up to 1%. Principal is excluded from operating profit. Exercise debt checks use cash. | engine/finance.zig 7, 192, src/viewer/finance.zig 9, 175, engine/scenario.zig 339–341, engine/exercise.zig 158, 215 |
| Building | Ordinary placement takes effect immediately | One second plus a second per four cells, capped at ten. Dome entrance takes three seconds. Hut and lookout are instant. | scripts/build_tool.gd 1371, 1709, engine/building_records.zig 76–81 |
| Moving and removal | Some changes force the player out. An entrance has special restrictions. | Occupied lots and busy hatcheries can block edits. HQ removal is restricted while an entrance remains. This protects in-progress interactions. | scripts/build_tool.gd 1070–1117, 1258–1269, engine/construction.zig 140–143, 189–202, 229 |
| Departing guests | Guests with no route out can leave immediately | Zig retries a disconnected route for up to 15 seconds before escorting the party. A path demolition can temporarily change guest count and congestion. | scripts/entities/visitor.gd 3348–3377, engine/visitors.zig 38–62, 101 |
| Awards | An entrance suffices for the opening and day 30 and 100 checks | The gate had to be open for the corresponding achievements. Since `7ed6478e` (item-120) a finished entrance counts during a closure, as in 0.3.1. | scripts/achievements.gd 172, 188, engine/achievements.zig 80–85, engine/progress.zig 85–104 |
| Walk placement | Tab enters placement. Click a spot or press Tab again to favor a path. The old search takes a valid square-ring candidate. | Same controls. Zig prefers the nearest valid center within a 12-cell search for the second Tab or three for a blocked click. No valid spot means placement can fail. | scripts/camera_rig.gd 144, native/src/map.zig 922, engine/owner.zig 225–261 |
| Dinosaurs | The routine stores bed and patrol anchors, familiarity and cooldowns. | Bed and patrol anchors were absent and carried animals skipped the illness roll. Since `0d13b371` and `7ed6478e` (item-120) remembered beds, patrol posts and daily rhythms are restored (saved as ECO4) and carried animals can fall ill while treatment waits for landing. | scripts/entities/dino_routine.gd 61–78, 492, 685, scripts/events.gd 259, engine/behavior.zig 311–326, engine/herd.zig 374–397, engine/wildlife.zig 456 |
| Terrain and weather | Terrain erosion and event scheduling follow the old generation path. | Separate island generation and weather calendar. Reusing a seed can change buildable shores, routes and storm timing. The converter reads stored terrain. Since 2026-12-19 a new island's landing is no longer leveled, as in 0.3.1, and the built-in parks load stored ground from `data/islands/`. | scripts/world/terrain.gd, scripts/events.gd 176–200, engine/island.zig 99, engine/weather.zig 86, 131 |
| Incubation | Hatch, then choose where to release. | The same workflow exists. A separate targeted order can reserve a spot up front. The engine checks again when due and refunds an invalidated order. | scripts/research.gd, engine/construction.zig 243, 276–320 |
| Persistence | JSON park snapshots | Native saves include a catalog and simulation state. A one-way [importer](import-saves.md), offered in Load park, reconstructs supported records. | scripts/save_system.gd, engine/format.zig, src/import_park.zig |

## Matches and important qualifications

The field comparison found **770 matches and zero differences** across the selected values in scripts/game.gd and data/game.json. IDs joined records. Display strings, colors and models were excluded. Vector sizes and dig weights were normalized. This checks data, including prices, independently of the code applying it.

| Data set | Records | Compared values |
|---|---:|---:|
| Settings | 43 | 43 |
| Species | 12 | 254 |
| Buildings including retired types | 56 | 316 |
| Fossil sites | 7 | 28 |
| Paleontology studies | 18 | 69 |
| Technologies | 13 | 48 |
| Objective rewards | 12 | 12 |

- **Opening and demand.** $250,000 starting cash, $300 adult, $150 child and $225 senior admission, 480 seconds per day. The demand equation and maximum 0.0625 value penalty agree in scripts/park_sim.gd 447–464, scripts/game.gd 1039, engine/visitor_arrivals.zig 475–485 and engine/visitor_mood.zig 222. Six campaigns share prices and durations in scripts/marketing.gd 52–84 and engine/marketing.zig 14–29.
- **Goals.** Up to 100 recent reviews count toward thresholds. The rating averages the latest 50. Three stars needs 20 ratings and 4.5 needs 40. Both versions use $10,000 for the ordinary profit goal despite the internal name profit5k. See scripts/game.gd, scripts/events.gd 285–313, engine/visitor_feedback.zig 212 and engine/progress.zig 85–104.
- **Research.** Two starting dig teams, fossil processing at 18 seconds times rarity, study acceleration by additional labs, 50% genome threshold plus applicable embryo study, two incubators per hatchery and 30 seconds per incubation. See scripts/research.gd 119–303, 325, 401, 476 and engine/research.zig 106–182, 266, 337, 400.
- **Scenarios.** The six exercises and five missions passed the standalone challenge run. The player steers the T. rex and the pig in their respective missions. Rifle, darts and helicopter gun remain available in their applicable roles. Matching roles and conditions do not prove identical aim, collision or difficulty. See scripts/missions.gd 48–90, engine/mission.zig 100–144, 204–224 and the [scenario handoff](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-scenarios.md).
- **Survival.** The hunger, thirst, sleep and stamina constants agree at 960, 480, 220 and 900 respectively. See engine/survival_health.zig 205–216. The expanded reserve opening and the office computer are deliberate additions.

The most useful follow-up is a scored exercise run with borrowing disabled, then a closed-gate day rollover and a multi-night herd comparison. None of the findings requires making the runtime depend on Godot.
