# Frame cost and guest searches

December 18, 2026 · Dinosaur Park v0.4.0-beta.1+g845ace43 · Zig 0.17.1 · items 145 and 147. The CPU figures come from the headless simulator and apply to both renderers. The graphics checks used the **standalone SDL3 viewer** on software Vulkan. Neither establishes a desktop frame rate.

The release objective set for this work is a 3× increase in presented frames per second over `e3364627` at identical quality and simulation settings. **It has not been reached or measured on hardware yet.** The [dellpc hardware report](../handoffs/comparison/frame-cost.md) holds the GPU runs that exist. Compare `6289f05e` separately to isolate the later changes. The historical builds also differ in gameplay, so use controlled builds for attribution.

## Measuring frames

Use the [live population saves and benchmark procedure](standalone.md#live-populations), one process per camera in the foreground, on the physical display. Use ReleaseFast, four workers, 4× play speed, four seconds of warm-up and twelve timed seconds, 932 × 1005. Use the same checkpoint files, model pack, power mode and driver on both sides. Record actual settings, including the negotiated presentation mode. Start with High on dellpc, repeat on Ultra and use Low on mjapc when authorized. Alternate process order between pairs. Include a reserve and a park, each from overview and on foot.

The full hardware candidate is `845ace43`. `adbba72f` isolates the palette and shadow stage without the unrolled filter. Compare `e3364627`, `6289f05e` and `845ace43` on the same pair of saves and the full `models.dp`, each revision with its own embedded scenery lists. Start with the 1,104-dinosaur reserve overview, then reserve walk, park overview and park walk, with the built-in cameras. Record the GPU, actual window, present mode, hashes, FPS including the final drain, 1% low, p99, dropped ticks and model counts.

```sh
timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
    ./view --release-fast --benchmark "$work/$island.save" --models "$work/models.dp" \
    --threads 4 --speed 4 --quality "$quality" --size 932x1005 --route "$route" \
    --warmup 4 --seconds 12 --output "$name.csv" >"$name.log" 2>&1
```

For a matched reserve still use ticks 240, `--light-time 0.48` and camera `218,23.277,193,150,0.3,0.95`. The close camera is `224.09,19.4,209.07,14,3.13,0.08`.

For packaged builds, use the [installed game harness](standalone.md#run-an-installed-linux-build) with the window size above. It verifies the individual logs and frame CSVs. Compare each preset separately using the [paired report](../../tools/standalone/pacing/frames.py).

```sh
python3 tools/standalone/pacing/frames.py \
    --before old-1/summary.csv old-2/summary.csv \
    --after new-1/summary.csv new-2/summary.csv
python3 tools/standalone/pacing/test_frames.py
```

The report checks the device, camera, preset, size, presentation, clock, workers, durations, save hashes and one binary per side. Check the pack hashes separately. Each row gives the ratio of median FPS values including the final GPU drain, the median 1% low, median p99 in milliseconds and total dropped ticks. Examine dropped ticks and the original frame files before accepting a gain. A slower simulation or a different camera route can make the FPS misleading.

## Guest pathfinding

On a graph with 3,465 paved cells, 603 trees fit in 4,188,134 bytes. Each row uses two bytes per node, including an unreachable sentinel. A hit selects the existing row without copying or modifying the BFS queue. The predecessor direction is the edge actually taken by the original search. Equal-length choices therefore survive a cache hit. A cell or fence revision, version, size or map change discards every row when rebuilding the graph. Graphs with over 16,383 paved cells, fewer than 63, or no room for the allocation keep the original search. Staff always use their own edge rules.

The 1,000-guest park started at tick 4,196. After 240 warm-up ticks, the following 720 ticks issued 4,660 valid guest searches after consecutive repeats were excluded. A 512-row FIFO trial reused 3,157. The bounded clock policy reused 3,663 (78.6%) and expanded 3,454,605 guest nodes. Replaying the same graph and all 4,823 timed calls, including staff and repeat origins, gave identical reachability, distances and predecessor choices across 16,711,695 destination checks. All 16,674 sampled complete paths agreed.

The isolated native ReleaseFast replay rebuilt the warm state before each timed pass, then issued one distance query per search. Across twelve alternating pairs the median time fell from 142.74 to 38.58 ms (3.70×). This measures search reuse in the recorded workload, excluding graph setup and the rest of the simulation.

### Whole simulation

The following isolates the route cache on 6289f05e. The fixture writer came from 5ba088be. On a shared Linux VM with a four-CPU quota, each result is the median across seven alternating ReleaseFast process pairs. The headless benchmark uses 240 warm-up and 720 timed ticks per run, four workers, and the same checkpoint on both sides. A reserve has no guests. Its timing provides a control for unrelated variation.

| Scene | Mean tick before → after, ms | Speedup | p99 before → after, ms |
| --- | ---: | ---: | ---: |
| Park | 1.142 → 0.968 | 1.18× | 4.378 → 3.785 |
| Park walk | 1.175 → 0.994 | 1.18× | 3.965 → 3.662 |
| Reserve | 1.097 → 1.128 | 0.97× | 5.053 → 3.878 |
| Reserve walk | 1.508 → 1.690 | 0.89× | 6.008 → 5.985 |

Peak park RSS rose about 4 MiB. The park had three ticks over 33 ms across the cached runs and zero in the control. The reserve had eight and fourteen respectively. The longest reserve interruption was 433 ms. Check frame tails on dedicated hardware. All 56 runs and eight additional single-worker controls agreed on a single final digest per workload. An uninterrupted 960-tick control and a cached 480 + 480 tick restart with different worker counts produced identical saves for each island.

### Combined CPU changes

For a fixed gameplay comparison, use e3364627 and apply only the CPU changes from items 145 and 147. The variant takes guest_kernel.zig, jobs.zig, map.zig, spatial.zig, route.zig, route_cache.zig and standalone.zig from src/kernels at 845ace43, plus src/game/visitors/visitor_path.zig. Both builds use the original data. This captures dispatch, spatial queries, collision broad phase and route caching. The same four-worker protocol ran after the builds and frame captures finished. Each row covers seven pairs.

| Scene | Mean tick before → after, ms | Speedup | p99 before → after, ms |
| --- | ---: | ---: | ---: |
| Park | 1.629 → 1.029 | 1.58× | 5.009 → 4.044 |
| Park walk | 1.643 → 1.001 | 1.64× | 5.355 → 3.770 |
| Reserve | 1.232 → 1.087 | 1.13× | 3.641 → 3.321 |
| Reserve walk | 1.531 → 1.469 | 1.04× | 3.825 → 4.648 |

All 56 ending digests matched within each scene. The reserve walk has a small mean gain and a worse p99. Six control ticks and eight optimized ticks exceeded 33 ms across the four scenes. Keep the slower tails visible when assessing hardware frame pacing. An earlier batch overlapping software rendering is excluded from this table.

### Dispatch, spatial queries and collision

Item-145 made three CPU changes. Guest phases run on the calling thread below 2,048 live guests (see [threads](threads.md#guest-phases)). Spatial queries read adjacent squares as one horizontal slice in insertion order. The collision broad phase marks 8 × 8 blocks holding a building or fence during the region flood and skips empty ones. North and west edges belong to the cell at their coordinates, and the two outside lines map to the last cell. Before the next flood and above 512 cells a side the original scan runs. Occupied blocks keep the original gate, wall, collision and overflow logic.

Same fixtures and protocol as above, on `e3364627` with the three changes through `855723b0`, then on `593c1320` (guest scheduling already in) with only the spatial and collision changes:

| Changes | Scene | Pairs | Mean tick, ms | Speedup | p99, ms |
| --- | --- | ---: | ---: | ---: | ---: |
| All three | Park | 11 | 1.719 → 1.109 | 1.55× | 6.12 → 3.58 |
| All three | Park walk | 3 | 1.558 → 1.225 | 1.27× | 4.23 → 3.73 |
| All three | Reserve | 11 | 1.262 → 1.195 | 1.06× | 4.04 → 4.11 |
| All three | Reserve walk | 3 | 1.496 → 1.440 | 1.04× | 3.18 → 5.37 |
| Spatial and collision | Park | 11 | 1.144 → 1.133 | 1.01× | 3.61 → 3.55 |
| Spatial and collision | Reserve | 11 | 1.246 → 1.099 | 1.13× | 3.55 → 3.47 |

Replaying 65,536 reserve and 10,360 park body queries, every ordered edge list and overflow bit matched the full scan. The median reserve lookup fell from 123.67 to 38.84 ns. Park queries with many real edges rose from 139.79 to 142.59 ns. All 84 timed pairs kept the scenario digest, and a one-worker 960-tick save matched 480 ticks on four workers plus 480 resumed on one, byte for byte. Tails on a shared VM are noisy (the highest park tick reached 93 ms), so measure stalls on an idle physical host. A prototype guest route cache from this audit needed about 13 MiB more memory and was left out. The bounded cache above replaced it.

## Graphics checks

All 295,270 source dinosaur vertices across twelve rigs have four nonzero weights. Preserve all four weights and their order. The desktop renderer packs the three rows used by position and normal as full floats. The storage stride drops from 64 to 48 bytes per joint, including translation. WebGL retains the four-column texture format. The depth stage shares the pose code, passes six varying inputs instead of fifteen, and drops the inverse normal transform. Tree cutouts, shadow-map sizes, bias, sample positions and all nine weighted High and Ultra comparisons remain unchanged. Fixed indices remove two dynamic loops from the compiled receiver shader.

On the 6289f05e source, compare the original shaders, the palette and depth stage alone, and both plus the filter change. The seven corresponding offscreen Vulkan reserve PNGs are byte-identical at 932 × 1005. These include Low, High and Ultra, a close tyrannosaur view and a five-tick advance. The High overview retains 2,262 visible instances, 2,798,544 model triangles and a 3,072-pixel shadow map. Ultra retains 3,298,284 triangles and a 4,096-pixel map. These comparisons use the software rasterizer for image verification. Only the hardware runs can establish the effect on desktop FPS.

Four additional park captures covering High, Ultra and Medium matched on 6289f05e. After integrating the independent weather work in e92f7f18, three more views matched a control with the same weather, tree and clothing code. The resulting 14 pairs cover afternoon shadows, tree cutouts, an animated herd, guests, buildings and close dinosaur skinning. This verifies the changes since 6289f05e. The [dinosaur detail levels](../models.md#dinosaur-detail-levels) have separate outline error measurements.
