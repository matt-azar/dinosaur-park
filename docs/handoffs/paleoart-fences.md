# Exhibit fences and sliding gates (codex-22)
Status: done

## Done

- eb19f86 claimed the fence kits, gates, textures and art notes.
- e849b74 recorded the original bank views and inspected both kits. The ordinary gate has a field of torn triangles between the braces. The high gate has interrupted bars. Both have bright yellow paint over the sliding leaves and a darker orange lintel.

- 616ee9f rebuilt the two post and panel sets and both sliding leaves in `park_visuals.gd` and `gates.gd`. Added a painted joinery layer to `tex.gd` and updated the art guide.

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

Compare `flock ~/.cache/dinopark-agents/suite.lock bash "$S/check" before` and the same with `final`. Both ran before rebasing over the other agents’ changes. All GPU captures and measurements used the GPU lock and the NVIDIA card.

One uncapped `--showcase --crowd=1000 --framecost=1000` run on each preset per revision, ms per frame. ParkVisuals stayed at 0.03 ms throughout. The mean differences are small and go in opposite directions, so no claim of a frame rate gain.

| Preset | Mean before → after | Max | Engine | Drawing |
|---|---|---|---|---|
| Low | 7.31 → 7.51 | 22.4 → 27.3 | 2.75 → 2.74 | 0.08 → 0.07 |
| Medium | 8.56 → 8.31 | 36.1 → 23.2 | 3.22 → 3.17 | 0.27 → 0.26 |

`--rendercount --nohud --rckinds=fences,gate` gave the same draw deltas in all six views. Walk counts below sum to 102k → 76k triangles on Low and 200k → 133k on Medium. Distant fences in overview fell from 120k to about 75k on both presets. The sweep drifted by 25k triangles while counting, including 25k assigned to zero near pieces, so its per-kind triangle deltas are unreliable. Medium sweep as a whole went from 1,793k to 1,774k.

| Walk | Low draws | Low triangles | Medium draws | Medium triangles |
|---|---|---|---|---|
| Chunk fittings and foundations | 8 | 16k → 16k | 13 | 25k → 25k |
| Distant | 6 | 70k → 48k | 9 | 99k → 67k |
| Near | 2 | 7k → 4k | 8 | 58k → 26k |
| Gates | 1 | 9k → 8k | 2 | 18k → 15k |

## Choices made

- Target no new draws, no increase in triangles and no new per-frame work. Keep the four parts at two levels, merged distant chunks and one batch per sliding leaf kind. No fal spend.
- Keep the design of the original models and rebuild the broken spans with straight members. Leave selection, inspection, gate calls, movement, health and collision alone.

- Use five stained slats on the ordinary kit, crossed braces on the high kit, and the original braced and barred profiles on sliding leaves. Keep the swinging camp leaf. Both levels use the same rail geometry so the openings stay constant. One extra 128 px grayscale layer in the shared array, no extra shader samples. Narrow the lintels and use the shared hazard decal on the leaves.
- The first washers took the ordinary leaf to 1,348 triangles. Six sides instead of eight brought it back under the old count. The three small bindings on each gate post add 36 triangles in the plain chunk mesh.
- Left `fence_part.gd` unchanged. It handles the inspector and upgrades.
- Queued the interface touches next per Matt’s overnight list.

## Tests

- Original `tools/test/run_all.sh -q -j 4` passed 17/17.

- `godot --headless --path . --import` clean. Revised quick tier passed 17/17 and `tools/test/run_all.sh -j 4 -k 'fencetest|fenceinspect|busfencetest'` passed 3/3. Repeated the quick tier with `NO_BUILD=1` after the final washer adjustment, 17/17.
- Both leaf bounds and single surfaces passed the clearance check. All four final capture runs rendered at 932 × 1005. The red damage tint is distinct from the steel fittings and ochre paint, including on Low. One earlier capture overlapped the runner rebuilding the native library and failed to load it. Repeated successfully with the library present.
- `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` gave byte-identical TICKS lines (habits=2449229189, money=252300, fences=144, high_fences=12).
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 9 min 52 s on 616ee9f.

## Left

- Rendercount logged one resource still in use at exit on both revisions.
- The two fence build pictures and the loading screen still refer to the original assets. The parts in play use the new geometry. No changes to the icon or loading files in this task.
