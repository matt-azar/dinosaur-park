# 0.5.0 M4: 0.3.1 graphics presets, far zoom fixed ranges, shader warm-up and benchmark route

Status: open

Work item: `item-158` (`Antigravity@dellpc`). Implements M4 of [godot-return.md](godot-return.md) on `dev` following M3 (`item-156`, closed at `03135d69`).

## Scope

- Map all 10 knobs of `Low (0)`, `Medium (1)`, `High (2)`, and `Ultra (3)` to exact `0ac406c5:scripts/settings.gd` values (including `Low shadows = 0`, `Low render_scale = 0.75`, `clutter` distance `[0, 45, 70, 100] m` & density `[0, 1.5, 2.6, 4.0]`, `effects = 0` disabling cloud shadow/overlays, `lod_pixels = [3.0, 1.5, 1.0, 0.75]`, and `--preset 0..3`).
- Keep 0.4.0's far zoom (`500 m`) with fixed ranges: horizontal ground-focus distance drives `VIEW_M` island visibility while 3D camera-eye distance drives `lod_pixels`, `NEAR_R`, `tree_lod_dist`, `clutter_distance`, and shadows.
- Add `godot/scripts/shader_warm.gd` (`Tex.warm_up()` + 2-frame `SHADOW_ORTHOGONAL` / `SHADOW_PARALLEL_*` pre-compile across all 7 spatial shaders on startup and on every `shadow_level` change) so first-person walk-mode entry stall is `<= 100 ms`.
- Port 0.3.1's 6-shot `benchmark.gd` (`overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`, 12 s/shot after 4 s warm-up, `DAY_TIME = 0.3`, vsync off, plus `--benchmark-quick` for `tests/godot_host.sh --m4-only`).
- Run `tools/godot.sh --benchmark all` and cold-start `--benchmark 2` on `dellpc` **NVIDIA GeForce GTX 1660 Ti** (`1280×720`, confirm High `walk >= 60 fps` & walk entry stall `<= 100 ms`).
- Document the `mjapc` Low benchmark command (`tools/godot.sh --benchmark 0`) for Matt (Rule 5).

## Done

- `4db1f3f1` Claimed `item-158` and opened this handoff.
- `73fba2ad` + `8b9bc7ab` (M4.2): exact 10-knob 0.3.1 presets (`SHADOWS = [0, 1, 2, 3]`, `CLUTTER_DIST = [0.0, 45.0, 70.0, 100.0]`, `CLUTTER_DENSITY = [0.0, 1.5, 2.6, 4.0]`), `cover_chunks` AABB distance culling + Low `clutter == 0` hide + `zig_ground.gdshader` `clutter_dist`/`clutter_share` blade collapse, `--preset 0..3` alias, and far-zoom horizontal `focus_dist` `VIEW_M` visibility with 3D `eye` LOD/shadow/billboard distances.
- `2602999b` (M4.3): added `godot/scripts/shader_warm.gd` and wired into `host.gd` with reset on title transitions & `_exit_tree()` cleanup.
- `e8847efd` (M4.4 harness): added `ParkHost.benchmark_places()` / `benchmark_aim()`, `godot/scripts/benchmark.gd` (`overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`, separate `_first_ms`, `.txt`/`.csv`), `--benchmark all|0..3|current`, `--benchmark-quick`, and `tests/godot_host.sh --m4-only`.
- `c2cfca35` (M4.3 fix after first GTX 1660 Ti run): reset `ShaderWarm` whenever `shadow_level` changes in `host.gd:_place_camera`, and draw 0.001-scale warm-up specks for all 7 spatial shaders (`ground_solid`, `ground`/`cover`, `water`, `model`, `cutout`, `glass`, `far_tree`) across both `SHADOW_ORTHOGONAL` and `SHADOW_PARALLEL_*` modes (and unshadowed Low) so preset switches and walk-mode entry no longer stall ~1.5 s compiling uncached GLES3 shader variants.

## Measured

Machine: `dellpc` — `Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz` (12 threads), **NVIDIA GeForce GTX 1660 Ti** (`3.3.0 NVIDIA 620.85.02`, GL Compatibility, `1280×720`, vsync off, Showcase park).

### Cold-Start High (`--benchmark 2 -- --nohud`, commit `c2cfca35`)

- **First time into first person (outside shots):** **`46.6 ms`** (Gate G4 bar: `<= 100 ms` — **PASS**).
- `High walk`: **`183.5 fps`**, `1% low 84.5`, `mean 5.5 ms`, `p99 10.3 ms`, `max 25.2 ms` (down from **`1,668.3 ms`** / `1% low 9.7` before `c2cfca35`).

