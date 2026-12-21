# 0.5.0 trial: Godot draws the Zig game

Status: done (M1 complete on `dellpc`; Matt proceeded to M2 in [godot-host.md](godot-host.md))

Started on branch `godot-showcase-trial` off `dev` at `b792b85`, then fast-forward merged into `dev` at M0 (2026-12-18). Stage M1 of the [0.5.0 plan](godot-return.md), with Matt's decisions recorded there. The trial has no pass bar: it runs, Matt sees the result and decides the next step.

## Done

- `040df60` The Zig game runs as a Godot 4.7 GDExtension and Godot draws it (`src/godot.zig`, `src/godot/gpu.zig`, `src/godot/gdext.zig`, `src/godot/gde.zig`, `godot/`).
- `b7f9363` Ground and water: 0.4.0's surfaces lit the 0.3.1 way (`godot/shaders/zig_ground.gdshader`, `godot/shaders/zig_water.gdshader`).
- `0559ce0` Removed agent role assignments from `docs/art-direction.md` and `docs/principles.md`. Matt edited `godot-return.md` in `7e051bd`.
- `270fdbdf` **Fixed instance uniform overflow and wired ground and water:**
  - Replaced `instance uniform int draw_start` with a plain `uniform int draw_start` and one `ShaderMaterial` duplicate per draw slot in `godot/scripts/host.gd` (keyed by mesh, range, surface id, and shadow flag). Zero `"Too many instances using shader instance variables"` warnings.
  - Split terrain into three `MeshInstance3D` nodes: solid ground (`cull_back` shader variant, shadows on), low cover (`cull_disabled`, shadows off, hidden when clutter is 0), and water (shadows off).
  - Reordered `_step()` so `_take_terrain()` runs before `_light()`, and wired `seconds`, `cell_size`, `blade_limit`, `surface_detail` (`0` on Low, `1` otherwise), `dry_season`, plain sRGB water sky colors, and `cover`.
  - Fixed `inst.spare[0]` in `src/godot.zig` (`@floatFromInt` instead of `@bitCast`, avoiding subnormal floats for livestock IDs).
  - Added `ParkHost.set_light_time`, `--light_time`, `--camera`, `--fov`, `--warmup`, vsync-off wall-clock benchmarking, and `"freeze": true` view capture in `host.gd`.
  - Removed temporary `debug_view` / `--debug` code from `zig_model.gdshader`, `zig_model.gdshaderinc`, and `host.gd`.
- `17096d00` **Ported crowd, livestock, and fish shaders:**
  - Ported `posePerson`, `paintPerson`, `poseLivestock`, and `poseFish` from `src/viewer/shaders/` into `godot/shaders/zig_model.gdshaderinc` (with sRGB round-trip for `paintPerson` and raw `skin_mask` read from `normal_tex`).
  - Added close-crowd camera dither discard in `godot/shaders/zig_model.gdshader`.
- `1c50a66c` **Added `tools/godot.sh`** launcher (builds `zig build godot`, caches ReleaseSafe CLI, Showcase save, `models.dp`, and Godot import under `DINOPARK_TRIAL_DIR`, selects NVIDIA PRIME offload on laptops or software GL under `--xvfb`, forwards `--quality`, `--morning`/`--noon`/`--evening`, `--camera`, `--shots`, and `--benchmark`).
- `994a645d` **Clean exits, fixed capture sizing, and import retry:**
  - Added `_exit_tree()` in `host.gd` freeing all `RenderingServer` instance and MultiMesh RIDs (zero leaks at exit).
  - Added `--fixed_size` passed by `tools/godot.sh` for `--shots`/`--benchmark` (interactive windows remain resizable).
  - Stripped PRIME vars during headless `godot --import` and retried once for Godot 4.7's initial `.godot/` bootstrap crash.
