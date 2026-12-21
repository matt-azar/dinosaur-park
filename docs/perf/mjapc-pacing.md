# Showcase Park on Intel UHD · Frame pacing

Renderer: the **standalone SDL3 viewer** (`src/view.zig`, SDL GPU on Vulkan and Wayland), 0.4.0-beta.1, item-144. The presentation choices below are for that viewer. The Godot 0.5.0 frontend sets its own presentation.

Dinosaur Park v0.4.0-beta.1 on mjapc, December 17–18, 2026. Follow-up to [distant scenery and terrain](mjapc-scenery.md).

**Keep VSync and the default two frames in flight. Leave the 30 FPS cap off.** The opening exceeded 30 FPS on average at 941 × 1030, but missed the goal of 25 FPS for the slowest 1%. All three pacing experiments increased the frequency of long visible frames. The largest repeatable CPU spikes came from routing the maintenance truck. The usual delay was waiting for earlier GPU work and presentation.

## What the player sees

The principal comparison uses two ten-second sweeps per setting and camera at 1× speed. FPS and the 1% low use benchmark submission intervals, including the end drain only in average FPS. Late means a displayed image lasted three or more refreshes on the 60 Hz output. Use actual presentation feedback for this comparison. The walk uses one twelve-second run per mode. Both walks covered 19.15 m.

| Camera | VSync FPS | 1% low FPS | p95 / p99 ms | Game GPU ms | Late, VSync | Late, timer at 30 FPS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening | 31.35 | 21.56 | 39.99 / 43.85 | 22.10 | 14.0% | 22.2% |
| Lakeside | 49.35 | 31.14 | 28.30 / 31.24 | 14.01 | 0.1% | 13.8% |
| Shops | 50.53 | 27.44 | 26.57 / 31.78 | 13.50 | 0.0% | 20.7% |
| Walking | 53.21 | 31.88 | 26.36 / 29.18 | 12.75 | 0.0% | 19.5% |

**The opening had 88 long display gaps out of 630 with VSync and 131 out of 591 with the timer.** VSync delivered 145 one-refresh gaps, 397 two-refresh gaps, 87 three-refresh gaps and one four-refresh gap. The timer delivered 110, 350, 130 and one respectively. Neither discarded an opening frame. Interval standard deviation on screen rose from 10.09 to 10.69 ms. In the three closer views the timer limited the game to about 30 FPS and reduced render-engine occupancy, but p95 display gaps grew from 33.3 to 50.0 ms. The uncapped walk had 12 compositor discards among 641 submissions and still delivered 52.2 displayed FPS.

### What the slowest frames were waiting for

The six slowest VSync opening submissions averaged **46.38 ms**. SDL spent 38.05 ms waiting for an in-flight slot and another 0.14 ms acquiring the image, together 82% of the interval. Simulation advance averaged 5.26 ms across those six, dominated by one truck dispatch. Encoding after acquire averaged 1.07 ms and submission itself 0.19 ms. Across all 632 frames, main-thread CPU time averaged 3.00 ms and simulation advance 0.45 ms. A typical frame spent most of its elapsed time waiting.

| Camera | Slowest 1% count | Mean interval ms | In-flight wait ms | Image acquire ms | Advance ms | Submit ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening | 6 | 46.38 | 38.05 | 0.14 | 5.26 | 0.19 |
| Lakeside | 9 | 32.12 | 25.51 | 4.04 | <0.01 | 0.21 |
| Shops | 10 | 36.44 | 23.19 | 3.89 | 6.45 | 0.49 |

The timing points are where the CPU blocked. Some waits include GPU scheduling, other clients and compositor behavior. In the opening the process used about 70% of the render engine at a sampled mean of 966 MHz. The 22.1 ms GPU estimate and 28.7 ms mean in-flight wait overlap. Neither the idle fraction nor their difference identifies a specific driver or desktop bottleneck.

### Changing queue depth

All rows use the same opening. Wait columns average over all measured frames. Delay runs from entry to SDL submission to the compositor's presentation timestamp. It excludes input, CPU frame preparation and any deliberate pre-submit sleep.

