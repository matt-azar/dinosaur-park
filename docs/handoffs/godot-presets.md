# 0.5.0 M4: 0.3.1 graphics presets, far zoom fixed ranges, shader warm-up and benchmark route

Status: done

Work item: `item-158` (`Antigravity@dellpc`). Implements M4 of [godot-return.md](godot-return.md) on `dev` following M3 (`item-156`, closed at `03135d69`).

## Scope

- Map all 10 knobs of `Low (0)`, `Medium (1)`, `High (2)`, and `Ultra (3)` to exact `0ac406c5:scripts/settings.gd` values (including `Low shadows = 0`, `Low render_scale = 0.75`, `clutter` distance `[0, 45, 70, 100] m` & density `[0, 1.5, 2.6, 4.0]`, `effects = 0` disabling cloud shadow/overlays, `lod_pixels = [3.0, 1.5, 1.0, 0.75]`, and `--preset 0..3`).
- Keep 0.4.0's far zoom (`500 m`) with fixed ranges: horizontal ground-focus distance drives `VIEW_M` island visibility while 3D camera-eye distance drives `lod_pixels`, `NEAR_R`, `tree_lod_dist`, `clutter_distance`, and shadows.
- Add `godot/scripts/shader_warm.gd` (`Tex.warm_up()`, `ParkHost.all_parts()` LOD pre-warming, and exact-attribute `MultiMeshInstance3D` / single-mesh specks + temporary Omni/Spot lights across `SHADOW_ORTHOGONAL` and `SHADOW_PARALLEL_*` modes on startup and every `shadow_level` change) so first-person walk-mode entry stall is `<= 100 ms`.
- Port 0.3.1's 6-shot `benchmark.gd` (`overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`, 12 s/shot after 4 s warm-up, `DAY_TIME = 0.3`, vsync off, plus `--benchmark-quick` for `tests/godot_host.sh --m4-only`).
- Run `tools/godot.sh --benchmark all` and cold-start `--benchmark 2` on `dellpc` **NVIDIA GeForce GTX 1660 Ti** (`1280×720`, confirm High `walk >= 60 fps` & walk entry stall `<= 100 ms`).
- Document the `mjapc` Low benchmark command (`tools/godot.sh --benchmark 0`) for Matt (Rule 5).

## Done

- `4db1f3f1` Claimed `item-158` and opened this handoff.
- `73fba2ad` + `8b9bc7ab` (M4.2): exact 10-knob 0.3.1 presets (`SHADOWS = [0, 1, 2, 3]`, `CLUTTER_DIST = [0.0, 45.0, 70.0, 100.0]`, `CLUTTER_DENSITY = [0.0, 1.5, 2.6, 4.0]`), `cover_chunks` AABB distance culling + Low `clutter == 0` hide + `zig_ground.gdshader` `clutter_dist`/`clutter_share` culling, `--preset 0..3` alias, and far-zoom horizontal `focus_dist` `VIEW_M` visibility with 3D `eye` LOD/shadow/billboard distances.
- `2602999b` (M4.3): added `godot/scripts/shader_warm.gd` and wired into `host.gd` with reset on title transitions & `_exit_tree()` cleanup.
- `e8847efd` (M4.4 harness): added `ParkHost.benchmark_places()` / `benchmark_aim()`, `godot/scripts/benchmark.gd` (`overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`, separate `_first_ms`, `.txt`/`.csv`), `--benchmark all|0..3|current`, `--benchmark-quick`, and `tests/godot_host.sh --m4-only`.
- `c2cfca35`: reset `ShaderWarm` whenever `shadow_level` changes in `host.gd:_place_camera` and warm all 7 spatial shaders.
- `1b6248fc`: resolved all 8 independent graphics review findings from `f5fda344` (forward-facing `walk` yaw `atan2(ahead - at)`, flat `clutter_drop` + fragment `discard` replacing per-vertex `y = -500.0`, `PolicyContext.focus` fallthrough when `shot.camera == null`, `owner.sync()` & `scene.walk = .{}` in `benchmarkAim`, `--nohud` and `_parse_preset()` in `host.gd`, synced `gpu.zig` `view.fog_end` to `[0, 45, 70, 100]`, `overlay_mat` speck + shadow flags + dropped stale Frame 2 restore in `shader_warm.gd`, removed duplicate `if/else` in `benchmark.gd`).
- `7b04c8c1`: added `ParkHost.all_parts()` + `host.gd warm_all_parts()` to build all LOD `ArrayMesh`es once at park startup, and upgraded `ShaderWarm` to spawn 1-instance `MultiMeshInstance3D` specks with exact vertex attribute formats across all 3 shadow-cast modes plus temporary `OmniLight3D` / `SpotLight3D` lights. Eliminated the `1,074.2 ms` forward-walk entry stall (`-> 37.6 ms` cold High, `-> 13.0 ms` Low) and the `~93 ms` close-up LOD0 spikes.

## Measured

