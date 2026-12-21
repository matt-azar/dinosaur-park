# Staff vehicles drive long detours on Huge

Status: done

Claude@cloud-p0912t, December 21, 2026. Item-209. Matt (December 21): "Fix long routes in huge", after [item-184](item-184.md) found that a ranger whose job lies behind a long fence with a far gate gave up and walked.

## Done

- `src/game/vehicles/vehicle_route.zig` (in item-142's broad `src/game/` claim, a small independent edit under rule 13):
  - **Cause.** The body-aware search stops at 4,096 expansions. After 2,048 it builds a `Guide`, a breadth-first distance map from the goal, but that map's queue stopped at 65,536 cells. On a Large or Huge island a long detour got no guide and ran out of budget.
  - The guide's queue now holds every cell.
  - Once the guide reaches the start, the budget rises to 6 expansions for each step of the guided way, up to 16,384 (`guided_expansions`, `guided_most`). It stays 4,096 for everything else.
  - If the vehicle zones are already flooded and the start has no zone, or the goal's zone differs from the start's, the guide is skipped. The flood could not reach the start anyway, so the result is the same flooded or not.
  - A guide cell's position comes from one division instead of five. `builtBeside` reads the flags directly. Same order, same values.
  - The penalty for a cell the guide never reached is 2^20 steps (was 65,536), more than any way across the largest map.

## Measured

Cloud VM, four CPUs, `0.5.0-dev`, ReleaseFast, a throwaway test on an empty 768-cell map with a fence across the whole island and one gate near the edge (`solve` with the default budget).

| Case | Before | After |
|---|---|---|
| Open ground, 156 to 690 cells | 0.2 to 1.0 ms | the same (no guide) |
| Behind the fence, 700 to 1,750 cells of driving | failed after 4.5 to 5.1 ms | found, 16 to 27 ms (the guide flood is most of it) |
| No gate, zones flooded | failed, 4.5 to 5.1 ms | failed, 1.9 to 2.6 ms |

Planning happens once per dispatch, not per frame, so a detour this long costs about one late frame at 60 fps when a crew sets out. The test fence crosses the whole island, the worst case. An exhibit-sized detour floods far fewer cells. Most of the flood's cost is `park.route.vehicleSteps` per cell. A cardinal-only variant in `src/kernels/route.zig` would cut it further if this shows up on Matt's machines.

## Choices made

- Searches that succeeded before take the same route: the budget only grows, and the guide is identical wherever the old 65,536-cell queue did not fill (any map of 256 cells or fewer). Strictly, the larger penalty for unreached cells could reorder the search only if a guide distance passed about 59,000 steps on a 256 map, which takes a fence maze over the whole island. Large and Huge saves where the old guide gave up can now drive a different, guided way, so their replays can differ from before.
- Road legs (parking, driving home) still have no guide. Their 4,096-expansion budget was not changed.

## Tests

- `tests/run_all.sh -q`: ENGINE PASS (9 min).
- The `vehicle_route.zig` and `traffic_test.zig` tests are not reached by `zig build test` (nothing imports them from a test block). Run them with a temporary `_ = @import("game/vehicles/vehicle_route.zig");` and `traffic_test.zig` in `src/unit.zig` and a filtered test step (`.filters = &.{"vehicles"}`): 113 of 113 pass. Wiring them into `zig build test` is left to whoever owns `src/unit.zig`.

## Left

- Independent read-only review (Claude subagent) of the first version: it found that skipping the guide when the goal has no zone made the result depend on whether zones were flooded yet (a goal on a footbridge or water cell), and asked for a ceiling on the raised budget. Both are fixed as described above. A second read-only review of `5e87526` found no bugs ("ok with notes": the penalty note above, and that maintenance, medic and security legs on Huge can still pay the full flood when zones are not flooded yet and no way exists).
- Not measured on Matt's machines or on a built-up Huge park.
- Head-on standoffs on a narrow path are item-210, a separate thread.
