# A Huge island twice the width of today's (item-179)

Status: done

Claude@cloud-hugemap, December 20, 2026. Matt (thread "Add a new Huge map size"): "make a map size that's 2x the width of the huge map currently. The new largest map size will be called huge. The current small map will be called tiny. The current medium map will be called small, and so on. Do the per chunk rebuild." Background: project memory `bigger-island-cost.md` (memory and load cost of 2x, 3x and 4x area).

## Done

- **Sizes.** `data/source.json` `map_sizes` is 128, 192, 256, 384, 768. Names come from one place, `Settings.islandName(cells)` (`src/integration/settings.zig`): Tiny, Small, Medium, Large, Huge. The title's island picker (`islands.zig`, five sizes, the list box grows with them), the Esc menu's seed line, the exercise and mission cards use it. Preferences and challenge designs accept 768. Browser text: "Medium, Large and Huge parks need the desktop version." The browser rule is still by cells (`edition.largest` 192). Default island stays 256 cells (now called Medium).
- **Ground noise lattice** (`src/godot/ground_hash.zig`): origin -512, side 1536 (4.7 MB) so the five lattice lookups of a 1,536 m map stay inside it (about -400 to 970).
- **Reserve stocking** (`wild_seed.zig`): one press releases the same founder set on every size (94 dinosaurs). The once-per-384x384 stocking of 2026-12-20 was taken out the same day (Matt: "The player can just click the button multiple times if he wants more").
- **Per-chunk rebuild (Godot).** `Scene.load` no longer copies every cached ground tile and meadow patch into one buffer for the Godot renderer: `terrain.Cache.segmented` and `meadow.Cache.segmented` keep them in their caches, and `Renderer.uploadSegments` takes them as `Segment`s (`terrain_chunks.zig`: vertices, layer, an id from the tile or patch key). `buildTerrainChunks` (`src/godot/gpu.zig`) places a run whose triangles all lie in one chunk whole (checked once per id, `SegmentInfo`), sorts only the loose triangles (scenery without a model, fences, open sea) one by one, then walks only the chunks it must compare. `uploadStatic` is the same code with no segments. The SDL viewer and the browser keep the one buffer.
- **Minimap and shore** (`Renderer.repaintMap`): on maps drawn one pixel a cell (above 512 cells, so Huge) only the cells an edit changed are painted again (`minimap.paintRect`, `terrain.shoreRect`, `Cache.mapCells`). Fences moving, a new map or an untrusted build paint everything.

## Measured

Cloud (4 cores, llvmpipe), fresh seed-7 park and the Showcase, Medium, 640 x 360, ReleaseFast (both built by `tools/godot.sh`, dev 25b8f3d0 against this change, same session), `--edit_bench tree` (a tree cleared and replanted near the focus), steady state after the first edit. A 384-cell park measured 15-16 ms of sim edit and 48-76 ms of rebuild before.

| island | sim edit | static rebuild before | static rebuild after |
|---|---|---|---|
| 768 (Huge) | 52-60 ms | 139-146 ms (models 10-13, land 39-43, cover 5-6, upload 71, map 13) | 15 ms (models 10, land 1, cover 0.1, upload 2.2, map 1.9) |
| 192 (Showcase) | 3-5 ms | 16.7-18.7 ms (models 0.8, land 2.5, cover 2.3, upload 8.3, map 3.3-4.6) | 6.1-6.8 ms (models 0.8, land 0.4, cover 0.1, upload 1.5, map 3.4-3.9) |

Godot then rebuilds 1 chunk of 1,315 (3-5 ms). Loading a 768 park: generation 2.5 s (park) and 6.6 s (reserve) in the CLI, a 20 MB save, the first static build about 650 ms plus 400 ms of Godot chunks. The first edit after loading still compares everything (about 95 ms), as before this change. Not measured on `mjapc`, `omarchy` or `dellpc`.

## Choices made

- Segments are Godot-only, so the SDL viewer's and browser's single buffer and their culling ranges are untouched.
- A segment's id hashes its kind, index and the key of everything it was built from, so the same id always means the same vertices; ids not seen for a build are dropped from the classification table.
- The meadow keeps its whole-island vertex budget (`meadow.zig`, 1,000,000 vertices), so cover is about a quarter as dense a patch on Huge as on Large. Raising it costs memory and first-build time; left as it was.
- The `PARK ... static_triangles=` count of a Godot build now covers only the loose triangles (scenery without a model, fences, open sea): tiles and meadow are no longer in the buffer it counts. Figures from before this change do not compare.
- The minimap is one pixel a cell only on Huge (`textureSide`: two on Large); smaller maps keep the full repaint.

## Route keys at 768 cells

The Pell route-key bound (`src/kernels/route.zig`, `docs/perf/route-keys/Proof.md`) is derived from `CELLS_MOST` = 2^20 cells (1,024 a side), checked at compile time. Its bound is 2,098,175,000 against Q = 3,166,815,962 (Q is 1.51 times it), and bound x P = 9.4e18 against the u64 limit of 1.8e19 (1.96 times). A 768-cell map has 589,824 cells, inside the 20-bit cell field; its own worst case is 1,180,415,000 (Q is 2.68 times it). Nothing in the proof changes.

## Tests

- `zig build test`: 1323 of 1324. The one failure is `ui_diff_test`, as on dev before (its 26 other differences). The four island-name differences this change makes are in `tests/fixtures/uidiff/accepted.tsv`.
- Terrain generation tests now include 768 cells (`src/world/generation/terrain.zig`).
- `tools/godot.sh --xvfb --mute --save PARK768 --size 640x360 --fixed-size --quality medium --benchmark 8 --warmup 2 -- --edit_bench tree --verify_chunks`: `CHUNK_VERIFY PASS` and `MAP_VERIFY PASS` on every edit (the chunks and the minimap and shore against a full build). Make the save with `zig-out/bin/park new 7 768 --save PARK768`.
- `tests/run_all.sh -q`.

## Left

- **The simulation's own edit is still whole-map**: 52-60 ms on Huge, 15 ms on Large, 3-5 ms on the Showcase, in the frame. `Draft.init` decodes the whole map section (`Grid.restore`, about 8 ms), and `Grid.bake` rebuilds the whole native map from bytes (`world.finish`: about 35 ms on Huge). Making that local (patching the native map, its regions and route graphs for the changed cells) is a simulation change in `src/world/` and the kernels, with its own risk to saves and replays. It is the next stage.
- `models.rebuild` re-places all 37,000 scenery rows each edit (11 ms on Huge). A diff by cell would make it local.
- The first edit after a load is untrusted and compares every chunk.
- Big parks with paths, guests and buildings were not measured at 768, nor anything on Matt's machines.

## Review

An independent read of db6a15f8 found no serious bugs. Fixed after it: `repaintMap` could keep a half-allocated pair of buffers after an allocation failure (now both lengths are checked), and the title's upload with no segments emptied the segment table so the first park build after it reclassified every run. Noted above: the `static_triangles` count.
