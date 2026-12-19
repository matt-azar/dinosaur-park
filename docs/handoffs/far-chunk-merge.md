# Merge distant fences and buildings per chunk (0.5.0 Godot host)

Status: open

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

## Left

All of it.
