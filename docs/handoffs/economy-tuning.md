# Economy tuning

Status: open

Matt (2026-12-21 17:06 UTC): "I want it to be a challenge that feels interesting and rewarding to create a profitable park. There shouldn't be a simple easy strategy nor a single dominant strategy." At 17:34 UTC he approved the whole staged plan and said the Showcase does not matter (it goes away with 1.0).

Plan and baseline measurements: [Park economy: measurements and tuning plan](https://claude.ai/artifact/UN52tLLdFezsMHDUVghkKv). Item: item-211 (risk: simulation).

Overlap: item-142 (Grok Build, comparison pass) claims all of `src/game/`. Under rule 13 the economy edits in `src/game/economy/` and `src/game/visitors/` land as separate, independent commits, noted in `docs/handoffs/comparison-pass.md`.

## Done

- ef019cf, stage 1 (data): each species has its own upkeep (`upkeep` in `data/source.json`, default 240 for old saves, $120 Edmontosaurus to $1,000 Tyrannosaurus) summed in `economy.projected` and `economy_payroll.estimate`. Loan interest 0.1% a day (`finance.interest`). Hatchery upkeep $300, Fossil Lab $450. Billboard $6,000 + $120 a day. Triceratops egg $15,000, Deinosuchus $16,000. Visitor `base_cap` 8, `base_rate` 0.012, `variety_bonus` 0.1. The harness in `tools/economy/`. `tests/operations.sh` and `data/examples/dispatch.json`: the medical call moved from tick 2060 to 2000 because the couple now arrives earlier and is on the bus at 2060.
- a1281da, stage 2 (formulas): `visitor_arrivals.fairFee` and `priceFactor` (fair ticket from draw and reviews, price factor also scales the cap), `afterTicket` (purse includes a ticket at the anchor price), `visitor_sales.dearer` (soft refusals above a fair service price), `marketing.price`/`reach` (campaigns scale with yesterday's ticket sales above $20k), fade within a day, flop launch x1. Report texts show the park's current fair ticket.

## Measured

Baseline at dev b97deb6 (before any change):

- Fresh park (park mode, seed 12345, Small, $250k, scripted player, 30 days): all 12 strategies lose $2k-8k a day.
- Staffed Park (starter): -$5,600 a day.
- Showcase: +$52k a day (seed noise about +-3k). Fee $450 +74%, full-price concessions +28%, all campaigns +55%. Decor, platforms, towers, souvenir shops, the resort and loans add nothing or lose money.

After stage 1 (fresh park, seed 12345, 30 days, `tools/economy/fresh.py`): Edmontosaurus-only +$1.4k a day from day 4, balanced +$2-3k a day from day 15, fee $450 +$5-7k a day (still dominant). Starter -$2.6k a day. Showcase $35k a day.

After stage 2 (measured with the 0.12 ticket penalty cap that was later reverted, so ratings may sit slightly higher): fresh park Edmontosaurus-only about +$1.2k a day, balanced +$3-5k a day late, staff lodge best, fee $200 worse, fee $450 about -$5k a day, herbivore spam about even, campaigns roughly even. Showcase base $50k (underpriced, factor 1.2), fee $375 $66k (the best), $450 $51k, $600 $4k, $200 $28k, full-price concessions $58k, all campaigns +13% (was +71%), no billboards $45k, services at 1.5x $45k.

## Choices made

Not yet confirmed by Matt.

- Upkeep per species roughly by size and diet (figures in Done). Bred young still sell at Matt's 1/10 of the egg.
- Fair ticket = $300 x clamp((0.85 + 0.25 log2(1 + draw/40)) x (0.6 + 0.5 rating), 0.6, 2). Price factor = clamp(1 + 1.25 (1 - mean/fair), 0.1, 1.2), applied to both rate and cap.
- Soft service refusal chance 1.5 x the share above fair.
- Campaign price x max(1, yesterday's tickets / $20,000).
- Kept 0.3.1's ticket rating penalty cap (0.0625). Raising it to 0.12 broke 11 parity cases and hurt dull parks at fair prices.
- Billboards left as they are. They still pay back in about 2.5 days on a large park, a deliberate scale investment.

## Workarounds

## Tests

- `tests/run_all.sh -q` (stage 1 passed at ef019cf, stage 2 at a1281da).
- Harness: `tools/economy/README.md`. `python3 tools/economy/fresh.py` (12 strategies on a fresh park) and `python3 tools/economy/variants.py` (one-change variants on the Showcase and starter).

## Left

1. Stage 3, amenities: wider exhibit draw, decks and decorations with real effects, hotel lodgers who spend. Measure each with the harness against the stage 2 figures above.
   Starting points: the exhibit mark scales an exhibit's draw by about 0.7-1.25 (search the exhibit card and `countExhibits` in `src/game/visitors/visitor_arrivals.zig`); the plan widens it to about 0.5-1.5 so a well-made exhibit beats a bare one with the same animals. Viewing decks and decorations currently add nothing to draw or spending (`visitor_viewing.zig`, `visitor_mood.zig`). The resort is nearly empty and its lodgers spend little (`lodging` in `visitor_sales.zig`). Rebuild the harness saves after any `data/source.json` change (saves embed their catalog).
2. Independent review (`work.py brief item-211`), full suite once, `work.py finish`.
