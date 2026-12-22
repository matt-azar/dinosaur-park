# Terrain tools keep the frame rate

Status: open

Claude@cloud-terrain, December 20, 2026. Matt (thread "Fix the frame rate drop when shaping terrain"): holding raise, lower, flatten and the other terrain tools took the Godot 0.5.0 frontend from 45 fps to under 1.

## Cause

- A held brush stamps every 80 ms (`Scene.holdBrush`, `stamp_delay`). Each stamp is a map edit, `Draft.install` bumps `graph_version`, and `Scene.draw` then runs `Scene.load`: the whole park's static scene again (scenery placements, every terrain tile, fences, open sea, the meadow cover, the lakes, `uploadStatic`, `uploadMap`). Every other map edit (paths, fences, buildings, trees, wild tree growth) does the same.
- The Godot host then freed and rebuilt all 105 ground, cover and water `ArrayMesh`es and sent all 200k triangles to the GPU again (`host.gd` `_take_terrain`).
- `./play` built the host library in Debug (`zig build godot` with no `-Doptimize`), so all of that Zig work ran several times slower than in the shipped packages (`tools/godot-native.sh` builds ReleaseFast).

## Done

- `src/godot/gpu.zig` `buildTerrainChunks`: chunks keep a `rev`. The triangles are bucketed in two passes and compared in place with the old chunk of the same key and size; only a chunk that differs is copied and gets a new `rev`. The whole-scene copy (`frame.terrain`) and the unused `terrain_vec3` / `terrain_colors` host calls are gone; winding is fixed per triangle while sorting.
- `src/godot.zig` `terrain_chunk_info` returns `[layer, count, unbounded, cx, cz, rev]` (small edit beside item-172's claim on that file).
- `godot/scripts/host.gd` `_take_terrain` keeps each chunk node by `(layer, unbounded, cx, cz)` and rebuilds only those whose `rev` changed; gone chunks are freed.
- `tools/godot.sh` builds the host library ReleaseFast (`DINOPARK_OPTIMIZE=Debug` or `ReleaseSafe` for a checked build), and repacks `models.dp` into a new file then swaps it (the pack writer refuses an existing file, so a pull that touched `assets/` made `./play` fail with `PathAlreadyExists`).
- The first `PARK` line (item-172's console) also names the cost of each stage of the static rebuild: `stages_ms=(models land cover upload map)`. Later rebuilds are summed in its `[rebuild]` lines.
- Test hooks: `host.sculpt_bench(i)` (raise for even `i`, lower for odd, 4 x 4 cells under the map focus), `--sculpt_bench` with `--benchmark SECONDS` stamps every 80 ms and prints `SCULPT submit ms=` and `TERRAIN chunks= rebuilt= ms=`; a `"sculpt": N` field in a `--views` shot raises the ground N stamps before the picture.

## Measured

Cloud container, llvmpipe, Showcase, Medium, one stamp:

| | Zig `Scene.load` | Godot `_take_terrain` | edit submit |
|---|---|---|---|
| before, Debug (what `./play` ran) | 205-235 ms (upload 128-146) | 64-70 ms, 105 chunks | 20 ms |
| after, ReleaseFast | 30-34 ms (models 0.7, land 5-6, cover 9-10, upload 11-13, map 3.5) | 2.4-3 ms, 3 chunks | 5-8 ms |

Not measured on `mjapc` or `dellpc`.

## Choices made

- Compare chunk bytes rather than carry a dirty rectangle from the edit: no sim change, and any static change (paths, fences, trees) benefits the same way.
- ReleaseFast for `./play`, like the packages. `ReleaseSafe` ran `models.rebuild` at 15 ms against 0.7 (not investigated).

## Tests

- `tests/godot_host.sh --m3-only`: `M3_CHECK PASS chunks=105`.
- `tools/godot.sh --xvfb --mute --showcase --no-build --benchmark 6 --warmup 1 -- --sculpt_bench`
- `tests/run_all.sh -q`: 1274 of 1275 Zig tests pass; `ui_diff_test` fails on the finances, notices, manager and building inspector windows (48 differences), code this change does not touch.

## Left

- The rest of a stamp is still whole-map: the meadow cover (9-10 ms, `src/presentation/meadow.zig`, under item-142's claim; could cache 8 x 8 patches keyed by their cells as the terrain tiles are), the chunk compare (11-13 ms), `uploadMap` (minimap and shore, 3.5 ms) and in the sim the quote plus the edit (`Draft.init`, two `Grid.restore`, `bake`, `decor.rebuild`, routes) at 5-8 ms each. A dirty rectangle from `Draft.install` through `Scene.load` would make all of these local.
- `ReleaseSafe` `models.rebuild` cost.
- December 20: [hitches.md](../perf/godot.md#hitches) (item-175) made the meadow a per-patch cache, skips tiles, patches and Godot chunks away from the changed cells, and keeps the static buffers between rebuilds. What still costs a full pass is listed there.
