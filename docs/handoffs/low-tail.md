# Low's slow frames on the showcase

Status: done

grok-21, carried on as grok-29 after the 15:38 UTC stop. The 1% low on Low is still under 30 fps on `mjapc` after grok-11. Two parts: a first-time stall of 113–173 ms, almost always in the sweep, on a frame that also poses the herd for about 5 ms; and, apart from that stall, a slowest 1% of frames at 35–40 ms.

## Done

- `e7c0d5a` Claim: Low's slow frames on the showcase. `scripts/livestock.gd`, `scripts/entities/dinosaur.gd` (herd draw and first-seen warm-up only), `scripts/util/shader_warm.gd`, `scripts/benchmark.gd`, `docs/concepts/livestock.md`, `docs/concepts/performance.md`, `docs/perf/rendering.md`, this file.
- `e451150` Claim again for grok-29, after the watcher stopped the previous run. The diagnostic `SPIKES` / `SLOWFRAME` edit in `scripts/sim.gd` was in the stash and is not kept.
- `e52f554` capped Low's mesh trees at 90 m. `0f58062` takes that back: the cards cost what the meshes saved, and the exhibit's whole-frame GPU stayed about 19.5 ms.
- `8653ac1` Warm the livestock and fish shaders before the first animal is on screen. One goat, one pig, one vulture and one fish are drawn as a speck under the loading screen and again when the benchmark applies a preset (`Livestock.present_for_compile`, `ShaderWarm.present_fish`). The fish cull box only covers the water, so the speck grows it for that frame or the high camera culls it and the shader never compiles. `scripts/sim.gd` is unchanged. Docs: `docs/concepts/livestock.md`, `docs/perf/rendering.md` step 12.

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

**Intel UHD 630, cold shader cache, `2026-12-15T08-30-49`.** Same window `(932, 1005)`. `DINOPARK_GPU=integrated`, folders `~/.cache/dinopark-agents/grok-21/intel/`. The suite had finished. `--verbose` plus the temporary `SLOWFRAME` print. Low, 351 guests, 3750 frames. First person before the pass: slowest frame 32 ms.

| Shot | fps | 1% low | mean ms | max ms | GPU ms |
| --- | --- | --- | --- | --- | --- |
| all | 52.1 | 28.5 | 19.20 | 39.9 | 18.48 |
| overview | 49.5 | 28.4 | 20.21 | 36.3 | 19.54 |
| exhibit | 46.1 | 26.6 | 21.69 | 39.9 | 20.98 |
| sweep | 49.1 | 28.7 | 20.38 | 36.5 | 19.71 |
| low | 53.9 | 31.4 | 18.54 | 33.9 | 17.77 |
| horizon | 55.5 | 30.1 | 18.02 | 36.2 | 17.39 |
| walk | 58.4 | 32.1 | 17.13 | 37.3 | 16.27 |

No counted frame over 40 ms, and no 113–173 ms sweep stall. Draw CPU is 2.61 ms. The frame-by-system sum is engine 13.22 ms out of 19.24. The slowest counted frames (39 of them at 33 ms or more, mean 35.0) are spread through every shot, 23 of them in the exhibit, and each one stands alone: the next frame is often 8–12 ms with the same triangle count. Script parts on those frames stay about 1–3 ms (`animals draw`, `guests settle`). Godot 4.7 printed no `Shader cache miss` line under `--verbose`. The long frames before measurement are the load and the Low preset's first picture: 10.0 s, 3.1 s, 1.3 s, then 3.6 s on the frame after `BENCHMARK pass 1 of 1: Low` (the shadows-off variants of whatever that view draws), all inside the warm-up. **Intel UHD 630, warm cache, `2026-12-15T08-32-35`.** Same window. First person: slowest frame 35 ms. 3688 frames.

| Shot | fps | 1% low | mean ms | max ms | GPU ms |
| --- | --- | --- | --- | --- | --- |
| all | 51.2 | 24.5 | 19.52 | 188.4 | 18.72 |
| first five | 50.3 | 27.0 | 19.89 | 73.3 | 19.17 |
| overview | 49.5 | 28.3 | 20.21 | 41.2 | 19.46 |
| exhibit | 45.9 | 26.5 | 21.80 | 39.1 | 20.97 |
| sweep | 48.3 | 23.0 | 20.72 | 73.3 | 19.99 |
| low | 52.8 | 30.7 | 18.94 | 36.4 | 18.22 |
| horizon | 55.0 | 32.4 | 18.19 | 31.4 | 17.60 |
| walk | 55.9 | 17.1 | 17.88 | 188.4 | 16.71 |

