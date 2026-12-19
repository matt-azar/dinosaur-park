# Dinosaur Park performance

Use the [isolated profile](../testing-flags.md) and run `tools/standalone.sh version` before collecting results.

| Hardware | What to measure |
| --- | --- |
| **dellpc** · gaming laptop, GeForce GTX 1660 Ti | Start on **High**, aiming for 60 fps. Repeat on **Ultra** to assess headroom. Compare both walking and overview scenes. |
| **mjapc** · older laptop, Intel UHD | Aim for 30 fps on **Low**. Matt runs this test or explicitly authorizes it. |

Medium is the [initial graphics preset](../../src/ui/management/preferences.zig) and useful for comparisons with older runs. Results on Medium cannot qualify High or Ultra. Log actual resolution, driver, power and presentation mode, window size, pack, camera, worker count and game speed. Compare long frames and the slowest 1% as well as averages. Use [matched stills](standalone-visual.md) to catch quality regressions.

## Which renderer a figure belongs to

Dinosaur Park 0.5.0 has two desktop renderers over the same Zig simulation. Always name the one you measured.

- **Godot frontend** (`godot/`, GL Compatibility, through `src/godot.zig`): the primary 0.5.0 desktop game. `tools/godot.sh --benchmark all` runs the six-shot route ported from 0.3.1 (`overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`) on Low, Medium, High and Ultra in one process, with 4 s of warm-up and 12 s a shot, vsync off and no frame cap. `--benchmark 0` to `3` runs one preset, `--benchmark current` the saved one and `--benchmark-quick` a short smoke run. The [benchmark script](../../godot/scripts/benchmark.gd) writes `.txt` and `.csv` reports (frame time, draws, triangles) to `benchmarks/` in the Godot user folder and prints the time to enter first person separately. `--rendercount` prints draws and triangles by kind. On mjapc Matt runs `tools/godot.sh --benchmark 0 -- --nohud`.
- **Standalone SDL3 viewer** (`./play`, `src/view.zig`, Vulkan): kept compiling as a long-term native backend. **Every procedure and figure below, and in the other files in this folder, is for this viewer or the 0.4.0-beta.1 Linux package built from it, unless it says otherwise.** They do not describe the Godot frontend's frame rate.
- **Headless simulator** (`src/tests/benchmark.zig`, `tools/run.sh`): tick times without drawing. These apply to both renderers.

The other reports here: [mjapc Showcase profile and Low shaders](mjapc-showcase.md), [distant scenery and terrain chunks](mjapc-scenery.md), [frame pacing](mjapc-pacing.md), [maintenance truck routing](maintenance-routing.md), [guest searches and CPU changes](frame-cost.md), [worker rules](threads.md) and the [route key proof](route-keys/README.md).

Run the examples below in one Bash session. The temporary copy gives each benchmark entry point access to the full source tree without creating files in the checkout.

## Distant buildings and fence posts

On Low and Medium the renderer can select a second triangle list for each visible building, fence post, guest and staff member. For people it scales the error by the largest axis of the body and keeps the original animation, textures and clothing masks. It projects the simplifier's error at the nearest edge of the model's bounding sphere. The switch is at 0.16% of screen height on Low and 0.10% on Medium, with 10% hysteresis on approach. This keeps detail under zoom. High and Ultra use the original geometry. Both levels share vertices, materials and textures. When the same model appears near and far, each level gets a separate instanced draw per surface.

Desktop Low adds a third list for distant rigid buildings, fence parts and props. It shares the same vertices. The error budget is 0.18 m on building assets and 0.11 m on smaller objects, scaled conservatively by the placement transform. Switch below 0.20% of frame height and switch back above 0.22%. On the single-sample Low pass the far surfaces use albedo, local lighting and haze. Glass uses the original pass. The landing pads, viewing platform and both timber towers keep the previous levels. Fence panels may lose only the caps inside posts. The browser retains the first two lists.

