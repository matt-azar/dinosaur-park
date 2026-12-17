# Compile-time map geometry and data checks
Status: done

## Done

- Claimed the save, game and WebGL files in `39399697`. Item-126 narrowed its HUD scope in `ed930f31`, freeing `overlay_shapes.zig` for `bd136fe0`.
- `4929c1ff` shared the optional checkpoint fields between both codecs. Checked controller tags, scenario definitions and campaign offers at compile time.
- `30135f17` precomputed 12, 20 and 40 unit directions. Checked the two WebGL layouts and used the same stride for binding and uploading each vertex format in the renderer.
- Independent review of `30135f17` found no actionable issues. The reviewer reproduced the original fixture checksum and checked the comparison harness, matching replays and interrupted-write protections.

## Measured

On dellpc with Dinosaur Park 0.4.0-beta.1 and Zig 0.17.1, all 8,192 subsets of the 13 optional fields with and without commands matched the `bd136fe0` writer byte for byte. The new reader recovered the expected fields and scenery in all 16,384 cases.

The ReleaseFast comparison found no differences across 1,473,630 vertices. Each case drew 256 circles at 16 offsets, including clipped fills and outlines. A single set of nine alternating timings on a busy host gave median times of 71 to 39 µs for needs, 136 to 71 µs for takings and 764 to 642 µs for staff coverage. These are CPU geometry timings only.

At tick 4,220 the previous build, current build and four-worker restart all wrote SHA-256 `a91d1e34f7da62d043b0326cf631b8dd7ef576398144380b8846c1e6e04c0ad9`. The first comparison used different working directories. Without the staff assets the simulator omitted STY1. Running both builds from the game root gave the same bytes, as did running both from the source-only directory.

## Choices made

Keep the mandatory scenery section separate from the optional scenario section. Both use SCN1 in their respective positions. Pin the checksum of a fully populated fixture from the previous writer. Check the whole backing range of nonexhaustive enums and the declared values of exhaustive enums.

The WebGL layout checks cover the Zig side of the interface. Keep the attribute list in `renderer.mjs` and the compile-time checks in `gpu.zig` together when changing the shaders.

## Tests

Use the [isolated profile](../testing-flags.md). Local evidence is in `~/.cache/dinopark/agent-user/codex-comptime/item127` on dellpc.

- `zig test src/game/visitors/visitor_codec.zig` passed both cases.
- The portable unit target passed 49 focused checks covering scenarios, saves and controller tags. The disposable comparison under `compare` used the original encoder with the same capture type and populated each present field with its name.
- Create one starter with `park starter --save start.save`. From the project root, run `park run start.save 900 --threads 1 --save one.save` with each ReleaseSafe build in separate output paths. Compare with two 450-tick runs using `--threads 4` and resuming the first checkpoint. Both `cmp` and `park verify` passed.
- `zig build test -j2 --summary all` passed all nine steps. Repeated with a fresh `--cache-dir` and all 666 tests passed.
- Both readers returned the same errors for six malformed section sequences with valid checksums in `compare/src/broken_sections.zig`. Cases included duplicate, reordered and unknown sections, zero and oversized lengths, and a truncated length.
- Checked both directions of the controller codec with tag 256, inserted and reordered scenarios and audiences, swapped UV sets, changed the signedness of joints and swapped terrain position and normal. Each of the nine disposable variants failed at its intended compile-time check.
- Compiled the full game with the [browser build flags](../../tools/standalone/web/package.py). Node validated the WebAssembly module. Chromium WebGL 2 with SwiftShader loaded the generated shaders and both renderer versions, then reported matching types, strides, offsets, integer joints and buffer sizes across the terrain, HUD and model vertex arrays. Repeated with a nonempty HUD triangle after review.
- Compared two isolated Linux Debug viewers built from `30135f17`, substituting the original circle code in one. The temporary capture hook selected each layer with the existing map control. Used `./play --shot-list` under the GPU lock with the Recovery model pack and the starter at tick 4,220. On the NVIDIA GeForce GTX 1660 Ti at 1440 × 810, all six High and Ultra PNG pairs matched byte for byte. Takings had 10 markers and staff reach had three. Loading the park clears unmet needs.

- In a separate viewer check, seeded 16 transient marks after loading and confirmed the food, drink, restroom and seat colors. The diagnostic hooks stayed in disposable copies.

## Left

No outstanding changes. The desktop checks covered Linux. Browser checks covered WebAssembly and the renderer in Chromium. No whole-game frame rate claim.
