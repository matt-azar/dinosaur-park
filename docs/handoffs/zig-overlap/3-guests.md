# Guests and visits: engine/ against the shipped game

Read-only comparison, dev as pulled 2026-12-16. Paths are relative to the repository. "Game" means what ships: GDScript plus `native/src`. "Engine" means `engine/`.

## The short answer

There is only one Zig copy of the guests' per-tick row work: needs, timers, walking, following, crowd index and the per-animal sight test. It lives in `native/src/guests.zig` and `guest_kernel.zig`, and engine/ already calls it through `park` (`engine/guests.zig:8`, `engine/visitor_viewing.zig:178`). Pool-5 and pool-6 (GuestKernel 8) moved sight lines, memory codes, thought budgets and placements into the native kernel. Those are building blocks. The decisions stay in GDScript (`docs/perf/guests.md:70`, `:94`, `:110`). So guest **decisions** have two copies, not three: GDScript `Visitor`, `Party`, `ParkSim` and `ShopItems`, and engine `visitor_*.zig`.

The engine's visitor layer is a mix. Arrivals, party make-up, the mood formula, prices as guests judge them and the resort's nights are ports of the game's numbers with features left out. Destination choice, queues and capacity, litter and the park rating are the engine's own designs. Rule of thumb: keep the game's behavior everywhere. Two places where the engine's version is clearly better are marked **Matt's pick**.

## Overlaps

### 1. Needs, timers, movement, following, crowd index (already one implementation)

| | Where |
|---|---|
| Native (shared) | `native/src/guests.zig:379-410` `needs` (hunger 1/220, thirst and bladder 1/200 a second, 0.35 aboard, energy by `TIRE`, ×2.5 fleeing). `guest_kernel.zig:576-605` (`needs` plus thought budget), `:616` `step`, `:726` `index` |
| Game host | `scripts/park_sim.gd:144-193` (`every = clamp(0.25*speed, 0.5, 1)`, `budget = max(8, ceil(n*dt/every)+2)`, a quarter of that on a gate-report tick, `starts = max(3, ceil(n/100))`) |
| Engine host | `engine/simulation.zig:175-182` (`budget = max(8, (n*2+14)/15+2)`, `starts` the same). `engine/guests.zig:120-135`, `:267-275` (`every` fixed at 0.5, no quarter budget) |
| GDScript reference | `scripts/entities/guest_draw.gd:308` `needs_gd` and the other `*_gd` functions |

- **Differences.** The kernel is the same code. Only the host's parameters differ. The engine copies the budget at `every` = 0.5 but keeps `every` at 0.5 at 4× speed, and it has no gate-report quarter. That is harmless today, because the engine ignores `THINKS` for decisions (`engine/visitors.zig:122-150` reads only `LITTERED` and the step codes). It runs its own once-a-second-per-party schedule instead (`engine/visitors.zig:59`).
- **Port or independent:** shared kernel.
- **Tests.** Game: `guesttest` (kernel against `*_gd`), `tickguests`, `threadguests`, `nativetest`/`nativeshow`, `movetest1/2/4`, `crowdtest`. Engine: `engine/guest_test.zig` (6 tests), and `verify` replays 60 ticks of captured game rows (203,580 field checks).
- **Keep:** the game's host formula. When merging, one Zig host function should own `every`/`budget`/`starts`, with the speed as a parameter.

### 2. Arrivals and demand (cap, rate, soft top end, admission)

| | Where |
|---|---|
| GDScript | `scripts/park_sim.gd:16-39` (constants), `:260-291` `_arrivals`, `:354-357` `eased`, `:374-467` `report`, `:472-510` `spawn_party` |
| Engine | `engine/visitor_arrivals.zig:296-369` (`countExhibits`, `demand`), `engine/visitor_people.zig:14-22`, `:24-73` `admit`, `:77-111` `arrivals` |

