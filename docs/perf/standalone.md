# Standalone performance measurements

## Live populations

The [fixture writer](../../engine/benchmark_fixture.zig) creates two ordinary, reloadable checkpoints. Run from the project root. Choose a new destination for each save.

```sh
work=$(mktemp -d)
zig build-exe -O ReleaseSafe --cache-dir "$work/cache" --dep park \
    -Mroot=engine/benchmark_fixture.zig -Mpark=native/src/standalone.zig \
    -femit-bin="$work/create"
"$work/create" park "$work/park.save"
"$work/create" reserve "$work/reserve.save"
engine/run.sh verify "$work/park.save"
engine/run.sh verify "$work/reserve.save"
engine/run.sh visitors "$work/park.save"
engine/run.sh reserve "$work/reserve.save"
```

Both islands use seed 12345 and a side length of 192 cells. Keep the same saves when comparing builds.

- **Park.** An authored sandbox layout supplies two entrances, a service plaza, 25 planted enclosures and 174 adult dinosaurs from all 12 species. Normal construction finishes the buildings and opens the park. The standard admission logic brings in whole paying parties at the default prices. The writer stops at the first tick with at least 1,000 guests. No one is inserted into a guest slot, kept from leaving or given an artificial route.
- **Reserve.** The standard full stocking option starts with 1,104 dinosaurs and 396 livestock. The census counts living animals, excluding eggs and carcasses. The same 1,500 were alive after 960 ticks in the first headless trial. It recorded 84,303 animal decisions and 14,676 routes.

On December 17 the park reached exactly 1,000 guests at tick 4,185. The 408 parties paid $248,625 in admissions, made 444 purchases, received 705 services and viewed exhibits 1,916 times. Both fixtures reproduced byte for byte and passed a save and reload check. Ticket sales and service volumes help distinguish a live park from a crowd posing for the camera.

## Reproduce a run

Use a clean profile and the full model pack. Keep a common shader cache and window size. Run on an idle machine. The following commands use the `work` directory above. A release build can substitute its `park-view` executable for `engine/view.sh`.

```sh
zig build-exe -O ReleaseSafe --cache-dir "$work/cache" --dep park \
    -Mroot=engine/benchmark.zig -Mpark=native/src/standalone.zig \
    -femit-bin="$work/park-ticks"
engine/models.sh "$work/models.dp"
for island in park reserve; do
    "$work/park-ticks" "$work/$island.save" --threads 4
done
```

The headless command loads the selected save, runs 240 warm-up ticks, then times 720 individual ticks without a frame cap or drawing. These cover the game time of four real seconds and twelve real seconds at 4×. Change the counts with `--warmup TICKS` and `--ticks N`. Add `--walk` to exercise owner input during the timed portion. The report separates save loading and computation, prints the population at each boundary and hashes the ending world outside the timed interval. At 4× a healthy simulation must sustain at least 60 ticks a second.

For the live measurements, use one process per camera so every view begins at the same tick. The [original showcase route](../handoffs/engine-benchmark.md) is still the default, with two seconds of warm-up and five timed seconds per camera at 1×. The new routes use four seconds of warm-up and twelve timed seconds. The window stays visible. Changing its size while measuring, minimizing, closing, pressing Esc or losing control of the player invalidates the pass.

```sh
quality=medium
mkdir -p "$HOME/.cache/dinopark-agents"
result="$work/$quality"
mkdir "$result"
for island in park reserve; do
    for route in overview walk; do
        name="$result/$island-$route"
        timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
            engine/view.sh --benchmark "$work/$island.save" --threads 4 \
            --quality "$quality" --models "$work/models.dp" --speed 4 \
            --route "$route" --warmup 4 --seconds 12 --output "$name.csv" \
            >"$name.log" 2>&1 || { cat "$name.log"; exit 1; }
        cat "$name.log"
    done
done
```

For the separate Low comparison, set `quality=low` on the authorized reference machine. Match actual window sizes, presentation mode and game speed when comparing results. The Medium goal on dellpc is 60 fps and the Low goal on mjapc is 30 fps. Only run on mjapc with Matt's approval. Follow [the machine and locking rules](../handoffs/assignments.md) when collecting measurements.

## What the numbers mean

