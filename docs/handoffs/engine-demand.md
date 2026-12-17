# Guest demand, exhibits and marketing · item 89

Status: done

## Done

Codex@dellpc, 2026-12-16. `9fc2609` added campaign billing, targeting, reputation, launches, mascot effects, the press, exit interviews and staffed reports. `baec6fa` linked exhibit cards, holding pens, native sight calculations, shows, kill reactions and viewpoints on decks, domes, buses, jeeps and balloons. This increment adds show diversions and crowd avoidance, party interests, spending and walking distance by origin, two kinds of play, local scenery, grounds care, guard reassurance, escaped-animal fear and a limited wave of panic.

`park visitors` lists demand multipliers, spending, press, campaigns, exhibit marks and causes, guest reasons, tastes, five-star histograms and staff recommendations. The command-line diagnostic includes raw comments even without an office. In-game reports update four times per day per guest services worker. A single worker gives the two leading concerns. The public rating covers 50 departures, the reason summary 100.

## Measured

Paid comparison on dellpc using the source at this increment. Start with `engine/park.sh`, seed 12345, map 128 and the standard $300 adult ticket. Advance its tick-41200 park 2000 ticks to day 7 dawn. Branch one copy with this order and one with no order.

```json
[{"tick":43200,"action":{"marketing":{"campaign":{"audience":"families","days":3}}}}]
```

The first charge was $1,500. Charges at dawn on days 8 and 9 brought the marketing ledger to $4,500. Draw rose 18% at full strength. The end event fired at 64800 and the effect faded to zero by 86400. Figures below are cumulative since opening.

| Paid park | Tick | Admissions | Tickets | Other guest spending | Stars |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before either run | 43200 | 33 | $8,625 | $4,084 | 4.846 |
| No campaign | 54000 | 41 | $10,575 | $6,382 | 4.894 |
| Families | 54000 | 47 | $11,925 | $7,252 | 4.903 |
| No campaign | 86400 | 55 | $14,175 | $8,030 | 4.640 |
| Families | 86400 | 61 | $15,225 | $9,523 | 4.668 |

The starter has no ranger station. Illness cost both branches their three animals by day 13. Extra guest revenue of $2,543 covered only part of the $4,500 campaign. The campaign branch had 16 children among the 61 interviews, compared with 11 of 55. Four guests complained of needing a drink, two of missing a seat in time. Five in each branch had been soaked. The unstaffed verges left a complaint in every exit interview.

The paired check with animal care used the same commands with these changes from the wildlife task. Widen the first level tool to 44 tiles. Add two z-axis gates of length 2 at (64,43) and (79,43). Extend the tick-3100 road to depth 44. At tick 41000 add a ranger station at (84,35) rotated three quarter turns. This retained all three species through day 13.

| With animal care | Tick | Admissions | Tickets | Other guest spending | Stars |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before either run | 43200 | 33 | $8,625 | $4,106 | 4.852 |
| No campaign | 54000 | 41 | $10,575 | $6,106 | 4.899 |
| Families | 54000 | 47 | $11,925 | $6,708 | 4.907 |
| No campaign | 86400 | 73 | $18,825 | $11,490 | 4.950 |
| Families | 86400 | 91 | $22,125 | $13,914 | 4.968 |

Here extra revenue was $5,724. After the campaign fee, cash improved by $1,224 to −$3,391. Both parks still ran short of cash. Among the 83 campaign interviews, 29 mentioned a hunt, 27 a newborn, 10 an unhappy animal and three a distant seat. These two paired runs show how the same campaign depends on what visitors can see. They are single-seed checks, not a forecast.

## Choices made

Use the shipping formulas in `scripts/marketing.gd`, `park_sim.gd`, `exhibit.gd`, `entities/visitor.gd`, `entities/taste.gd` and `game.gd`. Prices come from the catalog and marketing terms. Campaigns bought partway through a day pay on purchase and every dawn while running, as in the shipping game. A holding pen still supports care and sale. It supplies no attendance, launch, species goal or mascot.

Each party shares a line of sight per animal. Every member gets individual rewards by taste. Cached display measurements, observation totals, alarms and remembered shows persist across saves. Eight recent animal moments per visitor bound memory. The paths and crowd map are rebuilt. No change to the native kernels, dependencies or Zig version.

## Tests

ReleaseSafe visitor-root Zig filters cover pricing, restarts, invalid purchases and saves, campaign strength and stopping, mascot, launch, the interview ring, holding pens and witnessed kills. The paid opening passed its 1 versus 4 thread replay. Each campaign produced identical save bytes from a single 43200-tick run with one thread and a restart at 54000 followed by 32400 ticks with four threads. A separate sandbox check covered a launch flop. The visitor scenario checks tour service during the whole visit and light-load litter rules.

