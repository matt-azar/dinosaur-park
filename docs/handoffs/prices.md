# Prices are a strategic choice

Status: open

Item-278. Matt (2026-12-24): "Making ticket/amenity prices cheaper seems to have very little effect on how many guests purchase. There should be real strategic consequences to lowering/raising prices." The fair price is hidden by default and studied on request by a Guest Services Office, one at a time per office. "Interest on loans is too cheap. Make it 1% per day."

## Done

- **Why prices did little.** Guests never looked at a price below fair, above fair there was a hard cutoff, and the ticket's bonus for a low price was capped at 20%, which the Showcase already had.
- **One curve** for the ticket and every amenity, and a fair price that differs from park to park ([rules](../concepts/park.md#prices)).
- **Drifting fair prices** (`prices.Guests`, `price_study.follow`), the same for every amenity.
- **Fair price studies** ([price_study.zig](../../src/game/economy/price_study.zig)), asked for in a building's panel or in Park & Tickets. Dave, the guest cards and the attendance forecast no longer reveal an unstudied fair price.
- **Loans** cost 1% a day.
- Two commits before this one: "Guests follow prices, fair prices need a guest services study, loans cost 1% a day" and "Old loans still load, a study ends with its office, and forecasts no longer reveal the fair ticket".

## Choices made

Not confirmed by Matt.

- The curve: half price draws 63% more, 10% off 13% more, 25% over 31% fewer, 50% over 56% fewer.
- Fair prices lie between 0.75 and 1.35 times the catalog price, set by the park's seed. Otherwise the starting price would always be the fair one and hiding it would mean nothing.
- A study takes one surveyor half a day (two a quarter), is free, and covers one building type or the ticket. Every answer carries its day, never updates by itself and can be asked again.
- Matt (2026-12-24) said yes to amenity fair prices that drift slowly, "with things like park rating and season". Added slow changes of taste, or souvenirs in a settled park would hardly move. Reviews move fair prices by -25% to +10%, the season by up to 18% (drinks) and taste by up to 12%.
- A park saved earlier that day, when answers had no date, keeps the prices it showed and takes the day of loading.
- Without a study the clues are sales, "N put off by the price today" and guests' remarks. Dave says only how many were put off.

## Measured

Cloud container, ReleaseSafe, one run each. Treat small differences as chance.

Showcase, 3 days, against the usual price (`tools/economy/demand.py`):

| Price | Sold at half | Sold at 1.5 | Profit a day at half | Profit a day at 1.5 |
| --- | --- | --- | --- | --- |
| Food stand | x2.00 | x0.67 | -$1,400 | +$1,900 |
| Ticket | x1.23 | x0.67 | -$33,300 | -$11,100 |

Before this work, half price sold x1.10 food and x0.98 tickets.

New park, the `balanced` strategy of `fresh.py`, 20 days: $1,500 to $4,600 a day lost on days 1 to 8, about $4,700 a day earned by day 20, much as before. A loan of $100,000 now costs $1,000 a day of that and the full $250,000 costs $2,500.

Park & Tickets, the food stand and the souvenir shop were looked at in the Godot game at 1280x720 on Low.

## Tests

```sh
tests/unit.py "price study" "interface diff" ui_fit
tests/economy.sh
tests/changed.py
tests/run_all.sh -q
```

All passed on the final code (cloud container), after merging item-276 and item-279. The souvenir shop and ticket pictures were taken just before that merge.

## Review

One independent review of the first commit confirmed the same results on one and four threads and across restarts. It found five faults: parks with an old loan failed to load, a demolished office left an unloadable save, resort guests got stuck on a dear meal, Dave blamed fairly priced shops, and the attendance forecast gave the best ticket price away. All are fixed. The fixes were not reviewed again.

A second independent review read the drifting prices (item reopened 2026-12-24) and found saves, determinism and the dated answers sound. It found Dave calling a study made today out of date, and suggesting a higher price where guests already refuse the current one. Both are fixed, with a test, and not reviewed again.

## Left

1. Matt's look, and his word on the figures above.
2. A guest's thoughts on the room price ("bargain room") still hint at the resort's fair price. Left as a clue.
