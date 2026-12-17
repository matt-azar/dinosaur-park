# Island tools and park management · item-88
Status: done

## Done
Codex@dellpc · December 16, 2026. Claimed in e39d14d and extended the icon bake claim in d35fc9b.

- 188438b connected all 27 existing landscape edits, sized brushes, drags, previews, a season and weather clock, sky, rain, drying foliage, the park report and three finance sheets.
- f0c80ce brought the shipping left strip, construction categories, input gestures, icons, compass and minimap shading back into the viewer. Added the ruler, map zoom, dinosaur list, guest rating distribution and shortcuts to opening requirements. 1527417 records the differences.
- fca7c79 joined adjacent bridge strips, kept the railings outside, followed the movement surface at each half cell and added eight treads per stair cell over roads. Shared model posts over water stand on piers. The no-model fence fallback raises the rails to the waterline.
- 941c167 removed all six price overrides from the [staffed park setup](../../engine/examples/operations.json). New park and Staffed park now both inherit the shipping catalog. The title check flags any future override during setup.
- 4b84660 connected the existing drag input to BuildTool-style line planning, including straight spans, ragged banks, stairs, level crossings, width, billing and the tour midline. Added an area bulldozer command and blocked entrance demolition. No layout changes.
- 920445d applied the shipping rain threshold, arrival factors, hurry flag, shelter radius, free lobby visits and weather penalty. A sparse WET1 tail in VIS1 preserves exposure per active slot. Older parks load dry. The Grand Garden now offers its secondary rest service.
- 27a33ad tied pasture regrowth to the season, added turf replacement, lightning damage and billing for mending. 208018f connected customer wear, breakdowns, automatic dispatch and contractor payment to operating buildings.
- aee6fd0 and 3e2d5df replaced the two sample loans with shipping sandbox grants. Grants sit outside operating income. Crews prioritize breaches and keep the original fence or gate type. 6fe21a1 improved approach yielding, right-hand lanes and shift traffic.
- fe8682f hardened the slot store and recovery after a play or exit error. See [slots](engine-slots.md).
- e6f6897 derives crew sizes, wage overrides, accommodation, demand, animal measurements, lifespans, hunting timers and weather constants from the shipping scripts and rigs. The existing export check covers the simulation tables too.

- The hatchery uses Research.EGGS_PER_HATCHERY. An egg without a target finishes into the park-wide waiting count. Release and sale consume one waiting animal only on success. The original targeted order still reserves the site, with a refund if the site becomes unusable.

## Measured
Generated seed 12345 at 128 cells reaches tick 3320 with 7 dinosaurs, 9 guests, 24 staff including commuters, 9 vehicles, $41,852 cash and $0 debt. The 18 employee posts use 12 beds and 6 hotel places. Two $100,000 grants and one $10,000 grant avoid $2,100 in daily interest on the old sample loan. The packaged starter, Continue and Load all produced digest `552220c294e0831873d77e936783fd20fb23ecd27019ca66bbeac448dff8f7ef`.

Run `park commands` with [operations.json](../../engine/examples/operations.json) for 3320 ticks and then `park events` for 169480 with no further input. The first dry day starts at tick 86400. The wet season had 64 building repairs and 11 blocked trips, down from 52 with automatic dispatch before the traffic fix. Through day 24 there were 131 building repairs, one fence repair, 26 blocked trips, 209 tours and 2,551 boardings. Lightning damaged a fence at 147943. Job 122 dispatched at 147990 and 148935, finished at 149186 and cost $30 once.

Three Thescelosaurus reached their natural lifespans on ticks 137641, 139210 and 149677. Each matched the age and lifespan saved at 86400 to the tick. Six dinosaurs remained alive with full health. Cash fell to −$2,875 at wet season close and −$44,088 after day 24. Operating income was $524,622 and expenses $600,610, including $448,320 upkeep, $134,160 salaries, $13,130 work and $5,000 compensation. The $75,988 operating loss excludes setup, incubation and grants.