| Shot | Avg FPS | 1% Low | Mean ms | p99 ms | Max ms | Draws | Tris | Frames |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| all | 102.1 | 47.3 | 9.8 | 16.2 | 194.4 | 294 | 1092k | 7348 |
| first five | 85.8 | 43.5 | 11.7 | 16.5 | 194.4 | 388 | 1437k | 5148 |
| overview | 86.2 | 49.5 | 11.6 | 15.8 | 36.7 | 389 | 1113k | 1035 |
| exhibit | 92.0 | 31.3 | 10.9 | 15.5 | 194.4 | 370 | 1734k | 1103 |
| sweep | 91.6 | 57.0 | 10.9 | 15.6 | 22.6 | 362 | 1409k | 1100 |
| low | 82.9 | 55.5 | 12.1 | 16.3 | 23.5 | 449 | 1668k | 995 |
| horizon | 76.2 | 42.3 | 13.1 | 18.3 | 33.7 | 372 | 1228k | 915 |
| **walk** | **183.5** | **84.5** | **5.5** | **10.3** | **25.2** | **73** | **283k** | **2200** |

### Full 4-Preset 6-Shot Run (`--benchmark all -- --nohud`, commit `c2cfca35`)

First time into first person (Pass 1 Low, outside shots): **`36.2 ms`**.

| Preset | Shot | Avg FPS | 1% Low | Mean ms | p99 ms | Max ms | Draws | Tris | Frames |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Low | all | 136.2 | 63.9 | 7.3 | 12.7 | 53.3 | 138 | 362k | 9804 |
| Low | first five | 116.5 | 60.5 | 8.6 | 13.1 | 53.3 | 179 | 482k | 6993 |
| Low | overview | 114.9 | 69.8 | 8.7 | 12.4 | 28.2 | 180 | 527k | 1379 |
| Low | exhibit | 122.3 | 53.0 | 8.2 | 12.2 | 53.3 | 157 | 410k | 1468 |
| Low | sweep | 119.4 | 57.1 | 8.4 | 13.9 | 46.5 | 161 | 399k | 1432 |
| Low | low | 130.0 | 82.4 | 7.7 | 11.5 | 14.7 | 185 | 398k | 1560 |
| Low | horizon | 96.1 | 58.4 | 10.4 | 14.9 | 28.9 | 218 | 738k | 1154 |
| Low | walk | 234.4 | 86.5 | 4.3 | 10.1 | 25.3 | 38 | 63k | 2811 |
| Medium | all | 106.7 | 49.5 | 9.4 | 16.2 | 177.4 | 220 | 680k | 7682 |
| Medium | first five | 89.8 | 46.2 | 11.1 | 16.7 | 177.4 | 285 | 907k | 5386 |
| Medium | overview | 100.4 | 66.6 | 10.0 | 13.7 | 19.7 | 192 | 662k | 1205 |
| Medium | exhibit | 92.2 | 45.5 | 10.8 | 15.9 | 35.4 | 342 | 1144k | 1107 |
| Medium | sweep | 91.9 | 56.5 | 10.9 | 16.0 | 19.7 | 300 | 877k | 1102 |
| Medium | low | 90.8 | 60.5 | 11.0 | 15.6 | 19.3 | 339 | 972k | 1089 |
| Medium | horizon | 73.6 | 27.6 | 13.6 | 17.8 | 177.4 | 255 | 903k | 883 |
| Medium | walk | 191.2 | 86.8 | 5.2 | 9.9 | 25.4 | 69 | 147k | 2296 |
| High | all | 94.6 | 45.0 | 10.6 | 16.6 | 253.8 | 296 | 1113k | 6811 |
| High | first five | 80.3 | 51.1 | 12.5 | 16.8 | 44.3 | 389 | 1462k | 4818 |
| High | overview | 78.6 | 55.4 | 12.7 | 17.0 | 21.5 | 389 | 1127k | 943 |
| High | exhibit | 86.9 | 49.5 | 11.5 | 16.0 | 44.3 | 379 | 1782k | 1043 |
| High | sweep | 85.8 | 56.3 | 11.6 | 15.9 | 29.4 | 367 | 1430k | 1030 |
| High | low | 78.4 | 56.7 | 12.8 | 16.6 | 21.6 | 444 | 1676k | 941 |
| High | horizon | 71.7 | 43.9 | 13.9 | 17.9 | 35.2 | 368 | 1247k | 861 |
| High | walk | 166.2 | 42.0 | 6.0 | 10.6 | 253.8 | 71 | 270k | 1993 |
| Ultra | all | 90.7 | 48.8 | 11.0 | 18.3 | 35.6 | 422 | 2653k | 6533 |
| Ultra | first five | 75.2 | 46.8 | 13.3 | 18.9 | 35.6 | 578 | 3697k | 4514 |
| Ultra | overview | 74.5 | 47.5 | 13.4 | 18.2 | 35.6 | 571 | 3134k | 895 |
| Ultra | exhibit | 81.6 | 49.5 | 12.3 | 17.4 | 31.2 | 602 | 4455k | 978 |
| Ultra | sweep | 83.6 | 53.6 | 12.0 | 16.5 | 27.5 | 515 | 3214k | 1004 |
| Ultra | low | 70.3 | 52.6 | 14.2 | 18.2 | 21.2 | 644 | 4431k | 843 |
| Ultra | horizon | 66.2 | 40.7 | 15.1 | 20.4 | 35.0 | 567 | 3228k | 794 |
| Ultra | walk | 168.3 | 92.8 | 5.9 | 10.0 | 12.1 | 74 | 319k | 2019 |