- `fc915c21` `tools/godot.sh` removes a stale cached `showcase.save` before regenerating (`park showcase --save` returns `PathAlreadyExists`).
- `49524405` `host.gd` records the first two cold-start frames in `startup_max_ms` instead of letting them expire the warmup and benchmark windows.
- `6b8b7df8` **Two-sided foliage normals and native `part_colors`:**
  - Flipped back-facing normals on double-sided trees (`kind == 3`) and fish (`kind == 6`) before `shade()` in `godot/shaders/zig_model.gdshader`, matching 0.3.1 `environment_foliage.gdshader` and 0.4.0 `model.frag`.
  - Added `ParkHost.part_colors` returning `PackedColorArray` directly from Zig instead of looping per vertex in GDScript.

## Measured

### Real-GPU benchmarks on `dellpc`

Hardware: `NVIDIA GeForce GTX 1660 Ti` (OpenGL 3.3.0 NVIDIA 620.85.02 Compatibility, Intel Core i7-9750H).
Note: Hyprland tiled the Xwayland window to `932×1005` (~937k px, +1.6% vs `1280×720`) for both 0.3.1 and 0.5.0. All 0.5.0 runs used `--noon` (`0.30`), `--warmup 2`, `--benchmark 5` (vsync off, cold start separated into `startup_max_ms`).

| Build | Preset | View | Avg FPS | 1% Low | Longest | Startup Max | Draws (Zig / Godot) | Primitives |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 0.5.0-dev (`49524405`) | Low | `overview` | 151.1 | 78.7 | 21.1 ms | 31,139 ms | 132 / 133 | 452,613 |
| 0.5.0-dev (`49524405`) | Low | `fp_street` | 146.6 | 71.8 | 18.2 ms | 31,224 ms | 141 / 144 | 434,388 |
| 0.5.0-dev (`49524405`) | Medium | `overview` | 124.8 | 65.3 | 22.0 ms | 31,715 ms | 146 / 192 | 1,397,747 |
| 0.5.0-dev (`49524405`) | Medium | `fp_street` | 116.7 | 57.8 | 26.7 ms | 31,460 ms | 168 / 319 | 1,765,154 |
| 0.5.0-dev (`49524405`) | High | `overview` | 119.6 | 54.0 | 33.4 ms | 31,826 ms | 149 / 235 | 2,928,148 |
| 0.5.0-dev (`49524405`) | High | `street` | 113.4 | 56.8 | 22.7 ms | 31,551 ms | 163 / 270 | 3,446,019 |
| 0.5.0-dev (`49524405`) | High | `fp_street` | 108.9 | 59.9 | 19.7 ms | 31,390 ms | 156 / 296 | 3,767,640 |
| 0.5.0-dev (`49524405`) | Ultra | `overview` | 101.0 | 56.6 | 25.4 ms | 31,600 ms | 153 / 359 | 4,750,214 |
| 0.5.0-dev (`49524405`) | Ultra | `street` | 89.1 | 46.1 | 25.6 ms | 31,666 ms | 163 / 441 | 6,692,266 |
| 0.5.0-dev (`49524405`) | Ultra | `fp_street` | 84.6 | 47.7 | 24.5 ms | 31,618 ms | 158 / 476 | 7,327,295 |
| 0.5.0-dev (`6b8b7df8`) | High | `overview` | 114.5 | 52.2 | 31.9 ms | 31,425 ms | 149 / 235 | 2,928,148 |
| 0.3.1 (`0ac406c5`) | High | `all` (6-shot route, 351 guests) | 121.4 | 35.4 | 953.6 ms | 1,709 ms (1st FP) | 452 | 2,286,000 |
| 0.3.1 (`0ac406c5`) | High | `overview` | 126.2 | 58.0 | 19.2 ms | — | 433 | 1,978,000 |
| 0.3.1 (`0ac406c5`) | High | `walk` | 118.1 | 61.6 | 19.6 ms | — | 345 | 1,695,000 |

- **Cold start note:** The ~31.4 s `startup_max_ms` in 0.5.0 is nearly unchanged after moving `part_colors` to Zig (~400 ms faster), showing that cold-start cost lives in frame-1 asset/mesh/shader setup and GL compilation without a loading screen (target for M2/M4).
- **Draw & primitive counts at `1280×720` (llvmpipe, exact 16:9 side-by-side captures):**