- **Low resolution** (Matt, 2026-12-17). Low renders the 3D scene at 75% of the window on each axis, as 0.3.1 did. A 50% trial (item-135) was vetoed for its image. The distant crowd meshes from that trial stay. 50% is only an explicit Custom setting.
- **Second list, item-133** (SDL viewer, 2026-12-17). It covers 60 building models and both fence posts: 405,130 triangles at full detail and 131,330 in the distant lists, 617 KiB more in the compressed pack and up to 1.5 MiB of extra GPU indices. Offscreen shadow casters keep full detail. A color-weighted reducer was tried and dropped: it added 24,213 triangles to the Low overview for no visible gain. On the Showcase at tick 90,226, 1710 × 1030, the mean over seven views fell from 1,484,714 to 853,984 model triangles on Low (draws 111 → 116) and from 1,721,338 to 1,063,926 on Medium (213 → 228). Matt had seen 9.7 to 29.6 fps in a map view on Low on mjapc before the change.
- **Crowd lists, item-135** (SDL viewer, 2026-12-17). The 18 person models go from 14,664 to 4,506 triangles in their distant lists, 19 KB more in the pack. At the 1365 × 1030 start camera, Low drew 1,152,289 → 1,006,755 model triangles in the same 151 calls. A mixed near and far crowd needs two draws per surface. The error bound is in the rest pose, so an extreme bend can still change a distant silhouette.
- **Third list, item-143** (SDL viewer, 2026-12-17). The pack keeps the original 80 entries byte for byte and adds 59 far meshes (651,240 → 929,395 bytes compressed). Signs, lamps and transparent surfaces keep their meshes. There is no interior rule, because the packed models have no reliable interior flag. Figures are in [mjapc-scenery.md](mjapc-scenery.md).

## Static terrain

The desktop viewer with models enabled partitions the park into 16 × 16 cells. Each chunk has separate bounds for ground including bridges and for water. Draw adjoining visible chunks together. Only split water on the Low ground shader. The reflection pass retains one draw for stable paused frames. Skip a chunk only when all of its bounds lie outside one frustum plane or beyond opaque fog. Keep the sky and open sea, landmark stand-ins, fallback rails and meadow on their existing paths.

On a map refresh, check the inputs to each chunk, including adjacent heights and the eight cells that can affect road markings. Reuse unchanged mesh data. When the new static mesh fits the buffer, copy only changed or moved ranges and the unpartitioned sections to the GPU. A larger mesh needs a fresh buffer. The `PARK static_triangles` count still describes the entire upload. The [Showcase Park measurements](mjapc-scenery.md) count the triangles actually drawn.

The `[frames]` line from `./play --release-fast` averages `model_triangles` and `model_calls` over the same frames as the timing. As in the benchmark, triangles count visible models in the color pass and calls include model shadow draws. The `PARK static_triangles` line counts a separate mesh. The window size includes the native-resolution HUD. The final `scene` field shows the last 3D target size. Low uses 75% of the window width and height, so 1365 × 1030 becomes 1024 × 773. Use 50% only as an explicit Custom setting. Medium keeps the native size. To isolate the effect of model detail, hold the 3D resolution fixed in the Graphics menu.

## Regenerating scenery meshes

For a model edit, regenerate the offline lists from the standalone GLBs with `tools/setup.sh --meshopt`, NumPy and Zig 0.17.1. From the project root run

```sh
source ~/.config/dinopark/env
python3 tools/standalone/art/scenery_lods.py
python3 tools/standalone/art/scenery_lods.py --check
```

`--park EXE` uses an existing `park` executable instead of building one through `tools/run.sh`.

The [bake](../../tools/standalone/art/scenery_lods.py) targets one twentieth of the original triangles for the smallest rigid meshes. For the second level it targets one fifth of the triangles per opaque surface with meshoptimizer error limits of 0.08 m for buildings, 0.04 m for posts and 0.055 m for people in their rest pose. The simplifier weights the limb and bending attributes and checks that all limb IDs survive. It preserves small and transparent surfaces. A model needs at least 25% savings to qualify. Each list includes a SHA-256 digest of the staged GLB. A missing list or changed GLB, including a reordered custom model, falls back to the full mesh. The clean source export includes `data/scenery.dpz` as an art input so ordinary builds need no meshoptimizer.

## Live populations

The [fixture writer](../../src/tests/benchmark_fixture.zig) creates two ordinary, reloadable checkpoints. Run from the project root. Choose a new destination for each save.