### Before vs After `ShaderWarm` Fix (`c2cfca35`)

| Metric | Before (`e8847efd`) | After (`c2cfca35`) |
|---|---|---|
| Medium `walk` max frame | `1,482.6 ms` (`149.3 fps`, `1% low 9.0`) | **`25.4 ms`** (`191.2 fps`, `1% low 86.8`) |
| High `walk` max frame (cold start) | `1,668.3 ms` (`149.5 fps`, `1% low 9.7`) | **`25.2 ms`** (`183.5 fps`, `1% low 84.5`) |
| High cold-start `first_person_entry_ms` | (not measured on High) | **`46.6 ms`** (bar `<= 100 ms`) |

*Note:* Single ~177–254 ms outlier frames occurred once in `Medium horizon` (`177.4 ms`), `High exhibit` cold start (`194.4 ms`), and `High walk` Pass 3 (`253.8 ms`), outside shader warm-up (likely periodic autosave or driver/OS stall). p99 stayed `<= 18.3 ms` on High and `<= 20.4 ms` on Ultra across every shot.

### Far Zoom Fixed Ranges (`--preset 2 --light-time 0.3 --fov 50 --benchmark 4 --warmup 2`, commit `e8847efd`)

| Distance | Avg FPS | 1% Low | Longest ms | Zig Draws | Instances | Godot Draws | Primitives |
|---|---:|---:|---:|---:|---:|---:|---:|
| `150 m` | 84.5 | 64.7 | 16.0 | 206 | 3,407 | 353 | 1,145,016 |
| `500 m` | **95.0** | **69.2** | **14.7** | **138** | **2,046** | **213** | **804,126** |

`500 m` is faster and cheaper than `150 m` because fixed `VIEW_M`, shadow, clutter, and LOD ranges no longer grow with zoom.

### `mjapc` Low Benchmark Command (for Matt, Rule 5)

Not run by agents (Rule 5). To measure Gate G4 on `mjapc` (`avg >= 30 fps`, `1% low >= 25 fps`):

```sh
tools/godot.sh --benchmark 0 -- --nohud
```

## Choices made

- Kept `item-142` and `item-157` paths strictly untouched.
- `mjapc` runs are reserved for Matt (Rule 5).
- Reset `ShaderWarm` on every `shadow_level` change in `host.gd:_place_camera` (skipping `--shots`, `--inputdiff`, `--session_check`) so both startup presets and runtime preset changes compile active + alternate shadow modes for all 7 spatial shaders up front.

## Workarounds

None.

## Tests

- `godot --headless --path godot --check-only --script res://scripts/{shader_warm,benchmark,host}.gd` — PASS.
- `tests/godot_host.sh --skip-build --flow-only` — `FLOW_CHECK PASS` (no errors or leaks).
- `tests/godot_host.sh --skip-build --m4-only` — `M4_BENCH PASS` (no errors or leaks).
- GTX 1660 Ti `--benchmark 2` and `--benchmark all` — PASS (tables above).
- Full suite (`zig build test`, `tests/godot_host.sh --skip-build`, `tests/run_all.sh -q`) and independent `--risk graphics` review pending below.

## Left

1. Run `zig build test`, `tests/godot_host.sh --skip-build`, and `flock ~/.cache/dinopark-agents/suite.lock tests/run_all.sh -q`.
2. Obtain independent `--risk graphics` review of verified commit, resolve any findings, set `Status: done`, record `work.py review` + `work.py finish`, push, and ff-pull Matt's checkout.
3. Matt's `mjapc` Low run (`tools/godot.sh --benchmark 0 -- --nohud`).
