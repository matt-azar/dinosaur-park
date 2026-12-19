# 0.5.0 M3: 0.3.1 look across all material families and 0.3.1 drawing policy

Status: open

Work item: `item-156` (`Antigravity@dellpc`). Implements M3 of [godot-return.md](godot-return.md) on `dev` using the frozen 0.3.1 reference on `origin/shipping/godot` (`0ac406c5`).

## Scope

- Port 0.3.1's look across all material families:
  - Ground, water, and sky (including side-by-side `--ground 040` Living Paleoart vs `--ground 031` `Tex.ground()` comparison)
  - Rigid scenery, buildings, fences, roads, and bridges (`Tex.surface()`, `world_surface.gdshaderinc`, bridge/open-sea winding fix)
  - Foliage and far-tree billboards (`forest_views.png`, `forest_normals.jpg`, `zig_tree_far.gdshader`, `zig_model_cutout.gdshader`)
  - Skinned creatures and people (`Tex.scales()`, fixed fill-light dot product, `person_surface.gdshaderinc` lighting)
  - Effects, rain, litter, tracks, dust, and local lamps (`1 SpotLight3D + 7 OmniLight3D`)
  - Interiors (`park_hq`, `restaurant`) and the HQ office CRT screen
- Move the Godot host's drawing policy to 0.3.1's fixed `VIEW_M`, shadow extents/splits/atlas, `tree_lod_dist`, `BuildingDraw` NEAR/MID/FAR tiers, `FENCE_FULL_R`/`FENCE_SHADOW_REACH`, and `lod_pixels` screen-error LODs.
- Fix `OUTPUT_IS_SRGB` color-space double-darkening probed in Godot 4.7 GL Compatibility.

## Done

(In progress.)

## Measured

(Pending M3 captures and GTX 1660 Ti benchmarks.)

## Choices made

- Kept `item-142` and `item-153` paths strictly untouched. Only `godot/`, `src/godot.zig`, `src/godot/`, `tools/godot.sh`, and `tests/godot_host.sh` are claimed.
- `OUTPUT_IS_SRGB` in Godot 4.7 GL Compatibility returned `true` under both `glow_enabled = true` and `false` with `TONE_MAPPER_FILMIC`; shaders use `to_output(c) = OUTPUT_IS_SRGB ? c : srgb_to_lin(c)` to match 0.3.1 and prevent double-darkening.
- Normalize `mesh.zig` CCW triangles to Godot CW winding in `src/godot/gpu.zig:uploadStatic()` for terrain and water ranges so bridge plank decks and open-sea rim strips are not back-face culled.

## Workarounds

None.

## Tests

(Pending.)

## Left

1. Implement bridge winding fix, 64 m spatial chunking, `src/godot/policy.zig`, far-tree buffers, lights, room/office hooks, and `kind_report()`.
2. Port `godot/scripts/tex.gd` and update all `godot/shaders/*` (including `zig_model_cutout.gdshader` and `zig_tree_far.gdshader`).
3. Wire `godot/scripts/host.gd`, `godot/scripts/host_checks.gd`, `tools/godot.sh`, and `tests/godot_host.sh`.
4. Run G2a, G2b, flow check, and M3 check; push working stage.
5. Capture all Gate G3 views + `--ground 040`/`031` side-by-sides + `--rendercount` comparisons against 0.3.1; tune triangles to <= +10%.
6. Benchmark GTX 1660 Ti (Low/Medium/High/Ultra), run full suite, obtain independent `--risk graphics` review, and present Gate G3 artifact to Matt.
