# Compile-time checks and HUD icon lookup
Status: open

## Done

- `177d38ff` claimed the three files after item-124 landed manual save replacement in `7472c257` and narrowed its scope in `e2313f97`.
- Implemented the shared slot header field list, collision dimension checks and static HUD rectangle map in Dinosaur Park 0.4.0-beta.1 with Zig 0.17.1.

## Measured

On dellpc the starter park reached tick 4,220 with byte-identical checkpoints before and after the changes in the first comparison. The one-worker run matched a four-worker restart at the halfway point.

## Choices made

Keep the explicit tag, label and reserved word validation in the slot reader. Check fixed headers with known checksums, since a shared field list could reorder two equally sized fields and still round-trip successfully. Keep unknown HUD icons blank.

## Tests

The focused Zig run passed all 52 checks including imports, slot recovery, confirmed overwrite, growth, HUD drawing and every named icon. Ran `park starter`, `park run` for 900 ticks or twice for 450 ticks, `cmp` and `park verify` on a disposable profile.

## Left

Verify the merged source with the full Zig tests, check the viewer and web build, and review the save changes independently.
