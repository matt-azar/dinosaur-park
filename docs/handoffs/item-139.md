# Showcase Park on Intel UHD
Status: done

## Done
Claim 345ca1e1. [Profile and reproduction procedure](../perf/mjapc-showcase.md) in 83b4e9f3. No changes to production code.

## Measured
Dinosaur Park v0.4.0-beta.1+g425b21e5 on mjapc. Low opening 22.3 FPS, lake 33.7, shops 42.0, walk 46.6. Rendering saturated the shared GPU. Foliage and ground shading are priority targets.

## Choices made
Use a fresh showcase recipe, ReleaseFast, default single simulation thread and immediate presentation. Compare against the same window size throughout.

## Workarounds
Hyprland tiled to 941×1030. Used isolated SDL probes and per-client i915 counters to separate CPU timing from GPU backpressure. Raw evidence is local to mjapc under ~/.cache/dp-mjapc-425b.

## Tests
Ran park showcase and park-view --benchmark as detailed in the report. In the evidence directory ran python3 summary.py and python3 verify.py. Checked 23 runs, 67 timed camera sweeps and 14,904 frames. All had matching dimensions, no failed models and no dropped ticks. Checked report links, shell syntax and git diff --cached --check.

## Left
Profiling complete. Production optimization and matched image review are separate work. Recheck the opening p95 after any change.
