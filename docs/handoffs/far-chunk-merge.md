# Merge distant fences and buildings per chunk (0.5.0 Godot host)

Status: done

Matt, 2026-12-19 23:02 UTC: "Yes, merge per chunk at distance." This follows [distance-meshes.md](distance-meshes.md) (item-160, done), which fixed the zoom-out trend. Ranges now come from the camera and vehicles have distance levels. On Medium, the Showcase still rises from 120 m to 180 m (Godot primitives 496k to 546k) as more fences and buildings come into view.

## What 0.3.1 did (tag v0.3.1)

- **Fences** (`scripts/world/park_visuals.gd` around lines 280-440):
  - Each 64 m chunk draws its posts and panels at their distant level, merged into one mesh (`_fence_far`).
  - Blocks of `BLOCK` = 8 cells inside `FENCE_FULL_R` are drawn at full detail as MultiMesh pieces (`_fence_pieces`). The chunk's merged mesh leaves those blocks out.
  - Shadows follow `FENCE_SHADOW_REACH`.
- **Buildings** (`scripts/world/building_draw.gd`, header comment): NEAR / MID / FAR / OUT by `NEAR_R`, shadow reach and 0.9 x render distance.
  - FAR buildings are merged per 128 m block into one mesh with two surfaces. One holds the textured models (texture array `LayerStack`, shader `building_far`). The other holds the vertex-colored parts (`world_far`).
  - A NEAR building is hidden inside its block by a slot bit (`shaders/far_hide.gdshaderinc`) rather than by rebuilding the block.
  - Glass models are not merged.
- **Trees and rocks** were also merged per chunk (`_tree_merged`, `_rock_chunks`).

## Where 0.5.0 is

- The Godot host draws one MultiMesh per (part, surface, shadow tag, style) (`godot/scripts/host.gd` `_draw_models`). Zig picks instances and levels in `src/godot/gpu.zig` `record()` (policy constants in `src/godot/policy.zig`).
- Fences past `FENCE_FULL_R` use level 2: about 64 triangles a piece, 2,934 pieces in view at 260 m. Buildings past the shadow reach use level 2.
- Medium by kind:
  - 120 m: fences 150k, buildings 122k, terrain 81k, water 25k.
  - 260 m: fences 173k, buildings 129k.
- **Merging alone cuts draw calls, not triangles.** To shed triangles, the merged chunk mesh must be simplified as a whole. For example, a straight run of panels and posts becomes one long strip, or a chunk is simplified with meshoptimizer against a projected-error budget (as `tools/standalone/art/scenery_lods.py` does per model). Measure both draws and primitives.

## Suggested approach (to confirm by measuring)

1. **Zig.**
   - Build a per-chunk far mesh for fences, and a per-128 m-block far mesh for buildings, from the instances already placed.
   - Keep it current with a dirty flag on build, move and remove, as 0.3.1 did.
   - Pick the near or merged path in `record()` by camera distance.
2. Simplify the merged fence chunk across pieces, so a run sheds triangles with distance.
3. **Godot host.** Upload the merged meshes as static RenderingServer instances, with the same `building_far` / far-hide idea, or exclude near items in Zig and rebuild a block lazily.
4. **Keep 0.3.1's look.** Check the overview, 180 m and 260 m on Low, Medium and High, and fences beside the camera.

Claims: item-159 (Antigravity@dellpc) holds `godot/`, `src/godot.zig` and `src/godot/`. Coordinate under rule 13 or ask that owner.

## How to measure

- Setup in the cloud: `DINOPARK_CACHE=$HOME/.cache/dinopark tools/setup.sh`. The tool-cache mount is noexec. For the bake, set `LD_LIBRARY_PATH=/root/.local/lib`.
- Views JSON: Showcase camera `[201, 12.46, 121, DIST, -2.983, 0.845]`, fov 50, light_time 0.3, quality 0-3. Overview: `[192, 0, 192, 476, 0, 1.39]`.
- Run `tools/godot.sh --xvfb --mute --no-build --shots DIR --views VIEWS.json`. The SHOT line gives Godot primitives, including the shadow pass.
- For a breakdown by kind, temporarily add `print("KINDS %s %s" % [v.name, host.kind_report().get_string_from_utf8()])` before the SHOT print in `godot/scripts/host.gd` `_shots`. Don't commit it.
- Figures to beat (Medium, dev 1ddf4681): 60 / 120 / 180 / 260 / 768 m = 702k / 496k / 546k / 476k / 475k. Low: 120 m 391k, 260 m 121k.

