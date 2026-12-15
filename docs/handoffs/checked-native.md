# Checked native build

Status: done

The test suite loads a ReleaseSafe library, so a broken invariant in the native core fails the test. `bin/` stays the ReleaseFast library that `./play` and the exports load.

## Done

- `92a291d` Claim.
- `3ddb4c5`: `native/build.sh --safe DIR` writes ReleaseSafe only into `DIR` and refuses `bin/`. `tools/test/run_all.sh` builds that library into the run's own project view and runs Godot with `--path` there. `FAST=1` keeps the old path (ReleaseFast in `bin/`, `NO_BUILD=1` skips rebuilding it). CI's nightly suite uses the runner's default, and the `native-libs` artifact stays ReleaseFast. Asserts in `world.zig`, `rows.zig`, `jobs.zig` and the tick in `main.zig`, through `native/src/check.zig`. Notes in `docs/native.md` and `docs/testing-flags.md`.
- `222896b`: `dinotest` loads the ReleaseFast library in `bin/`. A default run refreshes `bin/` as ReleaseFast first (`NO_BUILD=1` skips that refresh and still builds the checked copy). CI passes `NO_BUILD=1` because `native/build.sh all` has just filled `bin/` for the artifact; a linux-only rebuild there would rewrite `bin/dinopark.gdextension` between the build and the upload.
- This commit: the full suite on the checked build, which the cut-off run never finished. 117 of 117 passed. No code change.

## Measured

On `dellpc`, 2026-12-14, `TMPDIR=/home/mja/.cache/dinopark-agents/tmp/grok` (on disk), `-j 4`. The ReleaseFast library was `bin/libdinopark.linux.x86_64.so`, 507656 bytes before any of these asserts and 507656 after. `strings` on it does not contain `native invariant failed`. The checked library in a run directory was 6123992 bytes (debug info kept).

`godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --ticks=4000`, before the asserts, after them on ReleaseFast, and on the checked build, one line:

```
TICKS 4000 browsed=0 dead=0 died=0 habits=1520480191 staff=2,2,1,0,2,2,2,0,0,1 grass=1378.53 gardens=1 manager=Dave/0 money=254476 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=2329 pos=1160.1 needs=15.51 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

`--ticks=400 --rowsum --threads=1` on the same three runs:

```
TICKS 400 rows guests=0 208ccbee animals=-2a45286b4463b39d dinos=5 stock=1 money=252000
```

`tickrates` (the same `--ticks=4000` at 30 and 144 fps) printed one line, and that line matched on the checked build and on ReleaseFast:

```
TICKS 4000 browsed=1 dead=0 died=0 habits=3482228517 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 money=254519 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1484.8 needs=14.88 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

Quick tier, 17 of 17 both ways, each 1 min 58 s:

| | Slowest |
|---|---|
| Checked (default) | nativetest 118s, simtest 73s, tickrates 54s, movetest4 27s, exercisetest 26s |
| `FAST=1` (ReleaseFast) | nativetest 118s, simtest 66s, tickrates 49s, movetest4 23s, savetest 20s |

`nativetest` spent 104.1 s (checked) and 104.0 s (release) comparing 12,536,623 answers. That loop is the GDScript reference, so ReleaseSafe did not move the suite's wall time. `tickrates` passed on both, so the two-frame-rate check still holds.

A temporary `check.holds(false, ...)` in `beginTick` (not committed) made `ticktest` fail: exit status 134, and the log contained `panic: native invariant failed: probe: a tick assert reaches the test log`. The unwinder did not name the Zig frame.

## Choices made

