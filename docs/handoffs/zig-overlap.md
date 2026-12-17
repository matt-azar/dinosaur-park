# Shared simulation review
Status: open

## Done

The [original comparison](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/zig-overlap.md) and [six subsystem reports](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/zig-overlap) compared two trees at `d3b3739c`. Godot has since left dev. The [repository layout](../zig-engine.md#repository-layout) and [local kernels](../kernels.md) describe current ownership. The old file-by-file merge plan has been superseded.

## Measured

The previous comparison identified differences in terrain, routing, guest decisions, animals, finance and staff movement. Those observations belong to the named commit. See the [subsequent review](engine-review.md) and [integration trials](geonomos.md) for follow-up.

## Choices made

Keep gameplay policy in [game](../../src/game/), map generation and edits in [world](../../src/world/) and reusable batch algorithms in [kernels](../../src/kernels/). Share behavior across modes. Preserve local implementations while Geonomos remains a candidate. Follow [the operating rules](../../CLAUDE.md) for any dependency or behavior change.

## Tests

Use `zig build test-core` for the independent core and [seeded restart checks](../testing-flags.md) for changes to shared simulation behavior. Record the first differing command, event or row.

## Left

- Before combining searches, compare route costs, width, turning clearance, obstacles and stable tie-breaking. Check buses, service vehicles and guests separately.
- Check long hunts in the showcase, including chases over 60 seconds and thirst during pursuit. Compare herd behavior over multiple nights.
- Verify entity removal and ownership boundaries when revisiting duplicate calculations. Keep the [license review](geonomos.md#left) with item 100.
