# Optimization sweep of dev

Status: open

Claude@cloud-optsweep, December 20, 2026, on branch `claude/jolly-rubin-7ebi2l` (not on `dev`: this cloud thread pushes only to its own branch). Matt: "Go through the dev branch and look for creative optimizations. Look for areas to implement cutting edge or even novel experimental approaches to solve challenges. Be creative." Base: dev `12a43ad`.

Two exact changes landed here. The rest of what the sweep found is listed under Left, measured where a number is given, each with what it would change. Earlier work was read first so nothing repeats it: the [performance audit](../performance-audit.md), [integer route keys](../perf/route-keys/README.md), [hitches](hitches.md) and [Huge island](huge-island.md).

## Done

- **The route search's open queue** (`src/kernels/route.zig`, `56e1706`). Same routes and the same count of expanded cells, 19 to 32% less time for a dinosaur on the Huge island. The method, the argument for why nothing can change, the table and the script are in [the route queue note](../perf/route-queue/README.md). This is the "faster heap select" follow-up of item-184, taken further.
- **The autosave's digest leaves the frame** (`src/saves/save.zig` `encodeOpen` and `seal`, `src/game/simulation/simulation.zig` `checkpointOpen`, `src/ui/management/filing.zig`, `7d33cad`). `save.encode` ended by hashing the whole save with SHA-256 on the main thread. The frame now takes the bytes with the digest's 32 bytes left zero, and the autosave's worker fills them in before it writes. The file is byte for byte what it was. Every other save (`checkpoint`, `encode`) is unchanged, and so is the fallback when the worker cannot start.

## Measured

Cloud container (four Xeon threads, no GPU), ReleaseFast. Nothing here ran on `mjapc` or `dellpc`.

