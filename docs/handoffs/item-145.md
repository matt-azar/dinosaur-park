# Dinosaur rendering and guest scheduling

Status: done

## Done

- Claimed as Codex@cloud-36a3 in 55e83a2d. Started with Dinosaur Park v0.4.0-beta.1+g5ba088be, Zig 0.17.1.
- 9b0cdc22 dispatches guest phases according to live rows.
- a1b6ab17 adds two baked levels per dinosaur. The submitted draw counter from item-142 remains intact.
- 855723b0 scans each spatial row as one span and bypasses empty collision blocks.
- d09ecfdc preserves the reference scan when extreme coordinates invert clipped bounds. Independent review found that case and verified the fix.

## Coordination

For item-142, the small independent hooks under assignment rule 13 touch only dispatch calls in guest_kernel.zig, dinosaur level lookup and selection in models.zig and passing the chosen level through model_gpu.zig while retaining the full skinned shader. The changes preserve parity's role classification, behavior, camera, shaders and pose work. The bake, selection policy, worker helper and checks live outside its scope. Item-144 covered Intel pacing measurements. No changes here to presentation timing, GPU synchronization or benchmark instrumentation. The item-146 maintenance work retains the same fence query contract. The final replay includes the concurrent vehicle route changes in 0b54e3e4.

## Measured

The project fixture produced 1,000 guests, 174 dinosaurs and 46 livestock in the park and 1,104 dinosaurs and 396 livestock in the reserve. On this four-CPU-quota Linux VM I alternated the process order for six pairs per scene, 240 warm-up ticks and 720 timed ticks per process, four workers, 4×, native ReleaseFast. On 5ba088be with only the guest dispatch change, the median of mean park tick times fell from 1.559 to 1.156 ms (1.35×) and median p99 from 5.76 to 3.85 ms. Reserve controls without guests varied from 1.212 to 1.140 ms. All final digests matched within each scene. VM stalls occurred in both builds.

### CPU comparisons

The [benchmark procedure](../perf/standalone.md) uses fixture seed 12345, 192 cells per side, 240 warm-up and 720 timed ticks. Native ReleaseFast, four workers requested, median of per-process means. Each control and variant used the same save. Only the listed changes differ within each pair. Speedups are separate measurements.

| Revision and changes | Scene | Pairs | Mean tick in ms | Speedup | Median p99 in ms |
| --- | --- | ---: | ---: | ---: | ---: |
| e3364627 with the three CPU changes through 855723b0 | Park | 11 | 1.719 → 1.109 | 1.55× | 6.12 → 3.58 |
| Same | Park walk | 3 | 1.558 → 1.225 | 1.27× | 4.23 → 3.73 |
| Same | Reserve | 11 | 1.262 → 1.195 | 1.06× | 4.04 → 4.11 |
| Same | Reserve walk | 3 | 1.496 → 1.440 | 1.04× | 3.18 → 5.37 |
| 593c1320 already has guest scheduling. Add final spatial and collision changes | Park | 11 | 1.144 → 1.133 | 1.01× | 3.61 → 3.55 |
| Same | Reserve | 11 | 1.246 → 1.099 | 1.13× | 3.55 → 3.47 |
| Same | Park walk | 3 | 1.201 → 1.212 | 0.99× | 3.94 → 3.87 |
| Same | Reserve walk | 3 | 1.525 → 1.555 | 0.98× | 4.60 → 5.14 |

The park improved in every combined four-worker pair. Reserve walks varied, improving in only one of three paired runs. The combined four-worker series without walks recorded one control tick and four changed ticks above 33 ms across both fixtures. In the final eleven-pair series per scene those counts were three and one respectively. The highest combined park tick reached 93 ms. The final spatial changes improved the one-worker reserve 1.18× in four pairs. Measure tails on an idle physical host before drawing conclusions about stalls.

I also replayed the first 65,536 reserve and 10,360 park body queries from up to 60 ticks on each final grid. Every ordered edge list and overflow bit matched the full scan. In eight alternating rounds of about a million calls per case, the median reserve lookup fell from 123.67 to 38.84 ns (3.18×). No fences intersected those reserve queries. Park queries with many actual edges rose from 139.79 to 142.59 ns (2%). This isolates the broad phase. The whole-simulation test includes index construction.

### Dinosaur geometry

I compared the 12 source rigs after fitting their foot weights and sampling each rig at eight stride phases plus eating, drinking, sleeping and death inputs. Six directions per pose gave 864 two-sided outline comparisons against full geometry at a 400-sample bounding diagonal. Mean symmetric difference divided by union went from 1.830% with the previous coarse list to 1.261% distant and 0.628% intermediate. Distant p95 fell from 2.865% to 1.775%, with 42 individual samples worse. Intermediate p95 was 0.969%. The bake keeps every active bone. I kept extra triangles for the pterosaur, ceratopsian, raptor and stegosaur after the first outline comparisons. These statistics compare against the old **coarse** list. Intermediate detail replaces full geometry at some distances.

