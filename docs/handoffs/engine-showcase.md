# Item 107 · Standalone starting parks
Status: done

Codex@dellpc · December 17, 2026

## Done

- `9bd5b991` recorded the survey. `9687f1f8` fixed buses leaving storage and jeeps clearing their platform. The [damaged save and resume](engine-recovery.md) produced identical bytes at tick 90,976.
- `0cf17411` added `park starter --save NEW` and `park showcase --save NEW`. Both commands use the same simulation and save writer as a played island. The desktop and browser builds can ship the same two files.
- The [editable survey](../../engine/examples/showcase/README.md) supplies the grounds, structures, lots and residents of the hand-edited park described in [Main menu](../main-menu.md). The builder publishes all map layers together, pairs the dome and its hut, computes gates, staff posts and routes and releases the residents into four exhibits.
- `75318a98` runs the park through the first 3,826 ticks of Day 13 on seed 3. All 13 technologies and the dinosaur studies are complete. Genomes range from 60% to 100%. Three teams are at Cypress Bend, the mascot is Triceratops and the standard adult ticket is $300.
- `c3c9f935` separates adult founders from animals hatched in the park. Every species counts toward the full roster. Eight species qualify for hatch medals, including the three surviving initial youngsters. The opening has no journal entries or story progress.
- A depot that fronts a narrow curb can now place an empty bus on the first clear straight stretch of its route. On wide roads, drivers leave enough room for the full bus beside the platform. Safari jeeps hold the narrow track through the station until the rear clears. Security and medical carts brake earlier for tight corners.

## Measured

| Entry | Staffed Park | Showcase park |
|---|---:|---:|
| Island | 128, seed 12345 | 192, seed 3 |
| Tick | 3,320 | 90,226 |
| Buildings | 44 | 161 |
| Dinosaurs | 7 | 30 |
| Guests | 11 | 215 |
| Cash | $42,230 | $960,940 |

The showcase had 87 paying parties, $53,850 in ticket sales, 170 additional purchases, 181 exhibit views, 12 bus calls and 52 boardings. Five passengers were riding the first safari. After another 3,560 ticks it reached Day 14 with 287 guests, 30 dinosaurs, 27 bus calls, 113 boardings and four completed safaris for 15 guests. Day 13 operating profit was $51,712.

## Choices made

- Keep Staffed Park in sandbox mode with the existing grants and incubation queue from `examples/operations.json`. The showcase is a regular paid park. The menu opens a read-only starting file and player progress goes into a separate save.
- Keep all 161 surveyed sites and rotations. The building system requires level foundations, including shared corners. Across 139 groups of touching foundations, 15 needed changes. Averaging the unshared samples adjusted 292 corners by at most 0.691 m.
- The opening statement records $579,864 in inherited capital over the initial $250,000. Live simulation added $131,076 net through the morning. There is no historical sales estimate or debt. Earlier guest reviews and individual staff histories start fresh.
- In this park a zero birth tick represents an adult founder. Initial young use the first tick. Later births retain their ages in simulation ticks. All have new resident IDs and social groups, and no invented parent IDs.

## Tests

Ran both commands with new output files, then `park verify` on each and on the Day 14 continuation. The resumed simulation reported the same digest as reloading its next save. Focused checks covered buses, shuttles, safari loops and boarding, narrow turns, security, opening medals and a subsequent Edmontosaurus hatch. Checked the answers from `park advice`, the paid ledger, active research, guest visits and story state.

## Left

The real workers and queues can leave repairs pending. During the measured opening one empty maintenance truck met the other truck head-on on a narrow path and returned to base after the traffic timeout. Both trucks completed six jobs by Day 14. No public ride hit that timeout or required refunds. Rebuild the two starting files with the same revision as the release binaries.