In a separate run at tick 3320 set ranger, maintenance, cleaning, landscaping, guest_services and security to one post each, leaving both buses and all other roles unchanged. That cut payroll by $850 per day and freed hotel rooms. Across 24 days this variant lost $28,953 and ended with $2,947, 172 patrols versus 322, 196 tours versus 209 and 56 litter items versus 10. One seed does not establish an optimal crew. Keep the operations example fully staffed. The [shipping starter economy](../concepts/park.md) has a separate open balance question and a different layout.

The two starting parks have identical `park prices` output. Admission is $300 for adults, $150 for children and $225 for seniors. All 14 other prices match the catalog, including the safari ($50), balloon ride ($60), fossil museum ($30), plush dinosaur ($50) and resort ($250). See [Game](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/game.gd) and the [catalog export](../../engine/data/export.py). Player price changes belong to the saved park.

## Choices made
Matt clarified on December 16 that the shipping game is the baseline. Compare the same workflow in Godot first and document the benefit of a deliberate difference. A substantial improvement is welcome when supported. The UI still falls short of the shipping game and Matt deferred further UI work. See [engine changes](../engine-changes.md). Keep these gaps visible in the [inventory](../engine-parity.md).

Generated parks derive weather and rain from separate calls to park.rng.at. The GPU uploader references the existing park.map.Map type. The same park module still comes from native/src/standalone.zig. Optional records for grants, exposure, wear and repairs preserve old checkpoint reads. No player saves were edited. No changes to native/src/rng.zig, the module wiring, Zig 0.17.1 or Godot. No Geonomos migration or shared-code removal.

## Tests
Used focused Zig checks per Matt. 37 selected viewer, weather and transport checks passed, along with the guest route closure case. The SDL release build passed --title-test with the model pack and --ui-test on the first dry morning at 1280 × 720. The debug build also passed the 53 steps at 900 × 580. --edit-test on the seed changed the graph and terrain. Screenshots on dellpc are in ~/.cache/dinopark-agents/shots/item-88, including shipping-park, shipping-build, final-before, finalui-history and season-{bridge,storm,dry}. The weather pictures use the same camera at ticks 30600 and 133200.

After the price fix, `python3 engine/data/export.py --check`, 19 focused Zig tests, `engine/operations.sh --viewer`, ReleaseSafe `--title-test` and the 53 steps of `--ui-test` passed. The operations script interrupts the first eligible departure and checks refunds for every party against the fare paid at boarding. The updated 1280 × 720 pictures use the priced and pricedui prefixes.

The map checks cover both directions over a ragged bank for all three widths, elevation over roads, a fallback at a blocked stair, a corner over water, an unaffordable drag, the $5,900 price of a four-lane crossing with approaches, bridge removal, bollard priority, manual gate cleanup and a closed entrance.

The operations, economy, visitors, construction, commands, edit and island scripts passed. The operations run completed 77 shifts, 18 tours, 166 boardings and five requested jobs. Two legacy checkpoints at ticks 3320 and 30600 round-tripped unchanged. The 24-day run produced identical final checkpoint bytes and 56,909 identical event lines across a single-worker run and a run interrupted at 30600 and 86400 with worker count changes. Final digest `cbdfb23c869431898b7a99dd31398732137d87c7cba07260dab555903e518169`. The generated rule tables preserved the starter, all events and the year-end save. The final ReleaseSafe viewer with models passed --title-test and --edit-test (the latter uses the seed only). Screenshots with prefix rulesFinal in the item-88 directory match across Continue and Load. The preview in ~/Documents/ChatGPT/Dinosaur Park Game/Zig Preview has the verified build and starter.

Hatchery follow-up on dellpc. All 41 selected Zig checks, seven exporter tests and the construction, economy and operations scripts passed. Two Edmontosaurus incubated together, a third egg was rejected at capacity, and a blocked release left both hatchlings ready. A new egg started on the completion tick. One successful release and one $600 sale exhausted the pair. A second sale was rejected. Reloading with two pending eggs and again with two waiting hatchlings preserved every event and the final save. The older targeted starter still produced exactly the [RNG trial](geonomos.md) event log and year-end bytes. ReleaseSafe title, Continue, Load and edit checks passed. The dellpc preview has this build.

