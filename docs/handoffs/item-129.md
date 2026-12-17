# Compile-time rendering, controls, fonts and staff records
Status: open

## Done

- Claimed the two rendering files in `363e7d76`. Item-128 released the staff codec, bindings and font in `dd68285b`. The two management files wait for the Clay edits.
- Precomputed the common ring and latitude directions and the fixed height and brush inputs for landscape paint.

## Measured

The three height grids hold 3,118 floats. The 32 × 32 brush grid stores seven floats per cell. The combined input data occupies 41,144 bytes.

## Choices made

Keep a shared runtime path for uncommon subdivision counts. Preserve the exact seam and pole positions. Leave the per-pixel brush blending and interpolation in the startup pass.

## Tests

Use the [isolated profile](../testing-flags.md) on dellpc with Dinosaur Park 0.4.0-beta.1 and Zig 0.17.1. Local evidence is in `~/.cache/dinopark/agent-user/codex-comptime/item129`.

- `zig test src/presentation/rendering/mesh.zig` passed all three cases, including the uncached 11 × 7 ellipsoid and 11-sided cone.
- `zig test src/presentation/rendering/land_paint.zig` passed texture wrapping and channel checks.

## Left

Complete the controls, font and staff work, compare old and new outputs and verify the integrated builds.
