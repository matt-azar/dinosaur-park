# Review of Codex's engine work, 2026-12-16
Status: open

Review of Codex's commits from 06:56 UTC to b047f786 (228 commits, about 54k lines: the whole of `engine/` plus `native/src` changes), for Matt. Read against the guardrails in `docs/engine-changes.md` and Matt's 21:05 UTC message to Codex: the shipping game is the baseline and reference, broad changes only for clear wins. The findings under Left are for Codex (item-88 and after) and the coordinator to turn into items.

## Done
- 233b2e6c: the `engine` row of `run_all.sh` failed at b047f786 (383 of 385 Zig tests): f0c80ce2 made `Preferences.labels` default to false, and two preference tests still expected the old default. Fixed the expectations. `tools/test/engine.sh` now also runs `engine/resources.sh --check` (the embedded `game.json` matches `scripts/game.gd`) and the seven headless scenarios (`engine/{economy,visitors,operations,construction,commands,edit,island}.sh`, about 6 s), and runs on its own outside `run_all.sh`.
- 8f350c78: American spelling in four engine comments and one loop variable.

## Item 88 follow-up · December 16
- 2 and part of 3. aee6fd0 and 3e2d5df removed example debt, retained shipping prices and added Grants. 4b84660 protects the entrance. Both incubators work, with saved waiting hatchlings and later sale or release by command. The targeted viewer workflow and other gaps in 3 remain.
- 4 and part of 10. e6f6897 exports Staff, ParkSim, Wildlife, DinoModel, Season, Events and model measurements. The shared resource check compares both generated files. This checks inputs only. End-to-end rule comparisons and key bindings remain open.
- 5 and 6. 6fe21a1 improves vehicle motion and yielding. Consolidating path searches remains open. The engine still uses a heading-aware search for service vehicles. Check gate turns, workshop access and blocked trips when comparing it with the native routes.
- 7. fe8682f added recovery on a returned play error, scoped exit confirmation and isolated unreadable, truncated and newer-version slots. Graphics allocation failures and settings rollback remain open.
- 9. Staff can finish assigned repairs and care with negative cash. A contractor needs funds. The entity removal scan remains open. See [park management](engine-management.md) for the measured runs.

## Measured
- `run_all.sh -k '^engine '`: 1 of 1 passed in 255 s with a warm Zig cache (about 5 min cold on 4 cores; the root test compile takes about 1 GB).
- Game quick tier at b047f786: 18 of 18. `threadguests`, `threadreserve`, `nativeshow`, `vehiclebody`: 4 of 4.
- `native/src` built for x86_64 and wasm32 at b047f786; `zig test native/src/standalone.zig` 7 of 7.

## Choices made
- Only the failing test and spelling were fixed. Everything under Left changes behavior, saves or ownership, so it is Codex's or Matt's.

## Tests
`tools/test/run_all.sh -k '^engine '` (or `bash tools/test/engine.sh` from the repository root), `tools/test/run_all.sh -q`.

## Left
Ranked, most important first.

**Baseline: the engine still differs from the shipping game without a log line**
1. Default keys (`engine/viewer/preferences.zig:14-55` against `scripts/keys.gd`): F is Finances (game: Fence), G Guests (Rocks), I Hatch (Inspect), P Repay loan (Path), O open or close the park (Dig pond), Tab next animal (walk mode). F5 and F9 are tested as keycodes (`view.zig:963`, `977`) and refused as bindings (`preferences.zig:100-103`), against the rule that every key but Esc, the conversation numbers and the mouse can be changed.
2. The Staffed park start still borrows $210,000 (`engine/examples/operations.json:115`, $2,100 a day in interest; the attractions example borrows $90,000). Its prices were put back to the game's in 941c167a. The credit line is a logged engine feature, but a start state the game never has is not.
3. Rules that differ and are not in `engine-changes.md`: land costs $10 per changed vertex (`economy_land.zig:88-91`; the game charges by height moved or brush area, `build_tool.gd:364-366`); one egg per hatchery with the release spot fixed at purchase (`construction.zig:157-173`; the game has two and releases later); an entrance can be demolished, the HQ cannot while an entrance stands, buildings in use cannot be demolished (`construction.zig:124-141`); only grown animals in exhibits can be sold (`economy.zig:153`); forest is cleared at the landing (`generation/forest.zig:140`; trees reach the shore in the game); the ground brush is a rectangle that refuses bad cells (`edit_ground.zig:1-2`; the game's is a circle with falloff); finance drops Research, Theft, Rewards, Medical and Grants and the history has no rating (`finance.zig:12-33`, while `engine-economy.md` says it uses the game's categories).
4. Constants copied by hand with no drift check: wages, crews, rent and commute from `staff.gd` (`economy_payroll.zig`), arrivals from `park_sim.gd` (`visitor_arrivals.zig:361-367`), keys, `Wildlife.CHASE`/`HUNT_REST` (`behavior.zig`), the `Wildlife.ECO` lifespans and `DinoModel.BODY` (`hatch.zig`). Only `game.gd` goes through `export.py`. Export the rest the same way so the drift check covers them.