The 1% low is two engine frames the cold run did not have: sweep index 521, 73.3 ms (`COST spike` 68.6 ms, engine 59.0, animals draw 1.6), and walk index 600, 188.4 ms (engine 169.4). Both are late in the shot. Draw CPU stays 2.8 ms and the mean GPU is 18.7 ms, the same as the cold run.

**Intel UHD 630, exhibit kind times, after `8653ac1`, warm shader cache, `2026-12-15T11:58:01-05:00`.** `DINOPARK_GPU=integrated`, the same `grok-21/intel` folders, `./play --resolution 1600x900 -- --rendercount --preset=0 --nohud --rcshot=exhibit --rctime=20 --rcwarm=3`. The log does not print a Window line; the benchmark runs above at this resolution were `(932, 1005)`. OpenGL Mesa Intel UHD Graphics 630. Exit 0. CSV `~/.cache/dinopark-agents/grok-29/exhibit-intel.csv`. Whole shot: gpu 20.38 ms, draw CPU 1.54, frame 19.82; the repeat at the end was gpu 19.39, frame 20.86. 117 draws, 763k triangles, 351 guests. A negative GPU reading is timestamp noise.

| Kind | GPU ms | spread | draws | triangles |
| --- | --- | --- | --- | --- |
| trees merged | 3.19 | 0.55 | 5 | 168k |
| buildings merged | 2.62 | 2.41 | 8 | 247k |
| guests | 2.15 | 1.64 | 13 | 91k |
| fences far | 1.46 | 1.05 | 8 | 63k |
| water | 1.00 | 0.51 | 1 | ~0 |
| terrain | 0.93 | 1.04 | 14 | 29k |
| staff on foot | 0.93 | 0.81 | 5 | 8k |
| dinosaurs | 0.65 | 0.37 | 16 | 45k |
| livestock | 0.55 | 0.96 | 2 | 6k |
| gates | 0.48 | 0.89 | 2 | 15k |

Trees merged is the largest figure the spread does not swallow. Buildings merged is too noisy to chase first. Tree chunks 34, merged simple 26 (drawn 21), whole 4 (drawn 4), 393,196 vertices, whole within 29 m, longest merge 1.9 ms. The upload is not the 169 ms engine frame. Far trees and trees near read as noise (about 0). The earlier unbounded `--rctime` of every kind never printed `RCOUNT` because it waits while `ParkVisuals._merge_next` is non-empty; this bounded exhibit shot did finish.

**Intel UHD 630, cold shader cache, after `8653ac1`, `2026-12-15T12-06-10`.** Same window `(932, 1005)`, same folders, `./play --resolution 1600x900 --verbose -- --benchmark=0`. Godot's `user://shader_cache` was moved aside first; the Mesa cache in `XDG_CACHE_HOME` was left. No `Shader cache miss` line. Low, 351 guests, 3747 frames. First person: slowest frame 31 ms.

| Shot | fps | 1% low | mean ms | max ms | GPU ms |
| --- | --- | --- | --- | --- | --- |
| all | 52.0 | 20.8 | 19.22 | 510.7 | 18.33 |
| overview | 49.2 | 28.2 | 20.33 | 39.0 | 19.59 |
| exhibit | 46.2 | 26.3 | 21.65 | 45.3 | 20.90 |
| sweep | 49.9 | 27.4 | 20.03 | 37.5 | 19.30 |
| low | 53.0 | 8.9 | 18.85 | 510.7 | 17.40 |
| horizon | 54.7 | 30.9 | 18.27 | 35.8 | 17.57 |
| walk | 59.2 | 31.4 | 16.90 | 33.4 | 15.99 |

