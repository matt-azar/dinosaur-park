# Maintenance truck pathfinding on mjapc

Item-146. The search times are simulation work and apply to both renderers. The live frame figures used the **standalone SDL3 viewer**.

Dinosaur Park v0.4.0-beta.1, dev, December 18, 2026. Intel Core i7-10510U with Intel UHD Graphics (CML GT2).

**Keep the full-precision planner in `0b54e3e4`.** The four maintenance searches together took 6.365 ms instead of 30.129 ms in the median headless replay with the GPU free, a 78.9% reduction. Neither coarser sampling interval was consistently faster. Both admitted some moves the original planner rejects.

## Time spent on the CPU

Each entry is the median wall time in milliseconds of eight one-worker replays with the same LLVM ReleaseFast executable. Each search includes setup and cleanup. The clock stops before path hashing and logging. The final two rows summarize each replay before taking the median, so they need not equal the sum or maximum of the other rows.

| Tick and event | States | Old | Exact, 0.4 m | Trial, 0.8 m | Trial, 1.2 m |
| --- | ---: | ---: | ---: | ---: | ---: |
| 90,330 dispatch | 2,550 | 9.081 | 1.968 | 1.758 | 1.942 |
| 90,681 return | 1,473 | 4.667 | 1.179 | 1.239 | 1.302 |
| 91,200 dispatch | 3,114 | 11.503 | 2.142 | 2.452 | 2.424 |
| 91,231 return | 1,435 | 4.513 | 0.999 | 1.185 | 1.149 |
| All four searches | | 30.129 | 6.365 | 7.095 | 7.031 |
| Slowest whole simulation tick | | 12.410 | 2.892 | 3.340 | 3.442 |

The old solver took 24.55–45.96 ms in total per replay. Exact took 5.67–9.01 ms. The ranges for the three optimized variants overlapped. The 0.8 m and 1.2 m trials beat exact in four and three of eight blocks respectively. Four searches represent only 0.28% of 1,450 ticks. The median p99 tick time moved from 1.33 to 1.13 ms. Simulation tick times include the probe's output.

These 32 replays used a balanced four-block sequence followed by its reverse, with one run of every mode per block. A separate 32-replay comparison used the same ordering with another interactive game open. Its i915 render counter advanced at 86.4% of wall time across the surrounding 39.1 seconds. Under that load the median total fell from 52.436 to 12.721 ms, saving 75.7%. The two coarser planners took 12.382 and 12.025 ms. The median maximum tick fell from 21.462 to 6.107 ms with exact. CPU and integrated graphics share resources, so keep these workloads separate.

## Live Showcase Park on Intel UHD

The same viewer executable ran Low at 941 × 1030, 1× simulation speed, one worker, VSync and two frames in flight. The benchmark spent two seconds warming up and ten seconds measuring each of overview, lakeside and shops. That covers the first dispatch at 90,330 and the first garage return at 90,681. Both searches agreed with the headless run on paths, parking and expanded states.

We recorded nine viewer runs. A process check during the first run showed another viewer taking screenshots. Regular sampling began during the second run. It showed three runs overlapping another viewer and a fourth overlapping compilation. The table covers the remaining four, with no other viewer or Zig compiler observed in the measured phases. It shows each search time and the full CPU simulation advance that contains it, in ms. No simulation ticks dropped.

| Planner in run order | Dispatch search | Dispatch advance | Return search | Return advance | Opening FPS |
| --- | ---: | ---: | ---: | ---: | ---: |
| Old | 14.820 | 16.474 | 7.352 | 7.973 | 28.52 |
| Exact | 3.482 | 5.000 | 2.349 | 3.295 | 37.40 |
| Old | 15.430 | 16.872 | 7.434 | 8.085 | 38.39 |
| Exact | 3.024 | 4.574 | 1.807 | 2.960 | 38.08 |

The dispatch search saved about **11.9 ms** and the return search **5.3 ms** on average. The full advance shrank by roughly the same amounts. Those savings affect individual ticks. There was only one dispatch search in each ten-second opening.

The opening FPS varied substantially even between the two old runs. For example, the first optimized dispatch took 3.48 ms, yet its submission interval was 28.98 ms. The following baseline dispatch took 15.43 ms and had a shorter 24.98 ms interval. The in-flight GPU wait was 21.44 ms on the optimized frame and 5.73 ms on the baseline frame. These runs show a clear CPU saving, but do not establish a sustained FPS gain or a guaranteed 30 FPS.

## What changed

The [Stage 5 traces](mjapc-pacing.md) showed spikes when maintenance trucks left for a job or returned to the garage. The [route search](../../src/game/vehicles/vehicle_route.zig) distinguishes arrivals from different headings. Several states can therefore ask about the same cell, road cost or obstacle.

