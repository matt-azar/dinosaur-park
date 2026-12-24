# The park: money, guests, vehicles and rooms

How the 0.5.0 park economy, guest behavior, staff vehicles and walk-in buildings work, and what a change can break. Prices and costs live in [source.json](../../data/source.json) (rebuild its outputs with `python3 -B data/export.py`). Differences from 0.3.1 are recorded in [engine changes](../engine-changes.md).

## Economy

Matt, 2026-12-21: "I want it to be a challenge that feels interesting and rewarding to create a profitable park. There shouldn't be a simple easy strategy nor a single dominant strategy." Test a price or upkeep change with the [strategy runs](../../tools/economy/README.md) before and after (item-211).

Arrivals and the guest limit are in [visitor_arrivals.zig](../../src/game/visitors/visitor_arrivals.zig).

- **Fair ticket** (`fairFee`): $300 x (0.85 + 0.25 log2(1 + draw / 40)) x (0.6 + 0.5 x rating), kept between 0.6 and 2 times $300. That is about $250 for a new park and $400 for a large one.
- **Tickets** (`priceFactor`): the arrival rate and the guest limit both follow the [price curve](#prices). Keep it on both, or a full park can raise its price for free.
- **Reviews** (`standing`) also scale the guest limit, x0.9 at a 0.5 rating and x1.1 at a perfect one.
- **Purse** (`afterTicket`): a guest's money includes a ticket at the $300 anchor, so a dearer ticket leaves less to spend inside.
- **Exhibit draw** (`Card.draw` in [exhibits.zig](../../src/game/visitors/exhibits.zig)): 0.5 + (mark / 10)^3.
- **Scenery** counts beside the services in a guest's rating, outside their shared cap ([visitor_mood.zig](../../src/game/visitors/visitor_mood.zig)). Under one cap it added nothing.
- **Services** ([visitor_sales.zig](../../src/game/visitors/visitor_sales.zig)): above the fair price more and more guests walk away, below it more of them come over and buy. See [Prices](#prices).
- **Lodgers** add half their arrival purse for each night (`lodgerAllowance`). Parties weigh a room over the last 240 s of their day.
- **Campaigns** ([marketing.zig](../../src/game/economy/marketing.zig)): the listed price grows once yesterday's ticket sales pass $20,000 (`reach`). The effect fades within a day of the last paid day. A launch that is not ready adds no guests.
- **Loans** cost 1% a day, rounded up (Matt, 2026-12-24). $10,000 costs $100 a day and the full $250,000 costs $2,500.
- The ticket rating penalty stays capped at 0.3.1's 0.0625. Raising it to 0.12 broke 11 parity cases and hurt dull parks at fair prices.

## Prices

Matt, 2026-12-24: "There should be real strategic consequences to lowering/raising prices." The figures are ours, not his.

- One curve ([prices.zig](../../src/game/economy/prices.zig), `demand`) covers the ticket, stands, restaurant, resort, museum, tours and souvenirs: `exp(0.65 x (1 - r^2))`, where `r` is price over fair price. Half price draws 63% more, 10% off 13% more, 25% over 31% fewer and 50% over 56% fewer. Capacity, needs and purses decide how much of that turns into sales.
- Each park's guests value things differently. A park's seed sets every fair price between 0.75 and 1.35 times the catalog's price, so the starting price is a guess. A `Guests` with seed 0 makes every usual price fair, which tests use.
- Fair prices drift, once each morning (`price_study.follow`, Matt, 2026-12-24). Three things move them: the reviews of the last three days (5% for each half star, from -25% to +10%), the season (drinks are worth up to 18% more in the dry season and less in the rains, meals and the museum 12% the other way, rides, tours and rooms 10% more when dry) and taste, which wanders by up to 12% over a week or two. All of it is worked out from saved records and the day, so nothing about today's guests is saved.
- Guests who refuse a price are counted once per party as put off. That count, sales and guests' remarks are the clues without a study.
- The fair price stays hidden until a Guest Services Office studies it ([price_study.zig](../../src/game/economy/price_study.zig)). A study covers one building type or the ticket and takes one surveyor half a day, two a quarter. Each office does one at a time. An answer is dated and stays as it was that day until the player asks again, for the ticket and amenities alike. Windows and Dave quote and compare with that answer (`studies.guests`), never with today's fair price. Nothing in the interface or from Dave may show a fair price without calling `studies` first.
- Measure a change with `tools/economy/demand.py`.

Billboards are gone (Matt, 2026-12-21: "Remove billboards entirely"). `Kind.billboard`, the model and the icon stay only so older saves can show theirs as props with no effect or upkeep. A save embeds its catalog, so old parks keep their old prices and upkeep.

### Upkeep

Matt, 2026-12-20: costs should scale with customers, and a livestock feeder should cost exactly what it releases (item-191).

- A building's daily cost is its fixed `upkeep` plus `unit_cost` for each customer, room night or animal released, `meal_cost` for each resort meal and `Item.cost` for each souvenir. The trade cost does not depend on the player's price, so a higher price is a higher margin.
- [visitor_books.zig](../../src/game/visitors/visitor_books.zig) `Supplies` collects trade costs in cents per lot. The day's close adds each lot's rounded dollars, so the treasury and the building table agree to the dollar. A lot demolished during the day still pays for what it sold. The optional `SUP1` save block holds the open day.
- A livestock feeder has no fixed upkeep and pays $200 for each goat or pig on the tick it is released (`economy.payFeeders`). Switched off, it costs nothing.
- Each species has its own `upkeep`, from $120 (Edmontosaurus) to $1,000 (Tyrannosaurus).
- Trade costs as a share of the fair price: food stand 50%, drinks stand 33%, restaurant 65%, resort room 28%, museum 10%, safari tour 16%, balloon 25%, souvenirs 25 to 55%. They follow real restaurant, attraction and hotel cost ratios.

### Figures

Headless runs at `1c6c08f` with the review fixes in `aad8d63`. The simulation is deterministic, so the machine does not matter. The harness README has the commands.

New park, seed 12345, mean daily profit on days 21 to 30 of 30 (one seed, so gaps under about $1,000 mean little):

| Strategy | Profit a day |
|---|---|
| Balanced with a staff lodge | $5,200 |
| Balanced, dearer snacks | $4,600 |
| Balanced, family campaigns | $4,400 |
| Balanced | $3,800 |
| Edmontosaurus only | $1,100 |
| Herbivore spam | -$200 |
| Carnivores first | -$500 |
| Services at the maximum price | -$5,600 |
| Ticket at $450 | -$6,200 |

Showcase, four seeds, eight days: $56,000 a day at the $300 ticket, $69,000 at $375, $62,000 at $450, $55,000 with every campaign and $35,000 with services at 1.5 times fair. Seeds differ by $5,000 to $10,000 a day, so compare several. Over eight seeds, removing the viewing platforms costs $7,000 to $12,000 a day and pricing out the resort $5,000 to $8,000. Decorations about break even.

## Guests

### Conversations

Matt, 2026-12-19: guests should talk sparingly, mainly within their own party, in real exchanges rather than single lines (item-164). The [speech tools guide](../../tools/speech/README.md#guest-conversations) owns the data, topics and pacing. [conversations.zig](../../src/game/advisers/conversations.zig) picks the partner and the talk. `speech.guestVoice` is the one voice rule for remarks, replies and conversations. A new topic needs a branch in `Context.fits`. After editing lines run `tools/speech/build.py --check`.

### Talking to people

Matt, 2026-12-20: encouragement lasts the rest of the day, and greeting guests should visibly raise satisfaction (item-188).

- An encouraged worker or vehicle crew gets +30% until the game's day counter turns over (`staff_effort.dayEnd`), not until closing time. Talking again that day changes nothing.
- `Owner.buffs` has 32 saved slots. A 33rd encouragement replaces the one that ends first.
- Greeting a guest adds 0.05 to the whole party's rating for the visit, once (`Mood.met_owner_bonus`).

### Storm shelter

Matt, 2026-12-20: "The weather shelter needs an interior" (item-201). The room mesh comes from [shelter_room.py](../../tools/environment/shelter_room.py) and its layout, blocks and places from [rooms.zig](../../data/rooms.zig) `shelter`. Change the two together.

- Capacity is 14, one per seat or standing spot. Change `visitor_service.capacity` with the places.
- Guests stay inside for 10 s, free, and gain 0.15 energy. The shelter has no staff.
- A line for shelter waits up to 300 s, where most lines give up after 30 s. With a short wait, a party that gave up was sent straight back to the same door.

## Vehicles

### Lanes, passing and parking

Matt, 2026-12-19: vehicles drive in the middle of their lanes, park off the road and go around parked vehicles.

- Routes are sequences of cells and favor the curb cell. Only driving uses the lane line: `lanePoint` in [vehicle_motion.zig](../../src/game/vehicles/vehicle_motion.zig) shifts the aim to the lane's middle. Legs still end at cell centers.
- `fixedLine` keeps the planner's cell line where a building stands within two cells. Without it a bus turning onto its lane clips the building and stalls.
- A driver overtakes a parked vehicle only on a two-way road, three to five cells across, once the other lane is clear. It waits behind a queue, or when its leg ends just past the obstacle. On paths and single lanes the older keep-right rule applies.
- Service vehicles park on open ground beside the road ([roadside.zig](../../src/game/vehicles/roadside.zig)). A stop in the road counts as 15 cells farther to walk.

### Head-on meetings

Matt approved this on 2026-12-21 (item-210). When two crews meet nose to nose for 2 s, the one with the shorter way back reverses to a cell off the other's route, waits, then plans again ([vehicle_yield.zig](../../src/game/vehicles/vehicle_yield.zig)).

- The way back is at most 24 cells. Buses and owner-driven vehicles never reverse.
- People standing between the bumpers do not start a reverse. The creep rule handles them.
- A reverse stuck for 8 s or a wait of 20 s hands back the original wait, so the old 12 s limit still ends the episode. Without that a reverse blocked from behind repeats forever.
- The reverse is saved (OPS1 detail tag `BACK`). Any new leg from dispatch must clear it.

### Long routes

Matt, 2026-12-21: "Fix long routes in huge" (item-209). [vehicle_route.zig](../../src/game/vehicles/vehicle_route.zig) searches 4,096 expansions. Halfway it builds a `Guide`, a distance map from the goal whose queue must hold every cell of the island. If the guide reaches the start, the budget grows to 6 expansions a step, at most 16,384. Skipping the guide by vehicle zone must give the same answer whether or not the zones are flooded yet, or replays part ways.

Cloud VM (four CPUs), ReleaseFast, `5e87526`, one fence across an empty 768-cell island: detours of 700 to 1,750 cells take 16 to 27 ms, open routes up to 1 ms and an impossible one 1.9 to 2.6 ms. This happens once per dispatch. It was a throwaway test, so there is no command to repeat it.

### Windows

Matt, 2026-12-20: vehicle windows should be see-through. Vehicle glass has alpha 0.04.

- In [host.gd](../../godot/scripts/host.gd) `_material`, pass `base_color` as a `Vector4`. Godot 4.7 drops a `Color` held for a `vec4` uniform when a material is duplicated, and every model then draws opaque white.
- [glass_cut.py](../../tools/environment/glass_cut.py) cuts painted windows out of the maintenance truck, old truck and helicopter. Run it only on uncut models from git history.
- Driver cabs are furnished within 40 m of the camera (`Library.furnishedCab`).

### Vehicle tests

`zig build test` does not reach the tests in `vehicle_route.zig` and `traffic_test.zig`. Add a temporary `_ = @import("game/vehicles/traffic_test.zig");` and the same for `vehicle_route.zig` to `src/unit.zig`, with a test step in `build.zig` filtered to `vehicles`.

## Viewing domes

Matt, 2026-12-20: no key hints in the tunnel, and the owner walks freely.

- The owner stands on strips along the guests' route plus the open deck ([owner_deck.zig](../../src/game/player/owner_deck.zig)). Overlapping floors are told apart by a 0.4 m height step. `deck_dist` still holds his place along the route for the tunnel light, stair camera and guests.
- Walking into the hut enters it and walking out leaves it.
- The ground under a hut is a hole, so [passage.zig](../../src/presentation/passage.zig) `nearby` must draw every tunnel within 40 m, not only the owner's. Otherwise the doorway shows the sky.

## Removed: exercises

Matt, 2026-12-20: "Remove the exercises game mode from the game completely." To bring them back, start from tag `v0.3.1`. Three leftovers are deliberate: `data/research.zig` accepts the old mode bit from catalogs in older saves, park saves write `sponsored` as null, and loading a profile skips the old award.

## Waiting on Matt

- **Economy figures.** Is a balanced new park that loses money for about its first 12 days right? Is the Showcase, which keeps about 45% of its income, too easy? The goal was 15 to 25%. The fair ticket, campaign, resort, species and building costs above are all our figures.
- **Guest talk.** Two remarks in three become a conversation when someone is within 3.5 m, then it is quiet for 45 to 90 s. Children never talk to strangers. Guests do not stop or face each other, and there are no captions. Nobody has listened to it in the game yet.
- **Greeting guests** gives +5% once a visit and cannot be renewed.
- **Storm shelter** holds 14 guests and has no attendant. Its look in the game is unseen.
- **Vehicles.** Crews park on the grass unless that adds 15 cells of walking. Buses never back up. A reversing truck turns corners a little sideways. The windows are clearer than in 0.3.1.
- **Dome tunnels and tower stairs** have not been walked by hand on a real GPU.

## Left to do

These differences from 0.3.1 were found in the December 18 comparison, which Matt ended on 2026-12-22 (item-142). Only the first was checked again in today's code. Check each before fixing it:

- An occupied tour station cannot be demolished. 0.3.1 let the trip finish first.
- Cleaners go back on patrol at once. 0.3.1 waited about 1.5 s.
- One mixed fence repair costs $210 instead of $270.
- A fence gap with a guest standing in it waits for repair, and a repair behind a blocked door is refused instead of assigned.
- Breakdown warnings have fewer wordings, and a first ranger's assignment differs.

Other open work:

- A docking truck and a bus can block each other for 12 s, then the truck jumps about 8.6 m into its bay. `vehicle_yield.zig` skips docking vehicles (item-211).
- If the vehicle with the shorter way back gets stuck, the other never tries (item-210).
- When the route after a reverse fails, the `trip_blocked` event and count are skipped. Standoffs with buses, rangers, medics, security, owner-driven vehicles or gates have no test (item-210).
- Wire the vehicle tests into `zig build test` (item-209). Detours are unmeasured on Matt's machines and on a built-up Huge park.
- The herbivore feeder costs a flat $240 whatever the animals eat, and gate tickets have no card fee (item-191).
- The rebate for helicopter meat is capped at the restaurants' fixed upkeep, not their food bill (item-191).
- A party that times out in a shelter line gives the general queue complaint, and the inspector calls the shelter busy while guests are inside (item-201).
- No replay test covers park storms since the exercise that forced one was removed. `tools/comparison/win_retry*` and some rows in `tests/fixtures/comparison/` still describe exercises.
- Dave's training questions still mention exercises and billboards. Removing them means retraining his model ([questions.py](../../tools/dave/questions.py)).