- ReleaseSafe, not Debug. Safety checks stay on and the optimizer stays on. Debug would drop the optimizer. The suite's long test is already the script side of `nativetest`.
- The checked library is a second copy, not a second name in `bin/`. Godot loads whatever `res://bin/dinopark.gdextension` points at for the project path. The runner makes a directory of symlinks to this tree, with a real `project.godot` and its own `bin/`, and passes that to `--path`. `./play`, `tools/setup.sh`, `tools/desktop/build.sh` and `tools/web/build.sh` never pass `--safe`, so they keep ReleaseFast. Replacing `bin/` for the duration of a run would race another agent, and a killed run could leave the shipped library checked.
- The quick tier was the same length on both builds and `tickrates` passed, so the suite stays on the checked build. `FAST=1` is there when a release run is what you want.
- `dinotest` is the one test that does not. Its crowd step has to stay under 20 ms (`scripts/dino_routine_test.gd`, not edited). On this machine, alone, that step was 15.9 ms on ReleaseSafe and 11.5 ms on ReleaseFast. With four tests at once the checked run was 20.4 ms and failed. ReleaseFast at 11.5 ms still has room for that load. So `dinotest` always loads `bin/`, and the other tests, including the nightly suite apart from that one, stay on ReleaseSafe. `dinotest` therefore does not exercise the new asserts.
- `check.holds` is a panic with the invariant's words when `std.debug.runtime_safety` is on, and nothing otherwise. Call sites that ask the engine for an array are inside `if (comptime std.debug.runtime_safety)` so ReleaseFast does not make those calls for the check. The release library's size did not change.

## Tests

```
godot --headless --path . --import
native/build.sh
native/build.sh --safe /tmp/grok8-safe
native/build.sh --safe bin   # exits 64, bin/ untouched
tools/test/run_all.sh -q -j 4
FAST=1 tools/test/run_all.sh -q -j 4
```

`TMPDIR` was `/home/mja/.cache/dinopark-agents/tmp/grok`. Import printed no `SCRIPT ERROR` or `Parse Error`. Both quick tiers: 17 of 17. `refuse` and `nativetest` are in that tier.

Full suite on the checked build before the `dinotest` exception (`run.mVfiMd`, `-j 4`): 116 of 117 passed in 12 min 14 s. The one failure was `dinotest`, exit status 1, not an assert abort: `STOCKCOST` reported 20389 us a frame against the 20 ms budget. `threadguests` (`--rowsum`) passed, twice the same line: `TICKS 2000 rows guests=1454 edb154af animals=3d615b4f68765e77 dinos=30 stock=25 money=1342711`. Slowest: threadguests 176s, threadreserve 155s, vehiclebody 129s, nativetest 116s, hittest 107s.

`dinotest` alone on the checked view (`run.DPhlGS`): pass in 42 s, 15926 us a frame. Alone on ReleaseFast (`run.b4ELIz`, `NO_BUILD=1`, the 507656-byte library): pass in 37 s, 11453 us a frame.

Full suite after `dinotest` loads `bin/` (`run.FoOPFm`, `-j 4`, same `TMPDIR`, under `flock ~/.cache/dinopark-agents/suite.lock` and the GPU lock). Game at `83a658f`. Rebuild of `bin/` first: `libdinopark.linux.x86_64.so` 507656 bytes. 117 of 117 passed in 9 min 17 s. `dinotest` passed in 35 s inside that run. Slowest: threadguests 143s, threadreserve 125s, nativetest 105s, hittest 103s, vehiclebody 89s. Logs: `/home/mja/.cache/dinopark-agents/tmp/grok/dinopark-tests/run.FoOPFm`.

## Left

- `dinotest` loads ReleaseFast, so a broken assert in the livestock step it times is not caught by that test. The other tests still load the checked build.
- `docs/orientation.md` section 5 still says `native/build.sh` only writes ReleaseFast into `bin/`. This task does not edit that file.
- The unwinder does not print the Zig file of a failed assert. The words in the panic are the invariant. A later change could put `@src()` at each call if a file and line in the log is worth the noise.
- More cheap asserts, not done here: a map cell inside the height field (`map.zig`), a guest or animal column index (`guests.zig`, `animals.zig`), a spatial-index bucket (`spatial.zig`), a route's step slice (`route.zig`), a packed-array handle before `items()` (`gdext.zig`).
- `jobs.Lists.ready` still returns without growing when the allocation fails (`catch return`). The next `of(chunk)` then trips the chunk assert on the checked build, and is still an out-of-range index on ReleaseFast.
