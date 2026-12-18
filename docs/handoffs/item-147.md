# Guest routes and frame cost

Status: done

## Hardware coordination

For [dellpc host-frames](comparison/frame-cost.md) and mjapc when authorized, **the full hardware candidate is 845ace43**. Please include it now. Use the [live population fixture writer](../perf/standalone.md#live-populations) once on 6289f05e (or reuse an existing pair). Preserve the exact same saves and full models.dp across runs. Keep each revision's own embedded scenery lists. Start with the **1,104-dinosaur reserve overview**, then reserve walk, park overview and park walk. Use the built-in cameras without overrides. Use a separate process per route, isolated profile, normal GPU lock, real foreground window, ReleaseFast. Compare e3364627, 6289f05e and 845ace43. If needed adbba72f isolates the palette and shadow stage without the unrolled filter. Prioritize High, then Ultra on dellpc. Use Low on mjapc. A single pass each is helpful, then repeat in reverse order where possible.

```sh
timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
    ./play --release-fast --benchmark "$work/$island.save" --models "$work/models.dp" \
    --threads 4 --speed 4 --quality "$quality" --size 932x1005 --route "$route" \
    --warmup 4 --seconds 12 --output "$name.csv" >"$name.log" 2>&1
```

Please publish the GPU, actual window, present mode, hashes, FPS including final drain, 1% low, p99, dropped ticks and model counts in your handoff. Note any unrelated simulation or art changes between revisions. For a matched still on reserve use the same window, ticks 240, light-time 0.48 and camera 218,23.277,193,150,0.3,0.95. Close camera 224.09,19.4,209.07,14,3.13,0.08. Thanks for coordinating weather and skin changes in separate shader sections.

## Done

- Started on Dinosaur Park v0.4.0-beta.1+g6289f05e, Zig 0.17.1. Requested GPU runs in items 148 and 149.
- a9f7edcd caches four-neighbor searches. The visitor graph owns lifetime and invalidation. The shared visitor_path hook preserves item-142's guest and staff behavior under rule 13.
- c82bddb8 includes cache tests in the standard build. adbba72f packs the desktop skin palette and removes unused shadow outputs. 845ace43 keeps the nine weighted taps and removes dynamic indexing. The shared model and shader hooks leave the weather, tree movement and tint work with item-142. The renderer test now checks the existing 176-byte camera and lamp offset on both vertex stages.

- Added a [paired hardware summary](../perf/frame-cost.md#measuring-frames) for the existing installed game harness. A repeat needs its own file. Keep the original raw receipts to cross-check the settings and frame tails.

- ef67ca63 adds the reporting tool and fixes duplicate input detection. 14699734 records the final controlled comparisons. Codex frame_review verified the combined changes and found no remaining blockers.

## Measured

The 1,000-guest fixture at tick 4196 produced 4,660 guest searches after same-origin reuse in 720 timed ticks following 240 warm-up ticks. A disposable instrumented build counted 3,157 hits with 512 FIFO rows and 3,663 with 603 clock rows (4,188,134 bytes). Staff made 127 independent searches. An isolated trace replay matched all 16,711,695 distance and predecessor checks, plus 16,674 sampled complete paths. The [performance notes](../perf/frame-cost.md) include controls and timing variability. Across seven four-worker pairs per workload, the park and park walk improved 1.18×. Reserve controls varied from 0.89× to 0.97×. The separate twelve-pair trace replay measured 3.70×. Combining both items on e3364627 measured 1.58× park, 1.64× park walk, 1.13× reserve and 1.04× reserve walk. Reserve walk p99 increased from 3.825 to 4.648 ms. Desktop FPS on this candidate remains unverified here. The separate maintenance planner results in item-146 use another revision, window and workload.

## Choices made

Use dense node IDs, retain the exact discovery direction and distance, discard the rows on graph rebuild and bypass on staff searches, small or oversized graphs and allocation failure. No save or simulation rate change.

## Workarounds

This cloud host has no graphics device. Use software Vulkan for frame equality and the hardware agents for desktop FPS.

## Tests

- `zig test src/kernels/route_cache.zig` and 83 focused Zig tests passed, including every reachable path on a network with ties, a staff interruption and edits.
- On both saves the uncached 960-tick one-worker run matched a cached four-worker 480-tick run resumed for 480 ticks with one worker, byte for byte. Commands used the `run SAVE TICKS --threads N --stats --save FILE` simulator interface.

- `node tests/web_renderer.mjs SDK`, SPIR-V validation, Metal generation and binding checks, GLSL ES color and shadow links and Wasm type-check passed. The separate palette test is in the viewer tests. All seven matched reserve views were byte-identical using software Vulkan with the graphics changes isolated on 6289f05e. The merged shaders after e92f7f18 passed the same compilation and link checks.
- `python3 tools/standalone/pacing/test_frames.py` passed four tests including rejection of duplicate results files found during review.

- `zig build test -j2 --summary all` passed 1,009 tests on the candidate including cached steps. A further 84 focused tests, the Wasm type-check and formatting passed on ef67ca63. Four park and three post-merge weather views also matched byte for byte.

- On 14699734 the updated 86-test selection, Wasm type-check, WebGL and shader checks passed. Native Metal and live WebGL were unavailable.

## Left

The cloud implementation and checks are complete. The 3× end-to-end goal remains open. For item-148, the dellpc agent confirmed preparation in [the hardware report](comparison/frame-cost.md). Please record the first available matched High pair there. For item-149, please run the same 845ace43 comparison on Low when mjapc is authorized and free. Start with reserve overview using the settings above. Keep the raw frame logs for both runs.
