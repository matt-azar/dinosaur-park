# Exhibit fences and sliding gates (codex-22)
Status: open

## Done

- eb19f86 claimed the fence kits, gates, textures and art notes.
- e849b74 recorded the original bank views and inspected both kits. The ordinary gate has a field of torn triangles between the braces. The high gate has interrupted bars. Both have bright yellow paint over the sliding leaves and a darker orange lintel.

- Rebuilt the two post and panel sets and both sliding leaves in `park_visuals.gd` and `gates.gd`. Added a painted joinery layer to `tex.gd` and updated the art guide.

## Measured

Codex on dellpc, GTX 1660 Ti. Use the isolated Codex XDG folders from assignments and set `S=~/.cache/dinopark-agents/shots/codex-22`. Run `bash "$S/run" before`, then repeat with `beforepath` for the dry version. The capture scene places twelve sections across the flylook pond in memory. Frames 0–5 show ordinary fence, 6–11 high security. Each set shows two sides, closed gates, strategy view, 75% damage and 53% open gates. The water crossing is a visual stress test. Players place hand gates on land.

Use `final` and `finalpath` on the revision with the new meshes. Also run `bash "$S/store" before` and `bash "$S/store" final` on the respective revisions for the five Medium showcase views in morning and evening light. `bash "$S/sheets" final` pairs each original on the left with the revision on the right. The numbered sheets use preset 0 for Low and 1 for Medium, then 0 for ordinary or 6 for high.

Triangle counts from the eight MultiMeshes and the gate clearance check (`godot --headless --path . "$S/clearance.tscn" -- --demo`). Each post and panel row counts one of each, excluding the chunk's concrete, wires and hazard bands.

| Part | Ordinary before → after | High before → after |
|---|---|---|
| Near post and panel | 2,860 → 1,176 | 2,432 → 1,200 |
| Distant post and panel | 288 → 156 | 268 → 180 |
| Sliding leaf | 1,198 → 1,188 | 1,496 → 1,272 |

Each sliding mesh has one surface and spans 1.96 m at the original drawn height. The old high leaf was 227 mm deep with 170 mm between layers. Both replacements measure 168 mm including bolt heads, leaving 2 mm free when stacked.

## Choices made

- Target no new draws, no increase in triangles and no new per-frame work. Keep the four parts at two levels, merged distant chunks and one batch per sliding leaf kind. No fal spend.
- Keep the design of the original models and rebuild the broken spans with straight members. Leave selection, inspection, gate calls, movement, health and collision alone.

- Use five stained slats on the ordinary kit, crossed braces on the high kit, and the original braced and barred profiles on sliding leaves. Keep the swinging camp leaf. Both levels use the same rail geometry so the openings stay constant. One extra 128 px grayscale layer in the shared array, no extra shader samples. Narrow the lintels and use the shared hazard decal on the leaves.
- The first washers took the ordinary leaf to 1,348 triangles. Six sides instead of eight brought it back under the old count. The three small bindings on each gate post add 36 triangles in the plain chunk mesh.
- Left `fence_part.gd` unchanged. It handles the inspector and upgrades.

## Tests

- Original `tools/test/run_all.sh -q -j 4` passed 17/17.

- `godot --headless --path . --import` clean. Revised quick tier passed 17/17 and `tools/test/run_all.sh -j 4 -k 'fencetest|fenceinspect|busfencetest'` passed 3/3. Repeated the quick tier with `NO_BUILD=1` after the final washer adjustment, 17/17.
- Both leaf bounds and single surfaces passed the clearance check. All four final capture runs rendered at 932 × 1005. The red damage tint is distinct from the steel fittings and ochre paint, including on Low. One earlier capture overlapped the runner rebuilding the native library and failed to load it. Repeated successfully with the library present.

## Left

- Finish the measured comparison and locked full suite.
- The two fence build pictures and the loading screen still refer to the original assets. The parts in play use the new geometry. No changes to the icon or loading files in this task.