```sh
work=$(mktemp -d)
cp -R src "$work/src"
for program in benchmark_fixture benchmark; do
    printf 'pub const main = @import("tests/%s.zig").main;\n' "$program" > "$work/src/measure.zig"
    zig build-exe -O ReleaseSafe --cache-dir "$work/cache" --dep park --dep content \
        -Mroot="$work/src/measure.zig" -Mpark="$work/src/kernels/standalone.zig" \
        -Mcontent=data/root.zig -femit-bin="$work/$program" || exit 1
done
"$work/benchmark_fixture" park "$work/park.save"
"$work/benchmark_fixture" reserve "$work/reserve.save"
tools/run.sh verify "$work/park.save"
tools/run.sh verify "$work/reserve.save"
tools/run.sh visitors "$work/park.save"
tools/run.sh reserve "$work/reserve.save"
```

Both islands use seed 12345 and a side length of 192 cells. Keep the same saves when comparing builds.

- **Park.** An authored sandbox layout supplies two entrances, a service plaza, 25 planted enclosures and 174 adult dinosaurs from all 12 species. Normal construction finishes the buildings and opens the park. The standard admission logic brings in whole paying parties at the default prices. The writer stops at the first tick with at least 1,000 guests. No one is inserted into a guest slot, kept from leaving or given an artificial route.
- **Reserve.** The standard full stocking option starts with 1,104 dinosaurs and 396 livestock. The census counts living animals, excluding eggs and carcasses. The same 1,500 were alive after 960 ticks in the first headless trial. It recorded 84,303 animal decisions and 14,676 routes.

In the original December 17 run the park reached exactly 1,000 guests at tick 4,185. The 408 parties paid $248,625 in admissions, made 444 purchases, received 705 services and viewed exhibits 1,916 times. Both fixtures reproduced byte for byte and passed a save and reload check. A repeat on Dinosaur Park 0.4.0-beta.1 at `1db62cc2` reached the same population and ticket revenue with 430 purchases, 702 services and 1,972 views. Ticket sales and service volumes help distinguish a live park from a crowd posing for the camera.

## Run an installed Linux build

Copy [measure.py](../../tools/standalone/measure.py), `park.save` and `reserve.save` to the test system. Extract the trusted Linux archive and run the following with Python 3.11 or newer. The game reads the artwork from that installation. The first path contains `DinosaurPark.sh`, the second the two test saves. Choose a new results directory.

```sh
python3 measure.py "/path/to/extracted game" "/path/to/test saves" results-high --quality high
python3 measure.py "/path/to/extracted game" "/path/to/test saves" results-ultra --quality ultra
```

On mjapc use a single run with `results-low --quality low` when authorized. The script uses a temporary profile and takes the shared GPU lock for each of the four windows. Let them run in the foreground. It requests 1280 × 720 pixels. Add `--size 932x1005` to reproduce the original window dimensions where the compositor permits it. The log includes the actual dimensions and presentation mode. The script checks population, models, elapsed simulation time and frame statistics against the raw files. Keep `summary.csv`, the four logs and frame CSVs together. The summary includes the executable and checkpoint hashes. A successful run records measurements even if the hardware misses a performance target.

## Reproduce a run

Use a clean profile and the full model pack. Keep a common shader cache and window size. Run on an idle machine. The following commands use the `work` directory above. A release build can substitute its `park-view` executable for `./play`.

```sh
tools/models.sh "$work/models.dp"
for island in park reserve; do
    "$work/benchmark" "$work/$island.save" --threads 4
done
```

The headless command loads the selected save, runs 240 warm-up ticks, then times 720 individual ticks without a frame cap or drawing. These cover the game time of four real seconds and twelve real seconds at 4×. Change the counts with `--warmup TICKS` and `--ticks N`. Add `--walk` to exercise owner input during the timed portion. The report separates save loading and computation, prints the population at each boundary and hashes the ending world outside the timed interval. At 4× a healthy simulation must sustain at least 60 ticks a second.

For the live measurements, use one process per camera so every view begins at the same tick. The [original showcase route](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-benchmark.md) is still the default, with two seconds of warm-up and five timed seconds per camera at 1×. The new routes use four seconds of warm-up and twelve timed seconds. The window stays visible. Changing its size while measuring, minimizing, closing, pressing Esc or losing control of the player invalidates the pass.

