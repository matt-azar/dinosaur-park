# Engine experiment baseline

Status: done

Items 1 to 4 of "First session" in `docs/engine-experiment.md`. No terrain fixture, no Zig port, no viewer, no new graphics dependency.

## Done

- `4cc643f` Closed grok-8. Full suite on the checked library, 117 of 117, at game `83a658f`. Later commits do not touch grok-8's files. `docs/handoffs/checked-native.md` is `done`.
- `2050463` Claimed this area.
- `0df15e2` Pinned the tree. The game files match `2050463`. This file was the only addition.
- This commit: the "Baseline (grok-9)" section in `docs/engine-experiment.md`, and this handoff.

## Measured

Every run is commit `0df15e2` on `dellpc`. Showcase sha256 `a777a24dd2384ea31c716dfc09a63b5166ce6d6ede2756c8af51179bdf7a2986`. Godot `4.7.stable.official.5b4e0cb0f`, Compatibility. GPU in every report: NVIDIA GeForce GTX 1660 Ti, OpenGL 3.3.0 NVIDIA 620.85.02, chosen by `./play` (PRIME render offload). Window and saved pictures 932×1005 on a 1920×1080 screen. Medium render scale 1.0, so that is the 3D size. Low render scale 0.75. `--resolution 1600x900` did not change the window.

Four quiet Medium benchmarks. Walk mean 8.25 to 8.78 ms, p95 11.82 to 12.63, GPU 2.34 to 2.50. Overview mean 7.13 to 8.14 ms, p95 10.89 to 12.75, GPU 2.31 to 2.32. Low once: walk mean 7.19 / p95 10.51 / GPU 1.86, overview mean 6.24 / p95 9.79 / GPU 1.68.

Three render-count runs. Terrain plus trees, GPU time saved by taking them out: about 0.11 ms in walk and 0.15 ms in overview. Merged trees repeat (walk 0.07 ms, overview 0.05 ms) and are clear of the 0.02 ms noise. Terrain repeats at 0.03 and 0.06 ms, just above that noise. Near trees do not. The sum is about 1% of the walk frame and 2% of the overview frame.

The forest test is not worth running. The bar is 1 ms and 20% of walk p95 (about 2.4 ms). The saving on offer is about 0.1 ms, smaller than the 0.5 ms spread of the walk mean.

Files: `~/.cache/dinopark-agents/engine-experiment/`. Reports in `data/godot/app_userdata/Dinosaur Park/benchmarks/` (`2026-12-14T22-16-12`, `22-21-06`, `22-28-09`, `22-29-39`, `22-31-08`, and the two suite-overlap runs `22-18-03` and `22-19-36`). Counts: `count.csv`, `count-time.csv`, `count-2.csv`, `count-2-time.csv`, `count-1600.csv`, `count-1600-time.csv`. Pictures: `shots/`, `shots-2/`, `shots-1600/`. Logs: `logs/`.

## Choices made

- The grok-8 suite ran at `83a658f`. Four commits landed after it that do not touch grok-8's files. The suite was not repeated.
- Codex's suite was already running and did not hold `suite.lock`. This run waited for that process in the foreground, then took the lock. The suite also held `gpu.lock`.
- Two Medium benchmarks overlapped Codex's suite (`run.00emvg` from 22:17). They stay in the cache and are not in the quoted spread. Four later runs, with no suite, are the ones quoted. The first of those four (`22-16-12`) finished before that suite started.
- The second and third render-count runs write numbered files so `count.csv` and `shots/` stay the paths in the plan.
- `--resolution 1600x900` was tried once for the benchmark and once for the render count, because Hyprland had tiled the doc's command to 932×1005. The window did not change. Those runs are extra samples at the same size.
- Kind deltas are added as an order of magnitude. The plan says the differences can overlap.
- "Worth running" is judged against the plan's own bar (1 ms and 20% of walk p95), not against whether a 0.07 ms GPU delta can be told from the removal test's noise.
- The captures stayed on `0df15e2` after `3530b9b` landed. The task says one commit for every run. The new trees were not measured.

## Tests

No game code, so no import and no suite for this step. grok-8's suite is in `docs/handoffs/checked-native.md`.

GPU commands, from the project root, with the three `XDG_*` homes under `~/.cache/dinopark-agents/engine-experiment`, each inside `flock ~/.cache/dinopark-agents/gpu.lock`:

```
./play --benchmark=1
./play --benchmark=0
./play --rendercount --preset=1 --nohud --rctime \
  --rckinds=terrain,trees,nothing --rcout="$U/count.csv" --rcshots="$U/shots"
```

## Left

- The height-field fixture (the next section of `docs/engine-experiment.md`) was not started. This task stopped at item 4.
- No run at 1600×900 or fullscreen. Hyprland tiled every window to 932×1005, and `--resolution 1600x900` did not override it.
- `3530b9b` replaced the six ordinary trees after the captures. The numbers are the forest at `0df15e2`. They were not taken again.
- Low on `mjapc` is still Matt's.
- The two suite-overlap Medium reports are not in the quoted spread. A reader who wants them: `2026-12-14T22-18-03` and `2026-12-14T22-19-36`.