## Done (Claude@cloud, 2026-12-19)

**Why merging was not the fix.** The Godot host already draws fences as about 19 instanced draws and buildings as about 60, so a per-chunk merged mesh saves no draws, and it holds the same triangles as its pieces. The rise came from each piece's cost staying the same at any distance. On Medium at 180 m, tall posts (471 x 166 triangles, level 2) and tall panels (468 x 124, level 0: the tall panel never had a far level) were 136k of the 180k fence triangles.

**Fix.** `tools/standalone/art/scenery_lods.py` bakes one more level for the four fence pieces, `far2/environment/<piece>`, loaded as level 3 by the Godot host only (`models.zig`, the same slot as the dinosaurs' `far2`):
- posts: `shaft()` keeps the largest part (the shaft) and parts larger than 0.25 m every way (the bottom collar). Collars and bolts go. Error = the largest dropped part's smallest size (a collar's color band shows as long as it is tall): 166 to 34 triangles, 0.20-0.23 m.
- panels: `sheet()` drops the end caps, and of two opposite faces under 0.3 m apart keeps the one facing up or +Z (model shaders are `cull_disabled`, so it stands in for the back). Error = the depth flattened: basic 60 to 20 (0.2 m), tall 124 to 58 (0.19 m).
- `gpu.zig record()` fences: past `FENCE_FULL_R`, `max(2, levelByError(meta, 3, ...))`. With Medium's 1.5 px that switches at about 100 m, Low about 50 m, High 150 m, Ultra 200 m.
- The rest of `scenery.dpz` is byte for byte unchanged (only `far2/environment/` added). Rebake: `LD_LIBRARY_PATH=/root/.local/lib MESHOPT_LIBRARY=<libmeshoptimizer.so> uv run --with numpy python3 tools/standalone/art/scenery_lods.py`.

**Buildings tried, left.** A coarser building level by the same simplifier (attribute-aware, so atlas colors hold) saves only 12% over `far/` at a 0.4 m error, and 63% only at about 1 m, which switches past the render distance. Not worth it.

**Measured** (Godot primitives with the shadow pass; Showcase camera above, 1280x720):

| Preset | 60 m | 120 m | 180 m | 260 m | 768 m | overview |
|---|---|---|---|---|---|---|
| Low before | 267k | 389k | 331k | 124k | 124k | 107k |
| Low after | 227k | 296k | 262k | 117k | 116k | 107k |
| Medium before | 700k | 495k | 543k | 480k | 480k | 491k |
| Medium after | 674k | 403k | 430k | 371k | 371k | 372k |
| High before | 1,136k | 876k | 789k | 583k | 554k | 554k |
| High after | 1,135k | 812k | 680k | 464k | 435k | 436k |

Fences on Medium 120 / 180 / 260 m: 150k / 180k / 173k to 57k / 66k / 64k. Pictures: under 1.1% of pixels change by more than 15 levels, all on fences; crops at 2x show no visible difference (cloud software rendering).

**What still rises on Medium 120 to 180 m** (Zig count, +10k): buildings +13k, people +12k, vehicles +11k, fences +9k, near trees -32k. Each is more pieces coming into view at their distant level, not a missing level.

**Tests.** `tests/run_all.sh -q` ENGINE PASS; `test_release.py` OK; `tests/godot_host.sh --skip-build --m3-only` M3_CHECK report fine, failing only on the cloud's missing ALSA device as before.

## Left

- Real hardware frame times (dellpc High, mjapc Low).
- A first-person look at far fences at eye level (sheets seen edge-on from behind) on a real GPU.