| Preset | View | Light | Zig Draws | Zig Tris | Instances | Godot Draws | Primitives |
|---|---|---|---:|---:|---:|---:|---:|
| Medium | `overview` | 0.08 (7:17 AM) | 168 | 888,755 | 4,202 | 248 | 1,910,975 |
| Medium | `street` | 0.08 | 199 | 1,095,601 | 3,448 | 367 | 2,521,800 |
| Medium | `fp_street` | 0.08 | 184 | 998,347 | 3,117 | 385 | 2,563,584 |
| Medium | `overview` | 0.30 (10:48 AM) | 162 | 874,685 | 3,856 | 227 | 1,770,799 |
| Medium | `street` | 0.30 | 196 | 1,090,569 | 3,319 | 339 | 2,315,367 |
| Medium | `fp_street` | 0.30 | 184 | 998,347 | 3,102 | 362 | 2,437,216 |
| Medium | `overview` | 0.92 (8:43 PM) | 176 | 874,685 | 4,095 | 255 | 1,918,943 |
| Medium | `street` | 0.92 | 212 | 1,090,569 | 3,542 | 351 | 2,450,095 |
| Medium | `fp_street` | 0.92 | 200 | 998,347 | 3,266 | 358 | 2,349,151 |
| High (`6b8b7df8`) | `overview` | 0.08 | 171 | 1,834,476 | 4,313 | 294 | 4,073,114 |
| High (`6b8b7df8`) | `overview` | 0.30 | 166 | 1,834,476 | 3,878 | 273 | 3,839,520 |
| High (`6b8b7df8`) | `street` | 0.30 | 165 | 2,125,946 | 3,855 | 314 | 4,778,821 |
| High | `street` | 0.08 | 171 | 2,124,440 | 4,081 | 347 | 5,741,842 |
| High | `fp_street` | 0.08 | 168 | 2,090,506 | 3,759 | 349 | 5,839,720 |
| High | `fp_street` | 0.30 | 165 | 2,091,480 | 3,744 | 328 | 5,620,842 |
| High | `overview` | 0.92 | 175 | 1,831,078 | 4,255 | 289 | 3,993,721 |
| High | `street` | 0.92 | 188 | 2,124,120 | 4,194 | 318 | 4,729,679 |
| High | `fp_street` | 0.92 | 188 | 2,090,952 | 3,933 | 344 | 5,254,355 |

