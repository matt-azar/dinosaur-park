# Maintenance truck routing on mjapc
Status: open

## Done
Claim 36de2d46. Item-142 landed the clearance filter, exit cache, turn table and turn memo in 0b54e3e4 while we were investigating the same hot path. Test that implementation on dev at d54316e0 (Dinosaur Park v0.4.0-beta.1). Leave vehicle and kernel files with their owners. 71eda4a0 added tools/standalone/pacing/trucks.py to generate an isolated comparison build. 146d57f2 recorded smoke checks and the matrix scope. The tool at 531c9695 runs balanced trials and checks every route and digest. 05a190bc recorded the clearance matrix, long replay and reproduction steps.

## Measured
The first four one-thread replays of the Stage 5 Showcase save all dispatched at 90,330 and 91,200 and returned at 90,681 and 91,231. All route hashes, parking choices, expansion counts and the simulation digest at 91,678 matched. The cached solver agreed with the original sweep on 297,216 single-edge cases. The 0.8 m variant incorrectly accepted 144 and incorrectly rejected 16. The 1.2 m variant incorrectly accepted 328. The clean replay and all three routes.sh controls matched. A longer comparison ran 21,600 ticks per mode. The same 46 searches succeeded with identical paths, parking and final digest. See the [measurement notes](../perf/maintenance-routing.md).

The four searches cost median 52.436 ms before and 12.721 ms after the change on mjapc. The median maximum simulation tick dropped from 21.462 to 6.107 ms. Coarser samples saved another 0.339 to 0.696 ms across the four events. Retain the full 0.4 m step.

## Choices made
Switch only maintenance searches between the previous algorithm from 5b851230, the integrated solver, and two coarser sweeps of that solver. Keep the driver and other callers at the original collision sampling interval in every run.

## Workarounds
Use git archive for each experiment. This isolates timing and artificial changes from shared gameplay files. The timing run used a single LLVM ReleaseFast binary with TRUCK_MODE set per process. A separate interactive viewer used about 86% of the GPU during CPU comparisons. Left that session alone. Built the release viewer, deferred fresh GPU timings until the machine is free.

## Tests
Ran python3 tools/standalone/pacing/trucks.py "$scratch" --revision d54316e0 and built src/measure.zig with Zig 0.17.1 ReleaseFast -fno-llvm. Replayed with --threads 1 --warmup 2 --ticks 1450 for TRUCK_MODE old, exact, double and triple. These are smoke checks only. The longer checks used a single LLVM ReleaseFast executable. The checker caught changed path hashes, changed parking, changed final digests, truncated and empty logs.

The targeted Zig 0.17.1 ReleaseSafe native tests imported vehicle_route, vehicle_motion and vehicle_clearance on clean d54316e0. All 51 test entries passed with --test-filter vehicle_route --test-filter vehicle_clearance --test-filter vehicle_motion --test-filter roadside. Run the comparison build with -Mroot=src/truck_clearance.zig and --test-filter "truck clearance matrix" for the additional 2 m and 1.75 m checks.

Follow the [reproduction commands](../perf/maintenance-routing.md#reproduction) for the clean control, 32 short LLVM comparisons and four long replays. Also checked the current dev integration at 05a190bc with the matrix and four short native replays.

## Left
Obtain independent review. Fresh isolated GPU and presentation timings need a free device. No live FPS claim.