| Setting | FPS | 1% low | Late | Prior unfinished, before / after acquire | Slot ms | Image ms | Delay ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Immediate, two | 30.43 | 19.10 | 17.6% | 1.99 / 1.00 | 29.50 | 0.13 | 85.27 |
| VSync, one | 29.67 | 15.29 | 20.7% | 1.00 / 0.00 | 30.38 | 0.10 | 52.89 |
| VSync, two | 31.35 | 21.56 | 14.0% | 1.99 / 1.00 | 28.73 | 0.13 | 83.64 |
| VSync, three | 30.93 | 18.17 | 16.4% | 1.99 / 1.00 | 0.01 | 29.15 | 84.83 |

Both prior fences were incomplete at 628 of 632 acquires under default VSync. With three allowed, the probe never observed more than two prior incomplete submissions. The delay moved to the swapchain acquisition call. With one allowed, the display received submissions about 31 ms sooner, at the expense of throughput and tail performance. The two one-frame runs averaged 30.5 and 28.9 FPS. The second had a 73.6 ms outlier. This tradeoff might matter in an input-latency study. These measurements cannot establish input-to-screen latency.

### Pacing the same frames

The timer waits just before submission, for at least 33.33 ms since the previous pacing wake. The other two experiments target every second display refresh with submission 4 or 12 ms after a refresh. They use the latest Wayland timestamps to correct drift. None changes the simulation clock or adds a game setting.

| Opening mode | FPS | 1% low | Submission p95 ms | Two-refresh gaps | Late opening | Late lakeside | Late shops |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| VSync | 31.35 | 21.56 | 39.99 | 63.0% | 14.0% | 0.1% | 0.0% |
| Timer | 29.49 | 19.86 | 36.58 | 59.2% | 22.2% | 13.8% | 20.7% |
| Refresh +4 ms | 29.72 | 21.72 | 35.29 | 56.0% | 22.8% | 7.0% | 13.2% |
| Refresh +12 ms | 29.40 | 19.16 | 39.34 | 59.5% | 22.1% | 17.0% | 19.6% |

For the shops the timer achieved a 33.63 ms p95 submission interval but a 49.99 ms p95 display interval. It also spent 31.22 ms asleep on average before submission, so the apparent fall in submit-to-display delay from 60.4 to 39.6 ms cannot be interpreted as an input improvement. The promising first +12 ms opening result of 16.8% late gaps did not hold up on repeat. Avoid a fixed phase or a submission timer as a general solution.

## Repeatable CPU spikes

Across all 14 ten-second 1× sweeps, the [maintenance dispatcher](../../src/game/staff/dispatch.zig) produced two distinct spikes. Median wall time in advance was 15.86 ms on tick 90,330 and 7.60 ms on tick 90,681. The worst VSync opening frame took 51.66 ms, including 29.68 ms in advance. The worst shops submission took 63.69 ms, including 59.59 ms in advance on the return tick. That frame used 18.50 ms of main-thread CPU time. Its wall time includes a substantial off-CPU interval whose cause was not isolated. Queued frames kept the corresponding display gap to 33.3 ms.

Isolated headless replays trace both spikes to synchronous [vehicle route search](../../src/game/vehicles/vehicle_route.zig) inside `operations.before`. The search distinguishes arrival headings. The counts below are expanded states, so several can represent one map cell. All were within the 4,096-state limit.

| Tick | Maintenance truck | Expanded states | Time in solveAround, three headless replays |
| ---: | --- | ---: | ---: |
| 90,330 | Dispatch to parking | 2,550 | 34.2–36.6 ms |
| 90,681 | Return home | 1,473 | 18.0–18.6 ms |
| 91,200 | Dispatch to parking | 3,114 | 39.2–42.5 ms |
| 91,231 | Return home | 1,435 | 16.9–18.9 ms |

The headless check uses Zig's native backend with `-fno-llvm` and ReleaseFast, while the live viewer uses LLVM. Use headless timings for attribution only. The route search consumed over 97% of each timed dispatch or return call. The uninstrumented replay and all three instrumented runs agreed at tick 91,678, digest prefix `8c6a53feed6e8ad1`.

