# Service exteriors · item-27
Status: done

Codex@dellpc · 2026-12-15

## Done

- `ed66d43` claimed item-27.
- `e840af4` baked a slatted bench, transfer diagram, post shoes and rear braces into the Bus Stop. Fitted the Storm Shelter with louvers, canopy brackets and door hardware. Added roof seams, vents, a sash and a broom rail to the Cleaning Hut. Refreshed all three build pictures. See [building art](../concepts/building-art.md#service-exteriors) for the source and rebuild.

## Measured

Godot 4.7, GTX 1660 Ti on dellpc. The budget was zero extra draws, distant triangles and per-frame logic. Each mesh still has one surface.

| Building | Close triangles before → after | Distant, both | Packed bytes before → after |
|---|---:|---:|---:|
| Bus Stop | 3,284 → 3,974 | 1,100 | 127,715 → 130,174 |
| Storm Shelter | 5,400 → 5,864 | 1,800 | 198,187 → 203,509 |
| Cleaning Hut | 4,500 → 4,870 | 1,480 | 171,307 → 167,339 |

Removing each building with RenderCount kept the same draw counts at all four angles. The Low front view took one draw each. Medium with shadows took three each from the front corner. In the showcase walk, `--rendercount --nohud --rckinds=buildings,nothing` gave 10 building draws on Low (32,256 → 32,720 triangles) and 45 on Medium (209,754 → 211,422). Some shots drifted during subtraction, so use the mesh table for exact geometry.

One `./play --disable-vsync -- --showcase --cam=90,49,0.3,0.68,16 --framecost=1000 --preset=N` pair per preset gave median frame times of 4.14 → 3.80 ms on Low and 6.13 → 4.79 ms on Medium. No speedup inferred. The GPU runs used isolated user folders and the GPU lock.

## Choices made

- Codex@dellpc used the packed shells and their own textures. No fal spend. The route diagram is a fixed illustration without lettering. All fittings stay within the old bounds. No change to paths, doors, occupancy or simulation code.
- The welcome panel and a tree obscured the first captures. The local comparison scene hides the panel and shows each assembled mesh in turn at the Bus Stop in `--buildings`. This keeps the sun and backdrop fixed. Compare the 1.65 m approach, corner, rear and overhead views, old above new, in `~/.cache/dinopark-agents/shots/item-27/{bus_stop,shelter,cleaning_hut}{0,1}.jpg` (0 Low, 1 Medium). See `icons.jpg` for the build menu.

## Tests

- Two bakes from the original resources produced identical SHA-256 hashes. The local `check27.tscn` verified the original positions, UVs, index prefixes, distant indices and error thresholds, finite new positions, unit normals and nondegenerate faces. The bake rejects a changed bounding box.
- Clean headless imports and `BAKEICONS 3 made`.
- `tools/test/run_all.sh -j 3 -k 'scenerytest|interiortest|icontest'` passed 3/3. One capture launch coincided with the test runner rebuilding the native library and failed to load it. Reimported and reran both presets successfully.
- To rerun the close views, copy the local `service27.gd` and `service27.tscn` pair from the shots directory into `.godot/`, set `OUT` to an existing folder, and run `./play --disable-vsync --fixed-fps 60 res://.godot/service27.tscn -- --buildings --nohud --frames=510 --speed=0 --preset=N` with the same isolation.
- Quick tier passed 18/18 before and after. The full `TICKS 600` lines matched for `--showcase --ticks=600` at 60 fixed fps. See `art.jpg` for five Medium views at opening and golden hour.

- At `e840af4`, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 125/126 in 9 min 36 s. Only `busfencetest` failed. Its 914-byte failure line matches the original item-17 baseline byte for byte (compare `item-27/vehicle-line` and `item-17/source-line` under the shots directory).

## Left

- The existing ranger jeep check reported 39 crossings of a fence or closed gate during treatment. Vehicle work belongs to item-26. No exterior work remains.
