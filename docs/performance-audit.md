# Performance audit

Claude@cloud-gv19x5, December 19, 2026. Dinosaur Park 0.5.0-dev at `f166781`, Zig 0.17.1. Work record: [item-163](handoffs/item-163.md).

This audit covers the simulation, the shared presentation code, the Godot 0.5.0 frontend and the standalone SDL3 viewer. It answers two questions: where time goes, and why frame rate falls steeply from Low to Medium and only gently from Medium to High and Ultra.

**Current guide:** [frame rate of the Godot 0.5.0 game](perf/godot.md). This page is the audit as it stood on December 19, 2026. [Since the audit](#since-the-audit) lists which findings have been dealt with. File lines and preset values below are from that day.

**Read this first.** The audit ran in a cloud container with no GPU. Simulation times are real. Draw, primitive and upload counts are real. Renderer times come from software rasterizers (llvmpipe and Lavapipe) and only show relative cost. Every frame rate claim needs a run on `mjapc` or `dellpc` before it is accepted. Findings marked *read* come from reading code and were not measured.

## Summary

1. **The simulation is not the frame rate problem.** The 1,000-guest park averages 0.55 ms a tick and the 1,500-animal reserve 0.94 ms, with no tick over 3 ms. Simulation work matters for hitches, not for average frame rate.
2. **Low to Medium is steep because Medium turns on every cost class at once.** It renders 1.78× the pixels, adds the whole sun shadow pass, swaps every reduced shader for the full one, turns on cloud shadows and clutter, and widens the view. Medium to High only scales what is already on (MSAA 2×, glow, a larger shadow map).
3. **Sun shadows are the largest single lane in the step.** With only shadows turned off, Medium costs 27 to 38% less on the software rasterizer. Render scale is second at 0 to 23%. No other single lane is above the noise.
4. **The rest of the gap is the Low-only shader and detail variants.** They need every lane at its Low value, so Medium gets none of them.
5. **Two Godot host savings landed** with byte-identical images. See [Landed](#landed).
6. **Flattening the step needs a decision on how Medium looks.** The options are in [Choices for Matt](#choices-for-matt).

## Measurements

### Simulation, headless

ReleaseFast, four workers, 240 warm-up ticks and 720 timed ticks, fixtures from `src/tests/benchmark_fixture.zig` ([recipe](perf/standalone.md#live-populations)). Four-CPU cloud VM, one run each.

| Scene | Population | Mean tick | p95 | p99 | Worst | Over 33 ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Park | 1,055 to 1,289 guests, 174 dinosaurs, 41 livestock | 0.549 ms | 0.687 ms | 1.401 ms | 2.853 ms | 0 |
| Reserve | 1,104 dinosaurs, 396 livestock | 0.941 ms | 1.297 ms | 1.491 ms | 2.493 ms | 0 |

Digests: park `7d0865bbabd5e7b3`, reserve `68bbd2a6e2ade36c`. At 4× speed a 60 fps frame carries one tick, so the simulation takes about 3 to 6% of a 16.7 ms frame. These fixtures do not include a fence break, a storm, a truck dispatch or a day boundary, which are where the hitches below come from.

### Godot frontend, work submitted

Showcase Park at tick 90,226, 941 × 1030, light time 0.30, paused frames, Godot 4.7 GL Compatibility on llvmpipe. Cameras `avenue`, `lagoon` and `woodland` from `tests/fixtures/parity.json`, plus `overview` (the lagoon focus from 150 m). Two runs gave byte-identical images and identical counts.

| Camera | Draws, Low / Medium / High | Primitives, Low / Medium / High | Medium ÷ Low | High ÷ Medium |
| --- | ---: | ---: | ---: | ---: |
| Avenue | 171 / 352 / 421 | 302,625 / 865,899 / 1,349,393 | 2.86× | 1.56× |
| Lagoon | 88 / 180 / 215 | 128,858 / 420,047 / 624,894 | 3.26× | 1.49× |
| Woodland | 83 / 178 / 210 | 87,077 / 246,166 / 512,154 | 2.83× | 2.08× |
| Overview | 96 / 165 / 230 | 158,500 / 307,178 / 458,964 | 1.94× | 1.49× |

Godot counts include the shadow passes. Medium also renders 1.78× the pixels of Low, so the fragment load rises by more than these ratios.

### SDL viewer, software frame time

Same save, cameras and size. Lavapipe with four threads, mean of 8 paused frames. Run-to-run noise was about ±10%. **These are CPU rasterizer times.** MSAA in particular costs far more here than on a GPU, so the High and Ultra columns overstate those steps.

| Camera | Low | Medium | High | Ultra | Medium ÷ Low |
| --- | ---: | ---: | ---: | ---: | ---: |
| Avenue | 120 ms | 321 ms | 595 ms | 1,138 ms | 2.68× |
| Lagoon | 158 ms | 375 ms | 490 ms | 854 ms | 2.37× |
| Woodland | 101 ms | 245 ms | 369 ms | 725 ms | 2.43× |
| Overview | 175 ms | 482 ms | 696 ms | 1,209 ms | 2.76× |

### Which Medium lane costs what

A scratch viewer build read one setting at a time from the environment. Each row is Medium with that one lane set to its Low value. Mean of 6 frames, same noise.

| Medium with | Avenue | Lagoon | Woodland | Overview | Change |
| --- | ---: | ---: | ---: | ---: | --- |
| Nothing changed | 318 ms | 380 ms | 283 ms | 521 ms | |
| Shadows off | 231 ms | 253 ms | 176 ms | 331 ms | −27 to −38% |
| Render scale 75% | 323 ms | 329 ms | 219 ms | 407 ms | 0 to −23% |
| Surface detail Low | 319 ms | 364 ms | 231 ms | 491 ms | within noise, −18% in woodland |
| View range Short | 317 ms | 384 ms | 245 ms | 493 ms | within noise |
| Water Low | 332 ms | 384 ms | 261 ms | 536 ms | within noise |
| Effects off | 358 ms | 381 ms | 267 ms | 500 ms | within noise |
| Clutter off | 353 ms | 420 ms | 264 ms | 507 ms | within noise |
| Low preset | 126 ms | 164 ms | 107 ms | 183 ms | −57 to −65% |

Shadow map size alone, Medium, mean of 6 frames:

| Shadow map | Avenue | Lagoon | Woodland | Overview | Pixels changed by more than 16/255 |
| --- | ---: | ---: | ---: | ---: | --- |
| 2048² (current) | 365 / 334 ms | 393 / 393 ms | 277 / 265 ms | 519 / 522 ms | |
| 1536² | 320 ms | 362 ms | 237 ms | 476 ms | 0.00 to 0.27% |
| 1024² | 298 ms | 363 ms | 237 ms | 482 ms | 0.05 to 1.19% |

Reading these together:

- Turning shadows off saves about a third. Shrinking the map to a quarter of the texels saves about a tenth. On this rasterizer most of the shadow cost is drawing the casters and sampling the map, not filling it. A bandwidth-bound integrated GPU will weigh the fill more, so the 1536² result is a floor for `mjapc`, not an estimate.
- Shadows off plus 75% scale still leaves Medium well above Low. The remainder is what Low gets only as a bundle: the `LOW_GROUND`, `LOW_RIGID` and `LOW_CANOPY` shaders, merged tree clusters and the coarser detail thresholds (`src/presentation/rendering/gpu.zig:567`, `model_gpu.zig:572`, `bounds.zig:165`).

## Why Low to Medium is a cliff

The presets follow 0.3.1 (`scripts/settings.gd` `PRESETS`). `Preferences.preset` in `src/ui/management/preferences.zig:147` sets every lane from one index.

| Lane | Low | Medium | High | Ultra |
| --- | --- | --- | --- | --- |
| 3D resolution | 75% (0.56× pixels) | 100% | 100% | 100% |
| MSAA | off | off | 2× | 4× |
| Glow | off | off | on | on |
| Sun shadows, Godot | off | 1024 atlas, 2 splits, 110 m | 2048, 2 splits, 170 m | 4096, 4 splits, 260 m |
| Sun shadows, viewer | off | 2048², 4 taps | 3072², 9 taps | 4096², 9 taps |
| View distance | 240 m | 380 m | 560 m | 850 m |
| Mesh detail error | 3.0 px | 1.5 px | 1.0 px | 0.75 px |
| Ground shader | reduced | full, with grit, blades and six-tap rock | adds a tier | same |
| Model shader, viewer | one texture for canopies and far props | full shader for everything | same | same |
| Water | 2 fetches | adds cloud reflection | adds ripples and bank reflection | same |
| Cloud shadows, seabirds | off | on | on | on |
| Clutter | off | 45 m, 37.5% | 70 m, 65% | 100 m, 100% |

Low to Medium changes ten lanes, and four of them go from off to on. Medium to High changes MSAA, glow and sizes. An integrated GPU pays for the Medium step three ways at once: more pixels, more work per pixel, and a second pass over the scene's geometry for shadows. A discrete GPU absorbs the later steps because they are mostly bandwidth it has to spare.

Two details make Medium heavier than it has to be:

- The viewer's Medium shadow map is 2048², four times the texels of the 1024 atlas that 0.3.1 and the Godot frontend use at Medium (`src/presentation/sun.zig:7`, `godot/scripts/host.gd:714`).
- In the Godot frontend the 62.5% of clutter blades that Medium drops are still rasterized and then discarded per fragment (`godot/shaders/zig_ground.gdshader:86`, `:708`). *Read.*

## Findings

Effort is S (hours), M (a day or two) or L (longer). "Identical" means the change should produce the same pixels or the same simulation digest and can be proved that way.

### Renderer, Godot frontend

| # | Finding | Where | Fix | Effort | Look |
| --- | --- | --- | --- | --- | --- |
| G1 | Every model slot re-sent its instance buffer every frame, static scenery included | `host.gd` `_draw_models` | **Landed.** Send only when the rows differ | S | Identical |
| G2 | One `seconds` uniform write per slot per frame, 68 to 206 material updates | `host.gd`, `zig_model.gdshaderinc` | **Landed.** One global uniform | S | Identical |
| G3 | Dropped clutter blades are discarded per fragment, which also blocks early depth on those triangles | `zig_ground.gdshader:86`, `:708` | Bake a per-clump seed and collapse dropped blades in the vertex stage | M | Identical if the seed matches |
| G4 | Instance, bone and far-tree float textures are rebuilt and uploaded as a new `Image` every frame | `src/godot.zig:1472`, `host.gd:1287` | Upload only the rows in use, skip when unchanged | M | Identical |
| G5 | Draw slots are keyed by a formatted string per draw per frame | `host.gd:1303`, `:1230` | Have Zig emit a stable integer slot id | S | Identical |
| G6 | The HUD and world overlay build a new `ArrayMesh` from seven arrays every frame | `host.gd:1083` | Keep the mesh and skip the rebuild when Zig reports no change | M | Identical |
| G7 | `multimesh_allocate_data` runs whenever a slot's count changes, which is every time the camera moves | `host.gd:1326` | Allocate with headroom and set the visible instance count | S | Identical |
| G8 | Sun shadows stay on when the orbit camera is farther from the ground than the shadow reach, so every fragment samples a map with nothing in it | `host.gd:713` | Turn the light's shadow off past the reach. Warm both shader variants first | S to M | Identical past the fade |
| G9 | All opaque models draw two-sided | `zig_model.gdshader:3` | Back-face cull closed meshes | M | Needs a check of model winding |
| G10 | About 16 ground uniform writes a frame with unchanged values | `host.gd:1544` | Write on change | S | Identical |

A single shadow cascade for Medium orbit views was tried and withdrawn. It cut primitives by 0 to 17% but visibly changed shadows near the camera.

### Renderer, SDL viewer

| # | Finding | Where | Fix | Effort | Look |
| --- | --- | --- | --- | --- | --- |
| V1 | Terrain draws before models, so ground under buildings, trunks and animals runs the costliest shader and is then covered | `gpu.zig:593` | Draw opaque models first, then terrain, then glass and water | S to M | Coplanar surfaces need a capture comparison |
| V2 | Medium uses the general ground and model shaders with High-only branches decided at run time | `gpu.zig:567`, `model_gpu.zig:305`, `shaders/build.py` | Build Medium variants with the quality constant folded in | M | Identical |
| V3 | Static shadow casters are redrawn into the shadow map every frame | `model_gpu.zig:534` | Keep static casters in a cached depth map, redraw when the snapped light origin or sun moves, add moving casters each frame | L | Identical |
| V4 | Off-screen shadow casters draw at their finest mesh level | `model_gpu.zig:605` | Pick a level from the shadow map's texel size | M | Shadow edges only |
| V5 | Every model pipeline, shadow included, has culling off | `model_gpu.zig:132` | Cull back faces on closed meshes | M | Needs a winding check |
| V6 | All terrain blends, which forces a read of the target for opaque land | `gpu.zig:74` | Split opaque land from sky, sea and bridges in the vertex order, then draw it without blending | M | Identical. The land range also holds blended kinds today, so a pipeline switch alone is wrong |
| V7 | The whole map's water is one unculled draw outside Low | `gpu.zig:620` | Chunk-cull water when single-sampled. The earlier pixel difference was under MSAA | S | Needs a capture comparison on Intel |
| V8 | A full 3×3 inverse per model vertex | `shaders/model.vert:244` | Cofactor form | S | Identical within float rounding |
| V9 | Glow takes 13 taps at full resolution | `shaders/post.frag:47` | Blur at half resolution | M | High and Ultra glow softens slightly |
| V10 | Ground fragments about to be replaced by fog still run full shading and shadow taps | `shaders/sky.glsl:165` | Skip detail and shadow taps when fade is near 1 | S | Identical at the threshold chosen |

All *read*, except that the lane table above supports V3 and V4 as the largest of these.

### Presentation, both frontends

| # | Finding | Where | Fix | Effort |
| --- | --- | --- | --- | --- |
| P1 | Dinosaurs within 160 m sample their full rig every frame. The 20 and 30 Hz far pose needs both distance and small size, so the usual 150 m overview throttles almost none of a 1,104-animal herd | `src/presentation/models.zig:1125`, `:1163` | Gate on screen size alone, or sample across the job pool | S or M |
| P2 | Every edit runs the full scene load: all fixed placements, a re-concatenated static mesh (about 12 MB in Showcase), the whole meadow and the minimap | `src/view.zig:704`, `terrain.zig:658`, `meadow.zig:158` | Cache the meadow per patch and rebuild placements for changed cells only | M to L |
| P3 | The same load resets the storm and seabird clocks, so lightning and birds jump on every edit | `src/view.zig:705` | Reset them on park entry only | S |
| P4 | Models, textures and room packs load on first sight, inside the frame | `models.zig:593`, `:450` | Warm people, dinosaurs, livestock and vehicles on the loading screen | S to M |
| P5 | Each dinosaur and each drawn person formats an asset name and looks it up in a string map every frame, before culling for dinosaurs | `models.zig:1126`, `:822` | Index assets by type | S |
| P6 | The fixed-scenery loop tests every tree, fence part and building each frame | `models.zig:764` | Bucket into 16-cell chunks | M |
| P7 | Instances are copied three times before reaching the GPU | `model_gpu.zig:490`, `:520`, `gpu_buffer.zig:15` | Stage ranges directly | S |
| P8 | Minimap markers for every dinosaur are re-tessellated every frame | `src/ui/hud/minimap.zig:234` | Cache per tick and zoom | S to M |

All *read*. No per-frame heap allocation or sort was found in the draw path.

### Simulation

| # | Finding | Where | Fix | Effort |
| --- | --- | --- | --- | --- |
| S1 | A dinosaur breaking one fence edge, a mended edge, a grown tree or a finished building each rebuild the whole map draft and bump every revision. That triggers a region flood, the guest graph rebuild with all cached routes dropped, the transport network and a re-search by every walking party. A breach of N edges costs N rebuilds | `src/world/edit.zig:281`, `:322`, `:455`, `game/staff/operation_fence.zig:95`, `wild_trees.zig:99` | An in-place path for single-edge and single-tree changes with a dirty rectangle. Batch same-tick mends into one draft | L, batching alone M |
| S2 | Autosave serializes, hashes, re-validates, writes and syncs on the main thread on the day-boundary tick, together with the economy close | `src/view.zig:3280`, `saves/slots.zig:445` | Keep the checkpoint on the main thread, move the store write and sync to a worker | M |
| S3 | Vehicle route solves have no per-tick limit. After a storm or breakout each pending order can run a 4,096-state search in the same tick, and each search allocates its queue and two hash maps | `game/staff/dispatch.zig:1087`, `vehicles/vehicle_route.zig:279`, `:476` | Reuse the solver's scratch (identical). One solve a tick in order id order (changes results) | S to M |
| S4 | About a dozen global systems all run on `tick % 15 == 0`, and several more stack on multiples of it. This sets the p99 | `breeding.zig:446`, `stock_birth.zig:138`, `wild_plants.zig:90`, `dispatch.zig:1045`, `exhibits.zig:411` and others | Give each system its own phase. Changes digests | S each |
| S5 | Welfare reads 169 cells per animal once a second for tree cover, about 237,000 reads on one tick in the reserve | `breeding.zig:242`, `kernels/map.zig:950` | Summed-area table keyed on the tree revision | S to M |
| S6 | Every building's door is recomputed every tick with a perimeter scan | `visitors/visitor_decisions.zig:40` | Cache on the graph version, as `Exposure.prepare` already does | S |
| S7 | The crowd grid and gardens are rebuilt every tick | `visitor_outings.zig:114` | Rebuild on change | S |

All *read*. S1 to S3 are hitch sources. S4 to S7 are worth doing only after a per-system timer confirms them, because the simulation already has headroom.

## Landed

Godot host, commit `Godot host: one clock write a frame and no upload for unchanged model rows`:

- **G1.** A slot's multimesh buffer is sent only when its rows differ from the previous frame. With a resting camera the 12 shots sent 0 to 2 buffers a frame, down from one per draw (68 to 206).
- **G2.** Models read the simulation clock from the `model_seconds` global uniform.

All 12 shots (Low, Medium and High at four cameras) are byte-identical to the baseline. The effect on frame time needs `dellpc`. It should show most at High and Ultra, where the frontend is more CPU-bound.

## Since the audit

Checked against the code on December 22, 2026.

| Finding | State |
| --- | --- |
| G5, G10 | Done. Zig decides the model slots (item-212), and the ground shader settings are written on change (item-214) |
| G6 | Tried and dropped for the interface: its vertices differ every frame (item-214) |
| G8 | Does not apply on Medium. The bottom of the overview is inside the 110 m shadow reach |
| P2 | Mostly done. Ground, meadow, chunks and the Huge minimap follow what changed (item-175, item-179). Scenery rows are still all placed again |
| P4 | Partly done. Flying animals, livestock and the owner load with the park. A vulture that first appears in play still loads in that frame |
| P6 | Done another way. Rows are tested eight at a time (item-194) |
| S1 | Mostly done. An edit patches the map (item-186). A fence change still floods the regions |
| S2 | Done. A worker hashes and writes the autosave (item-175, item-194) |
| V1 for Godot | Little to gain. Godot 4.7's Compatibility renderer already runs a depth prepass |
| G3, G4, G7, G9, P1, P3, P5 | Open |

The other viewer (V) and simulation (S) rows have not been checked again. What is left for the Godot game is in [its guide](perf/godot.md#left-to-do).

## Choices for Matt

Matt chose all five on December 19, 2026. They are on `dev`, see [item-163](handoffs/item-163.md) for what changed and the before and after counts.

Each of these flattens the Low to Medium step and each changes how Medium looks, so none was applied. They are independent and listed by expected gain.

1. **Shrink the viewer's Medium shadow map from 2048² to 1536².** 44% fewer texels, about 8 to 12% less software frame time, and 0.0 to 0.3% of pixels differ by more than 16/255. This moves the viewer toward the 1024 atlas that 0.3.1 used at Medium. Lowest risk of the five.
2. **Add an 87.5% render scale and use it for Medium.** 23% fewer pixels. The viewer's scale steps are quarters today (`gpu.zig:116`). Medium becomes slightly softer and the viewer gains a composite pass.
3. **Stagger Medium's detail rows** between Low and High instead of at High's side: mesh error 2.0 px, building near radius 45 m, view distance 320 m (`src/godot/policy.zig:10`). A deliberate difference from 0.3.1.
4. **Move the six-tap rock texturing and the bank reflection from Medium to High** (`ground_quality`, `water_detail`). Cliffs and banks get flatter on Medium.
5. **Stop terrain from casting sun shadows on Medium in the Godot frontend.** It removes the largest caster from both cascades. Hills stop shadowing objects on Medium.

A structural alternative to 2 to 5 is a fifth preset between Low and Medium that keeps Low's shaders and resolution and adds only shadows. The lane table says that is the one lane players would miss most and the one that costs most, so it is the natural halfway point.

## Suggested order

1. Time the landed Godot change and choice 1 on `mjapc` (Low, Medium) and `dellpc` (High, Ultra) with the [frame cost procedure](perf/frame-cost.md#measuring-frames).
2. V3 and V4, the shadow caster work. It is the largest measured lane and keeps the look.
3. V1 and V2 for per-pixel cost at Medium.
4. S2 and S1 for hitches, then P1 for the reserve.
5. G3 to G7 for the Godot frontend's CPU side at High.

## Not verified

- Any frame rate on real hardware.
- Godot's tap counts for each soft shadow quality level and its opaque draw order.
- The reserve fixture has no guests and the park fixture has no storm, breakout or day boundary, so S1 to S3 were not reproduced.
- Viewer findings other than the lane and shadow map tables.
- Windows and macOS.

## Reproduce

```sh
# Simulation
work=$(mktemp -d)   # then follow docs/perf/standalone.md#live-populations with -O ReleaseFast
"$work/benchmark" "$work/park.save" --threads 4

# Godot counts and images (Godot 4.7 on PATH)
tools/godot.sh --xvfb --mute --showcase --size 941x1030 --shots "$out" --views views.json

# Viewer images and software frame time (SDL 3.2, glslc and Lavapipe installed)
sdk=$(src/viewer/setup.sh)
zig build viewer -Doptimize=ReleaseSafe -Dviewer-sdk="$sdk" --prefix "$out/viewer"
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json SDL_VIDEODRIVER=offscreen LP_NUM_THREADS=4 \
    "$out/viewer/bin/park-view" --shot showcase.save --mute --size 941x1030 --quality medium \
    --camera 233.0,2.57,259.0,53.79,1.28,0.635 --fov 50 --light-time 0.3 --frames 8 --output "$out/lagoon.png"
```

Each entry in `views.json` has `name`, `quality` (0 to 2), `camera`, `fov`, `light_time` 0.3, `freeze` true and `frames` 6. `tools/view.sh --shot` fetches its software driver from a Debian mirror. Where that host is blocked, build the viewer against a system SDL as above.

## Medium on mjapc, December 20, 2026

Matt's slow Medium logs (`[frames] ... model_triangles=`) came from the SDL viewer, which `./play` opened until this date. The Godot frontend had never run on `mjapc`. Showcase, Medium, the six-shot benchmark of each frontend, dev `b04a6890`, Intel UHD (CML GT2), Mesa 26.3.1, Godot 4.7, all at 1896 × 1030 (the compositor stretched the 0.3.1 and viewer windows to that size):

| Frontend | fps | 1% low | Mean | Draws | Triangles |
| --- | ---: | ---: | ---: | ---: | ---: |
| Godot 0.3.1 (`0ac406c5`) | 22.3 | 8.4 | 44.8 ms (GPU 43.5) | 405 | 1.60M |
| Godot 0.5.0 (`tools/godot.sh --benchmark 1`) | 21.1 | 10.9 | 47.4 ms | 270 | 538k |
| SDL viewer (`--benchmark --route showcase`, 3 views, about 212 guests) | about 10.9 | | 91.4 ms | 108 to 300 | 268k to 884k |

0.5.0 is within 5% of 0.3.1 with a better 1% low. Medium on this laptop is GPU-bound in both. Since then `./play` and `dinopark` open the Godot frontend and the viewer is `./view` (`dinopark-view`).
