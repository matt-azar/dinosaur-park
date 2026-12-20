# 0.5.0 M3: 0.3.1 look across all material families and 0.3.1 drawing policy

Status: done (independently approved at `b82cc5356f0a56883bf1dbe3666dd143558d3cbb`; `--ground 040` default, `--ground 031` switchable via CLI/env for Matt's eye check)

Work item: `item-156` (`Antigravity@dellpc`). Implements M3 of [godot-return.md](godot-return.md) on `dev` using the frozen 0.3.1 reference on `origin/shipping/godot` (`0ac406c5`).

## Done

- `29d5dc56` Claimed `item-156` and opened this handoff.
- `6a68cb6d` Ported M3 material look and 0.3.1 drawing policy:
  - Fixed `OUTPUT_IS_SRGB` double-darkening via `to_output()` across `common.gdshaderinc`, `zig_ground.gdshader`, `zig_water.gdshader`, `zig_model.gdshaderinc`, `zig_glass.gdshader`, and `zig_world_overlay.gdshader`.
  - Normalized `mesh.zig` CCW triangles to Godot CW winding in `src/godot/gpu.zig:uploadStatic()` for terrain and water ranges so bridge plank tops and ocean rims render correctly.
  - Partitioned static terrain/cover/water into `64 m × 64 m` spatial chunks (`unbounded = 1` for spans `> 96 m`).
  - Ported `godot/scripts/tex.gd`: `surface()` (`128×128×18`), `scales()` (`256×256`), `scales_normal()` (`256×256`), `water_normal()` (`256×256`), `ground()` (`512×512×7`), and `clouds()`.
  - Split `zig_model.gdshader` (strictly opaque early-Z) and `zig_model_cutout.gdshader` (alpha-tested browsing, `tree_alpha`, `look.w` fade, `kind == 7` cab cutout).
  - Added `zig_tree_far.gdshader` reading `forest_views.png`, `forest_normals.jpg`, and 2-texel `RGBAF` `far_tree_data()` (`0..10` atlas order).
  - Ported `world_surface.gdshaderinc` (joinery `16.52..17.48` -> layer `17`, indoor tile grout/reed weave, glass sky streaks, interior `sqrt(hemi)` ambient), creature `scale_tex`/`scale_normal` + fixed positive `+dot` fill light, person lighting (`ROUGHNESS = 0.82`, `SPECULAR = 0.25`), water `NORMAL` assignment & pale aqua glint, and `pasture_at()` grass polarity fix.
  - Added `src/godot/policy.zig` (0.3.1 `VIEW_M`, shadows, `BuildingDraw` tiers, `FENCE_FULL_R`/`FENCE_SHADOW_REACH`, `lod_pixels`, `far_trees`, and `KindCounters`).
  - Wired `1 SpotLight3D + 7 OmniLight3D`, `enter_room()`, `kind_report()`, `--ground 040|031`, `--rendercount`, `--reserve`, and `--m3-check`.
- Follow-up visual & capture fixes (current working commit):
  - Routed `openSea` (`color.a == -3.0`) inside `[0..cover_start]` to water `layer = 2` (`unbounded = 1`) in `src/godot/gpu.zig:buildTerrainChunks()`, removing the red horizon rim.
  - Cleared `scene.capture = null` in `ParkHost.enterRoom()` (`src/godot.zig`) and `host.gd:_shots()` so `park_hq`, `restaurant`, and the HQ office CRT render inside their rooms.
  - Added `SubViewportContainer` + `SubViewport` (`fixed_vp`, `own_world_3d = true`) under `--fixed_size` and bound `scenario = cam.get_world_3d().scenario` after `scene_root.add_child(cam)` so captures stay strictly `1280×720` under Hyprland tiling (`PNG_CHECK total=24 bad=0`).
  - Updated `_report_benchmark()` to report `_viewport().get_visible_rect().size`.

## Measured

### Count-by-kind (`--rendercount` on Showcase, `NVIDIA GeForce GTX 1660 Ti`)

`chunks=105 far_trees=819 zig_draws=131 zig_tris=617,922 instances=1,794 godot_draws=197 primitives=644,147`

| Kind | Draws | Instances | Triangles |
| --- | ---: | ---: | ---: |
| `terrain` | 1 | 1 | 80,897 |
| `cover` | 1 | 1 | 192 |
| `water` | 1 | 1 | 25,232 |
| `building` | 61 | 213 | 137,804 |
| `fence` | 14 | 1,767 | 165,132 |
| `tree_near` | 11 | 274 | 24,470 |
| `tree_far` | 1 | 819 | 1,638 |
| `scenery` | 5 | 11 | 392 |
| `creature` | 11 | 23 | 80,612 |
| `person` | 16 | 253 | 63,794 |
| `vehicle` | 9 | 16 | 35,846 |
| `glass` | 3 | 225 | 808 |
| `shadow_only` | 1 | 1 | 400 |
| **totals** | **135** | **3,605** | **617,217** |

Note: `kind_report` sums per-surface instances/triangles across multi-surface models (and includes `terrain`/`cover`/`water`/`tree_far`), while `host.stats()` counts unique `instances_out` placements and `Batch.submitted_triangles` + static triangles. `road_bridge` draws inside static terrain (`-11`/`-12`), and `interior`/`office` draw inside rooms (`interior-park-hq`: 20 draws / 74,154 primitives; `interior-restaurant`: 14 draws / 63,470 primitives; `office-crt`: 18 draws / 52,300 primitives).

### Matched-view triangles vs 0.3.1 Medium (`1280×720`)

Baseline 0.3.1 figures from [godot-render-comparison.md](godot-render-comparison.md).

| View | 0.3.1 Medium | 0.5.0 M3 Medium | Delta vs 0.3.1 |
| --- | --- | --- | --- |
| Overview (`120 m`) | 226 draws / 0.91M | 263 draws / 762,529 | **-16.2%** |
| Street | 380 draws / 1.67M | 436 draws / 1,281,960 | **-23.2%** |

All matched views are well below the Gate G3 ceiling (`<= +10%`).

### Real-GPU performance (`dellpc`, `NVIDIA GeForce GTX 1660 Ti`, `1280×720`)

OpenGL 3.3.0 NVIDIA 620.85.02 Compatibility, `--benchmark 4 --warmup 2`, zero errors/leaks:

| View | Preset | Avg FPS | 1% Low FPS | Longest (ms) | Godot Draws | Primitives |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `street` | Low (`0`) | **124.2** | 80.2 | 13.1 | 204 | 426,567 |
| `street` | Medium (`1`) | **94.9** | 66.5 | 15.8 | 426 | 1,288,789 |
| `street` | **High (`2`)** | **81.9** | 56.5 | 18.9 | 506 | 2,143,155 |
| `street` | Ultra (`3`) | **73.6** | 52.5 | 20.0 | 696 | 5,105,654 |
| `overview` | **High (`2`)** | **81.6** | 56.5 | 18.3 | 390 | 1,256,588 |
| `fp_street` | **High (`2`)** | **91.1** | 50.8 | 25.9 | 438 | 1,911,420 |

### Ground comparison (`--ground 040` vs `--ground 031`)

- Default remains `--ground 040` (Living Paleoart procedural ground) with `--ground 031` (`Tex.ground()` layers) selectable via CLI/env for side-by-side comparison.
- Verified distinct visual output in `ground-closeup-040.png` vs `ground-closeup-031.png` under identical lighting: `040` has sharper clumped grass blades and richer dirt/rock transitions; `031` uses softer tiled texture layers.

### Captures verified (`1280×720`, `PNG_CHECK total=24 bad=0`)

- Showcase `tests/fixtures/parity.json` (7 views): `parity-avenue-040`, `parity-lagoon`, `parity-waterline-040`, `parity-woodland`, `parity-canopy`, `parity-gates`, `parity-sunset`.
- Lighting sweep: `overview-high-morning` (`0.08`), `overview-high-noon-040` (`0.33`), `overview-high-evening` (`0.92`).
- Ground side-by-sides: `ground-closeup-{040,031}`, `parity-avenue-{040,031}`, `parity-waterline-{040,031}`, `overview-high-noon-{040,031}`, `street-high-noon-{040,031}`.
- Interiors & CRT: `interior-park-hq`, `interior-restaurant`, `office-crt`.
- Stocked reserve (`tests/fixtures/paritydiff/parks/reserve.save`): `reserve-day` (`0.30`), `reserve-deep-night` (`1.25`).

## Choices made

- Kept `item-142` and `item-157` paths strictly untouched.
- Used `OUTPUT_IS_SRGB ? c : srgb_to_lin(c)` to match 0.3.1 in Godot 4.7 GL Compatibility.
- Used `SubViewport` with `own_world_3d = true` and `scenario = cam.get_world_3d().scenario` for `--fixed_size` captures because Hyprland tiles normal windows and `vp.world_3d.scenario` diverges from `cam.get_world_3d().scenario` when assigning `World3D.new()`.
- Left `--ground 040` as default and `--ground 031` selectable via CLI/env so Matt can compare both freely.

## Workarounds

None.

## Tests

- `godot --headless --path godot --check-only --script res://scripts/{tex,host,host_checks}.gd` — PASS (exit 0).
- `zig fmt --check src/godot.zig src/godot/*.zig` — PASS.
- `zig build godot` — PASS.
- `zig build test-core` — PASS.
- `zig build test` — PASS (`INPUTDIFF 1380 cases, 0 unexplained`, `UIDIFF 38 views: diff=0`).
- `tools/web.sh build` — PASS (`WEB_BUILD_OK`).
- `tests/godot_host.sh` (G2a, G2b, flow, M3) — PASS (`G2A PASS 1380`, `G2B PASS check=65b037a4… window=86918e04…`, `FLOW_CHECK PASS 75344768…`, `M3_CHECK PASS chunks=105 far_trees=1439`).
- `tests/run_all.sh -q` — PASS (`ENGINE PASS`).
- `./play --check` — PASS (`offscreen 800x450 tick=90241`).

## Left

None for M3. Follow-ups carried forward:
- Optional deep-night moonlight brightness tuning in M4 if Matt wants brighter silhouettes on `m3-reserve-deep-night.png`.
- Non-blocking shader cleanups (`zig_tree_far.gdshader` unused lighting uniforms, `Tex._cache` teardown helper).

## Follow-up 2026-12-19: low-sun light (Matt: mornings and evenings worse than 0.3.1)

- Models were lit from the side away from the sun. Model triangles are counter-clockwise and Godot's front faces are clockwise, so every outside face was a back face and `cull_disabled` turned its normal inward (shown by painting `FRONT_FACING`: all opaque models were back faces). Only trees and kind 6 undid it in the shader. `partIndices` in `src/godot.zig` now swaps two corners of each triangle. Buildings, fences, the balloon, vehicles, people and dinosaurs now take the sun on their sunlit side.
- The water's mirrored sky was unlit emission, so at low sun the water stayed bright and cool and the sun's glint had little contrast. `zig_water.gdshader` mixes the sky into the albedo and lights it with the body, as 0.3.1's `water.gdshader` did. Waves, reflected banks and foam are kept.
- Checked with matched 1280x720 shots of the showcase from 0.3.1 and 0.5.0 under xvfb (morning 0.08, evening 0.92, sunset 0.84, noon 0.30). Tests: `zig fmt --check src/godot.zig`, `zig build godot`, `tests/run_all.sh -q` (ENGINE PASS). Not measured on a real GPU.
- Not changed: tree crowns still look a little darker on their sunlit side than in 0.3.1.

## Follow-up 2026-12-20: shadows flickered (Matt: "Shadows constantly flicker")
- Cause: the sun's direction changed every frame (0.00625° a frame at speed 1, 480 s day). At each new angle the shadow map's texels fall differently on the ground, so the stair-step pixels of every static shadow edge (roofs, fences, towers, canopies) reshuffled each frame. 0.3.1 turned its sun every frame as well. Sun fixed and nothing moving changes 0 pixels, so depth-range refits and acne are not involved.
- Fix (`host.gd` `_shadow_dir`): the light holds its direction and steps to the true one once it is `SUN_STEP_DEG` (0.5°) off, about every 1.3 s at speed 1, or at once while the camera moves more than 0.25 m or turns more than 0.75° in a frame. The sky's sun disc and the far trees keep the true direction.
- Measured (llvmpipe, Showcase, Medium, 1280x720, camera `193,3.2266,83,35.96,-3.12,0.35`, consecutive frames, share of pixels changing by more than 8): before 1.32% a frame, sun fixed 0.82%, after 0.72% over 100 frames with no visible step frame. Heat maps and crops: project files `agent-shots/2026-12-20-shadow-flicker/` (`before-after.png`). Not yet seen on a real GPU, and the walking view (orthogonal shadow) was not measured. A slow pan with the sun still showed some staircase change in the software renderer (not measured).
- Superseded the same day (Matt: "Shadows seem to jump across the ground instead of moving smoothly"): the light no longer holds and steps. It turns every frame about the axis through the looked-at ground, which keeps Godot's texel grid in place there. See [smooth-shadows](smooth-shadows.md) (item-202).