The next CPU target is the repeated work per search state. Measure how much time goes into road access, vehicle clearance and turn tests. Evaluate caching equivalent checks within one search while preserving the selected route, reachability and tick ordering. Keep these simulation changes separate from the graphics work.

## Synchronization and uploads

The 24 traced runs produced **23,282 measured submissions** across 68 measured camera segments. All matched the engine CSV. Wayland returned 23,201 presentations and 81 discards, with no missing responses. Refresh sequence deltas agreed with elapsed-time classifications. No simulation ticks were dropped. No explicit game fence waits or GPU idle drains occurred inside a measured segment. The normal opening's final idle drain averaged 60.2 ms. That drain affects the benchmark FPS calculation once per segment and does not recur per frame.

The game queued three buffer copies per measured frame, with two exceptions. Mean buffer data in the default opening was 658,501 bytes per frame, about 21 MB/s at this frame rate. The maximum across all routes was 690,528 bytes. These counts exclude driver-internal traffic, shader sampling, attachment reads and writes, and implicit allocations. The largest combined transfer-buffer map time in a frame was 0.061 ms. The only measured texture updates were 760 copies of 2,304 texels each, consistent with the [48 × 48 two-channel pasture texture](../../src/presentation/wild_cover.zig) updating on game-second boundaries. The dispatch spike at 90,330 occurred during advance, before the pasture upload.

The exceptions were the 4× shops sweeps around ticks 91,667 and 91,666. Each added one submission, four buffer or texture creation calls and two extra buffer copies. Model count increased from 141 to 142 with textures unchanged at 137, consistent with a [mesh upload](../../src/presentation/rendering/model_gpu.zig). Those frames took 17.24 and 16.71 ms including just 0.09 and 0.08 ms in creation calls. No evidence points to streaming hitches in these runs.

## Faster simulation and larger windows

The two eight-second 4× sweeps gave 30.3 and 33.4 FPS in the opening and 48.3 and 50.5 at the lake. Shops varied more widely at 39.0 and 52.9 FPS. The worst shops frame in the first run took 114.93 ms including 104.34 ms waiting for a slot, with no new allocations or texture copies. That submission was discarded. During the rough patch, sampled clocks fell from around 1,000 to 700–800 MHz and the game's share of the render engine briefly fell below 25%. The second run peaked at 26.62 ms per submission. Its display reported a slightly different refresh period. The traces establish the wait location but do not explain that transient change in scheduling.

One eight-second sweep per mode at 1412 × 1545 puts the opening above the 33.33 ms GPU budget **before** allowing for presentation. A cap cannot supply the missing throughput. The next graphics experiment should reduce GPU work on the largest views and retest display gaps at the current resolution. Compare a lighter pixel workload against the original visuals.

| View | VSync FPS | Estimated GPU ms | Late | Timer FPS | Timer GPU ms | Timer late |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening | 19.84 | 37.17 | 86.9% | 18.59 | 38.88 | 89.3% |
| Lakeside | 26.49 | 27.28 | 35.5% | 25.97 | 27.48 | 40.0% |
| Shops | 29.35 | 24.75 | 18.2% | 27.06 | 26.09 | 29.0% |

## Pressure on shared memory

Linux rejected the uncore_imc read, write, graphics and CPU request counters with EACCES. The system has perf_event_paranoid set to 2. No permissions or power settings changed. **The experiment measures sensitivity to contention. Direct DRAM utilization and the GPU's GB/s remain unknown.**

Run one additional AVX2 reader pinned to logical CPU 3. Use the same sequential load loop on 16 KiB, which fits in its 32 KiB L1 data cache, and 128 MiB, which exceeds the 8 MiB last-level cache. Count logical bytes read per second by that thread. Run seven seconds per camera with VSync at the default depth, in cache then streaming order, then in reverse after a control. Each worker starts three seconds before the game. The streaming reader averaged 14.24 GB/s before launch and 9.71 GB/s in the opening. Prefetching, CPU scheduling and the shared package power budget affect both tests.