The mean and the GPU match the cold run from before the specks (52.1 fps, GPU 18.48). The 1% low is one frame: low shot, index 2099, 6.5 s into the shot, 510.7 ms, 276 draws and 740k triangles, the same load as the frames beside it (the next is 7.3 ms). `COST spike` 496.3 ms, engine 488.1, animals draw 2.3. Not a shader-miss line and not a first animal. Dropping that one frame, the slowest 1% averages 35.1 ms, which is 28.5 fps, the same as the earlier cold run. 32 frames are at or over 33.3 ms (13 of them in the exhibit), and 32 of the 41 frames at or over 33 ms are followed by one of 14 ms or less. The specks did not move the steady tail. The sweep's counted max is 37.5 ms. The frame times are one smooth shoulder, not a 16.7 / 33.3 split: the exhibit's middle is 21.4 ms and its 95th is 31.7.

**Exhibit, same chip and window, what a cut does to the GPU.** `--rcshot=exhibit --rctime=20 --rcwarm=3`. The second "all" figure is the repeat at the end of the pass. Kind differences of about 1 ms sit inside the noise unless the whole frame moves with them.

| Try | Trees merged | Trees far | All GPU, then again |
| --- | --- | --- | --- |
| 130 m, as on `dev` before `e52f554` | 3.19 ms, spread 0.55, 168k | ~0 | 20.38, then 19.39 |
| Mesh trees stop at 90 m | 2.08, spread 0.70, 149k | 0.86, spread 1.51 | 19.43, then 19.22 |
| Stop at 70 m | 1.38, spread 0.44, 149k | 1.15, spread 0.86 | 18.69, then 19.21 |
| 130 m, no wind trig and no browse fetch | 2.12, spread 1.51, 168k | ~0 | 19.92, then 19.61 |
| 130 m, depth prepass on the merged trees | 2.39, spread 0.43, 168k | | 19.46, then 20.16 |
| Render scale 0.5 instead of 0.75, at 130 m | 1.57, spread 1.70 | | 15.85, then 15.45 |

The camera-facing cards take back what a shorter mesh distance saves. Skipping the vertex wind and the browse fetch, and a depth prepass, leave the frame at about 19.5 ms. Render scale 0.5 is the change that moves it, by about 4 ms, so about a fifth of this chip's frame is fill. Buildings merged stay at 2.6 ms at both scales (2.62, then 2.57): that kind is vertices. Water, terrain and guests fall as the pixels do. The steady tail needs about 1.8 ms off a 35 ms frame. None of the source cuts delivered that on the whole frame. Low's render scale stays 0.75. Half scale barely helped on `mjapc` (2026-12-12, vertices and draws), which is the machine the 30 fps target is for, and a blurrier Low is not a fix at the source.

**Intel UHD 630, warm shader cache, after `8653ac1`, `2026-12-15T12-49-01`.** Same window `(932, 1005)`, same folders, the tree distance back at 130 m. Low, 351 guests, 3702 frames. First person: slowest frame 32 ms. No frame over 45 ms.

| Shot | fps | 1% low | mean ms | max ms | GPU ms |
| --- | --- | --- | --- | --- | --- |
| all | 51.4 | 26.6 | 19.45 | 44.1 | 18.62 |
| overview | 48.4 | 25.5 | 20.68 | 40.3 | 19.67 |
| exhibit | 45.8 | 26.0 | 21.84 | 41.6 | 21.04 |
| sweep | 47.4 | 24.6 | 21.10 | 44.1 | 20.11 |
| low | 53.6 | 28.4 | 18.65 | 40.0 | 17.74 |
| horizon | 54.4 | 32.1 | 18.38 | 31.7 | 17.82 |
| walk | 58.9 | 33.2 | 16.97 | 34.8 | 16.20 |

The 73 ms and 188 ms engine frames of the warm run before the specks are not here, and neither is the cold run's 511 ms frame. The 1% low is the steady tail: the slowest 37 frames average 37.6 ms, and dropping the slowest five still leaves 27.2 fps. 63 frames are at or over 33.3 ms. The counted max, 44.1 ms, is the sweep. The `COST spike` lines are the screenshot saves (`ui.late` 24 to 34 ms) except one 39.5 ms frame whose largest script part is `[livestock (inner) draw]` 5.4, the herd pose, not a compile. Mean GPU 18.62 ms, the same as before.

