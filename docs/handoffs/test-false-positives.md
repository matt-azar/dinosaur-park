# Test reliability · items 54 and 55

Status: done

Codex@cloud-a883 · December 16, 2026

## Done

[Failure inventory and checks](../perf/test-reliability.md) covers 728 commits and 114 handoff paths. `621572e8` protects native rebuilds. `b6806669` isolates livestock timing and refreshes missing import metadata. `df1b167b` corrects the launcher fixture and distinguishes changed debug symbols from changed executable code. `aacc6827` counts fence holds in active simulation ticks.

`82525a10` fixes a real herd formation spike uncovered by running the timing test under load. [Herd formation](../perf/animals.md#forming-herds-after-a-crowded-release) gives the algorithm and comparison recipe.

## Measured

Eleven historical suite reports missed the crowded budget. The integrated release library took 11.390 ms per crowded step and 0.652 ms as played in the first checked run.

A loaded run with the isolated slot still took 2.47 s in one simulation step. In the instrumented pair, the first full herd update fell from 1.095 s to 40.6 ms and 1,442 snapshots of herd assignments agreed.

## Choices made

Keep the 20 and 8 ms limits, the sample counts and the single attempt. Only the timing test runs ahead of the parallel pool.

## Tests

All 50 Python checks and the launcher fixture passed. Linux ReleaseFast and ReleaseSafe built. Interrupted and failed fake compilers left the working binaries and extension intact.

The [repeat table](../perf/test-reliability.md#repeated-release-tests) gives the five stable checks per test and the original timing failure. Repeat the workflow tests with `python3 -m unittest discover -s tools/test`, `python3 -m unittest discover -s tools/agents` and `tools/test/play_gpu_test.sh`.

The [integration runs](../perf/parallel-review.md#integration-runs-on-december-16) at `17b0836f` passed 18/18 quick, 14/14 focused, 16/16 release regression checks and 128/128 checked.

## Left

Keep monitoring the worst individual herd step. The [timing series](../perf/test-reliability.md#repeated-release-tests) separates that measurement from the original mean budgets.
