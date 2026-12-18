# Showcase Park frame pacing on Intel UHD
Status: open

## Done
Claim b8f60a80. Built Dinosaur Park v0.4.0-beta.1 on dev at that revision, with game source from ab0fdb5c. The Linux timing probe landed in be169d8d. All instrumentation lives in tools/standalone/pacing. No changes to the viewer, parity work, player settings, renderer or simulation.

## Measured
On mjapc the first 10-second Low opening at 941 × 1030 with the benchmark's immediate mode averaged 30.6 FPS. The slowest 1% averaged 47.69 ms, including 44.14 ms in SDL's in-flight wait. The compositor reported every measured frame. The [pressure comparisons](../perf/mjapc-pacing.md) show a 6.2% opening slowdown with 9.71 GB/s of concurrent streaming reads compared with the cache-only reader.

## Choices made
Time the in-flight slot and remaining acquire separately. Query fences without waiting. Ask Wayland for presentation feedback on the game surface. Correlate the camera phases with the game CSV using the benchmark's existing drains. The game prints the originally requested mode, so use the trace for the actual mode.

## Workarounds
The kernel denied access to uncore_imc. Use controlled memory contention and a cache-resident comparison. Neither measures total DRAM traffic.

## Tests
Built with zig build viewer -Doptimize=ReleaseFast and the isolated viewer SDK. Ran tools/standalone/pacing/build.sh, run.py and analyze.py in an isolated cache with the same Showcase checkpoint and owner pack as item-143. Validated the first immediate, VSync and 30 FPS traces against 3,501 measured CSV rows with no dropped ticks.

Both 4 ms and 12 ms refresh offsets produced monotonic Wayland results on all three cameras. The analyzer's synthetic tests cover pooling, drains, discards, missing feedback and a bad phase. Run python3 -B tools/standalone/pacing/test_analyze.py.

## Left
Complete the queue, display pacing, larger-output, first-person and shared-memory comparisons. Publish reproduction instructions and get focused graphics review.