| Camera | Cache FPS | Stream FPS | Stream GB/s | GPU MHz, cache / stream | Estimated GPU ms, cache / stream |
| --- | ---: | ---: | ---: | ---: | ---: |
| Opening | 28.26 | 26.52 | 9.71 | 886 / 880 | 23.83 / 24.19 |
| Lakeside | 42.54 | 41.73 | 9.71 | 867 / 890 | 15.61 / 15.38 |
| Shops | 46.27 | 41.82 | 9.08 | 878 / 856 | 14.50 / 15.08 |

The opening lost 6.2% against the cache control. Both orders agreed, 28.7 to 26.5 FPS and 27.8 to 26.6 FPS. Late display gaps went from 25.6% to 32.2%. The shops also slowed in both pairs. At the lake the direction changed between pairs. The cache workload itself lowered GPU clocks relative to the unloaded run. Comparing streaming with an idle machine would overstate the evidence for a bandwidth limit.

## Measurement method

Use the [benchmark](../../src/presentation/benchmark.zig) on dev at b8f60a80, game source ab0fdb5c. The production renderer, simulation and player settings are unchanged. Like the Godot 0.3.1 reference, normal play uses VSync while the benchmark requests uncapped presentation. The reference at 0ac406c5 uses a different population, six camera views and its own walk. Only the presentation policy is compared with that release. All live results here use the same dev game binary. The Linux [probe](../../tools/standalone/pacing/probe.c) overrides that request per process for the VSync tests. The game log still prints the requested mode. Read the actual SDL mode from the trace.

