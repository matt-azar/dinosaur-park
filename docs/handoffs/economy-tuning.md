# Economy tuning

Status: open

Matt (2026-12-21 17:06 UTC): "I want it to be a challenge that feels interesting and rewarding to create a profitable park. There shouldn't be a simple easy strategy nor a single dominant strategy." At 17:34 UTC he approved the whole staged plan and said the Showcase does not matter (it goes away with 1.0).

Plan and baseline measurements: [Park economy: measurements and tuning plan](https://claude.ai/artifact/UN52tLLdFezsMHDUVghkKv). Item: item-211 (risk: simulation).

Overlap: item-142 (Grok Build, comparison pass) claims all of `src/game/`. Under rule 13 the economy edits in `src/game/economy/` and `src/game/visitors/` land as separate, independent commits, noted in `docs/handoffs/comparison-pass.md`.

## Done

Nothing yet.

## Measured

Baseline at dev b97deb6 (before any change):

- Fresh park (park mode, seed 12345, Small, $250k, scripted player, 30 days): all 12 strategies lose $2k-8k a day.
- Staffed Park (starter): -$5,600 a day.
- Showcase: +$52k a day (seed noise about +-3k). Fee $450 +74%, full-price concessions +28%, all campaigns +55%. Decor, platforms, towers, souvenir shops, the resort and loans add nothing or lose money.

## Choices made

None yet.

## Workarounds

## Tests

## Left

1. Stage 1, data: upkeep by species, loan interest, bred sale price, early fixed costs, billboard price.
2. Stage 2, formulas: ticket against park value and paid from the purse, discounts that bring families, a tapering variety bonus, soft service prices, honest marketing.
3. Stage 3, amenities: wider exhibit draw, decks and decorations with real effects, hotel lodgers who spend.
