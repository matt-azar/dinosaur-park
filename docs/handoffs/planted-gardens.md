# Living Paleoart · planted gardens · item-13
Status: done

Codex@dellpc · 2026-12-15

## Done

- `1f77d83` claimed the garden decorations.
- `0a0d983` added a shared offline bake for the three small gardens, refreshed their packed meshes and photographed their build buttons. See [building art](../concepts/building-art.md) for the rebuild from git.

## Measured

Codex@dellpc on the GTX 1660 Ti, Godot 4.7. The three packed meshes grew by 126,696 bytes in total. Each still has one surface. Full mesh triangles and distant triangles are below.

| Garden | Close before | Close after | Far both |
|---|---:|---:|---:|
| Topiary | 4,452 | 6,248 | 1,500 |
| Flower | 5,000 | 7,600 | 1,600 |
| Fountain | 6,000 | 7,300 | 1,498 |

The first showcase instance of each type, isolated with RenderCount by hiding the mesh after settling at local (2, 1.65, 3.1) m, kept one draw each on Low. Medium including shadows kept three for Topiary and two each for Flower and Fountain. Medium triangles there went from 13,356 to 18,744, 10,000 to 15,200 and 12,000 to 14,600 respectively. Whole-scene `--rendercount --nohud --rckinds=buildings,nothing` totals drifted by up to one draw either way. Use the isolated comparisons.

`./play --disable-vsync -- --showcase --cam=90,49,0.3,0.68,16 --framecost=1000 --preset=N` under the GPU and suite locks gave median 4.80 to 3.78 ms on Low and 5.51 to 4.91 ms on Medium. One pair each, ending with 6 to 5 guests on Low and 6 both times on Medium. No speedup inferred.

Sheets and logs on dellpc in `~/.cache/dinopark-agents/shots/item-13/`. Each of `topiary`, `flower_garden` and `garden` has 0 (Low) and 1 (Medium) JPGs with before on the left. `menu.jpg` has before above after. `showcase.jpg` pairs the five standard views in morning and golden light. To repeat, copy the cached `plants13.gd` and `plants13.tscn` to the clone’s ignored `.godot/`, set D to `~/.cache/dinopark-agents`, S to the shots folder and export both. With isolated XDG folders run `timeout 20m flock "$D/gpu.lock" flock "$D/suite.lock" bash "$S/pair.sh" repeat`. Use views 1 and 3 for the beds, 2 and 3 for the dinosaur. Nearby foliage or buildings obscure the first side angle.

## Choices made

- I took the topiary, the remaining C in the exterior audit, with the two small B gardens. The clipped dinosaur had large bare faces and the other two gardens relied on painted flowers below the hedge line.
- Keep the same footprint, material count and distant indices. Budget up to 3,000 extra triangles per close garden and no new draws or per-frame code. The bake uses a local generator seeded by model name. No fal requests, estimated running total about $24.69 of $50.
- The first topiary trial reached 5.8 cm beyond the original depth. Keep the head and tail tips clipped and use quieter greens. Carry the sundial's four arcs into the taller flowers and keep the smaller fountain plantings in rose and cream.
- A read-only subagent checked the renderer, distant mesh and icon paths. I made all edits.

## Tests

- Baseline `tools/test/run_all.sh -q -j 3` passed 17/17. Godot headless import passed before the bake and after `./play --demo --bakeicons --only=topiary,flower_garden,garden`.
- Local `check13.tscn` checked all three against the original models. The original positions, UVs and indices match exactly, as do the distant indices and errors. Added vertices have finite positions, normalized normals and fit within the plot. No new degenerate triangles.
- Before and after, `godot --headless --path . --fixed-fps 60 -- --showcase --ticks=600` gave identical TICKS lines, including gardens=19.
- After import, `tools/test/run_all.sh -q -j 3` passed 17/17. `tools/test/run_all.sh -j 3 -k "scenerytest|icontest|interiortest"` passed 3/3.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 3 s.

## Left

- The audit text in `docs/art-direction.md` belongs to the open bugs claim. When folding this handoff, update entry 7 for the Topiary, Flower and Fountain Gardens.
