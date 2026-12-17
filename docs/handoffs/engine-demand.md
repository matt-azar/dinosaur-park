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
