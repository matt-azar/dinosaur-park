# Zig dynamic world editing

Status: open

## Done

Codex@cloud-6d6f claimed item-68 in `350a05c7`. `2cb43fed` added the viewer launcher to the claim. `6f08eeb1` added source-layer restoration and simulation ownership for changed landscapes. Subagent terrain_edit implemented rectangular raise, lower, level and smooth tools.

## Measured

The synthetic map retained every byte after restoration and a second bake, including manual and open gates.

## Choices made

Apply changes to private map layers and publish a rebuilt world between ticks. Keep existing capture input immutable.

## Tests

Seven map tests and all 131 current standalone root tests passed. All 15 ground checks passed, including rejected floods, locked corners, rollback and allocation failures.

## Left

Integrate and verify terrain, transport, scenery, fence and route changes in the CLI and viewer.