## Left

Adviser actions and full Manager and Marketing screens are tracked in item 93. No balance change was made from these two sample runs.

## Guest and survey windows

The Guest list filters live parties by rating, tourism, lodging, and departure state. A selection carries the party ID and the generation of the chosen person, so a reused visitor slot cannot hijack a selection. Each person has a stable display name drawn from the shipping NpcProfile name lists. The selected guest panel shows admission and purchases separately, party cash, departure plan, needs, travel or service, medical help, companions, species seen and comments. The Star rating tab shows the same eight factors used at departure. It calls the scoring routine on copies, so browsing cannot create a new complaint.

Guest Feedback shows the rating and five-bin departure histogram from the most recent 50 reviews. Guest Services survey results stay at the previous publication until the next sampling interval. The survey includes the ratings by interest, losses, component chart and, at two or more staff, the frequency of every recorded comment. An empty park and an unstaffed office have separate explanations.

A focused render check covered filter changes, selection and live ratings at 1280 × 720, 768 × 480 and 480 × 480. It verified that selecting a guest left the guest's simulation memory unchanged, and exercised reports with zero, one and two surveyors.

## Tickets, business records and notifications

Park & Tickets follows the shipping gate control and ticket rows. It adds the opening requirement and a route to the missing facility while the park is closed. Prices use the same choices and caps as Finances. The chart joins each of the last 60 days of peak attendance and ticket changes to its end-of-day guest rating. The building inspector uses seven completed days of receipts and actual running costs, including the building's share of role wages. A shopper is counted once even when buying several items. Item sales, customers and refusals are tracked separately, and sales history follows a moved lot.

The inspector shows live occupancy, repair jobs, contractor and relocation prices, reasons a control is unavailable, staffed roles, access and route status. Livestock feeders report current stock, release time, pause thresholds, meat demand and any offering to Moby. The live count released by a feeder follows its lot ID across a move or reload.

The notification log has its own 200-entry ring, matching the shipping count. Saving keeps the compact event fields and owned detail text, independent of rendering or draining the event stream. Staff resolutions appear dimmed. The read command acknowledges the log. Click a row to expand details and jump to the incident, subject or relevant panel. A jump checks the subject generation again and never follows a later occupant of a reused slot.

Focused checks covered a three-item purchase by two guests, a daily rollover, ticket changes, the save round trip and all building types at three window sizes. An open-park run switched a real feeder off and on, paid for a contractor, followed a notification link and reloaded the log and feeder identity. The ring check covers wrap, copies of borrowed event text, duplicate medical calls, unread counts and invalid dates.

## Fence and exhibit inspection

Click a fence edge to see section health, material, damage along the connected run, repair progress and any exhibits on either side. The inspector offers mechanic dispatch, repair and material upgrades using the ordinary work and construction commands. The price of a high-security upgrade covers only ordinary sections. A shared divider is charged once, and a changed boundary invalidates the quote. In a 104-section enclosure split with a 22-section divider, upgrading both pens cost $15,120 for 126 sections at $120 each. Upgrading seven sections with one broken cost $840 and restored full strength.

A holding pen can be temporary. In the player-built park at tick 4,380 the Edmontosaurus was wading 1.6 m below the waterline, 34 m from the closest path. No path within 40 m could see past the bank. Both platforms were outside the 28 m near range. At tick 4,545 the animal reached a visible bank and the pen went on display. The wider check also covers paths between spread-out herd members and includes height differences and bridge decks. A clear view from 32 m permits guest draw but earns no near-path credit.

Inspectors, Dave and the attendance forecast use private measurements when a paused edit, changed animal or expired sample makes the last display card stale. They never publish the new marks or change observation and show records. The gate condition counts enclosed dinosaurs even when temporarily hidden. A focused check removed every viewpoint, verified the paused forecast and animal card, then confirmed the old published mark was unchanged until the next update.

## Reading attendance and the map

The Guests counter opens Park & Tickets. F8 and the Guest list controls open the roster. The forecast explains arrivals, capacity, ticket discounts, current visitors, overnight stays, guest interests, admissions and the strongest twelve individual contributions to demand. A dinosaur's row follows it. The calculation is the same one used at the gate.

Hover the map for terrain, guest density, unmet needs, viewing, takings and staff reach. The guest layer uses each person's position in 32 m squares, including the first paused frame after a load. The needs layer follows the shipping rolling limit of 400 first complaints and discards locations older than a day. Those map marks are local and reset on loading. The viewing layer samples up to 150 paths per frame at the near range. The takings layer uses actual receipts today and yesterday. Staff reach shows clinics, landscaping and security.

