# Map edits touch only what changed in the simulation (item-186)

Status: done

Claude@cloud-mapedit, December 20, 2026. Matt (thread "Make the simulation's map edits per-chunk", yes to the coordinator's offer after [huge-island.md](huge-island.md)): the drawing side of a map edit was already per-chunk, but the simulation's own edit (`Draft.init` and `Draft.install` in `src/world/edit.zig`) still decoded, re-encoded and rebuilt the whole map for every tree cleared or planted, fence broken or mended and terrain stamp: 52-60 ms on the 768-cell Huge island. Rule: identical results to a whole rebuild, no change to checksums or behavior.

This item edits `src/world/` and `src/kernels/` beside item-142's broad claim on those folders (rule 13: small, separate files and functions; item-142 last recorded progress December 18).

## Done

- **The native map is patched, not rebuilt** (`src/world/world_patch.zig` `patch`, called through `Grid.bakeFrom`). The new map starts as a copy of the live map's fields, so every layer the edit left alone is *shared* with it. A layer whose bytes changed gets its own copy, recomputed only over the elements that differ (`diff` finds the first and last differing element of each MAP1 layer with 32-byte vector compares). Only those elements are validated (finite floats, byte limits, bridge values). The gate lists, open gates, bus links and probes are small and done in full. `Map.releaseExcept` frees only what the other map does not share, on success (`old`) and on failure (`next`).
- **When patching is safe**: `Map.baked` records `ground_rev`, `cells_rev`, `tree_rev` and `fence_rev` when a map is built from its section (`world.read`, `patch`, `install`). If anything has changed the map since without going through the section (a test writing `m.tree` directly), or the header's size, cell, sea level, probes or grass settings differ, `patch` does the whole `world.finish` as before.
- **Regions**: the flood runs only if a cell's flags or bridge, a fence's state (none, basic, high), the entrances or the bus links changed. A tree edit or fence damage without a breach keeps the regions as they are (shared). When it does run, the sea is kept if no water changed (`Map.sea_known`), and the grids it writes come from `Map.spare_u8` / `spare_i32`, which hold the arrays the last swap released, so no fresh memory is mapped (2.8 ms of page faults on Huge).
- **The saved section is edited in place** (`Grid.restoreInto`, `Grid.view`). The draft's planes point into a copy of the section (one `memcpy`, into the buffer of the section before the last edit, `Landscape.spare`), so there is nothing to decode, and `bakeFrom` writes only the header and the lists after the planes before handing the buffer on as the new section. The price quote's "before" grid reads the live section with no copy. Odd widths, big-endian hosts or a misaligned buffer use the old `restore`.
- **No-change test**: `install` asks the patch whether anything but the probes changed (`Grid.changed`) instead of comparing the two sections.
- `route.zig` `floodZones` allocates the vehicle zone grid on its first flood, so a new map maps none.

## Measured

Cloud container (4 cores), `park new 7 768` and `park new 7 384`, ReleaseFast, a tree cleared and replanted (natural) and a one-edge fence placed and removed near the middle, steady state, `Draft.init` through `install`:

| island | edit | before | after |
|---|---|---|---|
| 768 (Huge) | tree | 57-61 ms | 9.3-10 ms |
| 768 (Huge) | fence | 57-59 ms | 15-16 ms |
| 384 (Large) | tree | about 15 ms (handoff figure) | 1.8 ms |
| 384 (Large) | fence | about 15 ms | 2.8-2.9 ms |

What is left in a Huge tree edit (ms): copying the section into the draft 1.8-2.2, finding the changed layers 1.7-2.1, `decor.rebuild` 1.8, `Scenery.encode` 1.0, `decor.clearObstructions` 1.0, `decor.initChanges` 0.9, `lots.project` 0.4, open gates and probes 0.3. A fence edit adds the region flood, about 4.7 ms (the breadth-first walk of the open land itself). The bench (a temporary `park edit FILE tree|fence` hook with stage timers) is kept in `/mnt/project-files/map-edits-local/` (`editbench.zig`, `prof.zig`), not in the repository.

Not measured on `mjapc`, `omarchy` or `dellpc`, nor in the Godot frontend's `--edit_bench`.

## Choices made

- Find what changed by comparing the two sections rather than having every edit tool report a dirty box: nothing in the tools changes, and no writer can be missed. It costs one pass over the bytes (about 2 ms on Huge).
- Regions are flooded whole when they must be. A per-chunk flood giving the same ids, the same breadth-first cell order of each region and the same shore order is possible but a fence on the open land touches the largest region, so it would still walk most of the island. Not done.
- `edit.verify` is on in every Zig test (`builtin.is_test`): each edit's patched map is compared with a whole rebuild of the same bytes (`world.same`) and the section with a re-authored copy.

## Tests

- `zig build test`: all pass except `ui_diff_test`, as on dev before (1299 of 1301 with the first version of the new test, whose count threshold was too high, since fixed). New: "patched maps match whole rebuilds through random edits of every tool" (`src/world/edit_test.zig`): 300 random edits of every tool near the landing with ticks between, patched and rebuilt runs, identical checkpoints.
- Engine scenarios (`tests/engine.sh` after its Zig tests: economy, visitors, operations, construction, commands, edit, island, park): all PASS. `tests/run_all.sh -q` stops at `ui_diff_test` before reaching them, as on dev before.

## Left

- The scenery passes (`initChanges`, `clearObstructions`, `rebuild`, `encode`: about 4.5 ms on Huge) still visit every cell or row. They run before the section diff, so making them local needs the changed cells earlier, or a dirty box from the tools.
- The region flood on Huge fence edits (about 4.7 ms).
- The section copy and the diff (about 4 ms on Huge together) could become local with a dirty box from the tools.

## Review

An independent read of dad9f65b (subagent) found no case where the patched map differs from `world.finish`, and no ownership bug on the success or error paths. Fixed after it: `restoreInto` leaked its buffer if the section failed to parse; a publish refused after an in-place bake (`NoChange`, a resident in the way) freed the section while the draft's planes still read it, and lost the spare buffer (now `Grid.giveBack` returns it to the grid); `writableMap` now states the rule that in-place section writers must leave the map's layers as they are.