Routes: see [the note](../perf/route-queue/README.md#measured). The longest dinosaur route found on a Huge reserve went from 22.3 ms to 13.2 ms, the 95th percentile from 3.0 ms to 2.2 ms.

Autosave, milliseconds inside the frame (median of seven, `docs/perf/route-queue/checkpoint.zig`). `identical=true` in every row: `checkpoint` and `seal(checkpointOpen)` give the same bytes.

| Park | Save size | Before | After | Moved to the worker |
| --- | ---: | ---: | ---: | ---: |
| Showcase, `-mcpu x86_64` (shipped target) | 1.6 MB | 5.9 | 0.9 | 5.1 |
| 1,000-guest fixture, `x86_64` | 2.6 MB | 9.8 | 1.5 | 8.3 |
| Huge park, `x86_64` | 19.8 MB | 70.2 | 9.0 | 61.5 |
| Huge reserve, `x86_64` | 20.6 MB | 73.9 | 9.6 | 65.0 |
| Showcase, native (SHA extensions) | 1.6 MB | 1.6 | 0.6 | 1.0 |
| Huge park, native | 19.8 MB | 24 | 7.1 to 7.7 | 17 |

The shipped library is built for baseline x86-64, so it hashes in software even on a CPU with SHA extensions. A Huge park's daily autosave was a four-frame freeze at 60 fps and is now about half a frame.

Baseline for the rest (240 warm-up and 720 timed ticks, four workers): 1,000-guest park 0.55 to 0.57 ms a tick, 1,500-animal reserve 0.92 to 0.94 ms, as in the audit. A Huge island generates in 0.18 s (park) and 0.30 s (reserve), loads in 55 to 65 ms and ticks at 0.23 ms (reserve). The simulation is not where a Huge island costs: long routes, the 20 MB save and the scenery are.

## Choices made

- Grouped queue for dinosaurs only. Wheels keep one heap: grouping measured 10 to 13% slower with heavy off-road weights.
- `seal` is a separate public step instead of a flag on `encode`, so a caller cannot write an unsealed save by passing the wrong flag to the usual call. `checkpointOpen` has one caller, the autosave.
- No format change. BLAKE3 or per-section digests would cut the remaining cost of hashing at load too (see Left 3), and would change every save file.
- The work is not claimed in the shared records: claims are pushed to `dev` and this thread cannot push there. It overlaps item-142's claim on `src/kernels`, `src/saves`, `src/game` and `src/ui`, and item-184 (open, unclaimed). Whoever merges should run `tools/agents/status.sh --check-claims`.

## Tests

- `zig test -O ReleaseSafe src/kernels/standalone.zig`: 16 of 16, with the new "the grouped queue and the front slot give entries back in order, whatever order they come in" (random pushes, keys below the one served included, checked against a linear scan).
- `PARK_BUILD_DIR=<dir> tools/run.sh test`: 9 of 9 steps, 1,320 of 1,320 tests on the tree rebased onto `12a43ad`.
- `docs/perf/route-queue/run.sh <src>` on the base and the changed tree: all 15 route hashes equal, `identical=true` for the three saves.
- Earlier builds of the same queue were also compared at weights 1, 12 and 1,000 with 2,000 pairs and on 256-cell maps: equal hashes.
- `zig fmt --check` on the changed Zig files.
- Not run: `tests/run_all.sh -q`, `tests/godot_host.sh` (no Godot binary in this container at the time), any GPU or laptop run.

## Left

In order of what they would buy. "Exact" means the output is bit for bit what it is now.

### Needs only a decision

1. **Ship for `x86_64_v2` instead of baseline x86-64** (`tools/godot-native.sh:117` passes no `-mcpu`). Measured: ticks are 1.18 times (park) and 1.35 times (reserve) faster with `-mcpu x86_64_v2`, and the digests are identical on every target tried. `x86_64_v2` (SSE4.2, POPCNT) is every Intel CPU since 2009 and AMD since 2011, both laptops included. `x86_64_v3` (AVX2) excludes pre-2013 CPUs. This is a packaging choice for Matt.

### Exact, measured, not built

2. **Cull fixed scenery eight rows at a time** (`src/presentation/models.zig` `Library.begin`). Each frame walks every `Fixed` row (192 bytes) to test one sphere. With the spheres in four columns and the same arithmetic in 8-wide vectors, 37,000 rows (a forested Huge island) went from 0.90 to 0.95 ms a frame to 0.06 ms, 6,000 rows from 34 to 9 µs, with the same visible and shadow-only sets in a model of the loop. Next in this thread.
3. **Loading hashes the save twice** (`Capture.parse`, then the digest check): 2 × 20 MB in software on a Huge park. One pass, or a worker, is exact.
4. **Guest routes from a distance field rooted at the destination** (`src/game/visitors/visitor_path.zig:119` is 10% of the park tick, and `route_cache.zig:22` turns the cache off above 16,383 paved cells). A breadth-first field from each destination reproduces the forward search's paths: 112,553 random paths were identical in a model. Many guests share few destinations, so the fields would be shared.
5. **Two-phase rig sampling on the workers** (`src/presentation/models.zig`, `batch.bones`): about 3 times on four workers, same bones.
6. **`speciesIndex` by slot** (`visitor_arrivals.zig:331`): 3.8% of the park tick is a name lookup per guest per dinosaur.
7. **Exhibit watching recomputes each dinosaur's facts for each party** (`visitor_viewing.zig:374`), and the exhibit rating runs for every exhibit on the same tick once a second (`exhibits.zig:411`): compute once a tick, and stagger.
8. **`dinoMove` zero-fills a large stack struct per dinosaur per tick** (414,234 `memset` calls in a 300-tick reserve run, 2.4% of instructions).
9. **Waders divide per neighbor** (`wetOpen` in `route.zig` does `i % n`, `i / n` and `cellHeight`), as `builtAt` did.

### Changes the look or needs a GPU to judge

10. **Keyframed poses for dinosaurs that are not near**: sampling a rig costs 1.6 to 2.5 µs, blending two stored poses 55 to 61 ns. 1,104 animals: 2.2 ms to about 0.6 ms a frame with poses keyed at 15 Hz. Changes motion past 70 m slightly.
11. **No seabed under opaque water** (`src/presentation/terrain.zig:519`, `zig_water.gdshader:176`: alpha is 1 from 4 m deep). 13.9% of the Showcase's cells and 24.6% of the reserve fixture's draw ground that cannot be seen. Godot only, in item-173's `src/godot/gpu.zig`.
12. **The minimap shares the HUD atlas** (`godot/host.gd:1168`): a minimap change regenerates mipmaps for the whole 2048 × 4076 texture (about 20 ms and a 44 MB upload, inferred from sizes, not timed). Its own texture would not.
13. **Smaller renderer items**, read not measured: anisotropic 4× on every `land_tex` fetch, `inverse(MODEL_MATRIX)` per vertex for tree wind (`zig_model.gdshaderinc:415`), an `instance uniform` for `draw_start` (`host.gd:1436`), the `_draw_models` loop in Zig, dense slot arrays instead of `getOrPut` for `herd` and `crowd`, a cheap cull before per-animal setup (`residents.zig:946`).
14. **Godot 4.7's Compatibility renderer already runs a depth prepass** on Intel and NVIDIA, so the audit's draw-order idea (V1) buys little there.

### Tried, not worth it

- Landmark (ALT) estimates for routes: about 10% fewer cells expanded. See [the note](../perf/route-queue/README.md#tried-and-dropped).
- SIMD for `Joint.skin`: 5 to 7%.
- Reserving the checkpoint's buffer up front: no measurable gain.
- Polynomial trigonometry for the rigs (30% of a sample is library trig): faster, not exact, so left with item 10.

### For item-184

Its acceptance asks for a Tracy capture of a long route on a 768-cell park. The capture tooling for a container without a display was being set up when this was written. The numbers above say a worst-case dinosaur route on Huge was more than a frame (22 ms) and is now under one (13 ms), with routes unchanged.