Machine: `dellpc` — `Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz` (12 threads), **NVIDIA GeForce GTX 1660 Ti** (`3.3.0 NVIDIA 620.85.02`, GL Compatibility, `1280×720`, vsync off, HUD hidden via `--nohud`, Showcase park, forward-facing `walk` camera).

### Cold-Start High (`--benchmark 2 -- --nohud`, commit `7b04c8c1`)

- **First time into first person (outside shots):** **`37.6 ms`** (Gate G4 bar: `<= 100 ms` — **PASS**; down from `1,074.2 ms` at `1b6248fc`).
- **`High walk`:** **`105.1 fps`**, `1% low 36.2`, `mean 9.5 ms`, `p99 13.2 ms`, `313 draws`, `1,088k tris` (Gate G4 bar: `>= 60 fps` — **PASS**).

| Shot | Avg FPS | 1% Low | Mean ms | p99 ms | Max ms | Draws | Tris | Frames |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| all | 81.9 | 46.1 | 12.2 | 17.1 | 172.9 | 414 | 1450k | 5899 |
| first five | 77.3 | 51.9 | 12.9 | 17.2 | 32.8 | 441 | 1549k | 4637 |
| overview | 80.7 | 50.0 | 12.4 | 17.0 | 31.2 | 403 | 1276k | 969 |
| exhibit | 78.1 | 55.5 | 12.8 | 17.2 | 21.2 | 486 | 1922k | 936 |
| sweep | 72.2 | 53.3 | 13.8 | 17.7 | 20.8 | 461 | 1699k | 867 |
| low | 79.5 | 57.0 | 12.6 | 16.9 | 20.0 | 476 | 1636k | 954 |
| horizon | 75.9 | 47.5 | 13.2 | 18.4 | 32.8 | 382 | 1221k | 911 |
| **walk** | **105.1** | **36.2** | **9.5** | **13.2** | **172.9** | **313** | **1088k** | **1262** |

### Full 4-Preset 6-Shot Run (`--benchmark all -- --nohud`, commit `7b04c8c1`)

First time into first person (Pass 1 Low, outside shots): **`13.0 ms`** (down from `142.5 ms` at `1b6248fc`).

| Preset | Shot | Avg FPS | 1% Low | Mean ms | p99 ms | Max ms | Draws | Tris | Frames |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Low | all | 118.4 | 69.1 | 8.4 | 13.1 | 33.4 | 197 | 490k | 8524 |
| Low | first five | 111.1 | 68.1 | 9.0 | 13.3 | 33.4 | 207 | 548k | 6665 |
| Low | overview | 106.5 | 64.6 | 9.4 | 13.6 | 28.1 | 200 | 598k | 1279 |
| Low | exhibit | 118.9 | 75.7 | 8.4 | 12.3 | 17.8 | 191 | 477k | 1426 |
| Low | sweep | 108.3 | 71.7 | 9.2 | 13.0 | 17.2 | 220 | 537k | 1300 |
| Low | low | 126.7 | 77.8 | 7.9 | 11.7 | 15.5 | 199 | 426k | 1521 |
| Low | horizon | 94.9 | 60.9 | 10.5 | 14.3 | 33.4 | 230 | 758k | 1139 |
| Low | walk | 154.9 | 83.9 | 6.5 | 10.6 | 23.7 | 162 | 281k | 1859 |
| Medium | all | 89.5 | 51.7 | 11.2 | 16.8 | 34.8 | 306 | 933k | 6446 |
| Medium | first five | 85.0 | 49.9 | 11.8 | 17.1 | 34.8 | 320 | 1001k | 5100 |
| Medium | overview | 95.5 | 45.1 | 10.5 | 17.1 | 27.4 | 211 | 768k | 1146 |
| Medium | exhibit | 85.2 | 52.2 | 11.7 | 16.4 | 28.3 | 407 | 1276k | 1023 |
| Medium | sweep | 78.1 | 45.4 | 12.8 | 18.4 | 34.8 | 376 | 1131k | 937 |
| Medium | low | 90.7 | 65.7 | 11.0 | 14.9 | 15.8 | 351 | 941k | 1089 |
| Medium | horizon | 75.4 | 55.9 | 13.3 | 17.0 | 21.8 | 263 | 922k | 905 |
| Medium | walk | 112.2 | 68.2 | 8.9 | 13.8 | 17.7 | 255 | 677k | 1346 |
| High | all | 77.9 | 41.6 | 12.8 | 17.6 | 294.2 | 415 | 1483k | 5607 |
| High | first five | 74.1 | 51.1 | 13.5 | 17.9 | 32.4 | 441 | 1575k | 4444 |
| High | overview | 77.3 | 55.4 | 12.9 | 17.3 | 19.6 | 402 | 1308k | 928 |
| High | exhibit | 74.1 | 52.3 | 13.5 | 18.1 | 21.0 | 489 | 1963k | 890 |
| High | sweep | 71.8 | 48.5 | 13.9 | 18.9 | 25.5 | 461 | 1721k | 862 |
| High | low | 74.7 | 47.2 | 13.4 | 17.7 | 32.4 | 478 | 1664k | 896 |
| High | horizon | 72.4 | 55.3 | 13.8 | 17.4 | 19.1 | 376 | 1227k | 868 |
| High | walk | 96.9 | 26.2 | 10.3 | 13.9 | 294.2 | 318 | 1128k | 1163 |
| Ultra | all | 71.7 | 45.4 | 14.0 | 19.5 | 34.7 | 595 | 3507k | 5161 |
| Ultra | first five | 68.0 | 44.1 | 14.7 | 19.8 | 34.7 | 658 | 3965k | 4079 |
| Ultra | overview | 74.5 | 48.7 | 13.4 | 18.4 | 32.6 | 584 | 3034k | 895 |
| Ultra | exhibit | 66.2 | 41.7 | 15.1 | 21.5 | 25.8 | 765 | 5473k | 794 |
| Ultra | sweep | 66.0 | 47.2 | 15.1 | 19.9 | 24.2 | 647 | 4035k | 792 |
| Ultra | low | 65.8 | 42.6 | 15.2 | 20.1 | 32.9 | 712 | 4328k | 790 |
| Ultra | horizon | 67.4 | 44.8 | 14.8 | 18.7 | 34.7 | 591 | 3093k | 808 |
| Ultra | walk | 90.1 | 65.3 | 11.1 | 14.8 | 16.4 | 357 | 1777k | 1082 |

