---
name: park-benchmark
description: Measure Dinosaur Park's frame rate, hitches and tick cost so the figures can be trusted and compared - presets per machine, the six-shot benchmark route, before and after runs, Tracy captures. Use for any performance claim or question (fps, slow frames, stutter, hitch, draw calls, triangles, tick time), before and after a rendering, culling, batching, kernel or route-search change, when adding a feature that costs frame time, and when writing the Measured section of a handoff.
---

# Measuring Dinosaur Park

Performance here is a number, not an opinion, and a number is only worth recording if another agent can get it again. Most bad figures in this project came from the wrong machine, a different scene, a different window size or someone using the computer during the run, not from the code.

Reference: [benchmark procedure](../../../docs/perf/standalone.md), [hardware](../../../docs/concepts/performance.md), [profiling](../../../docs/profiling.md), [worker rules](../../../docs/perf/threads.md), [principle 2](../../../docs/principles.md).

## Targets

| Machine | Target | Who runs it |
| --- | --- | --- |
| `dellpc`, GTX 1660 Ti | 60 fps on **High**, then **Ultra** in the same scenes for headroom | Agents, under the GPU lock |
| `mjapc`, Intel UHD | 30 fps on **Low** | Matt, or with his explicit say |
| Cloud or Xvfb | None. Software frame rates cannot qualify GPU performance | Use only for tick cost and zone comparisons |

Medium is a comparison preset: a Medium result does not qualify High or Ultra. A frame over 33 ms misses the target even when the mean looks fine, so always report long frames and the slowest 1% beside the average. Pay attention to first person and to the stall on entering it.

## Before you measure

1. Sketch the cost first: how many things, how often, how much each. Design for the big case, the showcase with 1,000 guests and a reserve with 1,400 animals at 4x speed (60 ticks a real second).
2. `tools/standalone.sh version` for the build label. Commit first: a figure for uncommitted code cannot be reproduced.
3. Use the isolated profile and the GPU lock (the `park-playtest` skill's `isolated.sh --gpu`).
4. Make sure nothing else is using the machine: no other agent's suite or build, no second game. Run in the foreground and start nothing else until it ends.
5. Use a release build. Never `--quick`, never Debug.

## Godot frontend (the 0.5.0 game)

```sh
run=.claude/skills/park-playtest/scripts/isolated.sh
$run --gpu claude tools/godot.sh --profile ISOLATED --benchmark all -- --nohud   # Low to Ultra, six shots each
$run --gpu claude tools/godot.sh --profile ISOLATED --benchmark 2 -- --nohud     # High only (0 Low, 1 Medium, 3 Ultra)
$run --gpu claude tools/godot.sh --profile ISOLATED --rendercount                # draws and triangles by kind
```

The route is `overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`: 4 s of warm-up and 12 s a shot, vsync off, no frame cap. Reports (`.txt` and `.csv`: frame time, draws, triangles, first-person entry time) land in `benchmarks/` in the Godot user folder. With the isolated profile that is `~/.cache/dinopark/agent-user/<suffix>/data/godot/app_userdata/Dinosaur Park/benchmarks/`. `--benchmark-quick` is a smoke test, not a measurement.

While playing, the console prints `[frames]`, `[cost]` and `[hitch]` lines every 10 s with the camera position (`godot/scripts/diagnostics.gd`).

## Before and after

Use the fixed benchmark first: `tools/bench/compare.sh BASE NEW` (`.` for this checkout with its edits) builds both commits in their own worktrees and runs both, alternating, on the frozen parks in `tests/bench/parks` (Small with 1,000 guests, the December 21 Showcase, a fully stocked Huge reserve) with a stored camera route and a fixed 1/60 s step, so both builds draw the same frames. It prints the table to quote. Details and how the parks survive save format changes: [profiling](../../../docs/profiling.md#fixed-benchmark-two-commits-on-frozen-parks). The rules below still hold for it and for anything it does not cover.

- Same machine, same day, same save, same preset, same window size, same worker count and game speed. Use one `--save FILE` for both builds: `--showcase` regenerates its park from each checkout, so the scene itself can differ between commits.
- Run the old commit from a copy (`tools/agents/copies.py get NAME --from COMMIT`, then `done NAME`) with its own build, not by rebuilding in place between runs.
- Take each side at least twice, alternating (A B A B). A difference smaller than the spread between two runs of the same build is noise. Say so instead of reporting it as a gain.
- Discard a run taken right after loading or after another heavy job: laptops throttle while hot.
- Pair the figures with [matched stills](../../../docs/perf/standalone-visual.md) so a speedup that removed something visible is caught.

## Where the time goes

- **Tick cost without drawing** (valid on any machine): the headless benchmark in `src/tests/benchmark.zig` with the fixture writer, recipe under "Live populations" in the benchmark procedure.
- **Zones per frame:** Tracy. `./play --tracy`, connect the 0.14.1 profiler to `127.0.0.1:8086` before doing what hitches.
- **Without a window:** `tools/tracy/capture.sh REPO_DIR OUT_DIR SECONDS [godot.sh arguments]` writes each zone's count, mean, median, 95th and 99th percentile and longest time to `summary.csv`, and `--compare OUT_A OUT_B` sets two captures side by side. Under Xvfb capture 60 s or more and read medians: the first park frame holds the mesh build and dominates means and maximums.
- A new zone costs nothing in the ordinary build. Put zones on work that takes tens of microseconds or more, never on each guest or animal.

## Record

Under **Measured** in the handoff, for every figure:

- Build label and commit, which renderer (Godot frontend, SDL3 viewer or headless simulator)
- Machine, GPU, driver, power and presentation mode
- Preset, actual window size (a tiled window is not the size you asked for), save and scene or shot, worker count, game speed
- Mean fps, slowest 1%, frames over 33 ms, first-person entry time, draws and triangles
- How many runs, and anything that disturbed one

Mark which figures are Matt's and which are yours and not yet confirmed. A feature over its budget is not done: make it cheaper, or put it behind a setting and say so.
