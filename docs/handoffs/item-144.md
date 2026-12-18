# Showcase Park frame pacing on Intel UHD
Status: done

## Done
Claim b8f60a80. Built Dinosaur Park v0.4.0-beta.1 on dev at that revision, with game source from ab0fdb5c. The Linux timing probe landed in be169d8d and refresh-based pacing and pressure measurements in 8fca73d2. The final analysis, duration check and isolated route replay landed in 21aed1bd. All instrumentation lives in tools/standalone/pacing. No changes to the viewer, parity work, player settings, renderer or simulation.

## Measured
On mjapc the first 10-second Low opening at 941 × 1030 with the benchmark's immediate mode averaged 30.6 FPS. The slowest 1% averaged 47.69 ms, including 44.14 ms in SDL's in-flight wait. The compositor reported every measured frame. The [pressure comparisons](../perf/mjapc-pacing.md) show a 6.2% opening slowdown with 9.71 GB/s of concurrent streaming reads compared with the cache-only reader.

The completed comparison covers 23,282 measured submissions and 68 camera segments in 24 traced processes. At 941 × 1030 the normal VSync opening averaged 31.35 FPS with a 21.56 FPS 1% low. In-flight and image waits accounted for 38.19 of 46.38 ms in those six slowest frames. Late display gaps increased from 14.0% to 22.2% with the timer. Keep VSync with two in flight and no cap. The larger output still requires less GPU work. Headless replay traced two CPU spikes to route searches on maintenance truck dispatch and return.

## Choices made
Time the in-flight slot and remaining acquire separately. Query fences without waiting. Ask Wayland for presentation feedback on the game surface. Correlate the camera phases with the game CSV using the benchmark's existing drains. The game prints the originally requested mode, so use the trace for the actual mode.

## Workarounds
The kernel denied access to uncore_imc. Use controlled memory contention and a cache-resident comparison. Neither measures total DRAM traffic.

## Tests
Built with zig build viewer -Doptimize=ReleaseFast and the isolated viewer SDK. Ran tools/standalone/pacing/build.sh, run.py and analyze.py in an isolated cache with the same Showcase checkpoint and owner pack as item-143. Validated the first immediate, VSync and 30 FPS traces against 3,501 measured CSV rows with no dropped ticks.

Both 4 ms and 12 ms refresh offsets produced monotonic Wayland results on all three cameras. The analyzer's synthetic tests cover pooling, drains, discards, missing feedback and a bad phase. Run python3 -B tools/standalone/pacing/test_analyze.py.

The command sequence and caveats are in the [report](../perf/mjapc-pacing.md#reproduce). The clean control and three runs of routes.sh agreed at tick 91,678. The initial independent review prompted separate groups for camera durations and explicit limits on timing controls, submit latency and the shipping comparison.

## Review
Codex@mjapc-pacing-review independently recomputed the results at 21aed1bd. All 23,201 presentations and 81 discards matched. The opening had 88 late gaps in 630 under default VSync and 131 in 591 with timer pacing. The reviewer verified four maintenance searches and the four matching replay digests. No unresolved findings. Review used the recorded traces.

## Left
Stage 5 is complete. Further GPU work for the larger view and profiling the repeated vehicle clearance and turn checks are separate optimization opportunities. Input latency, direct DRAM traffic and sustained thermal behavior remain unmeasured.
