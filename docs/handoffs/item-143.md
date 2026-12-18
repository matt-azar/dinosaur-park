# Distant scenery and terrain on Intel UHD
Status: open

## Done
Claim 6c42877b on dev. Added a third index range for distant desktop Low rigid assets and a single-sampler color pass. Kept the original two ranges, glass and all animation paths. Shared the camp-gear compile diagnostics with item-142 in 44d4f1e5. Their fix is in 1011a36a. All changes here stay outside their files, including src/view.zig.

## Measured
Dinosaur Park v0.4.0-beta.1. The new pack retains the original 80 entries byte for byte and adds 68 far meshes. Compressed size grew from 651,240 to 947,836 bytes.

## Choices made
Use the nearest depth of the bounding sphere and an upper bound on the model transform's stretch. Switch below 0.2% of image height and return at 0.22%. Reduce opaque material groups within 18 cm on building sources and 11 cm on posts, panels and props. Preserve a material's original indices if pruning would empty it. After a 31-view trial showed broken fence lines and missing paint, preserve landing pad meshes and trim only end caps on panels that benefit. Keep actual signs, lamps and transparent surfaces. Use the Low preset's existing tiny-object cutoff. Avoid a building-specific interior rule because the packed models have no reliable interior flag.

## Workarounds
Compare 72932384 with just these rendering changes on the same Showcase Park checkpoint at tick 90226. This isolates the two stages from concurrent simulation and content changes on dev. Check integration separately.

## Tests
Run `python3 tools/standalone/art/scenery_lods.py --check --park "$park"` using the pinned meshoptimizer build. Passed 72 filtered Zig tests, zig fmt, spirv-val, Metal shader generation and glslangValidator on the eight web shaders. Local pictures, benchmark CSVs, per-frame traces and GPU logs are under ~/.cache/dinopark-agents/item-143.

## Left
Finish live comparisons and terrain chunk culling, check integration and request graphics review.
