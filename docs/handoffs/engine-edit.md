# Zig dynamic world editing

Status: open

## Done

Codex@cloud-6d6f claimed item-68 in `350a05c7`. `2cb43fed` added the viewer launcher to the claim. Added source-layer restoration and simulation ownership for changed landscapes.

## Measured

The synthetic map retained every byte after restoration and a second bake, including manual and open gates.

## Choices made

Apply changes to private map layers and publish a rebuilt world between ticks. Keep existing capture input immutable.

## Tests

Seven map tests and all 131 current standalone root tests passed.

## Left

Integrate and verify terrain, transport, scenery, fence and route changes in the CLI and viewer.
