# Test hygiene (codex-44)
Status: done

## Done

- `bebed65` claimed the render count exit, livestock timing and suite checks.
- `2a7a2a2` Render count now frees its off-tree Benchmark in `_exit_tree`, including when the window closes early.
- The timing subagent traced `stock_move` to `jobs.each` and reviewed how to count all its work on one thread. Read-only, no separate measurements.
- `3a7c3c1` Dinotest now measures both livestock loops on the calling thread. The test logs CPU and elapsed time and restores the previous thread count after each loop.
- `b68cbcd` The suite rejects Godot exit diagnostics for leaked ObjectDB instances or resources still in use, even after a PASS line.

## Measured

### Render count

On dellpc, `./play --verbose -- --rendercount --rcquick --preset=1 --nohud` under the GPU lock on the GTX 1660 Ti completed six shots both times (351 guests, 30 dinosaurs, 161 buildings). Before, Godot listed a Node, GDScript and GDScriptNativeClass, with `res://scripts/benchmark.gd` still in use. After, no leaks or resource errors. With `godot --headless --verbose --path . -- --rendercount` both runs exited cleanly with the expected renderer requirement, before allocating the helper.

### Livestock

ReleaseFast before the timing change, means in microseconds per step (crowded, as played). Alone 10,307 and 551. With nativetest and nativeshow at -j 3, 11,038 and 611. The reported 23.7 ms failure did not recur in these runs.

After, same 1,000 animals, 764 walking after release. Means in microseconds per step.

| Run | Crowded CPU | Crowded elapsed | As played CPU | As played elapsed |
| --- | ---: | ---: | ---: | ---: |
| Alone | 10,527 | 10,594 | 654 | 656 |
| Three tests on CPU 0 | 11,663 | 35,524 | 724 | 1,924 |
| Locked suite, -j 4 | 13,283 | 13,395 | 825 | 833 |

## Choices made

- Keep the camera helper outside the tree so its own benchmark never starts. Its owner handles cleanup, with no changes to game shutdown.
- Keep every step and the strict means below 20,000 and 8,000 us. Repeating a loop in place would give later samples a dispersed herd. Use Linux thread CPU time and run movement jobs on that thread only while measuring so no worker cost escapes the clock. Use elapsed time if the counter is missing or stalls. Keep the shipped ReleaseFast library and existing TESTS line.

## Tests

Baseline quick 17/17. Baseline dinotest alone and `FAST=1 tools/test/run_all.sh -j 3 -k '^(dinotest|nativetest|nativeshow) '` passed. Render count import, both verbose exits and quick (17/17) passed.

Timing import, standalone dinotest and quick (17/17) passed. Forced contention with `FAST=1 taskset -c 0 tools/test/run_all.sh -j 3 -k '^(dinotest|nativetest|nativeshow) '` passed 3/3.

Exit guard checked with `bash -n tools/test/run_all.sh` and by replaying the two GPU logs’ completion and exit lines through `run_one`. Before failed on the ObjectDB warning, after passed. Quick with the guard passed 17/17. `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 10 min 7 s with no leaks.

## Left

The artificial one-spot release has one very expensive step (1.19 seconds elapsed even alone). The budget guards the mean and leaves individual hitches visible in the log. Livestock simulation changes are outside this task.
