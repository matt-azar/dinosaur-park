# Maintenance truck routing on mjapc
Status: done

## Done
Claim 36de2d46. Item-142 landed the clearance filter, exit cache, turn table and turn memo in 0b54e3e4 while we were investigating the same hot path. We tested that implementation on dev at d54316e0 (Dinosaur Park v0.4.0-beta.1). The vehicle and kernel files stayed with their owners. 71eda4a0 added tools/standalone/pacing/trucks.py to generate an isolated comparison build. 146d57f2 recorded smoke checks and the matrix scope. The tool at 531c9695 runs balanced trials and checks every route and digest. 05a190bc recorded the clearance matrix, long replay and reproduction steps. 93cd6d73 recorded the first CPU measurements under load. 10679c4e repeated the measurements with the GPU free and checked mid-trip saves. 895b68d5 recorded the live results and 4493bb5d clarified the process observations.

## Measured
The dispatcher trace on the Stage 5 Showcase save recorded outbound searches at 90,330 and 91,200 and garage return searches at 90,681 and 91,231. All route hashes, parking choices, expansion counts and the simulation digest at 91,678 matched. The cached solver agreed with the original sweep on 297,216 single-edge cases. The 0.8 m variant incorrectly accepted 144 and incorrectly rejected 16. The 1.2 m variant incorrectly accepted 328. The clean replay and all three routes.sh controls matched. A longer comparison ran 21,600 ticks per mode. The same 46 searches succeeded with identical paths, parking and final digest. See the [measurement notes](../perf/maintenance-routing.md).

With the GPU free the median time for four searches fell from 30.129 to 6.365 ms on mjapc. The median maximum simulation tick dropped from 12.410 to 2.892 ms. With a separate viewer open the searches fell from 52.436 to 12.721 ms. Coarser samples saved at most another 0.696 ms across those events under load and had no consistent advantage with the GPU free. Retain the full 0.4 m step.

In four live 941 × 1030 Low runs the dispatch searches took 14.82 and 15.43 ms before, 3.48 and 3.02 ms after. Returns took 7.35 and 7.43 ms before, 2.35 and 1.81 ms after. The two old opening FPS values alone differed by nearly ten. Avoid inferring an average FPS effect from the CPU savings.

## Choices made
Switch only maintenance searches between the previous algorithm from 5b851230, the integrated solver, and two coarser sweeps of that solver. Keep the driver and other callers at the original collision sampling interval in every run.

## Workarounds
Use git archive for each experiment. This isolates timing and artificial changes from shared gameplay files. The timing run used a single LLVM ReleaseFast binary with TRUCK_MODE set per process. A separate interactive viewer used about 86% of the GPU during the first CPU comparison. Repeated the 32 headless trials when it closed. Of nine runs with the live viewer, the first overlapped a screenshot job observed directly before regular sampling began. Process samples showed three further runs overlapping another viewer and one overlapping compilation. Use old3, exact4, old4 and exact5. No competing viewer or Zig build appeared in the measured intervals of those four.

## Tests
Ran python3 tools/standalone/pacing/trucks.py "$scratch" --revision d54316e0 and built src/measure.zig with Zig 0.17.1 ReleaseFast -fno-llvm. Replayed with --threads 1 --warmup 2 --ticks 1450 for TRUCK_MODE old, exact, double and triple. These are smoke checks only. The longer checks used a single LLVM ReleaseFast executable. The checker caught changed path hashes, changed parking, changed final digests, truncated and empty logs.

The targeted Zig 0.17.1 ReleaseSafe native tests imported vehicle_route, vehicle_motion and vehicle_clearance on clean d54316e0. All 51 test entries passed with --test-filter vehicle_route --test-filter vehicle_clearance --test-filter vehicle_motion --test-filter roadside. Run the comparison build with -Mroot=src/truck_clearance.zig and --test-filter "truck clearance matrix" for the additional 2 m and 1.75 m checks.

Follow the [reproduction commands](../perf/maintenance-routing.md#reproduction) for the clean control, two sets of 32 short LLVM comparisons and four long replays. Also checked dev at 05a190bc with the matrix and four short native replays. The four-worker runs agreed with the single-worker results. A restart from tick 90,376, switching from one to four workers, matched the uninterrupted final save byte for byte with both planners.

The native CLI loads staff dialogue and the benchmark does not. Disabling that load in the CLI reproduced the benchmark digest. Changing speed alone left it unchanged.

## Review
Codex@mjapc-truck-review verified the integrated result through 4493bb5d. Corrected rounding, distinguished searches from completed trips, identified staff dialogue data in the state digest and distinguished a directly observed screenshot job from the subsequent process samples. The reviewer confirmed the 64 replay comparisons and all nine live traces. No remaining findings.

## Left
Complete. These measurements cover the two live maintenance events in this fixed Showcase sequence. They do not establish sustained frame rate or rule out all collision issues in custom parks.
