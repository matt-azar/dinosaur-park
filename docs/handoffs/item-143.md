# Distant scenery and terrain on Intel UHD
Status: open

## Done
Claim 6c42877b on dev. Stage 3 in d0c084a7 added a third index range for distant desktop Low rigid assets and a single-sampler color pass. Kept the original two ranges, glass and all animation paths. Shared the camp-gear compile diagnostics with item-142 in 44d4f1e5. Their fix is in 1011a36a. All changes here stay outside their files, including src/view.zig.

Stage 4 in ba47f001 adds cacheable 16-cell terrain chunks to the desktop static upload, two sets of visibility ranges and partial updates when the edited mesh still fits. Keep the mesh and its pending bounds in the model batch, the committed ranges with the GPU buffer. The title and fallback meshes work without pending ranges.

## Measured
Dinosaur Park v0.4.0-beta.1. The new pack retains the original 80 entries byte for byte and adds 59 far meshes after review. Compressed size grew from 651,240 to 929,395 bytes.

The [camera and edit checks](../perf/mjapc-scenery.md) compare 16-cell and 32-cell batches. Before review the opening dropped from 763,683 to 579,029 model triangles. Ground and water together drop from 106,129 to 45,285. The viewer's single path edit patched two terrain chunks and refreshed the meadow and shifted water. Its save matched the simulator.

## Choices made
Use the nearest depth of the bounding sphere and an upper bound on the model transform's stretch. Switch below 0.2% of image height and return at 0.22%. Reduce opaque material groups within 18 cm on building sources and 11 cm on posts, panels and props. Preserve a material's original indices if pruning would empty it. After a 31-view trial showed broken fence lines and missing paint, preserve landing pad meshes and trim only end caps on panels that benefit. Keep actual signs, lamps and transparent surfaces. Use the Low preset's existing tiny-object cutoff. Avoid a building-specific interior rule because the packed models have no reliable interior flag.

Prefer 16 cells to 32 for smaller edits and fewer submitted triangles. Keep the unpartitioned prefix and suffix including sky, rails, ocean and fallback landmarks. The chunk cache trades about 12 MiB on the showcase for rebuilding only affected terrain and water. Retain input neighborhoods for smooth normals, crossings, bridge joins and distant lane markings in the content key. Do not change terrain topology with distance.

## Review

Codex@mjapc-scenery-review spotted lost upright supports on the viewing tower in the sunny overview. The camp tower shares its geometry, and the platform had lost most of the lower structure. Retain their previous levels. Omit six props outside the current fixed placement list, including a parasol with a missing shaft. The reviewer checked the surface index ranges and the original 80 entries. Rebuilt and compared the pack after the correction. Only those nine far entries changed.

## Workarounds
Compare 72932384 with just these rendering changes on the same Showcase Park checkpoint at tick 90226. This isolates the two stages from concurrent simulation and content changes on dev. Check integration separately.

The High street view at ba47f001 failed the paused repeat. Raw readbacks showed three differing pixels. Drawing unculled land alone still reproduced it. Keeping the original single water draw restored an exact match for both High and Ultra street while retaining ground culling. Limit water culling to the Low ground shader.

## Tests
Run `python3 tools/standalone/art/scenery_lods.py --check --park "$park"` using the pinned meshoptimizer build. Passed 72 filtered Zig tests, zig fmt, spirv-val, Metal shader generation and glslangValidator on the eight web shaders. Local pictures, benchmark CSVs, per-frame traces and GPU logs are under ~/.cache/dinopark-agents/item-143.

Ran `tests/edit.sh --viewer` with isolated native-backend executables for both clients. Verified two writes to the existing buffer with an SDL copy probe. The 28 filtered chunk checks cover a cold rebuild, partial edges, topology changes, between-chunk joins, bounds and the uncached path. The browser compile check used the packaging command with `-fno-emit-bin`. Rechecked the 68-list bake and all 31 scenery views. Seven Low cameras also completed with both chunk sizes.

The integrated `zig build test -j1` passed 843 of 844 tests. The landing cursor assertion at src/presentation/edit.zig:727 also failed on clean b870ad17, before either change. Logged for item-142 in failure-b870ad17e50db000-landing.

## Left
Finish ReleaseFast timing comparisons, the integrated test suite and independent graphics review.
