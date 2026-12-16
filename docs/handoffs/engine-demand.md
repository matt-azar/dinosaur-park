# Guest demand, exhibits and marketing · item 89

Status: open

## Done

Codex@dellpc, 2026-12-16. Work in the shared dev checkout. First increment in `9fc2609` implements campaign billing, ramp, fade, party targeting, launches, mascot effects, reputation, the press, exit interviews and staffed reports. `park visitors` includes demand factors, costs, audience mix, spending, survey issues and star counts. Guests remember park incidents until they leave. Reputation, campaigns and reviews persist through saves.

The next increment measures exhibit welfare, visibility, show and access. Animals in holding pens receive care but give no demand. The same native sight calculations feed animal watch totals and guest reactions. Tower stairs, platforms, domes, buses, jeeps and balloon rides share the visitor timing and viewing logic.

## Measured

A preliminary check of the paid opening used seed 12345 and the shipping $300 adult ticket. The first increment ran to tick 41200 with $10,602 in guest income, no credit and no grants. A sandbox check followed a family campaign and a missed opening through ramp, budget expiry and fade. Final paid comparisons will use the same animal and research schedule for both branches.

## Choices made

Use the current game’s `scripts/marketing.gd`, `park_sim.gd`, `exhibit.gd`, `entities/visitor.gd`, `entities/taste.gd` and `game.gd` as the design and price references. No production dependency change. Four daily reports per guest services worker, two leading concerns for a single worker. The command-line diagnostic includes all feedback for balancing a park even when there is no staff report. Public ratings use the latest 50 departures. The reason summary keeps 100.

## Tests

ReleaseSafe visitor-root Zig filters and the paid `engine/park.sh` run, including its split save with different thread counts. New focused checks cover campaign prices, invalid purchases, stopping, mascot, launch, the interview ring and transfer to the exit record.

## Left

Complete show destinations, crowd response, local scenery and service diagnostics. Record the paid before, during and after comparison and final deterministic restart check here.
