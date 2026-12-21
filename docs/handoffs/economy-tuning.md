# Economy tuning

Status: done

Matt (2026-12-21 17:06 UTC): "I want it to be a challenge that feels interesting and rewarding to create a profitable park. There shouldn't be a simple easy strategy nor a single dominant strategy." At 17:34 UTC he approved the whole staged plan and said the Showcase does not matter (it goes away with 1.0).

Plan and baseline measurements: [Park economy: measurements and tuning plan](https://claude.ai/artifact/UN52tLLdFezsMHDUVghkKv). Item: item-211 (risk: simulation).

Overlap: item-142 (Grok Build, comparison pass) claims all of `src/game/`. Under rule 13 the economy edits in `src/game/economy/` and `src/game/visitors/` land as separate, independent commits, noted in `docs/handoffs/comparison-pass.md`.

## Done

- ef019cf, stage 1 (data): each species has its own upkeep (`upkeep` in `data/source.json`, default 240 for old saves, $120 Edmontosaurus to $1,000 Tyrannosaurus) summed in `economy.projected` and `economy_payroll.estimate`. Loan interest 0.1% a day (`finance.interest`). Hatchery upkeep $300, Fossil Lab $450. Billboard $6,000 + $120 a day. Triceratops egg $15,000, Deinosuchus $16,000. Visitor `base_cap` 8, `base_rate` 0.012, `variety_bonus` 0.1. The harness in `tools/economy/`. `tests/operations.sh` and `data/examples/dispatch.json`: the medical call moved from tick 2060 to 2000 because the couple now arrives earlier and is on the bus at 2060.
- a1281da, stage 2 (formulas): `visitor_arrivals.fairFee` and `priceFactor` (fair ticket from draw and reviews, price factor also scales the cap), `afterTicket` (purse includes a ticket at the anchor price), `visitor_sales.dearer` (soft refusals above a fair service price), `marketing.price`/`reach` (campaigns scale with yesterday's ticket sales above $20k), fade within a day, flop launch x1. Report texts show the park's current fair ticket.
- Stage 3 (amenities) and billboard removal: `Card.draw` is 0.5 + (mark/10)^3. `visitor_arrivals.standing` scales the guest limit by reviews (x0.9 at 0.5, x1.1 at 1). Scenery sits outside the services' cap in `visitor_mood.rate`. `visitor_service.lodgerAllowance` adds half the arrival purse a night. Parties weigh a room over their last 240 s. Resort upkeep $2,000. Billboards are gone (Matt, 2026-12-21 20:06 UTC: "Remove billboards entirely"): only `Kind.billboard`, the model and the icon stay, for older saves.

## Measured

Baseline at dev b97deb6 (before any change):

- Fresh park (park mode, seed 12345, Small, $250k, scripted player, 30 days): all 12 strategies lose $2k-8k a day.
- Staffed Park (starter): -$5,600 a day.
- Showcase: +$52k a day (seed noise about +-3k). Fee $450 +74%, full-price concessions +28%, all campaigns +55%. Decor, platforms, towers, souvenir shops, the resort and loans add nothing or lose money.

After stage 1 (fresh park, seed 12345, 30 days, `tools/economy/fresh.py`): Edmontosaurus-only +$1.4k a day from day 4, balanced +$2-3k a day from day 15, fee $450 +$5-7k a day (still dominant). Starter -$2.6k a day. Showcase $35k a day.

After stage 2 (measured with the 0.12 ticket penalty cap that was later reverted, so ratings may sit slightly higher): fresh park Edmontosaurus-only about +$1.2k a day, balanced +$3-5k a day late, staff lodge best, fee $200 worse, fee $450 about -$5k a day, herbivore spam about even, campaigns roughly even. Showcase base $50k (underpriced, factor 1.2), fee $375 $66k (the best), $450 $51k, $600 $4k, $200 $28k, full-price concessions $58k, all campaigns +13% (was +71%), no billboards $45k, services at 1.5x $45k.

After stage 3, without billboards. Showcase, eight seeds, ten days, mean of the last four, profit change against the same seed (mean and standard error):

| Removed | Ticket $300 (base $53k) | Ticket $375 (base $71k) |
|---|---|---|
| Decorations (gazebos kept) | +$0.6k ± 2.1k | -$2.4k ± 2.3k |
| Viewing platforms | -$6.6k ± 2.8k | -$11.9k ± 4.8k |
| Towers and dome | +$1.8k ± 1.2k | -$1.7k ± 3.0k |
| Resort guests (priced out, building still paid for) | -$5.0k ± 2.1k | -$7.7k ± 2.2k |

Four seeds, eight days: base $56k, fee $375 $69k, fee $450 $62k, services at 1.5x $35k, all campaigns $55k. One seed differs from another by $5-10k a day, so compare several.

New park, seed 12345, 30 days, mean daily profit on days 21-30: balanced $3.8k, with a staff lodge $5.2k, decorations $3.5k, no viewing platforms $3.2k, family campaigns $4.4k, dearer snacks $4.6k, fee $200 $1.7k, Edmontosaurus only $1.1k, herbivore spam -$0.2k, carnivores first -$0.5k, a bare park without cleaning -$4.0k, fee $450 -$6.2k, services at the maximum -$5.6k. One seed, so gaps under about $1k mean little.

## Choices made

Not yet confirmed by Matt.

- Upkeep per species roughly by size and diet (figures in Done). Bred young still sell at Matt's 1/10 of the egg.
- Fair ticket = $300 x clamp((0.85 + 0.25 log2(1 + draw/40)) x (0.6 + 0.5 rating), 0.6, 2). Price factor = clamp(1 + 1.25 (1 - mean/fair), 0.1, 1.2), applied to both rate and cap.
- Soft service refusal chance 1.5 x the share above fair.
- Campaign price x max(1, yesterday's tickets / $20,000).
- Kept 0.3.1's ticket rating penalty cap (0.0625). Raising it to 0.12 broke 11 parity cases and hurt dull parks at fair prices.
- Stage 3 figures: the draw curve, the review factor on the guest limit, half a purse a night, the 240 s room window, resort upkeep $2,000.
- Older saves keep their billboards as props with no effect and no upkeep (`Catalog.parse`). They can be demolished for the usual refund and cannot be built. Those saves also keep their own resort upkeep of $3,500. The 0.3 importer leaves them out.
- Dave's training questions still mention billboards (`tools/dave/`), as removing them means retraining his model. He answers them as marketing or building questions.

## Workarounds

- `construction_test.zig` "relocating the workshop during a call" now catches the truck 0.25 m into docking instead of 1 m. The review traced why: the truck and a staff bus stop nose to nose, and after 12 s the fallback in `vehicle_dock.zig` places the truck in its bay, a visible jump of about 8.6 m.

## Tests

- `tests/run_all.sh -q` (stage 1 passed at ef019cf, stage 2 at a1281da).
- Stage 3 and billboards: every step of `tests/run_all.sh` passed at the final code (d8dbc571 plus the review fixes, before the last rebase). After the rebase the engine and importer were rebuilt, and importing `assets/parks/showcase.json` gives 159 lots without billboards. No screen was looked at.
- Harness: `tools/economy/README.md`. `python3 tools/economy/fresh.py` (12 strategies on a fresh park) and `python3 tools/economy/variants.py` (one-change variants on the Showcase and starter).

## Left

- A docking truck and a bus can block each other for 12 s. `vehicle_yield.zig` skips vehicles that are docking, so the standoff handling of item-210 does not cover it. Older than this work, not fixed here.
- Matt's verdict on the figures in play.
- Accept targets not met: the Showcase keeps about 45% of its income, above the 15-25% goal, and a balanced new park loses money for its first 12 days or so (Edmontosaurus only turns a profit by day 5).
