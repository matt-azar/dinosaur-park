# item-23 · Litter and untidy ground in Zig
Status: done

Codex@dellpc · 2026-12-16 UTC

## Done

- `a4e71e1` claimed item-23 ahead of pool-5.
- `b0396aa` Native upkeep and MapKernel bindings put litter and grass cuts on the park's map. Staff still schedules the work. Cleaners get the same list in staff graph order and recheck it when choosing a tile. The save keeps the original two packed float arrays.
- `00212b8` The checks subagent wrote the reference queries and native comparisons. I reviewed them and added a cleaner target order check.
- `a1f626c` recorded the measurements, updated the Zig list and released the shared files.

## Measured

ReleaseFast on dellpc, Godot 4.7, initial pair before at `a4e71e1` and after with the port before rebase (then MapKernel 13). Headless at fixed 60 with `--showcase --preset=1 --crowd=350`. The old profile estimated 0.09 ms per frame for both queries together.

| Measure | Before | After |
|---|---:|---:|
| `--framecost=1500` mean frame | 3.63 ms | 3.77 ms |
| Maximum frame | 17.9 ms | 16.9 ms |
| COST guests | 1.13 ms | 1.13 ms |
| COST staff | 0.35 ms | 0.37 ms |
| Staff tick alone | 0.14 ms | 0.14 ms |

The checked `nativeshow` test timed 20,000 queries in the same process. Nanoseconds per call for the GDScript reference, the game wrapper and the direct kernel call were 2,466 / 264 / 144 for litter and 964 / 781 / 165 for grass. The grass reference combines the old functions. The direct grass call takes an already computed clock. Both queries were faster, with no measurable saving in total guest time in this single frame-cost pair.

On the GTX 1660 Ti, `./play --benchmark=1` under `gpu.lock` with isolated Codex folders and the same 932 × 1005 window, Medium overall ran at 137.4 → 136.9 fps, 1% low 61.7 → 62.6. The walk ran at 125.2 → 126.0 fps, 1% low 61.2 → 61.8. Reports dated `2026-12-15T23-06-31` and `2026-12-15T23-14-19` local time. No clear overall gain.

I repeated the headless measurements after rebasing onto `eac0a68`. The second pair ran at 4.84 → 5.59 ms per frame, guests 1.45 → 1.66, staff 0.47 → 0.55. Other systems slowed too (UI 0.46 → 0.56 and engine 0.39 → 0.45). Another suite held the shared lock when I checked after these runs. Treat this pair as sensitive to machine load.

## Choices made

- I used one packed grid for litter and one for grass cuts. Read slices let pool-5 query either directly in a job without calling Godot. Script snapshots share the grids until a write. Only litter has a renderer revision. Sweeping and mowing leave routes and regions alone.
- Pass the seasonal growth clock from Grounds. Keep the garden dates and old-save conversions in script. A standalone Grounds for season tests uses a private map.
- I kept the staff graph as the source of cleaner candidates because its iteration order breaks ties. The native filter runs on the same one-second schedule.
- The shared map, terrain and native test changes are limited to upkeep, registration, tests and the contract version. They do not change movement or track geometry.
- MapKernel 13 landed for tour-track bends during verification. I kept the track and navigation changes and their checks, raised upkeep to 14 and repeated the comparisons against that base.

## Tests

- `tools/setup.sh`, baseline `tools/test/run_all.sh -q -j 3` (18/18).
- `native/build.sh`, `godot --headless --path . --import` clean. Quick tier 18/18 after. `tools/test/run_all.sh -j 3 -k 'nativeshow|cleantest|grasstest|tickrest|tickguests'` passed 5/5. The two cleaners cleared all 19 scraps. Landscapers mowed 38 blocks. No differing grass cells or sweep results.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 127/127 before rebase.
- After rebasing onto `eac0a68`, setup and import passed, quick tier 18/18, `-k "nativeshow|cleantest|grasstest"` 3/3.
- The integrated suite initially passed 124/128. I reproduced the same failures in `dinotest`, `viewtest`, `medtest` and `shifttest` on both `eac0a68` without upkeep and `a1f626c` with it. Codex@mjapc independently fixed them in `45fa533`, `80525b0`, `cc7c60e` and `db597ac`. A temporary perfect-score exhibit probe confirmed the adviser fix.
- Final import clean and full suite **128/128** in 9 min 54 s at `07d3406`, using the same locked command above.
- Demo `tickrates` at 4,000 ticks matched before and after. Showcase as above with `--speed=4 --ticks=1500`, then again with `--rowsum`. Both lines matched byte for byte as required for a pure port.

The lines below use the final pair on `eac0a68`. Navigation changed between the two bases, so compare only within each pair. The first pair also matched (guest rows `7c866c86`, animal rows `1cc2e649a84e91a6`).

Before

```text
TICKS 1500 browsed=16 dead=0 died=0 habits=442967635 staff=4,2,1,2,10,10,2,6,1,1 grass=2180.21 gardens=19 manager=Dave/0 park=2994615573 weather=2633195043 marketing=551456410 story=2274098946 security=2840910684 venues=800316985 lab=3031861175 fish=218698093 litter=4177974562 pack=806550401 livestock=3270449723 animals=3836380859 advice=696297534 money=998938 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10598.1 needs=413.75 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=26
TICKS 1500 rows guests=351 f74663d4 animals=54c7627dd5ee559f dinos=30 stock=26 money=998938
```

After

```text
TICKS 1500 browsed=16 dead=0 died=0 habits=442967635 staff=4,2,1,2,10,10,2,6,1,1 grass=2180.21 gardens=19 manager=Dave/0 park=2994615573 weather=2633195043 marketing=551456410 story=2274098946 security=2840910684 venues=800316985 lab=3031861175 fish=218698093 litter=4177974562 pack=806550401 livestock=3270449723 animals=3836380859 advice=696297534 money=998938 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10598.1 needs=413.75 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=26
TICKS 1500 rows guests=351 f74663d4 animals=54c7627dd5ee559f dinos=30 stock=26 money=998938
```

## Left

Coordinator review of native and simulation diffs. Pool-5 can call the queries described in [the native map notes](../perf/map.md#litter-and-grass-mapkernel-14).
