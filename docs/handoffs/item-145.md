# Dinosaur rendering and guest scheduling

Status: open

## Done

- Claimed as Codex@cloud-36a3 in 55e83a2d. Started with Dinosaur Park v0.4.0-beta.1+g5ba088be, Zig 0.17.1.
- 9b0cdc22 dispatches guest phases according to live rows.
- a1b6ab17 adds two baked levels per dinosaur. The submitted draw counter from item-142 remains intact.

## Coordination

For item-142, the small independent hooks under assignment rule 13 touch only dispatch calls in guest_kernel.zig, dinosaur level lookup and selection in models.zig and passing the chosen level through model_gpu.zig while retaining the full skinned shader. Leave parity's role classification, behavior, camera, shaders and pose work intact. The bake, selection policy, worker helper and checks live outside its scope. Item-144 owns Intel pacing measurements. No changes here to presentation timing, GPU synchronization or benchmark instrumentation.

## Measured

The project fixture produced 1,000 guests, 174 dinosaurs and 46 livestock in the park and 1,104 dinosaurs and 396 livestock in the reserve. On this four-CPU-quota Linux VM I alternated the process order for six pairs per scene, 240 warm-up ticks and 720 timed ticks per process, four workers, 4×, native ReleaseFast. On 5ba088be with only the guest dispatch change, the median of mean park tick times fell from 1.559 to 1.156 ms (1.35×) and median p99 from 5.76 to 3.85 ms. Reserve controls without guests varied from 1.212 to 1.140 ms. All final digests matched within each scene. VM stalls occurred in both builds.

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

## Choices made

- Keep the same rows, chunks, phase boundaries, random draws and event order. Short guest phases can use the calling thread.
- Compare candidate triangle lists against the original posed skins before choosing detail levels. Keep close views and authored materials.

- Read adjacent spatial squares as one horizontal slice and retain insertion order. During the region flood mark 8 × 8 blocks containing a building or a fence. North and west edges belong to the cell at their coordinates. The two outside lines map to the last cell. Before the next flood and above 512 cells per side the original scan always runs. Occupied blocks still use the original gate, wall, collision and overflow logic.

## Workarounds

The cloud SDK uses software Vulkan for matched image comparisons. It cannot establish hardware frame rates.

## Tests

Nine standalone kernel tests passed with Zig ReleaseSafe, including sparse dispatch at the worker threshold. On e3364627 both fixtures gave byte-identical saves after 960 control ticks on one worker versus 480 changed ticks on four workers then 480 resumed on one. The unmodified scenery pack rebuilt byte for byte with meshoptimizer a225a57.

I built before and after viewers with the SDK from `src/viewer/setup.sh --software`, the same model pack from `tools/models.sh` and isolated profiles. Used `--shot` and `--shot-list` with the camera above. Rebuilt with `python3 -B tools/standalone/art/scenery_lods.py --check` using meshoptimizer a225a57 and verified the 139 preexisting entries were byte-identical.

The combined dispatch, spatial and collision changes passed all 11 tests in `zig test -O ReleaseSafe -fno-llvm src/kernels/standalone.zig`. On 593c1320 with and without the item-145 changes both fixtures matched a one-worker 960-tick save byte for byte after 480 ticks at four workers plus 480 resumed on one. Four-worker park, reserve and both walk digests also matched in the e3364627 benchmark comparison.

## Left

Finish CPU and visual comparisons. Review graphics and simulation changes independently.
