# 0.5.0 M4: 0.3.1 graphics presets, far zoom fixed ranges, shader warm-up and benchmark route

Status: open

Work item: `item-158` (`Antigravity@dellpc`). Implements M4 of [godot-return.md](godot-return.md) on `dev` following M3 (`item-156`, closed at `03135d69`).

## Scope

- Map all 10 knobs of `Low (0)`, `Medium (1)`, `High (2)`, and `Ultra (3)` to exact `0ac406c5:scripts/settings.gd` values (including `Low shadows = 0`, `Low render_scale = 0.75`, `clutter` distance `[0, 45, 70, 100] m` & density `[0, 1.5, 2.6, 4.0]`, `effects = 0` disabling cloud shadow/overlays, `lod_pixels = [3.0, 1.5, 1.0, 0.75]`, and `--preset 0..3`).
- Keep 0.4.0's far zoom (`500 m`) with fixed ranges: horizontal ground-focus distance drives `VIEW_M` island visibility while 3D camera-eye distance drives `lod_pixels`, `NEAR_R`, `tree_lod_dist`, `clutter_distance`, and shadows.
- Add `godot/scripts/shader_warm.gd` (`Tex.warm_up()` + 2-frame `SHADOW_ORTHOGONAL` / `SHADOW_PARALLEL_*` pre-compile under the loading screen) so first-person walk-mode entry stall is `<= 100 ms`.
- Port 0.3.1's 6-shot `benchmark.gd` (`overview`, `exhibit`, `sweep`, `low`, `horizon`, `walk`, 12 s/shot after 4 s warm-up, `DAY_TIME = 0.3`, vsync off, plus `--benchmark-quick` for `tests/godot_host.sh --m4-only`).
- Run `tools/godot.sh --benchmark=all` on `dellpc` **NVIDIA GeForce GTX 1660 Ti** (`1280×720`, confirm High `walk >= 60 fps` & walk entry stall `<= 100 ms`).
- Document the `mjapc` Low benchmark command (`tools/godot.sh --benchmark=0`) for Matt (Rule 5).

## Done

- `4db1f3f1` Claimed `item-158` and opened this handoff.
- M4.2 (this commit): exact 10-knob 0.3.1 presets (`SHADOWS = [0, 1, 2, 3]`, `CLUTTER_DIST = [0.0, 45.0, 70.0, 100.0]`, `CLUTTER_DENSITY = [0.0, 1.5, 2.6, 4.0]`), `cover_chunks` AABB distance culling + Low `clutter == 0` hide + `zig_ground.gdshader` `clutter_dist`/`clutter_share` blade collapse, `--preset 0..3` alias, and far-zoom horizontal `focus_dist` `VIEW_M` visibility with 3D `eye` LOD/shadow/billboard distances. Verified `zig fmt --check`, `zig build godot`, `host.gd --check-only`, and `tests/godot_host.sh --skip-build --m3-only` (`M3_CHECK PASS`, zero errors/leaks).

## Measured

(Pending M4 benchmark run.)

## Choices made

- Kept `item-142` and `item-157` paths strictly untouched.
- `mjapc` runs are reserved for Matt (Rule 5).

## Workarounds

None.

## Tests

- M4.3 (this commit): added `godot/scripts/shader_warm.gd` (pre-compiles orbit `SHADOW_PARALLEL_*` and walk `SHADOW_ORTHOGONAL` variants + `cover`/`water`/`far_tree`/`world_overlay` visibility during the park's first two frames, calling `Tex.warm_up()`), wired into `host.gd`. Verified `--check-only` and `tests/godot_host.sh --skip-build --flow-only` (`FLOW_CHECK PASS`, zero errors/leaks).

## Left

1. Implement 10-knob 0.3.1 preset mapping, clutter chunk culling + blade collapse, `--preset 0..3`, and far-zoom horizontal `VIEW_M` visibility (commit & push).
2. Add `godot/scripts/shader_warm.gd` and wire into loading screen (commit & push).
3. Port `godot/scripts/benchmark.gd` + `ParkHost.benchmark_places()` / `benchmark_aim()` + `--benchmark-quick` / `--m4-only` (commit & push).
4. Run full `tools/godot.sh --benchmark=all` + far-zoom `500 m` check on GTX 1660 Ti, record results, run full suite, obtain independent `--risk graphics` review, and close `item-158`.
