# Godot feed follow-ups after item-212

Status: done

Claude@cloud-feedfollow, December 21, 2026. Item-214. Matt said "yes" (20:41 UTC) to the two items after [item-212](item-212.md): terrain chunk visibility on Huge, and the overlay mesh rebuild. One source for three duplicated rules came with them.

## Done

- **Terrain chunks.** `src/godot/terrain_vis.zig` (new, std only) keeps each ground cover chunk's box and last visibility and returns only the chunks that changed (`cover_vis_boxes`, `cover_vis`). `host.gd` `_update_terrain` sets ground and water visibility only when the title, the park or the chunk list changes, and the shader settings only when one changes. The water and grass clock is still set every frame.
- **Rule for other scripts:** the host no longer shows every chunk again each frame. A script that hides or shows chunks itself must set `terrain_vis_mode = -1` and `cover_boxes_dirty = true` when done, as `shader_warm.gd` and `gpu_cost.gd` now do.
- **One source.** `policy.zig` holds the only copy of the view range (`VIEW_M`), the clutter reach (`CLUTTER_DIST`) and the night curve (`nightAt`). `host.camera()` sends the first two in lanes 70 and 71 (72 floats now). Night was already in lanes 67 and 68.
- **Night curve: Zig's wins, and nothing on screen changes.** The script's copy was a fallback for a camera array shorter than 68 floats, and the array has always been longer. It never ran, so there was no visible mismatch to fix.

## Tried and taken out: the overlay rebuild

Skipping the rebuild when nothing changed almost never applies: the minimap's view wedge and animal dots move every frame, so the HUD's vertices differ every frame. Cutting the HUD into meshes of 1,536 vertices and building only the changed ones gave 0.23 to 0.19 ms on the Showcase, but 0.32 to 0.37 ms on Huge, where dots fill most pieces. Pieces of 768 to 6,144 vertices were no better on Huge. It was not worth the code, so the overlay path is as before. What would help is drawing the minimap's moving marks apart from the rest of the HUD (its own vertex range and mesh), so the rest can be skipped. The most that can save is about 0.2 ms a frame.

## Measured

`0.5.0-dev`, cloud VM (llvmpipe), Low, 320x180, median of 80 frames, each build run twice, alternating:

| `_update_terrain` | Before | After |
| --- | --- | --- |
| Huge (frozen bench park) | 0.42-0.45 ms | 0.02-0.03 ms |
| Showcase | 0.09 ms | 0.04 ms |

`tools/bench/compare.sh --xvfb --parks medium,huge --quality low --size 320x180 --shot 2 --warm 2 e04288c 0d06e648`: whole frames are within noise (medium +0.3%, huge -2.5%), same end state in every run. Software rendering takes 125-184 ms a frame there, so a 0.4 ms saving cannot show. The huge figure is also flattered: the last old-build run overlapped the start of a test run. That comparison ran on `0d06e648`, which still had the overlay pieces. The terrain part is the same in the final commit. Not measured on `dellpc` or `mjapc`.

Look: 27 `--shots --hud` views before and after (Showcase in all four presets, dawn, dusk and night, and the Huge reserve on Medium and High) are pixel-identical.

## Tests

- `zig build test`, `tests/run_all.sh -q` (ENGINE PASS): on the version with the overlay pieces. After taking them out: `zig test src/godot/terrain_vis.zig`, `zig build test-core`, `zig build godot`.
- `tests/godot_host.sh --skip-build --m3-only` and `--flow-only`: both checks PASS. The scripts still print FAIL for the container's missing ALSA device only.
- Independent Claude review of `0d06e648`: no real bugs. Its points on the camera length check and a stale comment are fixed. One is left: after a shader warm-up in play, all cover chunks stay submitted for one extra frame, which the ground shader hides.

## Left

- Optional: the minimap's own mesh (above).
- Timing on Matt's machines.
