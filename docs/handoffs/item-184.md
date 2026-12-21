# Long routes on the Huge island

Status: done

Claude@cloud-p0912t, December 21, 2026. Backlog item-184 (Matt, December 20): after the 768-cell Huge island, check whether long routes hitch, and do the A* follow-ups in [pell-lab](../perf/route-keys/pell-lab/README.md) only if they do. **They do not hitch. The follow-ups were not done.** No game code changed.

## Done

- `a3b253b` claim. This note and the finished record. The timers below were local throwaway patches, not committed.

## Measured

Cloud VM, four CPUs, the `park` simulator built ReleaseFast from `0.5.0-dev` at `e4bf805`. Islands from `park new 7 768` (`--mode reserve`, and `--stock full` for the crowded case). Times are wall-clock timers around `route.find` and around each `Simulation.step`.

| Case | Ticks | Mean tick | Worst tick | Routes | Mean route | Worst route after the first |
|---|---|---|---|---|---|---|
| Reserve, 94 dinosaurs (the founder set) | 54,000 (1 game hour) | 0.07 ms | 8.7 ms, tick 0 only | 19,672 | 5 µs | 1.2 ms |
| Reserve, full stock (1,240 dinosaurs) | 54,000 | 1.1 ms | 10.5 ms, tick 0 only | 181,964 | 5.6 µs | 3.2 ms (13,744 cells expanded) |

- No tick after the first passed 8 ms. Routes were 1.7% of tick time in the full reserve.
- Tick 0 pays for the search scratch on first use (about 4 ms for 589,824 cells). It falls inside loading. Not worth moving.
- Random cross-island pairs, the worst case the game never asks for in a row: dinosaur (400 pairs) median 0.04 ms, p99 4.8 ms, worst 8.2 ms (59,513 cells expanded, a route around a lake). The `vehicle` and `bus` kinds of `route.find` reach 13 ms, but the game no longer calls them. Only tests and `park route` do.
- Vehicles in the game plan with their own body-aware search (`src/game/vehicles/vehicle_route.zig`), capped at 4,096 expansions, so its cost does not grow with the island. On an empty 768 map a 690-cell leg took 0.7 to 1.0 ms. A leg that has to detour about 1,400 cells to a far gate exhausted the cap in 4.5 to 5.1 ms and failed. The dispatcher then sends the worker on foot, so this is a limit on long detours, not a hitch.

## Choices made

- No Tracy capture. The item asked for one, but the route search already has a Tracy zone and direct timers give the same figure in the simulator without a GPU. A capture on `dellpc` or `mjapc` would add the frame around it.
- The pell-lab follow-ups (pairwise heap select, move masks, pruning) stay parked. The best they measured was about 40% off search time, which here would save well under 1 ms in the worst tick.

## Tests

None needed: no code changed. To repeat, wrap `route.find` and `Simulation.step` in `clock_gettime` and run `park run FILE 54000` on the islands above.

## Left

- Not measured on Matt's machines.
- If staff on Huge ever fail to drive to exhibits with a far gate, the 4,096-expansion cap in `vehicle_route.zig` is why. That is a behavior question for Matt, not a frame-rate one.