**One copy of shared Zig (guardrail)**
5. `engine/vehicle_route.zig:118-176` is a second vehicle route search (A* over cell and heading, its own costs). It leaves out the game's `BESIDE_BUILT`/`BETWEEN_BUILT` (`native/src/route.zig:254-258`, Matt 2026-12-15: vehicles drove through buildings), so engine trucks route differently. Not in the overlap audit. Use `route.find(.vehicle)` and `DriveWay.find` (`native/src/body_route.zig`).
6. Also still second copies: the bus Dijkstra and road union-find (`bus_map.zig:88-120`, `212-262`; `route.find(.bus)`, `route.zoneOf`), BFS in `visitor_path.zig` and `guest_routes.zig`, the island generator (`generation/terrain.zig`, no erosion, so engine islands lack the valleys Matt asked for on 2026-12-11), driving (`vehicle_motion.zig`, 722 lines from `drive.gd`, whose `Traffic.scan` at 182-232 loops over every entity for each vehicle each tick instead of asking the spatial index), foot planting (`viewer/dino_rig.zig:509-673` from `dino_feet.gd`).

**Saves and frame time in the viewer**
7. An error during play leaves without the exit save (`view.zig:2049`, up to a day since the autosave). One unreadable `.dps` file stops every save, autosave and Continue (`slots.zig:204-207`: only FileNotFound is skipped). A damaged auto or quick slot of a park stops every later save of that kind (`slots.zig:258-268`). After one failed exit save, later quits leave unsaved without asking (`view.zig:2052`, `retry` never resets). Saves from a newer slot version show as damaged with a Delete button (`slots.zig:90`). A render target that fails to allocate after a graphics change is fatal, and the setting is already saved, so the game will not start again (`view.zig:770-773`, `gpu.zig:385`).
8. The autosave hashes the save twice, scans every slot header and syncs on the main thread (`view.zig:1337`; the Godot game autosaves on a worker). Every edit rebuilds and uploads the whole island mesh (`view.zig:293`, `401`). Not timed.
9. A crew whose repair or care the park cannot pay for stays at work until the order expires a day later (`dispatch.zig:167`). Each removal scans every entity (`entities.zig:212-214`, `population.zig:321-327`).

**Tests**
10. No test compares the engine's own rules (economy, visitors, staff, construction, hunting, hatching) with the game's: `check.sh verify` replays only the native kernels both sides share, and the rest checks the engine against itself. The test in `tools/engine-experiment/walk.zig` runs nowhere. No test was removed or weakened in the range.

**Docs and handoffs**
11. item-78 is marked done while `engine-parity.md` calls the interface partial with no item for the rest (item-76's done-when). The parity list lacks the helicopter gun, the rifle and iron sights, hit shapes, axe damage, the cabin and foraging, building books, the build menu's pictures and hover cards, the developer tools submenu and the meat rebate. `engine-economy.md` says each crew building fills its posts (vacancies are now `ops.vacancies`). The item-98 sky line in `engine-changes.md` predates the day cycle and weather.
12. `native/src/guest_kernel.zig:487` calls `@import("root").guestViewPosition` and `storage.zig` picks its host by `@hasDecl(root, "park_host")`: a root without them fails to compile. `docs/native.md` does not cover `storage.zig`, `owned.zig`, `standalone.zig` or `jobs.start`. Worth settling with item-100 (the core apart from the game).

The `native/src` changes themselves (storage host swap, `stockPose` and pose extraction, the standalone worker pool in `jobs.zig`, `owned.zig`) were judged safe: no change to the shipped game's behavior or kernel contracts, no version bump needed.
