# Should Dinosaur Park have its own engine?

> **Shipping reference.** This note records work on earlier revisions. Use the [DP-Zig source map](orientation.md) and [current checks](testing-flags.md) for dev. Older paths and commands refer to the [archived game](versions.md).

**Update, December 16, 2026.** The [standalone executable](zig-engine.md) now loads a settled park, rebuilds the native map, runs new A* searches and advances guest batches at 15 Hz. [Build and capture instructions](../engine/README.md) cover the current tool. The smaller programs below remain useful to isolate a single calculation.

Matt asked for a starting plan on 2026-12-14. The time limits and decision thresholds below are suggestions. [Terrain queries now run in standalone Zig](#1-run-one-park-calculation-outside-godot). The [GPU measurements](#is-the-forest-test-worth-running) found too little time in the forest to justify building a viewer for it.

**Start with one island, two camera paths and one simulation calculation.** Can we run existing park code without Godot? Can we draw the same forest materially faster at the same quality? Decide each question separately. A successful test earns one more experiment. Godot remains the shipping engine throughout.

## First session • capture the evidence

Budget half a day. Deliver a baseline report and start the terrain fixture in step 1 before adding a graphics dependency.

1. Pin one clean `dev` commit and use its game, assets and tools for both runs. Record the showcase file hash, GPU, driver, build options, actual window and internal render sizes. Use the shipped showcase read-only. Keep captures, builds and caches outside the project.
2. On `dellpc`, run the commands below from the project root, one at a time with no other GPU work or test suite running. Follow [local run rules](handoffs/assignments.md). Check the report names the NVIDIA GPU. Leave the Low check on `mjapc` to Matt.
3. From [the benchmark](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/benchmark.gd), keep the per-frame CSV, report and pictures for all six shots. Highlight **walk** (first person) and **overview** (strategy). From [render counts](perf/rendering.md), keep the terrain, merged trees, far trees and empty control timings, including spread. Repeat noisy readings. These removal tests estimate where time goes. Their differences can overlap.
4. If terrain and trees together offer little room to save time relative to noise, stop the forest test here. Use the report to choose a more expensive workload or tune the current game. The standalone calculation is still useful.

```bash
U="$HOME/.cache/dinopark-agents/engine-experiment"
mkdir -p "$U"/{data,config,cache,shots}
export XDG_DATA_HOME="$U/data" XDG_CONFIG_HOME="$U/config" XDG_CACHE_HOME="$U/cache"
lock="$HOME/.cache/dinopark-agents/gpu.lock"
flock "$lock" ./play --benchmark=1
flock "$lock" ./play --rendercount --preset=1 --nohud --rctime \
  --rckinds=terrain,trees,nothing --rcout="$U/count.csv" --rcshots="$U/shots"
```

The benchmark measures a running park. Render counts freeze it. Neither is the control for a viewer that draws only part of the park. Build that control in step 2.

## 1. Run one park calculation outside Godot

**Passed on Linux x86-64.** [Build, capture and replay](../tools/engine-experiment/README.md) with Zig 0.17.1. The executable owns a float32 corner grid and streams float64 queries through the game's [HeightField.heightAt](../engine/src/kernels/height_field.zig). A file trace of a run with an empty environment showed only the fixture opened. This tool is separate from setup, exports, `./play` and the shipping extension.

**Compatibility.** In the cloud, Godot 4.7.2 and the game at `8327950c` generated a 256-cell island from seed 7. [Terrain.height_at_gd](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/world/terrain.gd) supplied the reference heights. Each capture covers all 66,049 corners, both halves of every cell, diagonal ties, non-binary fractions and probes across both limits. There were 2,371 shoreline cells and 8,503 cells with at least a meter between their highest and lowest corners. Two captures were byte-identical. With only the executable and one fixture present, two runs each matched all 333,313 answers to the bit.

**Can we improve on it?** The park clamps the high end of each axis 0.001 cell (2 mm) inside the map. On this island the seabed is flat there. To test slopes, we used the park's raise brush on a fresh copy at both far edges and their shared corner. Repeating the final row and column puts the clamp outside the original map. This uses the same kernel and adds 2,060 bytes to a 264,196-byte grid. The comparison holds both grids at once.

| Seed 7 | Changed queries | Changed inside the old limits | Vertices closer to stored height | Worst vertex error before → after |
| --- | ---: | ---: | ---: | ---: |
| Generated | 0 | 0 | 0 | 0 → 0 mm |
| With three brush strokes | 41 | 0 | 9 | 1.586 → 0 mm |

The [independent check](../tools/engine-experiment/test_replay.py) computed exact triangle weights for all 2,561 probes in the affected strip on each capture, with coordinates clamped to the actual map edge. All 41 differences moved to the correctly rounded height. At (512 m, 512 m) the raised corner is −2 m. The current answer is −2.001586 m.

**The same correction needs no extra grid memory.** The park's Zig and GDScript corner readers already clamp their indices. A [temporary build](../tools/engine-experiment/README.md#optional-edge-correction-without-padding) changed just the coordinate limit from `n - 0.001` to `n`. On both passes it corrected the same 41 answers and preserved every other sample across the two captures. This is a small accuracy gain at edited boundaries. We found no benefit to play and left the game unchanged.

For a straight port, exact replay catches accidental changes. For a proposed improvement, name the property being improved, measure it against an independent target, count regressions and record the cost. Keep the compatibility run available as a control. A change in the simulation still needs the project's [tick and row checks](perf/zig-todo.md).

### One guest walking step

The terrain result earned a [second portability check](../tools/engine-experiment/README.md#optional-guest-walk). At game revision `47456ded`, the capture copied the guests and their remaining routes from the demo and the showcase at frame 240. It asked [GuestKernel.walkOne](../engine/src/kernels/guest_kernel.zig) for one step per copy, with no traffic. The standalone executable embeds those inputs and expected outputs. It passes owned slices to [guests.move and turnHead](../engine/src/kernels/guests.zig) on a single thread.

| Park | Rows | Route points | Guests who moved | Guests past a waypoint | Fields with different bits |
| --- | ---: | ---: | ---: | ---: | ---: |
| Demo, 256 cells | 351 | 1,681 | 105 | 10 | 0 |
| Showcase, 192 cells | 351 | 4,516 | 134 | 7 | 0 |

Both replays agreed on all return codes and route cursors. Nine showcase walkers ended their step on a bridge. Each row has 58 fields. The check tolerates the same small math-library differences as [the guest test](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/guest_test.gd), including matching NaN sentinels. A trace of the standalone executable showed no file opens.

**Checking a later game revision.** At `eac0a68f` the showcase supplied 4,546 route points. Now 135 guests moved and 6 passed a waypoint. Both versions of the standalone code reproduced both sets of captures exactly, including the old code with the new inputs. This separates a change in the starting park from a change in the walking calculation. The terrain files stayed byte-identical.

The terrain prototype and its focused tests took about 25 minutes. The walking check took about another 20 minutes. Those figures exclude full game suites and packaging.

**Standalone storage.** The original replay constructed a partial map that could only answer ground queries. The [standalone backend](../engine/src/kernels/owned.zig) now owns its terrain, cell layers and rows. The [extension root](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/native/src/main.zig) continues to use Godot packed arrays. Both paths use the same map and walking calculations. The old walk fixtures fill missing layers with empty cells. Replay results stayed identical. The [15 Hz tick](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/sim.gd) and [worker pool](perf/threads.md) still drive the shipping game.

### Replay controls

Codex@cloud-35d9, December 16, 2026, item-52 (`97adcd4d` through `00e74146`). The two seed-7 captures measured 8,263,740 bytes each. Their SHA-256 digests are `d03408724cd5ba6404bbdae4a541ab7b93268fffdf417f3e923843d285081ce2` for the original and `9e091c4d774e9aedd22c4575a582972342f642c22c08c136049aa8826ddf3d5c` for the raised edges. At `4d990706` the terrain and demo inputs still matched. Five drawing fields on showcase guest 30 differed between captures of the two game revisions. Both replays matched their own inputs to the bit, including all 40,716 guest fields, return values and remaining route lengths.

Use the [replay commands](../tools/engine-experiment/README.md) after building the library and importing the game. The 12 Python checks passed. A one-bit change to sample 199,999 identified its index and coordinates. The edge variant passed 45,765 more exact triangle probes on 27 synthetic grids. The walking test rejects a truncated recording, bad route cursor or changed position. `tools/test/run_all.sh -k 'terraintest|nativeshow|guesttest'` exercises the game side. A serial suite passed 127/127 at `aa48e533`. A later run on `eac0a68f` stopped after nine passes at Matt’s request. These tools changed neither the shipped simulation nor its save format.

### Recheck after the guest and vehicle changes

Codex@cloud-a883 repeated the [standalone checks](../tools/engine-experiment/README.md) at `17b0836f` with Godot 4.7 stable and Zig 0.17.1 on Linux x86-64. The copy used the tested release libraries and source digest `5724d4a4b618b0a4`. The two frame-240 captures had 351 guests each. The demo provided 1,681 remaining route points and the showcase 4,546. The standalone step matched every return code, route cursor and all 40,716 fields bit for bit. The negative Zig test rejected each corrupted snapshot.

Both new terrain captures matched the hashes above. The repeated unmodified capture also matched byte for byte. The original kernel reproduced all 333,313 samples on each map. All 12 Python checks passed with the optional edge correction built separately. It changed 41 raised-edge samples and no interior samples. The game still uses the original coordinate limit.

## 2. Draw the same forest twice

Budget two days for capture and a matched Godot replay, then five days for a Linux viewer. Stop at each limit and record missing work before extending the budget.

**Capture once.** Freeze the showcase at the render-count time of day. Export a versioned manifest and binary buffers for terrain, merged near trees and distant forest across both paths. Include chunk bounds, transforms, mesh attributes, indices, material parameters, texture layers, color spaces, mip levels, atlas selection and instance data. Record units, axis conventions, byte order, lengths and hashes. Use [the tree exporter](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/landscape/export_trees.gd) as an example of reading Godot mesh resources. Keep the viewer independent of Godot's resource and save formats.

**Make the control first.** Replay that capture in a minimal Godot scene with the game's materials and chunk visibility rules. Export the benchmark camera transforms and projections at fixed sample indices along each 12-second path. Include enough chunks for shadows and changes in distance. Compare reference frames against the same layers in the original park. Fix missing chunks, incorrect bounds or changes in detail before timing.

**Build the viewer.** Try Zig with SDL3 for windowing and SDL GPU for drawing on one verified backend. Confirm a textured terrain patch renders on the target GPU before committing to the toolchain. Add near trees, then distant views, then the corresponding lighting, sky, fog, wind and shadows. Match [Living Paleoart](art-direction.md), including leaf edges and backlighting. Use the same camera samples, animation times and visibility distances in both programs. Upload static data once. Keep loading and shader compilation out of steady-state samples and report their costs separately.

**Check the picture first.** Save paired frames at the start, middle and end of both paths and either side of a tree detail transition. Inspect full-size crops and motion for missing geometry, shimmer, popping, color shifts and shadow loss. Log visible chunk IDs, triangles and draws. Explain differences. If a pass is missing or quality is worse, label the run incomplete. Exclude buildings, water, characters, UI, audio and gameplay equally from both replays.

## 3. Decide whether another week is justified

Use the same GPU, driver, power mode, resolution, render scale, antialiasing and shadow settings. Disable frame caps and vsync. Warm both programs for 30 seconds, then alternate which runs first across five pairs. Replay the same sequence of poses once per pair, one frame per pose, with no screenshot writes during timing. Save raw frame times and report each path separately.

| Record per path | What it tells us |
| --- | --- |
| Median, p95, p99 and frames over 33 ms | Typical cost and visible stalls |
| CPU submission and GPU time where available | Where any saving comes from |
| Draws, triangles, peak memory, load time | What the faster version trades away |
| Paired differences and run-to-run spread | Whether the result survives a rerun |

**Proposed pass.** At matched quality, reduce walk p95 frame time by both 20% and 1 ms in at least four of five pairs, with the gain larger than observed timing noise. Require no repeatable regression in overview p95 or either path's p99. The absolute floor keeps a tiny workload from winning on percentages alone. If a simple batching or shader change explains the win, try it in Godot and rerun against that improved control.

**If it passes**, add one animated dinosaur and a recorded stream of 350 guests to both replays. Measure animation, row uploads and culling while walking. **If it fails or stays inconclusive**, keep Godot, document the limiting factor and carry over any verified improvements. A portability result stands on its own either way.

Before proposing migration, demonstrate a playable slice with live simulation, a build action, inspection, save and reload. Verify identical `TICKS` and guest `--rowsum` results against the pinned game, including at 4x speed. Budget UI, input, audio, asset conversion, platform builds and maintenance separately. Only a running game can establish the real targets of 16.7 ms on Medium on `dellpc` and 33.3 ms on Low on `mjapc`.

Close each stage with the commit, commands, artifact paths, paired results, known omissions, time spent and a recommendation in the handoff. Follow [the test rules](../CLAUDE.md) for any game changes. This plan schedules no migration or changes to the current agent assignments.

## Baseline (grok-9)

Captured 2026-12-14 on `dellpc`, commit `0df15e2`. The game, assets and tools are that commit. `3530b9b` replaced the six ordinary trees after these runs, so the numbers are the forest at `0df15e2`, not that bake. Showcase `assets/parks/showcase.json` sha256 `a777a24dd2384ea31c716dfc09a63b5166ce6d6ede2756c8af51179bdf7a2986` (192 cells, 30 dinosaurs, guests topped up to 350, the reports say 351). Godot `4.7.stable.official.5b4e0cb0f`, Compatibility renderer. GPU from every report: NVIDIA GeForce GTX 1660 Ti, NVIDIA, OpenGL 3.3.0 NVIDIA 620.85.02. `./play` selected it with PRIME render offload. CPU: Intel Core i7-9750H, 12 threads. Screen 1920×1080. Vsync off, no frame cap.

Hyprland opened every window at 932×1005, including a run that passed `--resolution 1600x900`. Saved pictures are 932×1005, so that is the presented size. Medium's render scale is 1.0, so the 3D buffer is 932×1005. Low's render scale is 0.75, so its 3D buffer is about 699×754 and the saved picture is the upscaled window. Medium settings: shadows 1, msaa 0, render scale 1.0, view 1, clutter 1, water 1, effects 1, glow 0, detail 1, models 1. Low: shadows 0, msaa 0, render scale 0.75, view 0, clutter 0, water 0, effects 0, glow 0, detail 0, models 0.

Raw files: `~/.cache/dinopark-agents/engine-experiment/`. Benchmark reports, CSVs and pictures are in `data/godot/app_userdata/Dinosaur Park/benchmarks/`. Run logs are in `logs/`. Render counts: `count.csv`, `count-time.csv`, `count-2.csv`, `count-2-time.csv`, `count-1600.csv`, `count-1600-time.csv`, pictures in `shots/`, `shots-2/` and `shots-1600/`. The `1600` names are the run that asked for 1600×900. The window stayed 932×1005, so they are another sample at the same size.

### Playing frame

Four Medium runs with no test suite beside them. Two more Medium runs overlapped another agent's suite and are not in this table (walk mean 10.91 ms and 7.94 ms). One Low run, for reference.

Walk, Medium. Mean 8.25 to 8.78 ms. p95 11.82 to 12.63 ms. Drawing CPU 2.02 to 2.92 ms. GPU 2.34 to 2.50 ms.

Overview, Medium. Mean 7.13 to 8.14 ms. p95 10.89 to 12.75 ms. Drawing CPU 2.03 to 2.43 ms. GPU 2.31 to 2.32 ms.

One quiet Medium pass (`2026-12-14T22-29-39`), all six shots, mean / p95 / drawing CPU / GPU, milliseconds:

| Shot | Mean | p95 | Draw CPU | GPU |
| --- | --- | --- | --- | --- |
| overview | 7.13 | 10.89 | 2.03 | 2.31 |
| exhibit | 7.58 | 11.63 | 2.21 | 2.53 |
| sweep | 7.51 | 11.18 | 2.16 | 2.35 |
| low | 7.60 | 11.49 | 2.48 | 2.52 |
| horizon | 7.21 | 11.22 | 2.31 | 2.71 |
| walk | 8.28 | 11.93 | 2.02 | 2.38 |

Low, one run (`2026-12-14T22-21-06`): overview mean 6.24, p95 9.79, drawing CPU 1.72, GPU 1.68. Walk mean 7.19, p95 10.51, drawing CPU 1.62, GPU 1.86.

On that Medium pass the whole path splits as engine 3.33 ms, animals 1.24, guests 0.96, UI 0.93, drawing 0.29. `park_visuals` inside drawing is 0.05 ms. That split is the whole path, not one shot.

The frame is already under 16.7 ms. The GPU is a quarter of it.

### What terrain and trees cost

`--rendercount --rctime` freezes the simulation, so its frame time (about 4 ms) is not the playing frame. The GPU column is what taking that kind out saved, median of three rounds, shadows of that kind included. Three runs at this window. `(nothing)` is the timer noise: GPU spread about 0.02 ms, and the median itself is about 0.

Walk, GPU milliseconds, three medians:

| Kind | GPU | Across the three runs |
| --- | --- | --- |
| terrain | 0.03 | 0.025, 0.029, 0.030. Each run's own spread is about 0.02. |
| trees near | 0.00 | Inside the noise. |
| trees merged | 0.07 | 0.069, 0.073, 0.076. Own spread about 0.01. |
| trees far | 0.01 | Inside the noise. |

Overview:

| Kind | GPU | Across the three runs |
| --- | --- | --- |
| terrain | 0.06 | 0.055, 0.059, 0.062. |
| trees near | 0.00 | The sign changes. Not a measured cost. |
| trees merged | 0.05 | 0.048, 0.053, 0.068. |
| trees far | 0.04 | 0.039, 0.039, 0.049. |

Added up, terrain plus the three tree kinds are about 0.11 ms in walk and 0.15 ms in overview. The pieces that do not repeat are about zero, so the sum is the pieces that do. The doc's warning stands: the differences can overlap, so the sum is not a partition. It would have to be wrong by several times before it mattered below.

Triangles, from the same runs, do not match the time. Walk draws about 1.45 million triangles: terrain 86k, trees near 46k, trees merged 334k, trees far 45k. Trees are 29% of the triangles and about 0.08 ms of GPU. Overview trees are 18% of 1.08 million triangles and about 0.09 ms. The walk picture is full of trees. They are cheap.

Share of the playing frame: about 1% of walk (0.11 ms of 8.3 to 8.8 ms) and about 2% of overview (0.15 ms of 7.1 to 8.1 ms). Share of the GPU time: about 5% of walk and about 7% of overview. Merged trees are clear of the removal test's own noise. Terrain repeats at 0.03 and 0.06 ms, just above that noise. Near trees, and far trees in walk, are not.

### Is the forest test worth running?

No. The bar in this doc is a walk p95 cut of both 20% and 1 ms, larger than the noise. Walk p95 here is 11.8 to 12.6 ms, so 20% is about 2.4 ms. Terrain and trees together are about 0.1 ms. That is smaller than the run-to-run spread of the walk mean (0.5 ms) and far under 1 ms. A faster forest, at the same picture, cannot clear the bar on this card at this window.

A larger window was not measured. Hyprland ignored `--resolution 1600x900`. This window has about two thirds the pixels of 1600×900 and about half of 1920×1080. The draw counts did not change when the resolution flag was ignored, so a bigger window adds shading, not geometry. Scaling the 0.11 ms by pixels still leaves it under 0.3 ms. The separate [height-field check](#1-run-one-park-calculation-outside-godot) ran later in the cloud.