*Note:* 0.5.0 primitives remain ~1.7–2.2× above 0.3.1 in the same views (expected before M3/M4: Zig still scales draw distance with zoom, has no far tree billboards, and lacks 0.3.1's progressive dinosaur screen-error LODs).

### Visual comparison (`0.3.1` left vs `0.5.0` right, `1280×720`)

- **Matches closely:** sky dome gradient and cumulus clouds, warm morning (`0.08`) and golden-hour (`0.92`) light, shadow direction, stone plaza paving, stall clerks, and posed/varied crowds (`posePerson` + `paintPerson`). Lit tree crowns match closely in the three refreshed `6b8b7df8` High views (`overview 0.08`, `overview 0.30`, `street 0.30`) after the `!FRONT_FACING` normal flip; the other High shots and remaining benchmark rows predate `6b8b7df8`.
- **Remaining differences (M2/M3/M4 scope):**
  - Wooden gate deck and plaza garden beds appear dark/untextured in 0.5.0 (needs `surfaces.glsl` architectural layers in M3).
  - Lagoon water is deeper teal with foam lip and bank reflections vs 0.3.1's brighter pale aqua sun glint.
  - Guests in shade are slightly darker on the back side than in 0.3.1.
  - Flocking sky birds, HUD, menus, minimap, and audio are not yet wired (M2/M3).

### Animation verification (`1280×720`, `"freeze": false`, 4 vs 30 frames)

- `trex` enclosure: 41,948 changed pixels (4.55%, max delta 215).
- `feeder1` shoreline & dinosaur: 218,094 changed pixels (23.66%, max delta 211).
- `feeder2`: 46,160 changed pixels (5.01%, max delta 35).
- `feeder3` (walking pig via `poseLivestock`, Quetzalcoatlus, Spinosaurus): 147,618 changed pixels (16.02%, max delta 206).
- `street` (walking and posed guests via `posePerson` + `paintPerson`): 139,502 changed pixels (15.14%, max delta 206).

## Choices made

- **Godot draws from GDScript with per-slot material copies.** Keeps `draw_start` as a plain uniform and completely avoids Godot Compatibility's `instance uniform` buffer limit. Moving the draw loop into Zig can be considered if `mjapc` timings warrant it.
- **Native `part_colors` upload.** `ParkHost.part_colors` avoids the interpreted per-vertex GDScript `Color` conversion loop.
- **Three terrain nodes.** Splits solid ground (`cull_back`, shadows on), low cover (`cull_disabled`, shadows off), and water (shadows off) cleanly.
- **No title screen yet.** The trial opens the park directly. HUD, menus, minimap, and audio belong to M2.

## Workarounds

- `SDL_TimeToDateTime` and `SDL_OpenURL` are exported as stubs from `src/godot.zig`. Save dates show in UTC and "open folder" does nothing (M2).
- `tools/godot.sh` strips PRIME offload vars and retries headless `godot --import` once when a brand-new `godot/.godot/` triggers Godot 4.7's initial bootstrap segfault.
- `--fixed_size` is passed automatically for `--shots` and `--benchmark` so tiling window managers attempt the requested resolution (Hyprland still tiled Xwayland to `932×1005`; `--xvfb` guarantees exact `1280×720` comparison PNGs).

## Tests

- `zig build test-core`: PASS.
- `zig build test`: PASS (`INPUTDIFF 1380 cases, 0 unexplained differences, 25 wording differences`).
- `zig build godot`: PASS (`godot/bin/libdinopark_host.linux.x86_64.so`).
- `tools/web.sh build --output "$U/tmp/web-check" --showcase "$U/trial/showcase.save" --jobs 2`: PASS (`DinosaurPark-web.zip`, 173M).
- `./play --check "$U/trial/showcase.save"`: PASS (`MODELS loaded=142 textures=137 failed=0 PASS offscreen 800x450 tick=90241`).
- `tools/godot.sh --size 1280x720 --shots ...`: PASS on `NVIDIA GeForce GTX 1660 Ti` with **zero errors, zero warnings, and zero leaked RIDs**.
- `tools/godot.sh --quality high --noon --benchmark 5 --warmup 2 ...` (`6b8b7df8`): PASS on `NVIDIA GeForce GTX 1660 Ti` with **zero errors, zero warnings, and zero leaked RIDs**.
- `tools/godot.sh --xvfb --size 1280x720`: PASS for all 21 comparison views, 3 post-fix foliage checks, and 10 animation frames.
- `origin/shipping/godot` (`0ac406c5`): captured 18 matched `1280×720` shots under `xvfb-run` and ran `./play --resolution 1280x720 -- --benchmark=2` on `dellpc` GTX 1660 Ti.

## How Matt tries it on a laptop

Run from the repository root after pulling `dev`:

```sh
# dellpc: interactive window at High or Ultra
./tools/godot.sh --quality high --noon
./tools/godot.sh --quality ultra --morning
./tools/godot.sh --quality high --evening

# dellpc: benchmark (prints avg fps, 1% low, longest ms, startup max ms)
./tools/godot.sh --quality high --noon --benchmark 8 --warmup 2 \
  --camera "194,4.55602,81,34.015107,-3.112189,-0.004876" --fov 70

# mjapc: Low interactive and benchmark
./tools/godot.sh --quality low --noon
./tools/godot.sh --quality low --noon --benchmark 8 --warmup 2 \
  --camera "201,7.46342,121,120,3.3,0.85" --fov 50
```

Add `--morning` (`0.08`), `--noon` (`0.30`), or `--evening` (`0.92`) to inspect time of day while keeping the orbit and first-person camera free.

## Left

1. **Matt's `mjapc` Low run and visual check** on both laptops (`mjapc` was not run automatically, per rule 5).
2. **Matt's G1 decision:** proceed to M2 (host foundation: HUD, menus, minimap, audio, saves, title screen, key comparison gate G2a/G2b), adjust direction, or stop.