The headless camera replay uses e3364627, matching world digests, 932 × 1005 aspect, 150 m orbit, 0.95 pitch, 240 warm-up ticks and 144 samples over 720 ticks. Estimates use the engine's coverage, hysteresis, frustum, live population and tick positions. They exclude shadows, non-dinosaurs and rendering interpolation. The last column models transformed vertices with meshoptimizer's 32-entry cache and no warp or primitive group limits. Actual GPUs vary.

| Overview | Mean dinosaur triangles before and after | Estimated vertex transforms before and after |
| --- | ---: | ---: |
| Park High | 1,049,606 → 270,552 | 1,254,277 → 221,294 |
| Park Ultra | 1,651,108 → 339,718 | 1,924,458 → 274,420 |
| Reserve High | 5,175,250 → 2,263,308 | 6,622,113 → 1,977,843 |
| Reserve Ultra | 6,179,220 → 2,693,489 | 7,732,679 → 2,400,219 |

The actual offscreen SDL viewer on software Vulkan, same reserve save at tick 240, camera `218,23.277,193,150,0.3,0.95`, light 0.48, 932 × 1005, reported 5,678,289 → 2,798,544 model triangles on High and 6,961,271 → 3,298,284 on Ultra. Both loaded 84 models with zero failures and retained 2,262 visible instances. Draw counts rose from 85 to 87 and 92 to 94. These are geometry counts. Hardware FPS remains unmeasured. The compressed pack grew from 929,395 to 1,534,123 bytes.

High and Ultra overview frames differed by 0.363 and 0.306 on average per eight-bit RGB channel. The High close-up at `224.09,19.4,209.07,17,2.4,0.25` was byte-identical. The ground-level view at yaw 3.13 and pitch 0.08 showed the same foreground animal. The first low-angle camera at yaw 0.18 was inside the hillside in both builds. I excluded it and moved the camera for the comparison. Also compared Low and a pair of hillside views five ticks apart.

## Choices made

- Keep the same rows, chunks, phase boundaries, random draws and event order. Short guest phases can use the calling thread.
- Compare candidate triangle lists against the original posed skins before choosing detail levels. Keep close views and authored materials.
- Read adjacent spatial squares as one horizontal slice and retain insertion order. During the region flood mark 8 × 8 blocks containing a building or a fence. North and west edges belong to the cell at their coordinates. The two outside lines map to the last cell. Before the next flood and above 512 cells per side the original scan always runs. Occupied blocks still use the original gate, wall, collision and overflow logic.

## Workarounds

The cloud SDK uses software Vulkan for matched image comparisons. It cannot establish hardware frame rates.

## Tests

Nine standalone kernel tests passed with Zig ReleaseSafe, including sparse dispatch at the worker threshold. On e3364627 both fixtures gave byte-identical saves after 960 control ticks on one worker versus 480 changed ticks on four workers then 480 resumed on one. The unmodified scenery pack rebuilt byte for byte with meshoptimizer a225a57.

I built before and after viewers with the SDK from `src/viewer/setup.sh --software`, the same model pack from `tools/models.sh` and isolated profiles. Used `--shot` and `--shot-list` with the camera above. Rebuilt with `python3 -B tools/standalone/art/scenery_lods.py --check` using meshoptimizer a225a57 and verified the 139 preexisting entries were byte-identical.

The combined dispatch, spatial and collision changes passed all 11 tests in `zig test -O ReleaseSafe -fno-llvm src/kernels/standalone.zig`. On d09ecfdc, comparing against the same snapshot with the four changed kernel files restored to their original versions in a disposable copy, both fixtures matched a one-worker 960-tick save byte for byte after 480 ticks at four workers plus 480 resumed on one. Four-worker park, reserve and both walk digests also matched in the e3364627 benchmark comparison.

The integrated working build before the extreme-coordinate guard passed 998/998 checks with `zig build test -j2 --summary all`. On d09ecfdc, 76 focused ReleaseSafe tests covering the viewer, guests, routes and vehicle clearance passed, as did the 11 kernel checks and a wasm32-wasi type check with the web package compiler flags and `-fno-emit-bin`. Review of d09ecfdc found no remaining blockers.

All 84 timed pairs across the three stages preserved the scenario digest. Only the original dispatch study and the two matched comparisons above count toward this total.

## Left

- Measure High and Ultra GPU frame times and long frames on dellpc, then inspect continuous zoom, contact and animation. Keep mjapc runs under their separate authorization. No 3× end-to-end improvement has been established.
- Leave the prototype guest route cache out of this change. It required about 13 MiB more resident memory in the audit and overlapped active visitor work. Revisit a smaller cache with invalidation and route-tie tests after parity work.
