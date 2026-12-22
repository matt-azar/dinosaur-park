# Dinosaur Park on dellpc
Status: done

## Done

Compared three ReleaseFast builds of Dinosaur Park 0.4.0-beta.1 on the GTX 1660 Ti for the [paired comparison](../../godot.md#left-to-do) and [item 147](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-147.md). These measurements cover the specific builds below. The separate item-148 record can refer to these results.

## Measured

- The reserve overview is still the limiting scene. In 845ace43 the High runs averaged 60.10 FPS, with a 43.74 FPS 1% low. Ultra averaged 48.65 FPS with a 37.52 FPS 1% low. Walking in the same reserve averaged 117.60 and 93.35 respectively.
- None of the 51,531 frames in the 48 runs took over 33 ms. The longest was 28.169 ms. No simulation ticks were dropped. These are frame intervals after warm-up and exclude loading.
- Relative to 6289f05e, 845ace43 changed the mean FPS by less than 1% on each route. The High reserve overview p99 went from 20.78 to 22.12 ms and the High park overview from 14.86 to 16.62 ms. With two repeats the data do not establish a speedup or explain the tail differences. The goal of tripling performance remains open.
- All twelve matched reserve pictures loaded successfully. Each angle and preset produced byte-identical PNGs across the three revisions, including a close view of a herd on a steep grade. Compare within each preset. High and Ultra have different shadow and detail budgets.

## Choices made

Used the real foreground window on dellpc at **932 × 1005 physical pixels**, immediate presentation, 4 threads and 4× game speed. Built each revision with its own embedded scenery. Shared a full model pack and two live saves made at 6289f05e. The park loaded 1,000 guests in 408 parties, 174 dinosaurs, 46 livestock, 39 staff and 5 vehicles. The reserve loaded 1,104 dinosaurs, 396 livestock and a vehicle. Populations continued to change while running. The small count differences in the table reflect live simulation time.

This is a comparison of whole revisions. From e3364627 to 6289f05e the changes include skinning detail, guest scheduling, panic and staff routing. From 6289f05e to 845ace43 they include the step cache, 48-byte skin palette, shadow vertex path and nine unrolled taps as well as changes to hunting, territories and plants. Isolate those changes before assigning a frame-time difference to a specific patch.

## Workarounds

Hyprland tiled an initial resizable window to 932 × 492. Excluded that trial. Used only the SDL window creation flag mask from the [pacing probe](../../../tools/standalone/pacing/probe.c) to keep every timed window at the requested physical size. No render calls or timings were intercepted. Also excluded and repeated an initial park overview that overlapped another CPU job. Used the shared GPU lock and a separate build lock for the measurement process.

## Tests

1. Make a fresh pair of [live populations](../../perf/standalone.md#live-populations) on 6289f05e, or use the same saves identified below. Build each listed revision with Zig 0.17.1 and use [the commands for item 147](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/item-147.md#hardware-coordination). Use an isolated profile and a new process per route. Hold both locks through each timed run. Warm up for four seconds and measure twelve seconds. Repeat the route and build order in reverse.
2. Check every raw timing CSV and log with `tools/standalone/measure.py`'s `summarize`. Check the pairs with `tools/standalone/pacing/frames.py` separately for each preset. The [48 summarized receipts](hardware-frames.csv) include final drain in FPS, the mean duration of the slowest one percent converted to FPS, percentiles, memory and scene counts.
3. Render reserve at tick 240 with four workers, light time 0.48, 48° FOV, size 932 × 1005 and the same pack. Use `218,23.277,193,150,0.3,0.95` for wide and `224.09,19.4,209.07,14,3.13,0.08` for close. Compare the PNG hashes at High and Ultra.

## Left

The separate low-end hardware run and further optimization are outside this three-way measurement. Treat the resolution, build revisions and short duration as limits on extrapolation. The Godot comparison is a separate test.

## Results

Each row gives the two measured FPS readings and the arithmetic mean of each per-run metric, with dropped ticks summed. Counts are for model submissions.

| Build | Preset | Route | FPS A / B | FPS | 1% low | p99 ms | Drops | Visible | Calls | Triangles M |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| e3364627 | High | park overview | 95.7 / 95.4 | 95.55 | 64.98 | 13.28 | 0 | 2530 | 122 | 2.442 |
| e3364627 | High | park walk | 123.9 / 124.1 | 124.00 | 72.49 | 13.29 | 0 | 1754 | 91 | 2.090 |
| e3364627 | High | reserve overview | 60.0 / 60.0 | 60.00 | 45.88 | 21.30 | 0 | 1958 | 83 | 5.482 |
| e3364627 | High | reserve walk | 117.8 / 117.6 | 117.70 | 60.87 | 14.91 | 0 | 442 | 60 | 1.057 |
| 6289f05e | High | park overview | 95.3 / 94.1 | 94.70 | 59.33 | 14.86 | 0 | 2531 | 122 | 2.441 |
| 6289f05e | High | park walk | 123.4 / 124.8 | 124.10 | 67.46 | 14.13 | 0 | 1752 | 91 | 2.088 |
| 6289f05e | High | reserve overview | 60.0 / 60.0 | 60.00 | 46.85 | 20.78 | 0 | 1958 | 83 | 5.482 |
| 6289f05e | High | reserve walk | 118.2 / 117.3 | 117.75 | 62.55 | 14.55 | 0 | 442 | 60 | 1.057 |
| 845ace43 | High | park overview | 94.6 / 93.1 | 93.85 | 59.08 | 16.62 | 0 | 2532 | 122 | 2.441 |
| 845ace43 | High | park walk | 124.3 / 125.0 | 124.65 | 70.86 | 13.86 | 0 | 1752 | 91 | 2.088 |
| 845ace43 | High | reserve overview | 60.2 / 60.0 | 60.10 | 43.74 | 22.12 | 0 | 1958 | 83 | 5.482 |
| 845ace43 | High | reserve walk | 116.6 / 118.6 | 117.60 | 62.79 | 15.11 | 0 | 442 | 60 | 1.057 |
| e3364627 | Ultra | park overview | 79.9 / 80.5 | 80.20 | 51.88 | 18.91 | 0 | 2530 | 127 | 3.110 |
| e3364627 | Ultra | park walk | 98.0 / 95.6 | 96.80 | 59.50 | 16.29 | 0 | 2434 | 92 | 3.776 |
| e3364627 | Ultra | reserve overview | 48.7 / 48.8 | 48.75 | 37.91 | 26.02 | 0 | 1954 | 96 | 6.227 |
| e3364627 | Ultra | reserve walk | 92.3 / 93.6 | 92.95 | 50.57 | 19.09 | 0 | 443 | 62 | 1.293 |
| 6289f05e | Ultra | park overview | 79.0 / 79.4 | 79.20 | 51.81 | 19.03 | 0 | 2530 | 127 | 3.110 |
| 6289f05e | Ultra | park walk | 96.8 / 97.2 | 97.00 | 58.80 | 16.48 | 0 | 2433 | 92 | 3.774 |
| 6289f05e | Ultra | reserve overview | 48.4 / 48.6 | 48.50 | 37.74 | 26.07 | 0 | 1956 | 96 | 6.228 |
| 6289f05e | Ultra | reserve walk | 93.8 / 93.9 | 93.85 | 50.66 | 19.05 | 0 | 444 | 62 | 1.295 |
| 845ace43 | Ultra | park overview | 78.6 / 79.7 | 79.15 | 51.51 | 19.12 | 0 | 2531 | 127 | 3.108 |
| 845ace43 | Ultra | park walk | 96.8 / 95.4 | 96.10 | 57.97 | 16.67 | 0 | 2432 | 92 | 3.775 |
| 845ace43 | Ultra | reserve overview | 48.6 / 48.7 | 48.65 | 37.52 | 26.23 | 0 | 1954 | 96 | 6.227 |
| 845ace43 | Ultra | reserve walk | 92.9 / 93.8 | 93.35 | 50.69 | 19.38 | 0 | 444 | 62 | 1.295 |

## SHA-256 checks

- e3364627 `d56c9166e4a433e696c4db22e944ad2733361d48200f9c837b5d04aa36561102`
- 6289f05e `063693ae283d29829803a17af2770353d3e9ca72f7478e2fad0c49044a6220b0`
- 845ace43 `eebd691987ec2663c1190e977de4b5fb128b686197a3dc143a078727508453a3`
- models.dp `15122d710b88067b8aa22e1780a1ba2757108e7a9c2200d330bf4ae2c2b9280e`
- park `616078bf2e2d933dfb781826034c82f7358072fe732e23b8da326c88db0dd637`
- reserve `8a4d5968ad314b3e5f993125761bfddbd63cf3d4dc893e672b77690e9148dd3a`
- wide high `fd00dcfb2cd27eebe1beda331ab3cc6cc477b8cb473d4c1b79616a709dd25698`
- close high `24053c1d80e1287c7240ea9b49fe3e895c94b0728add23e8353a2a5055c78922`
- wide ultra `f0b64da63af7acc1b2ebdeca4fc406c218cb927e0c44188a7984976d945e7e37`
- close ultra `c2f0c1b8f921a75e7ebd408082d87203f4dc3943c2553d15ba753f7d61c72691`
