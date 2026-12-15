# Should Dinosaur Park have its own engine?

Matt asked for a starting plan on 2026-12-14. This is Codex's proposal. The time limits and decision thresholds below are suggestions. No prototype has been built or timed.

**Start with one island, two camera paths and one simulation calculation.** Can we run existing park code without Godot? Can we draw the same forest materially faster at the same quality? Decide each question separately. A successful test earns one more experiment. Godot remains the shipping engine throughout.

## First session • capture the evidence

Budget half a day. Deliver a baseline report and start the terrain fixture in step 1 before adding a graphics dependency.

1. Pin one clean `dev` commit and use its game, assets and tools for both runs. Record the showcase file hash, GPU, driver, build options, actual window and internal render sizes. Use the shipped showcase read-only. Keep captures, builds and caches outside the project.
2. On `dellpc`, run the commands below from the project root, one at a time with no other GPU work or test suite running. Follow [local run rules](handoffs/assignments.md). Check the report names the NVIDIA GPU. Leave the Low check on `mjapc` to Matt.
3. From [the benchmark](../scripts/benchmark.gd), keep the per-frame CSV, report and pictures for all six shots. Highlight **walk** (first person) and **overview** (strategy). From [render counts](perf/rendering.md), keep the terrain, merged trees, far trees and empty control timings, including spread. Repeat noisy readings. These removal tests estimate where time goes. Their differences can overlap.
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

Budget one day including the fixture. Put experimental sources under `tools/engine-experiment/` with a short README giving the exact build, capture and replay commands. Use the project's pinned Zig compiler. Keep the experiment out of normal setup, exports, `./play` and the required native library.

- Write a headless capture tool using [Terrain](../scripts/world/terrain.gd). Start with a 256-cell island, seed 7. Save the cell size in meters, corner heights as float32, and sample coordinates and expected heights as float64 from `height_at_gd`. Cover both sides of a triangle diagonal, exact corners, shoreline, slopes and out-of-bounds points.
- Build a standalone Zig executable that imports [HeightField.heightAt](../native/src/height_field.zig) directly. It owns the input buffers. Run it with only the executable and fixture present. Require bit-for-bit agreement on every sample over two runs. Report the first mismatch with coordinates and both values. Reject a truncated fixture and impossible dimensions before allocating.
- Record dependencies and hours spent. This tests data transfer and reuse of an already independent kernel. The [15 Hz tick](../scripts/sim.gd) still lives in GDScript. [The extension](native.md) supplies packed arrays and allocation, and [jobs](perf/threads.md) use Godot workers. A complete park cannot yet run on this executable.

If this works, the next portability test is one batch of guest movement with recorded inputs and expected output rows. Start single-threaded. Identify the smallest place to pass owned slices and an allocator into the existing math. Keep one implementation. Defer a new scheduler until the batch agrees and profiling warrants it.

## 2. Draw the same forest twice

Budget two days for capture and a matched Godot replay, then five days for a Linux viewer. Stop at each limit and record missing work before extending the budget.

**Capture once.** Freeze the showcase at the render-count time of day. Export a versioned manifest and binary buffers for terrain, merged near trees and distant forest across both paths. Include chunk bounds, transforms, mesh attributes, indices, material parameters, texture layers, color spaces, mip levels, atlas selection and instance data. Record units, axis conventions, byte order, lengths and hashes. Use [the tree exporter](../tools/landscape/export_trees.gd) as an example of reading Godot mesh resources. Keep the viewer independent of Godot's resource and save formats.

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