The parity work in `0b54e3e4` landed on dev during this investigation. It filters out distant segments before precise collision checks, saves walls, exit costs and straight clearance by cell, and looks up turn penalties. The [clearance code](../../src/game/vehicles/vehicle_clearance.zig) also reuses turn results for matching nearby walls on the standard 2 m grid. Each search has fresh caches. The actual starting position gets a separate entry so a later visit to the center of that tile cannot inherit its checks. The truck still has the same turn constraints and search budget.

The main comparisons use the game at `d54316e0` unless specified. The comparison binary switches only maintenance calls to `solveAround`. Old uses the planner from `5b851230`, the parent of the change. Exact uses the integrated solver. Double and triple change only its planning step, to 0.8 m and 1.2 m. The map index, other vehicle roles, dispatch logic, physical driver, save and graphics are shared. No switch or extra logging ships in the game.

## Does a faster search choose the same route?

The Stage 5 Showcase checkpoint loads at tick 90,226 with 212 guests, 65 staff and 13 vehicles. After two warm-up ticks the 1,450-tick replay contains two dispatch searches and two garage return searches confirmed by the dispatcher trace. A clean build and three separately instrumented controls finished at tick 91,678 with SHA-256 prefix `15e073668e83ba9f`.

A longer replay compared **46 maintenance searches per solver** over 21,600 simulation ticks with one worker. Each of the 25 outbound and 21 homebound searches found a route. These counts can include reroutes and do not measure completed trips. Eight searches expanded the entire 4,096-state budget. The timing probe recorded the tick, goal, trip direction, success, parking cell, expanded states, number of path cells and SHA-256 hash of all path cells in order. All four modes agreed on every field and ended at tick 111,828 with digest `4950bdf0a68f2667b79e0cc3ea11169653a758140ed3d5f3d69020a3c5abd6f6`. Use this longer run for correctness only because other builds were active. The [separate dellpc check](../handoffs/comparison/staff-emergency.md#showcase-maintenance-route-cost) used a different simulation revision.

A second correctness check on integrated dev at `05a190bc` repeated the matrix and the four native-backend short replays after further parity and guest routing changes. The results matched, including the digest at tick 91,678. All 64 timed replays and another four replays with four workers matched that digest and the four route records.

A separate native CLI test saved at tick 90,376 between the first dispatch search and the first return search. Restarting with four workers produced byte-identical final saves at tick 91,678 for both the old and the exact planners, also identical to uninterrupted one-worker runs (file SHA-256 prefix `947d956db1cb7cfa`). The CLI's default state digest begins with `ba1a2e54`. It loads staff conversations, adding story data in the `STY1` section. The benchmark does not initialize those assets. Running the CLI with a missing staff directory reproduced the benchmark's `15e07366` exactly. Changing speed alone left the digest unchanged.

## How much accuracy would we lose?

Only the collision **samples during planning** changed. A sample limits how far a point on the truck's body can move between checks, including its swing around a turn. In all modes the actual driver still checks the current map and traffic at full precision. A false clearance means a truck could be sent toward a gap that its driver rejects. It does not demonstrate a collision in live play.

The test checks single horizontal and vertical segments for ordinary fences, high fences and building walls in 36 positions. It exercises all legal heading pairs from a cell center and eight departures from each of 81 possible starting positions in that cell. It compares each result with the original unsplit collision check. This covers the narrow collision test. The game's existing vehicle tests cover gathering obstacles, compound layouts, gates, traffic, blocked jobs, curb parking, garage returns and allocation failures.

| Grid | Planning step | Cases | Incorrectly allowed | Incorrectly blocked | Differences on first moves |
| --- | --- | ---: | ---: | ---: | ---: |
| 2 m | 0.4 m | 148,608 | 0 | 0 | 0 |
| 2 m | 0.8 m | 148,608 | 96 | 16 | 112 |
| 2 m | 1.2 m | 148,608 | 208 | 0 | 208 |
| 1.75 m | 0.4 m | 148,608 | 0 | 0 | 0 |
| 1.75 m | 0.8 m | 148,608 | 48 | 0 | 48 |
| 1.75 m | 1.2 m | 148,608 | 120 | 0 | 88 |

The standard sweep blocked 27,092 and 36,188 moves on the two grids respectively. All the 0.8 m disagreements involved departures, where the vehicle can start off-center. The 1.2 m sweep also missed 32 conflicts at ordinary nodes on the 1.75 m grid. This deliberately samples many positions near obstacles. The counts quantify disagreement with the current solver. They cannot estimate the chance of a stuck truck in a real park.

## Reproduction

Use Zig 0.17.1 on Linux, a dev checkout containing the [comparison tool](../../tools/standalone/pacing/trucks.py) and its Git history, and an [isolated benchmark environment](standalone.md). Use the [original Stage 5 inputs](mjapc-showcase.md#reproduce-the-baseline) with checkpoint SHA-256 prefix `e960b33b288b1ab8` and model pack prefix `a827edb7d478da72`. Set `save` and `PARK_MODELS` to their absolute paths. Run from the repository root.

```bash
p=tools/standalone/pacing
out=$(mktemp -d)
rev=d54316e0
lock="$HOME/.cache/dinopark-agents/gpu.lock"
mkdir -p "$(dirname "$lock")"
python3 "$p/trucks.py" "$out/src" --revision "$rev"
(
    cd "$out/src"
    zig test -O ReleaseSafe -fno-llvm src/ui/clay/layout.c \
        --dep content --dep park --dep sdl -Mroot=src/truck_clearance.zig \
        -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig \
        -Msdl=src/web/sdl.zig --test-filter "truck clearance matrix"
    zig build-exe -O ReleaseFast -fllvm --dep park --dep content \
        -Mroot=src/measure.zig -Mpark=src/kernels/standalone.zig \
        -Mcontent=data/root.zig -femit-bin="$out/replay"
    sdk=$(src/viewer/setup.sh)
    zig build viewer -Doptimize=ReleaseFast -Dviewer-sdk="$sdk" --prefix "$out/live"
)
"$p/build.sh" "$out"
flock "$lock" "$p/routes.sh" "$save" "$out/control" "$rev"
flock "$lock" python3 "$p/trucks.py" "$out/runs" --replay "$out/replay" "$save"
grep '^DIGEST' "$out/control/baseline.log"
python3 "$p/trucks.py" "$out/runs" --check
```

Compare the clean control digest with the replay digest. The control uses Zig's native backend and is for correctness only. The comparison command rejects inconsistent route records or final digests, including changed parking choices and expansion counts. If a new checkpoint yields different paths for a coarse planner, inspect the individual logs before comparing timings. The [clearance test](../../tools/standalone/pacing/truck_clearance.zig) fails on any disagreement between full-precision cached and uncached results. Coarse variants are diagnostic.

The [live probe](mjapc-pacing.md#reproduce) requires SDL3 and Wayland. Run on an idle GPU. The runner takes the lock and isolates player settings. Keep each solver in its own group when pooling results.

```bash
for run in old1 exact1 old2 exact2; do
    TRUCK_MODE=${run%?} python3 "$p/run.py" "$out" "$out/live/bin/park-view" \
        "$save" "$out/$run" --vsync --seconds 10
    grep '^TRUCK' "$out/$run/log"
done
python3 "$p/analyze.py" --pool "$out/old1" "$out/old2"
python3 "$p/analyze.py" --pool "$out/exact1" "$out/exact2"
```

Use the first row of `frames.csv` that reaches the event tick and verify its `advance_ns` covers the logged search. Later frames can repeat the same tick without advancing the simulation. `interval_ns` includes graphics waits. The engine's benchmark summary prints the requested presentation mode. Check the actual mode in the probe trace.

To repeat the longer correctness check, reuse the same executable and save.

```bash
mkdir "$out/long"
for mode in old exact double triple; do
    TRUCK_MODE=$mode "$out/replay" "$save" --threads 1 --warmup 2 --ticks 21600 \
        >"$out/long/$mode.log" 2>&1 || exit 1
done
python3 "$p/trucks.py" "$out/long" --check
```

To exercise save and reload across a worker-count change, build the instrumented CLI in the same disposable snapshot.

```bash
(
    cd "$out/src"
    zig build-exe -O ReleaseFast -fno-llvm --dep park --dep content \
        -Mroot=src/main.zig -Mpark=src/kernels/standalone.zig \
        -Mcontent=data/root.zig -femit-bin="$out/park"
)
export PARK_STAFF="$PWD/assets/staff"
export PARK_ADVICE="$PWD/assets/dave"
for mode in old exact; do
    TRUCK_MODE=$mode "$out/park" run "$save" 1452 --threads 1 --save "$out/$mode-full.save"
    TRUCK_MODE=$mode "$out/park" run "$save" 150 --threads 1 --save "$out/$mode-mid.save"
    TRUCK_MODE=$mode "$out/park" run "$out/$mode-mid.save" 1302 --threads 4 --save "$out/$mode-resume.save"
    cmp "$out/$mode-full.save" "$out/$mode-resume.save"
done
cmp "$out/old-mid.save" "$out/exact-mid.save"
cmp "$out/old-full.save" "$out/exact-full.save"
PARK_STAFF="$out/no-staff" TRUCK_MODE=exact "$out/park" run "$save" 1452 --threads 1
```