BLD1 keeps the original 0/1 count and coordinate encoding for existing eggs. A second egg increases that count to 2. Two maximum u16 coordinates mean release later. A sparse NURS section before optional WEAR stores waiting counts by catalog species. Older builds cannot read a park using these new states. The viewer only reads the earliest egg for advice and still sends the targeted hatch order.

## Connected park · December 17

The earlier staffing experiments above used sandbox grants. The [normal opening](../../engine/park.sh) and [year](../../engine/year.sh) below keep the same island, shipping prices and research locks. Use new output directories. In a packaged build, point `PARK_EXE` at the standalone simulator.

| Reproduce | Inspect | Outcome on dellpc |
|---|---|---|
| `engine/park.sh park-run` | `park-run/park.save`, `events.jsonl`, `books` and `research` | Seed 12345, 128 cells, $250,000, $300 adult admission. Opened with Edmontosaurus, served 25 paying guests, collected $6,750 in tickets and $3,840 in other sales. Reached tick 41,200 with four visitors and three species. No grants or loans. |
| `engine/year.sh year-run` | `year-run/result`, `storm.save`, `year.save`, `year.finance`, `year.operations`, `year.visitors` and `year.wildlife` | 24 days with a new crossing, expansion, campaign, closure, road interruption and storm. Ended at tick 172,800 with 219 admissions, eight guests, four live dinosaurs across three species, seven treatments and 44 repairs. |
| `engine/view.sh year-run/year.save --threads 4` | Inspect accounts, guest feedback, staff and work orders | The same checkpoint is playable. After 15 ticks the viewer's checkpoint matched the simulator running on one worker. |

The advertised branch had 103 cumulative admissions and $39,074 income at the comparison, against 100 and $40,021 without advertising. The campaign cost $4,500. Long grass accounted for 15 reports versus 20, distant drinks for four versus three. Branches share their starting state, staffing, layout and prices. Do not infer a rate of return from this one island.

The gates closed at 57,000 and reopened at 60,000. Removing the road at 82,400 and restoring it at 84,600 changed vehicle access. The strike at 147,943 was repaired at 148,065. Resuming at 148,000 kept the same repair, complete event stream and final bytes. The year produced $89,081 of income and $201,850 of operating expenses including $26,200 interest. Closing cash was $46,936 after borrowing $220,000. The $112,769 operating loss is a balance result. The opening and year both use the original prices.

## Viewer and controls

The normal title start pauses for the adviser welcome. Use the bottom row to build, the left dock to manage the park and the minimap and overlays to check access and coverage. The circular brush, two-leg lines, priced groves, garden footprints, selectable rock shapes, staff bollards and bulldozer share their previews with the command validators. Gates slide. A viewing dome can have several separate access tunnels. The hatchery supports two simultaneous eggs, a ready list, release and sale. The guest, finance, campaign, staff, research, journal and notification windows use live state.

Run `engine/view.sh --play-test --threads 4 --size 1280x720 --output /tmp/opening` with a fresh prefix. The automated player uses the normal screens and no grants. At tick 4,380, the first paid admission had arrived and cash was $151,459. Continue recovered the identical park with a dig active. The player followed a locked egg to its missing research, completed the work and released Deinonychus at tick 19,951 with $117,095. The check also borrows and repays money, buys a campaign, closes and reopens and verifies the quoted cost of 11 trees and two giant trees.

The separate 54-step interface run starts at `year-run/year.save`. The Linux preview includes a side-by-side comparison of 27 shipping and Zig views at 1280 × 720. The HQ desk pair shows the original computer menu and the [new desktop](engine-owner.md) requested by Matt. The 13 management tools use the same actions and data as their counterparts in the park. Park Monitor keeps the day, operating profit, cash, visitors, rating and achievements together. The [card table](../../engine/src/ui/office/card_table.zig) is a separate application. The full year above was run through commands. No continuous human playthrough of all 24 days is claimed.

## Left

Keep the general interface and balance passes for later. Compare the actual shipping workflow before changing a screen. The [roadmap](../standalone-roadmap.md) separates healthy checkpoint replays from recovery after a failed or interrupted save. See [demand](engine-demand.md), [research](engine-research.md), [services](engine-services.md), [wildlife](engine-wildlife.md) and [rendering](engine-rendering.md) for their separate checks.
