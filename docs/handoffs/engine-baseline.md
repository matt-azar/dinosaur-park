# Engine experiment baseline

Status: open

Items 1 to 4 of "First session" in `docs/engine-experiment.md`. No terrain fixture, no Zig port, no viewer.

## Done

- `4cc643f` Closed grok-8. Full suite on the checked library, 117 of 117, at game `83a658f` (later commits do not touch those files). `docs/handoffs/checked-native.md` is `done`.
- `2050463` Claimed this area.
- This commit: pin the tree and the capture folders before the GPU runs.

## Measured

Not yet. Every run uses one checkout. The game, assets and tools are those of `2050463` (this commit adds only this file). Showcase `assets/parks/showcase.json` sha256 `a777a24dd2384ea31c716dfc09a63b5166ce6d6ede2756c8af51179bdf7a2986`, read only.

Machine: `dellpc`. GPU NVIDIA GeForce GTX 1660 Ti, driver 620.85.02, PCI `00000000:01:00.0`. `./play` reports `the NVIDIA card (PRIME render offload)`. Godot `4.7.stable.official.5b4e0cb0f`, Compatibility renderer (`gl_compatibility`). Project window 1600×900. The report's `Window` line is the size Hyprland actually opened. Medium preset: shadows 1, msaa 0, render scale 1.0, view 1, clutter 1, water 1, effects 1, glow 0, detail 1, models 1. Low: shadows 0, msaa 0, render scale 0.75, view 0, clutter 0, water 0, effects 0, glow 0, detail 0, models 0. Vsync off during the benchmark and during `--rctime`.

Captures: `~/.cache/dinopark-agents/engine-experiment/` (`data`, `config`, `cache`, `shots`, `shots-2`). Reports land in `data/godot/app_userdata/Dinosaur Park/benchmarks/`.

## Choices made

- The grok-8 suite ran at `83a658f`, then four commits landed that do not touch grok-8's files. The suite was not repeated.
- Codex's suite was already running and did not hold `suite.lock`. This run waited for that process in the foreground, then took the lock. grok-8 died waiting in the background.
- The suite also held `gpu.lock`, so a measurement could not share the machine.
- The second render-count run writes `count-2.csv` and `shots-2/` so the first run's files stay. The first run uses the paths in `docs/engine-experiment.md`.
- The whole measurement series holds `gpu.lock` and `suite.lock` together, so the three Medium benchmarks, the Low benchmark and both render-count runs are not split by other GPU or suite work.

## Tests

No game code in this step. GPU commands, from the project root, with `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME` under `~/.cache/dinopark-agents/engine-experiment`:

```
flock ~/.cache/dinopark-agents/gpu.lock ./play --benchmark=1
flock ~/.cache/dinopark-agents/gpu.lock ./play --benchmark=0
flock ~/.cache/dinopark-agents/gpu.lock ./play --rendercount --preset=1 --nohud --rctime \
  --rckinds=terrain,trees,nothing --rcout="$U/count.csv" --rcshots="$U/shots"
```

## Left

- Three Medium benchmarks, one Low, render counts until the spread is known, then the "Baseline (grok-9)" section and whether the forest test is worth running.