```sh
quality=high
mkdir -p "$HOME/.cache/dinopark-agents"
result="$work/$quality"
mkdir "$result"
for island in park reserve; do
    for route in overview walk; do
        name="$result/$island-$route"
        timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
            ./play --benchmark "$work/$island.save" --threads 4 \
            --size 1280x720 --quality "$quality" --models "$work/models.dp" --speed 4 \
            --route "$route" --warmup 4 --seconds 12 --output "$name.csv" \
            >"$name.log" 2>&1 || { cat "$name.log"; exit 1; }
        cat "$name.log"
    done
done
```

Repeat with `quality=ultra` in a new results directory on dellpc. For an authorized run on mjapc use `quality=low`. Match actual window sizes, presentation mode and game speed. Follow [the machine and locking rules](../handoffs/assignments.md#local-and-cloud).

## What the numbers mean

- **Camera.** The standalone overview uses the shipping 150 m orbit, pitch and eased turn. The walk finds a clear straight path through the starting population, favoring guest routes in the park and avoiding nearby predators in the reserve. It stands still through warm-up and uses normal first-person walking input during measurement. The world keeps running in both phases. A real attack can invalidate a run.
- **Timing.** The viewer presents on the actual SDL GPU swapchain. It requests immediate presentation, then mailbox, then accepts vsync. FPS includes the final GPU drain. Mean and percentiles use consecutive host frame intervals. The 1% low follows the shipping formula, counting frames in the slowest 1% divided by their combined time. The count rounds down, with at least one frame. Spikes strictly exceed 33 ms.
- **Load and memory.** Load runs from video initialization to the first rendered frame and a GPU wait. It excludes compilation and process startup. Linux peak RSS is process memory through the sample, in KiB. It does not measure GPU memory.
- **Diagnosis.** The optional CSV records every measured interval in nanoseconds, the simulation advance, draw and submission time, model calls, triangles and visible instances. Advance includes the simulation clock. Draw includes CPU scene work and any stalls while submitting or presenting. Neither field measures GPU execution directly. The model counts exclude separate terrain and HUD draws. The report also compares ticks completed against time supplied to the game clock.

The [Showcase Park frame pacing study](mjapc-pacing.md) compares actual Wayland display gaps with submission intervals on mjapc. It includes the queue, resource and bandwidth probes and the benchmark-only 30 FPS experiments.

## Historical results

The tables below record specific December 17 and 18 builds of the **standalone SDL3 viewer** and its 0.4.0-beta.1 Linux package. None of them measures the Godot 0.5.0 frontend. Preserve the measured settings when citing them.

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

The reserve overview ran below 60 fps at Medium. Its slowest frame took 34.72 ms and spent 31.01 ms in drawing and submission. This view submitted over six times the park overview's model triangles with fewer model calls. Check distant animal detail and shadow geometry first.

### Simulation without rendering

| Scene | Workers | Load ms | Ticks/s | Mean tick ms | p99 tick ms | Worst tick ms |
|---|---:|---:|---:|---:|---:|---:|
| Park | 4 | 20.66 | 771.54 | 1.30 | 3.00 | 6.11 |
| Park | 1 | 17.58 | 825.59 | 1.21 | 2.92 | 5.44 |
| Reserve | 4 | 28.71 | 902.00 | 1.11 | 2.61 | 3.21 |
| Reserve | 1 | 22.09 | 723.86 | 1.38 | 3.46 | 4.52 |

One and four workers produced identical end digests per island at ticks 5,145 and 960. These are single samples of the same 720 ticks after a 240-tick warm-up. All sustained the target tick rate. The independent Low run on mjapc remains outstanding.

## Medium with distant animal detail

[The distant skin change](https://github.com/matt-azar/dinosaur-park/commit/b5ef5e56) lowers detail for animals whose projected rest-pose diameter falls below 10% of the screen height at Medium. It restores full detail above 11% to avoid repeated switching. Both the main and the shadow pass use the same animated skin. Where an edge splits into two sets of texture coordinates, both sides now move together when the mesh is reduced.

These measurements used the same December 17 machine, saves, commands and camera paths. To isolate the effect, the second executable used the original d90462da benchmark source with only the changes to `bounds.zig` and `models.zig` (then under `engine/src/presentation/`, now [src/presentation/rendering/bounds.zig](../../src/presentation/rendering/bounds.zig) and [src/presentation/models.zig](../../src/presentation/models.zig)). All 8,624 measured frame intervals were checked against the four reports.

| Scene | Frames | FPS | 1% low FPS | Mean ms | p50 ms | p95 ms | p99 ms | Worst ms | Over 33 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Park overview | 1,713 | 142.6 | 74.27 | 7.01 | 6.30 | 12.24 | 13.06 | 14.06 | 0 |
| Park walk | 2,973 | 247.7 | 90.75 | 4.04 | 3.16 | 8.99 | 10.44 | 13.57 | 0 |
| Reserve overview | 1,003 | 83.4 | 52.09 | 11.98 | 11.04 | 16.70 | 18.56 | 21.82 | 0 |
| Reserve walk | 2,935 | 244.5 | 75.75 | 4.09 | 3.30 | 8.63 | 9.90 | 31.88 | 0 |

| Scene | First frame s | Peak RSS MiB | Ticks/s | Advance ms | Draw and submit ms | Mean model triangles | Mean model calls |
|---|---:|---:|---:|---:|---:|---:|---:|
| Park overview | 6.33 | 887 | 59.95 | 0.74 | 6.25 | 2,101,513 | 118 |
| Park walk | 6.35 | 894 | 59.98 | 0.40 | 3.62 | 1,106,196 | 79 |
| Reserve overview | 6.62 | 850 | 59.88 | 1.12 | 10.83 | 6,779,408 | 84 |
| Reserve walk | 6.25 | 796 | 59.99 | 0.43 | 3.64 | 905,740 | 43 |

All four views averaged over 60 fps at 4× with 720 measured ticks each and no dropped ticks. The reserve retained all 1,500 animals. Park attendance again grew from 1,000 to 1,281. In the reserve overview, mean model triangles fell 66% and mean draw and submission time fell 53%. The slowest 1% of frames still averaged below 60 fps. The reserve walk had two frames longer than 31 ms, with over 28 ms of each spent advancing the world.

The two executables produced byte-identical PNGs at the near camera. The overhead image at tick 540 changed by a mean absolute 0.15 levels per channel on a 0–255 scale. To compare those frames, run both builds with fresh output names.

```sh
timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
    ./play --shot "$work/reserve.save" --models "$work/models.dp" --quality medium \
    --threads 4 --size 932x1005 --frames 2 --camera 295,3.5,287,11,1.1,0.65 \
    --output "$work/near.png"
timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" \
    ./play --shot "$work/reserve.save" --models "$work/models.dp" --quality medium \
    --threads 4 --size 932x1005 --frames 2 --camera 218,23.277067,193,150,0.7,0.95 \
    --ticks 540 --output "$work/overview.png"
```

## Packaged Medium on dellpc

December 17, 2026 · `20d6307b` · Intel Core i7-9750H · GTX 1660 Ti · NVIDIA 620.85.02 · SDL 3.4.22 Vulkan. Linux ZIP SHA-256 prefix `63cc7a4cfe72`, executable `4cfa489ea8fe`. The [installed game procedure](#run-an-installed-linux-build) used `--quality medium --size 932x1005` at 4× with four workers. All four windows presented at 932 × 1005 in immediate mode through dellpc's normal graphical session. Compilation had finished. Each route warmed up for four seconds and measured twelve.

| Route | Frames | FPS | 1% low FPS | p50 ms | p95 ms | p99 ms | Worst ms | Over 33 ms | First frame s | Peak RSS MiB | Ticks/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Park overview | 1612 | 134.3 | 69.18 | 6.43 | 12.81 | 13.86 | 16.51 | 0 | 5.66 | 963 | 59.97 |
| Park walk | 2634 | 219.4 | 86.57 | 3.43 | 10.17 | 10.89 | 13.27 | 0 | 4.87 | 916 | 59.97 |
| Reserve overview | 1008 | 83.9 | 56.54 | 11.04 | 15.90 | 16.93 | 20.34 | 0 | 4.76 | 814 | 59.93 |
| Reserve walk | 2726 | 227.1 | 82.30 | 3.41 | 9.88 | 10.74 | 18.10 | 0 | 4.52 | 807 | 59.98 |

All four averages cleared 60 fps. The slowest 1% in the reserve overview averaged 56.54 fps. The longest interval was 20.34 ms. Each route advanced 720 ticks with zero dropped ticks. The park grew from 1,000 to 1,281 visitors. The reserve kept its 1,500 living animals. A second calculation from every frame CSV matched the logged tail statistics.

**Display choice matters.** The same executable, GPU, settings, saves and dimensions on a temporary Xvfb display with the X11 driver produced 29.4, 33.2, 28.4 and 31.0 fps in the same order. Check the normal display before diagnosing game speed from those numbers. Use Xvfb for functional checks. The two sets of raw files are in `Receipts/Dellpc` and `Receipts/Xvfb` in the local candidate folder.

### Simulation only

The simulator was compiled from the same exported game sources. Four workers, 240 warm-up and 720 measured ticks. A background compiler was active during this separate CPU sample. Each route needs 60 ticks/s at 4×. The fixed inputs reached tick 5,145 in the park and 960 in the reserve.

| Route | Load ms | Ticks/s | p99 ms | Max ms |
| --- | ---: | ---: | ---: | ---: |
| Park | 20.58 | 753.51 | 3.36 | 6.69 |
| Park walk | 16.45 | 762.15 | 3.50 | 5.93 |
| Reserve | 26.47 | 978.80 | 2.78 | 3.45 |
| Reserve walk | 21.79 | 800.18 | 3.24 | 16.21 |

Low on mjapc remains unmeasured. Get Matt's authorization before using that host, or accept his own run with the same package and saves.

## Living Paleoart package on dellpc

December 17, 2026 · item-116 · Linux package at `29deff62` (0.4.0-beta.1) · GTX 1660 Ti · NVIDIA 620.85.02 · immediate presentation · four workers · 932 × 1005 (the compositor's answer to a 1920 × 1080 request). This pass restored surface paint, shadows and shoals, reworked the gait and added the lighter skin for dense herds. Frame times exclude the load. No route dropped a tick or had a frame over 33 ms.

The normal-speed Showcase (day 13, tick 90,226, 30 dinosaurs, 11 livestock, 215 guests), ten seconds a route after three of warm-up:

| Route | Quality | FPS | 1% low | p99 | Worst |
| --- | --- | ---: | ---: | ---: | ---: |
| Walk | High | 160.7 | 83.16 | 11.66 ms | 13.34 ms |
| Walk | Ultra | 152.8 | 75.75 | 12.24 ms | 14.93 ms |
| Overview | High | 99.2 | 58.95 | 16.53 ms | 17.46 ms |
| Overview | Ultra | 84.0 | 57.82 | 16.96 ms | 17.49 ms |

The [live populations](#live-populations) at 4×, twelve seconds a route after four of warm-up:

| Island | Route | High FPS | High 1% low | Ultra FPS | Ultra 1% low |
| --- | --- | ---: | ---: | ---: | ---: |
| Park | overview | 91.2 | 56.50 | 73.3 | 50.85 |
| Park | walk | 136.6 | 65.88 | 107.1 | 58.15 |
| Reserve | overview | 59.4 | 46.19 | 42.3 | 34.40 |
| Reserve | walk | 160.8 | 70.17 | 141.8 | 67.58 |

The lighter skin for dense herds raised the reserve overview at 4× from 36.4 to 59.4 fps on High and from 23.3 to 42.3 on Ultra. In a fixed full-reserve overview at 1440 × 810 the model triangles fell from 18.25 to 7.90 million on High and from 26.45 to 9.92 million on Ultra, with the same 2,545 visible instances. Before that change, the restored painting cost 0.62 to 1.64 ms a frame on the Showcase routes. Peak process memory was 1.16 GiB.

**Still open.** The dense reserve overview at 4× stays below 60 fps, on Ultra most of all, and overview 1% lows can dip below 60 in ordinary parks. These windows are not a full-screen 1080p result. Native Windows and macOS, a live Godot frame match and Low on mjapc were not measured in this pass.

Rerun with the [installed game procedure](#run-an-installed-linux-build), `--size 932x1005`, once with `--quality high` and once with `--quality ultra`.