- **Same.** Base cap 1.5 + 1.4·attraction, rate 0.004 + 0.005·attraction, variety +0.15 a species, 0.7 per animal past the top of `social`, strongest counted first. The soft top end bends at 200 with span 250 and eases the rate by the same share. Cap and rate are per entrance. Rating factor 0.4–1.4 (the engine's `0.4 + score` with score 0..1). Price factor `clamp(1.6 − mean/(anchor·1.3), 0.1, 1.3)`, with the mean ticket over the 2,475-slot age mix (`engine/prices.zig:121-126`). The waiting party keeps its place. Up to five rerolls skip a party bigger than the cap. The cap counts day guests only. Newborn wow is `1 + 0.5·buzz·(1 − age/2)`.
- **Engine lacks:**
  - The exhibit-card draw multiplier (`Exhibit.of_dino(d).draw()`, `park_sim.gd:384-385`), holding pens and hidden pens.
  - Marketing (`draw_factor`, applied before the bend, `:455-457`).
  - Storms (×0.55, or ×0.3 when severe, `:449-451`).
  - `Marketing.on_arrival` and the launch-flop thought.
- **Other differences:**
  - The engine adds the whole second's credit on second boundaries and caps credit at 10,000. The game adds `rate·dt` every tick.
  - Gate choice: the engine uses a keyed roll between two gates, the game a pick from its stream among the open gates.
  - The engine makes one ledger posting a party. The game earns `Tickets` per person.
  - The engine rebuilds `buzz` from release order (`visitor_arrivals.zig:321-334`). The game stores it at hatch (`dinosaur.gd:730-735`), so the two drift once an older animal dies.
  - The engine tests "newborn" as `age < 2 and growth < 1`. The game uses the `hatched` flag.
- **Port or independent:** a port of `ParkSim.report` and `_arrivals` with the inputs above removed. The header comment says so (`visitor_arrivals.zig:356`).
- **Tests.** Engine: 2 tests in `visitor_arrivals.zig:490-564`. Game: `simtest`, `scratch` (books), `tickettest`, `parktest`, `marketingtest`, `exhibittest`, `breedtest` (buzz).
- **Keep:** the game's. When it moves to Zig, the engine's `countExhibits` is a good shape to start from. It must take the card draw, marketing, storm and stored `buzz` as inputs.

### 3. Party make-up and the member roll

| | Where |
|---|---|
| GDScript | `scripts/entities/party.gd:15-30` KINDS, `:95-141` `roll`/`_sexed`, `:144-179` `cast`. `scripts/entities/taste.gd:39-45`, `:87`. `scripts/entities/visitor.gd:63-67` AGE_TRAITS, `:514-554` `setup` |
| Engine | `engine/visitor_arrivals.zig:65-80`, `:103-118`, `:120-139`, `:162-197`, `:203-242` |

- **Same.** The 14 KINDS weights. Paired sexes and the unpaired male shares (from `NpcProfile.MALE_SHARE`). Taste weights. Cash: child 30–120, local 120–500, tourist 500–2,800, seniors ×1.2. Tourists 45%. Starting needs, think and wait offsets. Visit length 0.5–1.1 days, ×0.85 for a senior leader. Speed, tire and scale by age.
- **Differences:**
  - **RNG.** The game draws everything from one sequential stream, `Visitor.rng` (seeded at `park_sim.gd:116` and not saved). The engine uses counter-keyed generators: seed, party sequence, tick and purpose (`visitor_arrivals.zig:89`, `:164`, `native/src/world.zig:39`). With keys, a restart or a reordered thought budget does not shift later decisions. The engine checks this across a restart and 1–8 threads (`engine/visitors.sh`). The game re-seeds on load, and the 2026-12-15 budget change "shifted seeded decisions".
  - **Game only.** Marketing party and taste weights, names, surnames, backgrounds, followers sharing the leader's `max_time` and purse. The engine pools the purse too.
  - **Gait.** The game hashes the guest number. The engine rolls it.
- **Port or independent:** a port, with numbers matched step for step and a different RNG.
- **Tests.** Engine: `visitor_arrivals.zig:375-477`. Game: `partytest`, `tastetest`, `peopletest`, `marketingtest`.
- **Keep:** the game's numbers and features. **Matt's pick:** adopt keyed, per-party random numbers for guest decisions when they move to Zig. Every seeded outcome changes once, but saves and budgets stop perturbing the stream.

### 4. Happiness, feedback and price-as-value

| | Where |
|---|---|
| GDScript | `scripts/entities/visitor.gd:1477-1549` `_update_happiness`, `:1552-1553` `excitement_cap`. `scripts/game.gd:826-871` constants, `:1028-1051` `felt_worth`/`ticket_value`/`purchase_value` |
| Engine | `engine/visitor_mood.zig:88-162`, `engine/visitor_people.zig:140-163` |

- **Same.** Base 0.4 plus 0.45·e plus amenity up to 0.2. Amenity gains for food, meal, drink, restroom, souvenir, view and tour. Museum +0.25 excitement. The ticket-value bargain is capped at 0.1, with poor value at 1.5× worth (most 0.0625) and the scale 2.4. Gripes cost 0.01 each, up to 0.03. Needs over 0.7 (energy under 0.25) cost ×0.6. Crowding is `(c − 2.5)·0.06`, at most 0.08. Litter is `min(x·1.5, 1)·0.12`. Sent home costs 0.05.
- **Engine lacks:** taste amenity and scenery multipliers (and the family's extra room), the Scenery part, the whole Safety part (guards, rowdy guests, fear, dead or sick dinosaurs, no help), the Weather part, meeting the owner, launch flop, play per kind, the kill cap (`Taste.KILL_CAP`).
- **Different inputs.** In the engine, "litter" is the park-wide count over path cells. The game's is each guest's own exposure (`dirt`, `visitor.gd:1362-1369`). The engine keeps one primary thought. The game keeps a set of thoughts that feed `Game.record_feedback`, the Feedback window and Guest Services reports.
- **Museum and the cap.** In the game, any later sighting clamps excitement back to `excitement_cap()`. A museum's +0.25 above the species cap is lost at the next glance (`visitor.gd:1354-1355`, and the learner bonus at `:1255`). The engine keeps it (`visitor_mood.zig:90-95`, with a test at `:173`). **Matt's pick:** take the engine's rule (`max(e, min(cap, e + gain))`) into the game. It is a one-line fix. Guests who visit the museum rate higher, so `TICKS` changes.
- **Port or independent:** a port of a subset.
- **Tests.** Engine: 8 tests in `visitor_mood.zig`. Game: `simtest` (feedback), `tickettest`, `tastetest`, `scenerytest`, `securitytest`, `cleantest`.
- **Keep:** the game's.

### 5. The park rating that feeds arrivals

- **GDScript:** `scripts/game.gd:1719-1737`, the mean happiness of the last 50 guests to leave, ×5.
- **Engine:** `engine/visitor_records.zig:227-235`, the mean current rating of everyone in the park, else a running mean of the last 100 to leave (`visitor_people.zig:165-170`).
- **Independent.** Goals, exercises and achievements use the game's rule (`rating_counts`). **Keep the game's.**

### 6. Viewing animals: sight lines, sightings, memories, excitement

| | Where |
|---|---|
| Native (shared) | `native/src/guests.zig:1128-1207` `ExhibitView.look`, `native/src/map.zig:1575` `sight` |
| Game wrapper | `native/src/guest_kernel.zig:440-502` `visibleSlots`/`observe`. `scripts/entities/visitor.gd:1205-1263`, `:1325-1355` |
| Engine wrapper | `engine/visitor_viewing.zig:41-51` `excite`, `:88-123` head heights and `showing`, `:128-214` `observe`. `engine/visitor_service.zig:31-45` `watch`. `engine/visitors.zig:59-66` |

- **Same.** Each animal's test is the shared `look`: range, terrain and tree sight, show, and diet by taste. Gain is 0.012 × bonus × strength, damped by `(1 − e/cap)`. The cap rises from 0.55 to 1.0 ×1.2 over four species. Rides and platforms give ×2.
- **Engine differs:**
  - It keeps only the single best animal a glance (new species first). The game sums every animal in view.
  - No `_thrill` age factor (child 1.25, senior 0.9). The learner gets +0.05 at the first sighting, where the game waits for 5 s of watching.
  - Walkers get 0.35 s of watching a game second (`visitors.zig:62`). The game gives the full thought time with the map's viewing bonus.
  - Its own `showing` table (`visitor_viewing.zig:106-123`) drops the game's unhappy ×0.7 and giant-browse factors (`dinosaur.gd:771-779`), and head heights are hard-coded where the game reads `model.head_height()`.
  - It ignores dead and sick codes and spectacle moments, and passes a throwaway `Watch`, so its guests don't feed the exhibit visibility rows (AnimalKernel 17) that the exhibit card reads.
- **Port or independent:** shared core, independent wrapper.
- **Tests.** Native: `guesttest` (`observe_gd` reference), `sighttest`, `exhibittest`, `showtest`. Engine: 5 tests in `visitor_viewing.zig`.
- **Keep:** the game's `GuestKernel.observe` path. Delete the engine wrapper and its copied head and show tables.

### 7. Where to go next: destinations, needs, passing stops

| | Where |
|---|---|
| GDScript | `scripts/entities/visitor.gd:2312-2374` `_choose_destination`, `:2391-2431` `_pressing_need`/`_seek_needs`, `:2535-2577` `_exhibit_spot`, `:2666-2727` `_go_to_service`, `:1597-1636`, `:1653-1860` (`_passing`, impulses, `_carry_on`). `party.gd:262-288` `pressing` |
| Engine | `engine/visitor_decisions.zig:92-291` |

- **Shared numbers.** The urgent thresholds (0.65, 0.62, 0.62, energy under 0.3), the passing thresholds (0.45, 0.4, 0.3, eased 0.04 a pass), the 12 m passing reach, the impulse table, the family ×1.5 and the 60 s impulse gap.
- **Everything else is independent:**
  - The engine scores every venue (`weight / (1 + 0.012·steps + 0.07·queue)`) with made-up weights: new species 4, tour 6/3.5, museum 5.5/2.2, play 5/2.5, room 4/2.
  - The game runs a probabilistic cascade: souvenir, play, museum, tour, view, then 80% an exhibit spot by wow, taste and shows, else a stroll scored by distance, crowd cost and area pull.
- **Engine lacks:** storm shelter, buses and the ride out, shows, crowd cost (`ParkSim.crowd_cost`), area pull, distance cost by time left, flight and panic, guards, emergencies, broken buildings.
- **Port or independent:** independent.
- **Tests.** Engine: 1 unit test, plus `visitor_test.zig:212` (the detour resumes). Game: `partytest`, `showtest`, `bustest`, `buslinetest`, `medtest`, `securitytest`, `venuetest`, the simtests.
- **Keep:** the game's.

### 8. Queues, service and need relief

| | Where |
|---|---|
| GDScript | `scripts/entities/visitor.gd:3067-3150` `_arrive`, `:2088-2110` `_begin_service`, `:2125-2151` `_finish_wait`, `:2218-2283`, `:3310-3335` (tour). `scripts/entities/needs.gd:59-83` `serve` |
| Engine | `engine/visitor_service.zig:47-69`, `:120-139`, `:148-243` |

- **Same.** Relief: meal 0 hunger and thirst and +0.35 energy, rest +0.5, room 1.0. Durations: 4 s, meal and rest 10, museum 15, play 14, room 25. Tour patience 80 s. Followers join only if they want the service (`_wants`).
- **Differences.** The engine gives every venue a FIFO queue with 30 s patience and a capacity (`2·w·d`, at least 5; tour 12; resort 24). Ordinary shops in the game have no queue or capacity, and only the safari and balloon queue. The engine's safari is a 45 s timer with +0.2 energy, which the game doesn't have (the game's is a real vehicle ride). The engine has no viewing-deck walk time, no shelter and no first-aid trips.
- **Keep:** the game's. Per-venue capacity and queues are a gameplay change. Offer them to Matt only if he wants busy stands to matter.

### 9. Purchases and prices as guests see them

| | Where |
|---|---|
| GDScript | `scripts/entities/visitor.gd:2021-2033` `price_limit`, `:2045-2065` `_accepts_price`, `:2154-2181` `_browse`. `scripts/shop_items.gd` (`choose`, `basket`). `visitor.gd:3188-3299` `_consider_resort`/`resort_plan` |
| Engine | `engine/visitor_sales.zig:24-60`, `:120-167` `browse`, `:171-198` `room`, `:202-251` `quote` |

- **Same.** `price_limit`: fair price × wealth 1.3 for a non-child tourist × `(1 + 0.4·(happiness − 0.3))` × 1.4 when the need is over 0.85. The basket's mood, fit, reach, odds (at most 0.97), up to three items and another item at 0.35·mood. The resort's chance and nights (1 + enjoy + novelty + tourist − price penalty + bargain, locals 1, at most 5, 90% of the purse).
- **Differences:** no mascot price or pull. The whole party must afford view, museum and play too (the game: only tour and balloon). "Overpriced" is marked on each buyer (the game: the leader). The resort is booked from a destination score (rating over 0.52, under 160 s left), where the game considers the nearest resort once, at 70% of the visit. The engine's rating stands in for `happiness`.
- **Port or independent:** a port of the formulas with a different trigger. Prices and books belong to another agent (`engine/prices.zig`, `finance.zig`).
- **Tests.** Engine: 6 tests in `visitor_sales.zig`. Game: `shoptest`, `tickettest`, `lodgetest`, `marketingtest`.
- **Keep:** the game's. The engine's pure `quote` is a good Zig shape if purchases ever move.

### 10. Leaving, closing and a lost leader

- **GDScript:**
  - Leaving: `visitor.gd:1454-1463` (time up, exhausted, or happiness under 0.15 after 60 s) and `:3339-3404`.
  - No route out: the guest leaves the park at once (`_exit_park`).
  - Leader lost: the next Adult, then Senior, then Child takes the purse (`party.gd:411-431`).
- **Engine:**
  - Leaving: `visitors.zig:33-54` and `:83` (time up or closed only).
  - No route out: the party waits 15 s for a repair, then is escorted.
  - Leader lost: the next member in order takes over, whatever their age (`visitor_people.zig:186-212`).
- The "sent home" rule (more than 30% of the visit left) matches.
- **Keep:** the game's. The escort wait is a small realism gain, and Matt's choice if wanted.

### 11. Litter

- **GDScript:** `visitor.gd:752-755` (a wrapper goes to the bin unless `litter_pressure` says the bins are full) and `:1362-1373` (exposure, random drops). Uses the map's litter grid (MapKernel 14) and cleaners.
- **Engine:** `visitor_people.zig:214-234`. One entry a cell, at most 1,024, never swept, and the drop does not check the bins.
- **Independent.** **Keep the game's.**

## Commits since 2026-12-15 that touched `native/src/guest*.zig`, `rows.zig` or `spatial.zig`

| Commit | Whose | What | Shipped behavior |
|---|---|---|---|
| `0bfb64dc` | Engine, item-57 (Codex@cloud-35d9) | `gd` imports become `storage.zig`'s `host`, and `jobs.each` runs in order when not in Godot (also `animals.zig`, `jobs.zig`) | No change. Inside Godot `is_godot` is true at compile time, so `host` is still `gdext` and the threaded path is unchanged |
| `11925d9c` | Engine, item-57 | `guestViewPosition` is looked up through the root, and `main.zig` re-exports the same `AnimalKernel` function | No change. Same function in the extension |
| `a58f2770` | Pool-6, game work | Thought and start budgets, routine poses and party placements move into GuestKernel 8 | Meant to be none. 1,500-tick showcase and `--rowsum` identical (`docs/perf/guests.md:164-206`) |
| `28e7c3b2` | Pool-5, game work | Sight lines, memories and dinosaur visibility move into the kernels | Meant to be none. Same checks |
| `2ae41773` | Codex@mjapc, game feature | Guests yield to vehicles at crosswalks | Yes, on purpose: a game feature, not engine work |

`c4636d6b` (engine) changed `native/src/animals.zig`, which belongs to the animals area.

## Only one side has it

- **Engine only:** VIS1 visit-state codec (`visitor_codec.zig`), per-venue counters and an event stream, the wander controller for captured parks (`guest_routes.zig`), the CLI and SDL inspection panel.
- **Game only:** buses and the ride out, shows and moments, panic, guards, emergencies, storms and shelter, marketing (campaigns, launches, mascot), names and backgrounds, decks, seats and play drawn, Guest Services reports and the Feedback window, scenery, grass, gardens and wild animals, exhibit cards, the Unmet needs overlay, the `--disperse` exit log.

## Speed (structure only, nothing measured)

The engine decides once a second per party in Zig (venue scan, 16-cell stroll sample with sight queries). The game thinks twice a second per guest in GDScript within a budget. The engine is cheaper per decision, but it is a different model.

## Bottom line for the merge

Keep the shipped game's behavior in all 11 overlaps. The row kernel is already one copy. Delete the engine's visitor decision layer, or keep it only as a harness. Port the game's GDScript decisions into Zig step for step under the `TICKS` rule, using the engine's data shapes (`Party`, a pure `quote`, `countExhibits`) as scaffolding. Two items for Matt to decide: keyed per-party random numbers, and keeping museum excitement above the species cap.
