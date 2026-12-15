# Test hygiene (codex-44)
Status: open

## Done

- `bebed65` claimed the render count exit, livestock timing and suite checks.
- Render count now frees its off-tree Benchmark in `_exit_tree`, including when the window closes early.
- The timing subagent traced `stock_move` to `jobs.each` and reviewed how to count all its work on one thread. Read-only, no separate measurements.

## Measured

### Render count

On dellpc, `./play --verbose -- --rendercount --rcquick --preset=1 --nohud` under the GPU lock on the GTX 1660 Ti completed six shots both times (351 guests, 30 dinosaurs, 161 buildings). Before, Godot listed a Node, GDScript and GDScriptNativeClass, with `res://scripts/benchmark.gd` still in use. After, no leaks or resource errors. With `godot --headless --verbose --path . -- --rendercount` both runs exited cleanly with the expected renderer requirement, before allocating the helper.

### Livestock

ReleaseFast before the timing change, means in microseconds per step (crowded, as played). Alone 10,307 and 551. With nativetest and nativeshow at -j 3, 11,038 and 611. The reported 23.7 ms failure did not recur in these runs.

## Choices made

- Keep the camera helper outside the tree so its own benchmark never starts. Its owner handles cleanup, with no changes to game shutdown.

## Tests

Baseline quick 17/17. Baseline dinotest alone and `FAST=1 tools/test/run_all.sh -j 3 -k '^(dinotest|nativetest|nativeshow) '` passed. Render count import, both verbose exits and quick (17/17) passed.

## Left

Check the livestock step budgets under contention and check the full suite for other exit leaks.
