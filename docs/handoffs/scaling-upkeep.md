# Upkeep that scales with trade

Status: done

Matt (2026-12-20): "I want more realistic upkeep costs that scale with the number of customers and other factors that should be accounted for ... it doesn't make sense that a restaurant's upkeep would be the same on a day where it has no customers versus a day when it has many customers. Find realistic profit margins for the different building types." Then: "make the livestock feeders upkeep exactly proportional to the number of goats and pigs it releases each day, so that when it's turned off, it no longer has upkeep."

## Done

- A building's cost is now its fixed `upkeep` (open or idle: the minimum crew, power, repairs) plus a trade cost for each sale at the fair price, whatever the player charges, so a higher price is a higher margin and an idle day is cheap. New data fields in `data/building.zig`: `unit_cost` (dollars with cents per customer of the main service, per room night at a resort, per animal a livestock feeder releases), `meal_cost` (per meal at a resort) and `Item.cost` (per souvenir sold).
- Each served sale adds its cost to `Visits.supplies` (`visitor_books.Supplies`, cents per lot, `visitor_books.saleCost`), in `visitor_service.serve` and staff outings. A booking pays its nights up front, one family room a party, as the guests do. The day's total joins the upkeep line at the day's close (`economy.projected`), and each venue's books add the same lot's rounded dollars (`dailyCost`), so the treasury and the building table agree to the dollar. A lot demolished mid-day still pays for what it sold. Saved as an optional `SUP1` block in the visits state (before `WET1`), so older saves load with nothing owed.
- Livestock feeder: fixed upkeep $0, $200 per goat or pig released (`hunting.supply` counts `Feeder.released`, `economy.payFeeders` charges it on the same tick, so nothing new is saved). Switched off or paused, a feeder costs nothing.
- Build cards read "$800/day + $39 a guest", "$200 an animal", "$3,500/day + $70 a room night", "$220/day + stock". The inspector's cost hint splits upkeep, today's stock and wages.
- Commits: see `git log --grep "item-191"`.

## Figures (unconfirmed by Matt)

Real benchmarks used: full-service restaurant labor 36.5% of sales and limited-service 31.7% (National Restaurant Association, 2024); attraction cost of sales 20-40% for food and drink and 30-50% for merchandise, with in-park F&B and retail making 20-30% after staff (Attractions Management); hotel cost per occupied room about $35 for a midscale hotel, highest at resorts (Mews).

| Building | Fixed a day (was) | Trade cost | Share of fair price |
|---|---|---|---|
| Food Stand | $150 ($300) | $12 a guest | 50%: food 28%, extra staff 16%, packaging and card fees 6% |
| Drinks Stand | $100 ($180) | $4 a guest | 33%: drink 15%, cup and ice 5%, staff and fees 13% |
| Restaurant | $800 ($1,200) | $39 a guest | 65%: food 30%, staff 30%, supplies and fees 5% |
| Souvenir Shop | $220 ($480) | stock, per item | 25-55%: postcards $2, keychain $6, T-shirt $22, plush $22, guide $16, fossil $55 |
| Resort | $3,500 ($6,000) + $2,000 salaries | $70 a room night, $39 a meal | 28% of a $250 room: housekeeping, laundry, amenities, power, booking fees |
| Fossil Museum | $400 ($450) | $3 a guest | 10% |
| Tour Station | $400 ($500) | $8 a rider | 16%: fuel and wear |
| Balloon Ride | $220 + $500 salaries | $15 a rider | 25%: propane and fees |
| Restroom | $120 ($200) | $0.40 a visit | paper, soap, water |
| Fossil Dig Pit | $40 ($60) | $0.50 a child | sand and casts |
| Livestock Feeder | $0 ($500) | $200 an animal | a live goat or pig delivered |

## Measured

Showcase park, three days (ticks 90,226 to 111,826), per type, a day. Trade cost for venues is estimated from takings at fair prices (the resort's from 30% of takings); the treasury figures are the sim's own.

| Type | Takings | Before: profit, margin | After: profit, margin |
|---|---|---|---|
| Restaurants (4) | $21,140 | $15,760, 77% | $4,199, 20% |
| Food stands (7) | $7,528 | $5,604, 73% | $2,714, 36% |
| Drinks stands (9) | $4,740 | $3,304, 67% | $2,260, 48% |
| Souvenir shops (4) | $1,496 | -$69, -4% | -$63, -4% |
| Resort (1) | $5,677 | -$2,107, -36% | -$1,526, -27% |
| Fossil museum | $850 | $390, 46% | $365, 43% |
| Tour station | $917 | $350, 41% | $370, 40% |
| Restrooms (7) | 0 | -$1,400 | -$1,001 |

Livestock feeders (4): 16 animals released in three days, so about $1,070 a day against the old $2,000. Park: upkeep line $43,880 a day before, $55,500 to $57,900 after; profit $66,000 a day before, $43,400 to $49,100 after (tickets unchanged at about $74,000). The resort loses money only because it is nearly empty (about 6 of 48 rooms, the 0.5.0 hotel gap item-142 tracks): at 70% occupancy it makes about $1,400 a day (17%) and full about $4,100 (34%).

## Tests

- `zig build test`: 1,352 of 1,353; the one failure is `input_diff_test` (Shift crouch rows from 5761cc7e), failing on dev before this change. New: "trade costs count each sale at its fair cost, round once per lot and survive a save" (`visitor_books.zig`); the feeder test in `building_feed.zig` checks a switched-off feeder releases nothing to pay for. Two expectations moved with the new fixed upkeep (`economy_test`, `open_operate_test` restaurant rebate cap 2,400 to 1,600).
- Scenarios `economy visitors operations construction commands edit island` and `tests/park.sh`: all PASS.
- Save mid-day and continue across the day's close gives the same checkpoint hash as an unbroken run (showcase, 12,000 ticks).

## Edits inside item-142's claimed area

Small, independent: `src/game/economy/economy.zig`, `economy_test.zig`, `src/game/visitors/visitor_books.zig`, `visitor_records.zig`, `visitor_service.zig`, `src/game/staff/staff_outings.zig`, `src/game/dinosaurs/hunting.zig`, `src/game/wildlife/stock.zig`, `src/game/buildings/building_feed.zig` (test only), `src/game/simulation/simulation.zig` (one call), `src/tests/open_operate_test.zig`, `src/ui/palette.zig`, `src/ui/management/inspection.zig`. Item-189 (feeder lift cage) changes the feeder's look only.

## Left

- Matt to confirm the figures above.
- Not done, offered: herbivore feeder fodder by what the animals eat ($240 flat now); dinosaur upkeep by species size ($240 each now, a Thescelosaurus costs what a Brachiosaurus does); card fees on gate tickets.
- The kitchen rebate (helicopter meat) is still capped at the restaurants' fixed upkeep, not at their food bill.
- The build card text was checked as text, not in a picture.