Focused checks covered all six layers, zoom clipping, empty layers, adviser links, Guest Services placement, scrolling down to the last attendance row, per-person crowd counts against GuestKernel.blocks with a party across two blocks and one guest hidden, and identical save bytes before and after reading the reports.

## Livestock inspection and ranger pickup

The stock card follows `scripts/ui/hud.gd` and the ranger rules in `scripts/staff.gd` and `scripts/livestock.gd`. Pick a goat or pig to follow it or its mother, check age, condition, breeding, forage and water, or ask rangers to collect wild stock. There is no collection fee. The card reports missing crews, enclosures and access. It shows remaining meat for a carcass. The animal table does not retain a named killer.

Manual dispatch uses the permanent stock number and chooses the carnivore exhibit with the lowest stock relative to feeder capacity. Automatic collections only serve low pens. Both use the same jeep. A ranger approaches to 7 m, spends three seconds catching and chases again if the animal has moved more than 14 m away. The driver carries the animal until reaching its destination. Breaking the route releases it beside the vehicle. The optional `LIVE` record saves only occupied jeeps. A released animal keeps its number, sex, origin, age and condition.

A focused check used a seed 12345 sandbox at 128 cells with [the operations park](../../engine/examples/operations.json) open at tick 1,200. It added a wild goat, checked rejection without a carnivore, added a Deinonychus and five pigs inside the enclosure, then picked, followed and requested the goat through the card. Duplicate dispatch was refused. Full park restores before departure, during pursuit, on board at tick 1,895 and after delivery at tick 2,009 preserved a single goat. Removing the gate on board released it outside at 1,896 and recorded zero deliveries. Without the five pigs or a manual request, automatic pickup began at 1,215 and delivery finished at 2,012.

## Food stand and restaurant designs

The Amenities palette offers Brassclaw Grill, Tidewater Café and Orchard Kitchen from `scripts/world/venue_design.gd`. The wheel changes the kitchen and Ctrl + wheel zooms over the landscape. With models loaded, the cursor shows the actual kitchen on a valid site. The inspector shows the restaurant name, menu and special. Prices, customers and capacity use the regular building type. The optional `FOOD` section stores only the two alternate styles by lot ID.

A focused check used the paths and first five buildings from the operations example. The six previews resolved to six matching GLBs in `models.dp`, with a $2,500 quote for each stand and $7,000 for each restaurant. The palette produced three choices for each. A Tidewater stand and Orchard restaurant were saved during construction at tick 50. After completion, moving the stand and reloading at tick 450 preserved both choices and the correct live meshes.

## Building placement and tunnels

Placement and Move now begin at the requested rotation, then turn clockwise to find a free site facing the path or road. R selects the next legal turn. With no suitable front the tool leaves the turn alone. Even sides anchor to the first middle tile as in `BuildTool.held_origin`. This looks at the four possible footprints on the live map and leaves the transaction checks in the draft. The clean `--play-test --models none` passed with the new anchor and facing logic, including identical Continue at tick 4,380, two dinosaur species at tick 19,951 and the quoted bank, campaign and tree actions.

Choose Viewing Dome, place the proposed entrance beside a path, then click an existing dome for a $2,500 additional entrance or place a new dome for $17,500 total. Every connected entrance must stay within 30 tiles when moving. Each building has its own 50% demolition refund. When a dome goes, an entrance can serve the nearest remaining dome in reach. A disconnected entrance waits for another dome. Visitors use the entrance they chose. The inspector lists all entrances and their access.

A focused run of the open-park example started a dome and two entrances at tick 615 through the viewer tools. At the first entrance, a turn facing away from the path corrected from 2 to 0. Both deck journeys worked after reload. Removing the first entrance kept the second working. Removing the dome refunded $7,500 and left the second entrance disconnected after reload at tick 700. Building another dome reconnected that entrance. Its deck route survived a final reload at tick 800.

## Bulldoze

At brush size 1, right-click the lot marked in red to remove it. As in the shipping BuildTool an intact fence within 0.7 m takes priority. The refund and blocking reasons use the same rules as the inspector. Rectangles, including a drag that ends in the starting cell, leave buildings alone. The entrance must be moved. Damaged and breached sections remain available to the repair inspector.

A focused viewer check built the standard play-test park, dragged over a Food Stand and removed two path tiles while the stand remained, then dragged across the same single cell. A deliberate click paid the displayed $1,250. Clicking one fence removed one of 126 sections. The model pack showed the marked roof and fence. A second run with simple models checked that the entrance could not be removed or refunded.
