# Compile-time map geometry and data checks
Status: open

## Done

- Claimed the save, game and WebGL files in `39399697`. Item-126 narrowed its HUD scope in `ed930f31`, freeing `overlay_shapes.zig` for `bd136fe0`.
- Shared the optional checkpoint fields between both codecs. Checked controller tags, scenario definitions and campaign offers at compile time.

## Measured

On dellpc with Dinosaur Park 0.4.0-beta.1 and Zig 0.17.1, all 8,192 subsets of the 13 optional fields with and without commands matched the `bd136fe0` writer byte for byte. The new reader recovered the expected fields and scenery in all 16,384 cases.

## Choices made

Keep the mandatory scenery section separate from the optional scenario section. Both use SCN1 in their respective positions. Pin the checksum of a fully populated fixture from the previous writer. Check the whole backing range of nonexhaustive enums and the declared values of exhaustive enums.

## Tests

Use the [isolated profile](../testing-flags.md). Local evidence is in `~/.cache/dinopark/agent-user/codex-comptime/item127` on dellpc.

- `zig test src/game/visitors/visitor_codec.zig` passed both cases.
- The portable unit target passed 49 focused checks covering scenarios, saves and controller tags. The disposable comparison under `compare` used the original encoder with the same capture type and populated each present field with its name.

## Left

Map circles, WebGL checks, integrated tests and independent review.
