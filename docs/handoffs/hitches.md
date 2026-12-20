# Stop the occasional frame freezes

Status: open

Claude@cloud-hitch (item-175), December 20, 2026. Matt (01:13 UTC): "The framerate is much better but there are occasional hitches where the screen momentarily freezes." Causes from [mjapc-godot-frame.md](mjapc-godot-frame.md) ("Stalls and GPU pass", items 1 and 2): the static scene rebuilt for the whole island after map changes the game makes by itself (a wild tree cleared or replanted, a fence broken or mended), and the daily autosave inside a frame.

Note: item-173 ([terrain-edits.md](terrain-edits.md)) landed after Matt's report and already cut most of the stall (the `./play` host library was a Debug build: 205-235 ms of Zig and 64-70 ms of Godot a rebuild). This item takes the rest.

## Done

- **Only what changed is rebuilt** (`src/presentation/terrain.zig` `Cache`, `src/presentation/meadow.zig`, `src/view.zig` `Scene.load`, `src/godot/gpu.zig`).
  - `Cache.compare` keeps a copy of everything the ground tiles and meadow read (corner heights, deck, flags, tree, hole, bridge, the fence planes) and finds the cells an edit changed. Ground tiles and meadow patches away from them keep their vertices without computing their keys.
  - The meadow is cached per 8 x 8 patch like the ground tiles (`meadow.Cache`, `patchKey`): a patch is rebuilt only when what it reads changed. Same vertices as an uncached build (Zig test "a cached meadow matches a fresh one after an edit...").
  - The rest of the static scene (fences and scenery drawn without a model, the open sea) is compared as a set of triangles with the last build's (`compareRest`).
  - `Cache.touched` is the world box of every vertex added or removed. Godot's `buildTerrainChunks` no longer compares a bounded chunk clear of that box with as many triangles as before (a triangle belongs to the chunk of its centroid, inside its box). When nothing was added or removed, the upload stops before sorting (a fence break: Godot rebuilds no chunk). The renderer trusts `touched` only from the build right after the one its chunks came from (`build`, `last_build`): the title's studio or a failed build compares everything.
  - The minimap and shore textures (`uploadMap`) are not repainted when nothing they read changed.
  - The static vertex buffers are kept between rebuilds (`Cache.borrow` and `keep`) instead of mapping 40 to 50 MB of fresh memory each time.
- **Autosave on a worker** (`src/ui/management/filing.zig` `autosave`, `poll`, `settle`). The frame takes the park's bytes (`checkpoint`); the scan of the saves' headers, reading back and checking the last autosave, and the two written and synced files run on a thread. `poll` (each `Scene.advance`) finishes it with the same bookkeeping and "Park autosaved" message. Every other use of the saves (`getStore`), leaving the park and the host's shutdown wait for it first. A build without threads writes in the frame as before.

## Measured

Cloud container (4 cores, llvmpipe), Showcase, Medium, 640 x 360, ReleaseFast, one natural change (ms on the main thread):

| | sim edit | Zig rebuild | Godot chunks |
|---|---|---|---|
| tree, before (dev 46e31459) | 3.3-4.3 | 29-33 (land 5-6, cover 9-10, upload 10-13, map 3.5) | 0.8-1.2 |
| tree, after | 4-5 | 18-19 (land 3, cover 2.6, upload 8.5-9, map 3.6) | 0.8-1 |
| fence break or mend, after | 4 | 9.4-11 (upload 0.5-0.8) | none |

Autosave on the Showcase: 6.6-10.8 ms in the frame before, 2.6-3.2 ms after (the bytes), the other 7-10 ms on the worker. The container's disk syncs fast: on a laptop's drive the two syncs alone are usually longer, so the gain there should be larger.

Not measured on `mjapc`, `omarchy` or `dellpc`.

## Choices made

- Cell diff in the presentation, not a dirty rectangle from `Draft.install`: no simulation change, and every source of edits (player, wild trees, fences, loads) is covered.
- Chunks clear of the changed box are trusted without comparing, checked against a full comparison with `--verify_chunks` (all PASS for trees and fences).
- The autosave keeps one write at a time process-wide; a second day boundary while one is writing waits for it (`getStore`).

## Tests

- `tools/godot.sh --xvfb --mute --showcase --size 640x360 --fixed-size --quality medium --benchmark 6 --warmup 1 -- --edit_bench tree` (or `fence`): clears and replants a tree, or breaks and mends a fence, near the focus every 500 ms (`host.edit_bench`), printing `EDIT_BENCH sim_ms=`, `REBUILD ms= stages_ms=(...)` and `TERRAIN chunks= rebuilt=`. Add `--verify_chunks` to check each build that skipped chunks against a full one (`CHUNK_VERIFY PASS`).
- `... --benchmark 8 --warmup 1 -- --autosave_bench`: an autosave every second, alternately in the frame and on the worker (`AUTOSAVE in_frame|worker frame_ms= total_ms=`).
- Zig tests: meadow (cached equals fresh), the save parity tests (they wait for the autosave with `files.settle`).
- `tests/run_all.sh -q`: 1320 of 1321, the one failure is `ui_diff_test` (48 differences in the finances, notices, manager and building inspector windows), as on dev before this change.
- `tests/godot_host.sh --m3-only`: `M3_CHECK PASS chunks=105`, then FAIL only on the container's missing sound card (ALSA `ERR_CANT_OPEN`).
- An independent review (subagent) of the diff found five issues, all fixed: gate edits did not repaint the minimap (the gate planes are now in `Inputs`), a skipped `uploadMap` did not invalidate the pasture, `finish` ran before `uploadMap`, a double free when a thread could not start and the save in the frame failed, and the SDL viewer did not wait for a writing autosave at exit.

## Left

- A tree change still costs about 18 ms here: sorting every triangle into chunks (pass 1, about 3.5 ms) and `Patch.scan` (1 ms) in `uploadStatic`, copying the cached tiles and patches into one buffer (5 ms), the minimap and shore repaint (3.6 ms), and the simulation's own edit (4-5 ms: `Draft.init`, `Grid.restore`, `bake`, routes). Building the static scene per Godot chunk instead of as one buffer, or on a worker, would remove most of it.
- Speech decoded on the main thread (item 3 of mjapc-godot-frame.md, 10 to 60 ms a line) is another likely source of occasional hitches.
- Check on Matt's machines: hitches while a park with browsers runs at 4x for a few game days.