- **Camera.** The standalone overview uses the shipping 150 m orbit, pitch and eased turn. The walk finds a clear straight path through the starting population, favoring guest routes in the park and avoiding nearby predators in the reserve. It stands still through warm-up and uses normal first-person walking input during measurement. The world keeps running in both phases. A real attack can invalidate a run.
- **Timing.** The viewer presents on the actual SDL GPU swapchain. It requests immediate presentation, then mailbox, then accepts vsync. FPS includes the final GPU drain. Mean and percentiles use consecutive host frame intervals. The 1% low follows the shipping formula, counting frames in the slowest 1% divided by their combined time. The count rounds down, with at least one frame. Spikes strictly exceed 33 ms.
- **Load and memory.** Load runs from video initialization to the first rendered frame and a GPU wait. It excludes compilation and process startup. Linux peak RSS is process memory through the sample, in KiB. It does not measure GPU memory.
- **Diagnosis.** The optional CSV records every measured interval in nanoseconds, the simulation advance, draw and submission time, model calls, triangles and visible instances. Advance includes the simulation clock. Draw includes CPU scene work and any stalls while submitting or presenting. Neither field measures GPU execution directly. The model counts exclude separate terrain and HUD draws. The report also compares ticks completed against time supplied to the game clock.

## Initial Medium measurements on dellpc

December 17, 2026 · [d90462da](https://github.com/matt-azar/dinosaur-park/commit/d90462da) · Zig 0.17.1 ReleaseSafe · i7-9750H · GeForce GTX 1660 Ti · NVIDIA 620.85.02 · SDL 3.4.22 · 932 × 1005 pixels · immediate presentation · four workers. The machine kept its shader cache and each route had a fresh process. These short measurements use the full 299-file pack and the benchmark's silent audio path. They do not characterize cold installations, interactive audio playback or a full-screen desktop.

### Frame delivery at 4×

| Scene | Frames | FPS | 1% low FPS | Mean ms | p50 ms | p95 ms | p99 ms | Worst ms | Over 33 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Park overview | 1,440 | 119.9 | 66.65 | 8.34 | 7.07 | 13.38 | 14.21 | 16.87 | 0 |
| Park walk | 2,643 | 220.1 | 89.59 | 4.54 | 3.64 | 9.43 | 10.60 | 12.45 | 0 |
| Reserve overview | 472 | 39.2 | 29.32 | 25.43 | 24.72 | 31.58 | 33.39 | 34.72 | 5 |
| Reserve walk | 2,331 | 194.2 | 75.03 | 5.15 | 4.29 | 10.76 | 11.72 | 18.86 | 0 |

| Scene | First frame s | Peak RSS MiB | Ticks/s | Advance ms | Draw and submit ms | Mean model triangles | Mean model calls |
|---|---:|---:|---:|---:|---:|---:|---:|
| Park overview | 7.22 | 948 | 59.95 | 0.77 | 7.55 | 3,018,326 | 115 |
| Park walk | 6.38 | 886 | 59.96 | 0.45 | 4.07 | 1,705,455 | 78 |
| Reserve overview | 5.99 | 787 | 59.76 | 2.27 | 23.14 | 20,029,678 | 79 |
| Reserve walk | 6.08 | 794 | 59.99 | 0.50 | 4.64 | 2,746,328 | 42 |

The park loaded 1,000 active guests, reached 1,055 during warm-up and ended each measurement at 1,281. All 1,500 animals remained alive in both reserve trials. The park walk started at (291, 25) facing north and traveled 76.80 m. The reserve walk started at (185, 23) facing east and traveled 76.00 m. The bench reported zero missing models and zero dropped ticks. Recomputing the frame counts, percentiles, 1% lows, stalls and tick deltas from all 6,886 CSV samples agreed with the logs.

The reserve overview fell short of the Medium goal. Its slowest frame took 34.72 ms and spent 31.01 ms in drawing and submission. This view submitted over six times the park overview's model triangles with fewer model calls. Check distant animal detail and shadow geometry first.

### Simulation without rendering

| Scene | Workers | Load ms | Ticks/s | Mean tick ms | p99 tick ms | Worst tick ms |
|---|---:|---:|---:|---:|---:|---:|
| Park | 4 | 20.66 | 771.54 | 1.30 | 3.00 | 6.11 |
| Park | 1 | 17.58 | 825.59 | 1.21 | 2.92 | 5.44 |
| Reserve | 4 | 28.71 | 902.00 | 1.11 | 2.61 | 3.21 |
| Reserve | 1 | 22.09 | 723.86 | 1.38 | 3.46 | 4.52 |

One and four workers produced identical end digests per island at ticks 5,145 and 960. These are single samples of the same 720 ticks after a 240-tick warm-up. All sustained the target tick rate. The independent Low run on mjapc remains outstanding.
