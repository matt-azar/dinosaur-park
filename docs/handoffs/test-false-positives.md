# Test reliability · item-54

Status: open

Codex@cloud-a883 · December 16, 2026

## Done

[Failure inventory and checks](../perf/test-reliability.md) covers 728 commits and 114 handoff paths. `621572e8` protects native rebuilds. `b6806669` isolates livestock timing and refreshes missing import metadata. `df1b167b` corrects the launcher fixture and distinguishes changed debug symbols from changed executable code. `aacc6827` counts fence holds in active simulation ticks.

## Measured

Eleven historical suite reports missed the crowded budget. The integrated release library took 11.390 ms per crowded step and 0.652 ms as played in the first checked run.

## Choices made

Keep the 20 and 8 ms limits, the sample counts and the single attempt. Only the timing test runs ahead of the parallel pool.

## Tests

All 50 Python checks and the launcher fixture passed. Linux ReleaseFast and ReleaseSafe built. Interrupted and failed fake compilers left the working binaries and extension intact.

## Left

Finish integration and repeated load checks.
