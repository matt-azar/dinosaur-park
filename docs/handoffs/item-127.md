# Compile-time map geometry and data checks
Status: open

## Done

- Claimed the save, game and WebGL files in `39399697`. Item-126 narrowed its HUD scope in `ed930f31`, freeing `overlay_shapes.zig` for `bd136fe0`.
- `4929c1ff` shared the optional checkpoint fields between both codecs. Checked controller tags, scenario definitions and campaign offers at compile time.
- Precomputed 12, 20 and 40 unit directions. Checked the two WebGL layouts and used the same stride for binding and uploading each vertex format in the renderer.

## Measured

On dellpc with Dinosaur Park 0.4.0-beta.1 and Zig 0.17.1, all 8,192 subsets of the 13 optional fields with and without commands matched the `bd136fe0` writer byte for byte. The new reader recovered the expected fields and scenery in all 16,384 cases.

The ReleaseFast comparison found no differences across 1,473,630 vertices. Each case drew 256 circles at 16 offsets, including clipped fills and outlines. A single set of nine alternating timings on a busy host gave median times of 71 to 39 µs for needs, 136 to 71 µs for takings and 764 to 642 µs for staff coverage. These are CPU geometry timings only.

## Choices made

Keep the mandatory scenery section separate from the optional scenario section. Both use SCN1 in their respective positions. Pin the checksum of a fully populated fixture from the previous writer. Check the whole backing range of nonexhaustive enums and the declared values of exhaustive enums.

## Tests

Use the [isolated profile](../testing-flags.md). Local evidence is in `~/.cache/dinopark/agent-user/codex-comptime/item127` on dellpc.

- `zig test src/game/visitors/visitor_codec.zig` passed both cases.
- The portable unit target passed 49 focused checks covering scenarios, saves and controller tags. The disposable comparison under `compare` used the original encoder with the same capture type and populated each present field with its name.
- `zig build test -j2 --summary all` passed all nine steps, including 631 game tests and seven kernel tests with two cached targets.
- Checked both directions of the controller codec with tag 256, inserted and reordered scenarios and audiences, swapped UV sets, changed the signedness of joints and swapped terrain position and normal. Each of the nine disposable variants failed at its intended compile-time check.
- Compiled the full game with the [browser build flags](../../tools/standalone/web/package.py). Node validated the WebAssembly module. Chromium WebGL 2 with SwiftShader loaded the generated shaders and both renderer versions, then reported matching types, strides, offsets, integer joints and buffer sizes across the terrain, HUD and model vertex arrays.

## Left

Complete the replay comparison, inspect the map layers and obtain independent review.
