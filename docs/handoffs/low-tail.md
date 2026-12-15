# Low's slow frames on the showcase

Status: open

grok-21. The 1% low on Low is still under 30 fps on `mjapc` after grok-11. Two parts: a first-time stall of 113–173 ms, almost always in the sweep, on a frame that also poses the herd for about 5 ms; and, apart from that stall, a slowest 1% of frames at 35–40 ms.

## Done

- `e7c0d5a` Claim: Low's slow frames on the showcase. `scripts/livestock.gd`, `scripts/entities/dinosaur.gd` (herd draw and first-seen warm-up only), `scripts/util/shader_warm.gd`, `scripts/benchmark.gd`, `docs/concepts/livestock.md`, `docs/concepts/performance.md`, `docs/perf/rendering.md`, this file.

## Measured

Window on `dellpc` is the tiled size Hyprland gives `./play`. Both NVIDIA runs are `(932, 1005)` on a `1920×1080` screen, UI scale 1.0. Compare only that size. Folders `~/.cache/dinopark-agents/grok-21/nvidia/{data,config,cache}`. Codex's full suite held the CPU for both of these, so the CPU times are a little high. GPU time is about 2.4 ms, so the 1660 Ti is waiting on the CPU.

**NVIDIA GeForce GTX 1660 Ti, cold shader cache, `2026-12-15T08-20-34`.** Low, 351 guests, 8214 frames. First person before the pass: slowest frame 24 ms.

| Shot | fps | 1% low | mean ms | max ms |
| --- | --- | --- | --- | --- |
| all | 114.1 | 47.9 | 8.77 | 33.5 |
| overview | 114.9 | 43.3 | 8.70 | 33.5 |
| exhibit | 114.6 | 48.6 | 8.73 | 26.4 |
| sweep | 115.4 | 48.0 | 8.67 | 27.1 |
| low | 114.4 | 48.3 | 8.74 | 26.9 |
| horizon | 123.5 | 50.8 | 8.10 | 22.7 |
| walk | 101.7 | 47.6 | 9.83 | 26.4 |

No 113–173 ms sweep stall. One counted frame over 30 ms (overview, 33.5). The five `COST spike` lines are 34.0 ms (screenshot `ui.late` 20.1, not a counted frame), 32.1 ms (`[park_sim tick]` 19.7 with `guests.guests tick` 19.7), and three more screenshot frames. Mean animals draw 1.33 ms, livestock draw 0.05, fishery draw 0.01.

**NVIDIA, warm cache, `2026-12-15T08-22-29`.** 7512 frames. First person: slowest 31 ms.

| Shot | fps | 1% low | mean ms | max ms |
| --- | --- | --- | --- | --- |
| all | 104.3 | 25.8 | 9.59 | 1120.5 |
| overview | 111.7 | 34.6 | 8.95 | 72.4 |
| exhibit | 118.3 | 50.2 | 8.45 | 25.8 |
| sweep | 93.2 | 41.4 | 10.73 | 26.2 |
| low | 99.9 | 8.2 | 10.01 | 1120.5 |
| horizon | 119.3 | 50.6 | 8.38 | 22.7 |
| walk | 83.5 | 38.3 | 11.98 | 29.7 |

The 1% low is one frame: low shot, 1120.5 ms, `COST spike` 1104.6 ms of which engine 1100.4 and animals draw 2.0. Sweep max is 26.2 ms. A second engine hitch is 73.6 ms in the overview (engine 63.9). The warm cache makes a first compile unlikely; the suite was still on the CPU. One more real script spike: 37.5 ms, `[park_sim tick]` 19.9. Screenshot `ui.late` spikes are the jpg save, and the benchmark skips the next counted frame.

**Intel UHD 630:** not measured yet. The run waits on the suite lock, then uses `DINOPARK_GPU=integrated` and `~/.cache/dinopark-agents/grok-21/intel/`. Run 1 is `--verbose` with a temporary `SLOWFRAME` print. Run 2 is the figure to publish.

What the warm-up cannot see, and so can still compile on the sweep: the overview aim is 150 m out at pitch 0.95, about 122 m up. Fish are drawn only within 80 m and only when the camera is under 96 m (`Fishery.SHOW_REACH`), so the overview never draws `shaders/fish.gdshader`. Goats and pigs draw within 150 m on `shaders/livestock.gdshader`, and the MultiMesh stays at `instance_count` 0 until one is in range, so that shader compiles on the first animal. The sweep aim is 60 m at pitch 0.62, about 35 m up, which clears both gates. The 5 ms `[livestock (inner) draw]` on that frame is the herd pose (`Dinosaur.Herd`, registered from `livestock.gd`), which runs whenever dinosaurs are in view.

## Choices made

- The Intel run waits until Codex's suite releases `suite.lock`, then takes `gpu.lock`. A suite beside a GPU run dirties the CPU times, which is what the NVIDIA pair above already suffered.
- For the verbose Intel run only, `scripts/sim.gd` locally has `SPIKES` at 40 and prints `SLOWFRAME` on a frame of 50 ms or more, so the shader-miss lines sit just above the hitch. That edit is not a commit. It goes back to `SPIKES` 5 and no print before any product change.
- No other `.gd` edit until both Intel runs have exited. The running Godot loads the tree it starts with.

## Tests

No product change yet, so no import and no suite for this task. NVIDIA commands (suite was not idle):

```sh
BASE=~/.cache/dinopark-agents/grok-21/nvidia
XDG_DATA_HOME=$BASE/data XDG_CONFIG_HOME=$BASE/config XDG_CACHE_HOME=$BASE/cache \
  flock ~/.cache/dinopark-agents/gpu.lock ./play --resolution 1600x900 -- --benchmark=0
```

## Left

- Intel cold (verbose) and warm Low runs, then name the shader or mesh from `SLOWFRAME` and `Shader cache miss`.
- Move that first draw under the loading screen and under the benchmark's preset change, the same way `Flight.present_for_compile` does for the glide. A preset applied after load (the benchmark's Low) is a different variant from the one `ShaderWarm` compiled at the default preset.
- Rank the 35–40 ms tail from the Intel report and fix the largest cause. A tick change needs `TICKS` before and after.
- `dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `bone_ik.gd` are the animation overhaul's. `ride_models.gd` and `docs/art-direction.md` are Codex's Viewing Tower. A fix that has to live in one of those stays here.
- Matt's rerun, after this is done, on `mjapc`, own folders, twice (cold, then warm). Hyprland there may also ignore fullscreen; compare the report's `Window` line:

```sh
U=~/.cache/dinopark/agent-user/grok-21
mkdir -p "$U/data" "$U/config" "$U/cache"
XDG_DATA_HOME=$U/data XDG_CONFIG_HOME=$U/config XDG_CACHE_HOME=$U/cache \
  ./play --benchmark=0
```