What the warm-up before `8653ac1` could not see, and so could still compile on the sweep: the overview aim is 150 m out at pitch 0.95, about 122 m up. Fish are drawn only within 80 m and only when the camera is under 96 m (`Fishery.SHOW_REACH`), so the overview never draws `shaders/fish.gdshader`. Goats and pigs draw within 150 m on `shaders/livestock.gdshader`, and the MultiMesh stays at `instance_count` 0 until one is in range, so that shader compiles on the first animal. The sweep aim is 60 m at pitch 0.62, about 35 m up, which clears both gates. `8653ac1` draws one of each under the loading screen and again when the benchmark applies a preset. The 5 ms `[livestock (inner) draw]` on that frame is the herd pose (`Dinosaur.Herd`, registered from `livestock.gd`), which runs whenever dinosaurs are in view.

## Choices made

- The Intel run waits until Codex's suite releases `suite.lock`, then takes `gpu.lock`. A suite beside a GPU run dirties the CPU times, which is what the NVIDIA pair above already suffered.
- The `SPIKES` 40 / `SLOWFRAME` print that the first run used to line shader misses up with a hitch stays out of the tree. It was only a probe.
- The livestock and fish specks are applied from `_process` after `Sim` (the engine runs lower priorities first, and `Sim` is -1000), so they replace what `draw_frame` just wrote and are what that frame renders. A fish speck also grows the water-only cull box for that frame. Both are put back on the next frame, and only if a later draw has not already replaced them.
- No dinosaur posing change. The 5 ms `[livestock (inner) draw]` on the stall frame is `Dinosaur.Herd` posing animals already in view, and that file is free of this claim.
- The 90 m cap is taken back, and so are the 70 m cap, the skipped wind, and the depth prepass. None of them moved the exhibit's whole-frame GPU. Render scale stays 0.75.

## Tests

Import: `godot --headless --path . --import` (no script errors), again after the 90 m cap. Quick tier: `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok tools/test/run_all.sh -q -j 2` — 17 of 17 passed in 2 min 52 s (`run.oICxbp`), and again 17 of 17 in 2 min 39 s after the cap (`run.X6NceS`) and 17 of 17 in 2 min 40 s after taking the cap back (`run.JkSOxx`). Full suite: `TMPDIR=$HOME/.cache/dinopark-agents/tmp/grok flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` — 122 of 122 passed in 9 min 6 s (`run.nEnd1T`). NVIDIA commands from the first run (suite was not idle):

```sh
BASE=~/.cache/dinopark-agents/grok-21/nvidia
XDG_DATA_HOME=$BASE/data XDG_CONFIG_HOME=$BASE/config XDG_CACHE_HOME=$BASE/cache \
  flock ~/.cache/dinopark-agents/gpu.lock ./play --resolution 1600x900 -- --benchmark=0
```

## Left

- The sweep stall did not show up in a counted frame on either GPU here. The shader specks are in (`8653ac1`). After them, the cold run's 1% low of 20.8 is one 511 ms engine frame and the warm run (`2026-12-15T12-49-01`) has no frame over 45 ms and a 1% low of 26.6, which is the steady tail (slowest 37 frames average 37.6 ms). The GTX 1660 Ti figures above are from before the specks. The draw they measured is the draw after `0f58062` (the tree cap is gone), and the specks run in the warm-up, so that card was not run again.
- The steady tail on this UHD 630 stays under 30 fps. The cuts in the exhibit table did not move the whole frame. An engine frame of 70 to 500 ms still shows up in some runs and wrecks the 1% low when it does; nothing in the script timers accounts for it. Buildings merged, about 2.6 ms and flat when the pixels drop, are the vertex kind a later cut could aim at. There is no coarser building mesh in this claim.
- `dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd` and `bone_ik.gd` are the animation overhaul's. A fix that has to live in one of those stays here.
- Matt's rerun, after this is done, on `mjapc`, own folders, twice (cold, then warm). Hyprland there may also ignore fullscreen; compare the report's `Window` line:

```sh
U=~/.cache/dinopark/agent-user/grok-21
mkdir -p "$U/data" "$U/config" "$U/cache"
XDG_DATA_HOME=$U/data XDG_CONFIG_HOME=$U/config XDG_CACHE_HOME=$U/cache \
  ./play --benchmark=0
```