### Before vs After `all_parts()` + MultiMesh `ShaderWarm` (`7b04c8c1`, Forward Walk)

| Metric | Before (`1b6248fc`) | After (`7b04c8c1`) |
|---|---|---|
| High cold-start `first_person_entry_ms` | `1,074.2 ms` | **`37.6 ms`** (bar `<= 100 ms`) |
| Low `first_person_entry_ms` (`--benchmark all`) | `142.5 ms` | **`13.0 ms`** |
| High `first five` max frame | `92.9 ms` | **`32.8 ms`** |
| Medium `all` max frame | `167.7 ms` | **`34.8 ms`** |
| Ultra `all` max frame (`walk` max) | `36.9 ms` (`21.2 ms`) | **`34.7 ms`** (`16.4 ms`) |

*Note:* Every Low, Medium, High (`first five`), and Ultra frame across the `--benchmark all` run finished in `<= 34.8 ms`. One unexplained single-frame spike remained in `High walk` (`172.9 ms` cold start, `294.2 ms` Pass 3); its root cause was not determined.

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
- Reset `ShaderWarm` on every `shadow_level` change in `host.gd:_place_camera` (skipping `--shots`, `--inputdiff`, `--session_check`) so both startup presets and runtime preset changes compile active + alternate shadow modes up front.
- Pre-warm all model LOD `ArrayMesh` slices once per park load via `ParkHost.all_parts()` so first close-up views do not stall on GDExtension array extraction and VBO upload.

## Workarounds

None.

## Tests

- `zig fmt --check src/godot.zig src/godot/` — PASS.
- `zig build godot` — PASS.
- `godot --headless --path godot --check-only --script res://scripts/{shader_warm,benchmark,host}.gd` — PASS.
- `tests/godot_host.sh --skip-build` — PASS: `G2A PASS (1380 cases, exact match)`, `G2B PASS (SDL and Godot checkpoint digests match)`, `FLOW_CHECK PASS`, `M3_CHECK PASS chunks=105 far_trees=1439`, zero errors or leaks. (`--m4-only` verified `M4_BENCH PASS` at `7b04c8c1`.)
- GTX 1660 Ti `--benchmark 2` and `--benchmark all` — PASS (tables above).
- `zig build test` and `flock ~/.cache/dinopark-agents/suite.lock tests/run_all.sh -q` — `1246/1248` pass (`INPUTDIFF 1380/0 unexplained`, `UIDIFF 38 views/diff=0`). The 2 failures (`ui.management.guests.test` expecting `"Energy"` and `staff_parity_test` expecting `"fainted"`) are pre-existing upstream regressions from `f6d33a0d` (`src/ui/management/guests.zig`, outside M4 scope and claimed by `item-142`).
- Independent `--risk graphics` review (`f5fda344-c230-4b94-bca3-2c39e463aa5b`) — **`Verdict: Approve`** at `7b04c8c1` (non-blocking Low note: `_parts_warmed` is reset only on `cleanup()`, not on returning to title within the same session).

## Left

- Matt's `mjapc` Low run (`tools/godot.sh --benchmark 0 -- --nohud`, Rule 5).
- Unrelated upstream `f6d33a0d` test fixes in `src/ui/management/` (owned by `item-142` / `item-157`).
- Non-blocking Low follow-up: reset `_parts_warmed` when leaving/re-entering a park via the title screen in `godot/scripts/shader_warm.gd`.
