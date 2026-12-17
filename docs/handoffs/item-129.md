# Compile-time rendering, controls, fonts and staff records
Status: done

## Done

- Claimed the two rendering files in `363e7d76`. Item-128 released the staff codec, bindings and font in `dd68285b`.
- `2fdeb032` precomputed common ring and latitude directions and the fixed height and brush inputs for landscape paint.
- Claimed staff records, controls and font in `1532e05b`. In `1b15607f`, shared the six optional OPS1 fields, checked font metrics and default bindings at compile time and generated the ordered controls lists.
- Item-128 landed the Clay menus in `c8594992` and released the two files in `85b4031a`. Claimed them in `1d425341`. In `670e30fc`, kept the column layout, switched the controls list to the generated rows and resolved the two fixed lines of title lettering at compile time.
- Independent review found that an accidental browser Ctrl default for descent could pass general key validation. In `f439bfbc`, checked every default with the interactive binding rules at compile time too. The reviewer verified the fix and approved this revision.

## Measured

The three height grids hold 3,118 floats. The 32 × 32 brush grid stores seven floats per cell. The combined input data occupies 41,144 bytes.

ReleaseFast on dellpc matched all 479,952 vertex records and all 262,144 texture bytes. Median CPU times for 256 primitives over 11 alternating trials were 157 to 154 µs for tubes and 221 to 204 µs for ellipsoids. Landscape generation went from 8.18 to 4.74 ms over 13 alternating trials. This measures geometry and startup work only.

The current traffic build and both replays of the changed codec reached tick 4,220 with SHA-256 `13972717b49dee24d19241bc3509d0a0a56d3a4a28e02344f3c90bfae1414cbf`. The comparator uses the traffic changes from `f78ec4dd` in both binaries.

## Choices made

Keep a shared runtime path for uncommon subdivision counts. Preserve the exact seam and pole positions. Leave the per-pixel brush blending and interpolation in the startup pass.

Compile the fixed page membership separately from rebindable keys. Preserve the original OPS1 order regardless of the order of fields in Actor.

## Tests

Use the [isolated profile](../testing-flags.md) on dellpc with Dinosaur Park 0.4.0-beta.1 and Zig 0.17.1. Local evidence is in `~/.cache/dinopark/agent-user/codex-comptime/item129`.

- `zig test src/presentation/rendering/mesh.zig` passed all three cases, including the uncached 11 × 7 ellipsoid and 11-sided cone.
- `zig test src/presentation/rendering/land_paint.zig` passed texture wrapping and channel checks.
- The focused native target passed 13 checks. Compared the original six staff writes against the new ones in a disposable codec test using three actors and all 64 combinations of optional details. The new reader recovered every field. The committed test pins the full fixture checksum from the old writer.
- Used `park starter --save begin.save` from `1532e05b`, then `park run begin.save 900 --threads 1 --save after.save` with each ReleaseSafe build in separate output paths. Compared two 450-tick runs using `--threads 4`, resuming the halfway checkpoint. Both `cmp` and `park verify` passed.
- In disposable builds, rejected a duplicate key, a missing page entry and a reserved key on both native and WebAssembly. Rejected incomplete kerning, face and title data, a missing K in PARK and a malformed staff tag.
- On the NVIDIA GeForce GTX 1660 Ti, used `./play --shot-list` under the GPU lock with the Recovery models and the starter at tick 4,220. The 1440 × 810 Linux Debug captures matched byte for byte at High and Ultra between `227b2d31` and `1b15607f`.
- Repeated the comparison at High with `./play --title-test` on `670e30fc` with and without the two menu changes against `f4d7f1d3`. A temporary capture hook used the settings buttons to select each controls page. The opening, title and all six controls pages produced identical PNGs. The hook stayed in the disposable copies.
- `zig test src/ui/bindings.zig` passed. With a forced Ctrl default for descent, the native compile still succeeded and the WebAssembly compile failed with ReservedKey. The shipped defaults compiled for both.
- `zig build test -j2 --summary all` with a fresh `--cache-dir` passed all 686 tests at both `670e30fc` and `f439bfbc`. Used the [browser compiler flags](../../tools/standalone/web/package.py) and validated the emitted modules with Node's `WebAssembly.validate`. Adding only the browser binding guard left the module byte-identical.

## Left

No outstanding work. The visual comparisons covered Linux desktop. WebAssembly checks covered compilation and module validation. No browser playthrough or whole-game frame rate measurement.
