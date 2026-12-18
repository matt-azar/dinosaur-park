# Showcase Park on Intel UHD · Frame pacing

Dinosaur Park v0.4.0-beta.1 on mjapc, December 17, 2026. Follow-up to [distant scenery and terrain](mjapc-scenery.md). Measurements in progress.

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

Use the [benchmark](../../src/presentation/benchmark.zig) on dev at b8f60a80, game source ab0fdb5c. The production renderer, simulation and player settings are unchanged. Like the Godot 0.3.1 reference, normal play uses VSync while the benchmark requests uncapped presentation. The Linux [probe](../../tools/standalone/pacing/probe.c) overrides that request per process for the VSync tests. The game log still prints the requested mode. Read the actual SDL mode from the trace.

- Intel Core i7-10510U, UHD Graphics CML GT2, i915, Linux 7.3.6, Mesa 26.3.1, SDL 3.4.22, Vulkan on Wayland. AC power and performance energy preference. Other desktop work, compositor decisions and changes in clock rate can affect the results.
- Zig 0.17.1 ReleaseFast. The [same checkpoint and owner pack](mjapc-showcase.md#reproduce-the-baseline) as the earlier comparisons, SHA-256 prefixes `e960b33b288b1ab8` and `a827edb7d478da72`. The park starts at tick 90,226 with 212 guests, 65 staff, 30 dinosaurs, eight livestock and 13 vehicles. One simulation worker, muted, Low, no resolution changes between modes. Pin output dimensions by clearing the window's resizable and high-density flags. The 941 × 1030 window renders 706 × 773 plus the native HUD. At 1412 × 1545 it renders 1059 × 1159 plus the HUD.
- Use the opening of `--route showcase`, then lakeside and shops in the same process. The separately named overview route takes a different path. Start walking from the original save in a fresh process. Warm up each camera for two seconds. Small tick differences are expected. Exclude load, warm-up and the final idle wait from submission intervals. Include that last drain in reported benchmark FPS.
- Match measured submissions to the engine CSV between its existing GPU drains. Time SDL's in-flight wait immediately before the normal combined wait and acquire call. The remaining call includes another slot check and image acquisition. Both waits can overlap GPU work. Request a fence on each swapchain submission and poll earlier fences before and after acquiring and before submitting. Count incomplete game submissions. This does not reveal hardware command queue length or the compositor's own queue.
- Sample per-process i915 render nanoseconds from DRM fdinfo every 200 ms, once per client ID. Multiply the mean frame interval by the render busy fraction for a rough GPU time per frame. Main-thread time uses the thread CPU clock. Simulation advance is elapsed time within that frame. Do not add these overlapping metrics together.
- Request Wayland presentation feedback on the game's surface before each submission. Use monotonic presentation timestamps for gaps and submit-to-display time. That delay excludes input polling and CPU scene preparation. Count compositor discards separately. A discard lengthens the gap between the previous and next shown frame. Never bridge missing feedback or a camera boundary.
- For repeats, pool frame intervals within a setting. Divide total frames by total elapsed seconds for FPS. The 1% low is 1,000 divided by the mean milliseconds of the slowest floor(N/100) submissions, at least one. Compute p95 and p99 from ascending intervals at floor(N × percentile). Use the mean of run busy fractions for pooled GPU estimates. These short samples have few frames in the slowest 1%.
- On this display the reported refresh period was 16.660 ms. Two refreshes is the 30 FPS target. Group actual display gaps at the midpoints of one, two and three refreshes, 25 and 41.67 ms. A gap at least 41.67 ms usually means the previous image stayed for 50 ms or more. The engine's `over33ms` counter also includes a perfectly steady 33.33 ms timer, making it unsuitable for judging a cap.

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
python3 "$p/analyze.py" "$out/normal" "$out/timer" "$out/early" "$out/late"
```

Use `--pool` on the analyzer with repeated run directories. Analyze only traced runs. The untraced control has a normal log and CSV. The analyzer reports all timing fields in ms except raw trace and engine CSV values in ns. For another machine, check the sysfs paths for Intel frequency and package temperature and override `--clock`, `--temp` and the reader's `--cpu` as needed. The phase experiment requires monotonic Wayland presentation feedback at about 60 Hz. This probe is specific to this desktop benchmark's SDL entry points and drain order.