- Intel Core i7-10510U, UHD Graphics CML GT2, i915, Linux 7.3.6, Mesa 26.3.1, SDL 3.4.22, Vulkan on Wayland. AC power and performance energy preference. Other desktop work, compositor decisions and changes in clock rate can affect the results.
- Zig 0.17.1 ReleaseFast. The [same checkpoint and owner pack](mjapc-showcase.md#reproduce-the-baseline) as the earlier comparisons, SHA-256 prefixes `e960b33b288b1ab8` and `a827edb7d478da72`. The park starts at tick 90,226 with 212 guests, 65 staff, 30 dinosaurs, eight livestock and 13 vehicles. One simulation worker, muted, Low, no resolution changes between modes. Pin output dimensions by clearing the window's resizable and high-density flags. The 941 × 1030 window renders 706 × 773 plus the native HUD. At 1412 × 1545 it renders 1059 × 1159 plus the HUD.
- Use the opening of `--route showcase`, then lakeside and shops in the same process. The separately named overview route takes a different path. Start walking from the original save in a fresh process. Warm up each camera for two seconds. Small tick differences are expected. Exclude load, warm-up and the final idle wait from submission intervals. Include that last drain in reported benchmark FPS.
- Match measured submissions to the engine CSV between its existing GPU drains. Time SDL's in-flight wait immediately before the normal combined wait and acquire call. The remaining call includes another slot check and image acquisition. Both waits can overlap GPU work. Request a fence on each swapchain submission and poll earlier fences before and after acquiring and before submitting. Count incomplete game submissions. This does not reveal hardware command queue length or the compositor's own queue.
- Sample per-process i915 render nanoseconds from DRM fdinfo every 200 ms, once per client ID. Multiply the mean frame interval by the render busy fraction for a rough GPU time per frame. Main-thread time uses the thread CPU clock. Simulation advance is elapsed time within that frame. Do not add these overlapping metrics together.
- Request Wayland presentation feedback on the game's surface before each submission. Use monotonic presentation timestamps for gaps and submit-to-display time. That delay excludes input polling, CPU scene preparation and the pre-submit pacing sleep. Count compositor discards separately. A discard lengthens the gap between the previous and next shown frame. Never bridge missing feedback or a camera boundary.
- For repeats, pool frame intervals within a setting. Divide total frames by total elapsed seconds for FPS. The 1% low is 1,000 divided by the mean milliseconds of the slowest floor(N/100) submissions, at least one. Compute p95 and p99 from ascending intervals at floor(N × percentile). Use the mean of run busy fractions for pooled GPU estimates. These short samples have few frames in the slowest 1%.
- The reported refresh period was 16.660 ms in the principal study and 16.667 ms for both larger sweeps and the second 4× run. Two refreshes is the 30 FPS target. Group actual display gaps at the midpoints of one, two and three refreshes, 25 and 41.67 ms. A gap at least 41.67 ms usually means the previous image stayed for 50 ms or more. The engine's `over33ms` counter also includes a perfectly steady 33.33 ms timer, making it unsuitable for judging a cap.

- In a separate ten-second VSync control with frame tracing disabled, average FPS was 31.6, 49.9 and 50.3. The earlier eight-second control reached 31.8 in the opening. Controls keep the window and mode overrides and the inexpensive map and allocation hooks. They omit fence tracking, the extra wait call, feedback and frame logging. The close averages cannot rule out effects on individual frames. Live sound, autosaves, other parks, different drivers and long-term thermals remain untested.

## Not yet measured

Input latency, total DRAM traffic (the kernel refused the uncore counters) and sustained thermal behavior. More GPU work for the larger high-density view and the repeated vehicle clearance and turn checks remain separate opportunities.

## Reproduce

Follow the [isolated benchmark setup](standalone.md) and [Showcase build and save recipe](mjapc-showcase.md#reproduce-the-baseline). Use a fresh output directory for each named run. The runner acquires the shared GPU lock itself and isolates profile, config and data. Use the same shader cache throughout. The tools require Linux, SDL3 shared libraries and headers, Wayland client headers, the presentation-time protocol XML, wayland-scanner, pkg-config, GCC-compatible C, AVX2 for the pressure worker and Python 3.10 or newer. Run from the repository root.

```sh
p=tools/standalone/pacing
"$p/build.sh" "$out"
python3 -B "$p/test_analyze.py"
run_pacing() {
    label=$1
    shift
    python3 "$p/run.py" "$out" "$out/bin/park-view" "$out/show.save" "$out/$label" "$@"
}
run_pacing immediate
run_pacing normal --vsync
run_pacing timer --vsync --pace
run_pacing one --vsync --depth 1
run_pacing three --vsync --depth 3
run_pacing cache --vsync --pressure cache --seconds 7
run_pacing memory --vsync --pressure memory --seconds 7
run_pacing control --vsync --control --seconds 8
run_pacing early --vsync --phase-ms 4
run_pacing late --vsync --phase-ms 12
run_pacing control10 --vsync --control
run_pacing walk --route walk --seconds 12 --vsync
run_pacing walk30 --route walk --seconds 12 --vsync --pace
run_pacing fast --speed 4 --seconds 8 --vsync
run_pacing big --size 1412x1545 --seconds 8 --vsync
run_pacing big30 --size 1412x1545 --seconds 8 --vsync --pace
"$p/routes.sh" "$out/show.save" "$out/route-check" b8f60a80
python3 "$p/analyze.py" "$out/normal" "$out/timer" "$out/early" "$out/late"
```

For the measured run order use immediate, normal, timer, one, three, cache, memory, control, memory, cache, early, late, three, one, timer, late, normal, early, immediate, walk, control10, walk30, fast, big, big30, fast. Give repeats new labels. Keep compilation and headless tests separate from GPU measurement. The [route replay](../../tools/standalone/pacing/routes.sh) extracts a separate clean source snapshot, adds timing to the disposable copy, and checks all instrumented digests against its clean control.

Use `--pool` on the analyzer with repeated run directories. It keeps different camera durations separate, since the later views then start at different ticks. Analyze only traced runs. The untraced control has a normal log and CSV. The analyzer reports all timing fields in ms except raw trace and engine CSV values in ns. For another machine, check the sysfs paths for Intel frequency and package temperature and override `--clock`, `--temp` and the reader's `--cpu` as needed. The phase experiment requires monotonic Wayland presentation feedback at about 60 Hz. This probe is specific to this desktop benchmark's SDL entry points and drain order.
