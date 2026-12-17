# Standalone staff and transport · item 91
Status: done

Codex@dellpc working under the shared standalone engine claim.

## Done

Compared the standalone roster, shifts, duties, dispatch, routes and OPS1 records with the shipping staff, grounds, medical, security and vehicle controllers. Coordinated visitor incidents, staffing counts, animal care, finance and flight transforms with the other milestone owners.

`9fc2609` implemented patrol proximity and staffed-post coverage, theft charges and prevention, witnessed incidents and eight-second foot responses. Landscapers choose gardens, paths and then verges, walk on open ground and mow on the seasonal clock. Garden records follow lot IDs. Cuts update the live map and the saved MAP1 plane without a graph rebuild. Medic and security carts plan around buildings on dry ground before falling back to staff paths. The public operations inspector shows services and per-site care and prevention.

`2d094df` added timed emergency causes, saved witnesses and assisted walks, treatment on site, transfer by buggy, failure and guest departure, and guard protection during escapes. Rangers reserve one patient per crew, prioritize escaped carnivores, other loose animals, sickness, requested sterilization and wild livestock. A closed enclosure without a gate blocks ground dispatch. Route motion calls the shared gate controller. A sleeping escapee can be escorted home when the enclosure is repaired and a gate is reachable.

`bf2d0cf` added air response. A helipad now supplies a rescue helicopter. The crew compares critical response times with the buggy, gives medical calls priority over unladen wildlife flights, transports the party to a clinic or the mainland and can recover a sleeping animal. Both kinds of flight survive a checkpoint. A medical emergency cancels a walk to a bus or a place in the queue without touching occupied buses. An immediate or untreated visitor fatality promotes any surviving partner and charges the catalog compensation once.

`508e474` added off-duty visits. A commuter can now leave a lodge or hotel on a break, or visit a nearby venue on the way home. The stay timer and destination survive reload and a worker going back on shift can turn around. A purchase is included in venue sales, income, wear and total spending. The operations report separately lists outing receipts and active destinations.

`b9d8b8d` added rotated garage geometry and the placement and driveway checks. The motion pass put each workshop truck and ranger jeep in a separate bay, with a straight reverse onto the apron, a choice of swept turns on return and a nose-first final approach. Service routes now keep stopping crews clear of a breach. A ranger previously blocked a mechanic from repairing the very fence the ranger was waiting on.

## Measured

In the operations park, security prevented losses at both the souvenir shop and fossil museum. Removing the crew made those two losses cost $6,000 in total. The same park exposed a buggy stuck at a narrow path bend. The new dry-land route restored pickup.

The 18,561-tick dispatch scenario recorded 76 handovers, 23 tours and 179 boardings. All five player orders completed. Security handed off a blocked cart call to a guard on foot. The same park mowed 138 grass blocks and tended eight gardens. The active cleanup team kept guest numbers below the litter threshold.

## Choices made

Keep staff work and transport inside the standalone simulation tick. Save decisions, assignments and costs with OPS1. Rebuild spatial indexes from registry positions. The shipping game supplies the rules and prices.

## Tests

The focused operation_test, staff_duties and vehicle_motion run passed all 42 entries in an isolated Zig cache, including save and reload after mowing, theft and response.

Ground emergency and gate checks passed, including treatment after losing clinic access and a gate reopening for a sick animal with a pending sterilization. The revised operations.sh selects a real bus boarding, clinic transport and safari from the event log. It passed with byte-identical checkpoints and event history in one-thread and interrupted eight-thread runs.

A later flight and visitor pass completed 78 handovers, two tours, 286 boardings and the five requested jobs in the same interrupted replay. Cutting a road alone interrupted a real trip, released the family and restored service once rebuilt. A test fixture now resets and reloads the whole native map before resuming, preventing later grass cuts from leaking into earlier checkpoints.

The shift and outing pass ran 41 focused entries and the same 18,561-tick replay. It recorded 79 handovers, 19 outings, $132 of staff purchases and 296 boardings. A stay spanning a checkpoint charged its changed $47 price exactly once.

The final staff and transport run passed 67 focused entries. This included all four garage orientations, a fence over the driveway, the four tangent turns, a reverse into the road, a real job and a return through two restarts. A workshop truck used the ordinary turn and entered nose first. The one-thread and interrupted eight-thread events and saves matched, including a $100 safari refund after the track broke.

The standalone checkpoint lines before and after garage motion were

```
TICKS before tick=18561 guests=49 dinosaurs=9 staff=21 vehicles=9 sha256=490bc78a2e506dd9397f66e5f754b01c4138c6ea68f3dd90373c7b2ad193186b
TICKS after  tick=18561 guests=39 dinosaurs=9 staff=22 vehicles=9 sha256=838f8384e810d74b6a6a135150fb4eb67a66a2aed2cb87c6282249bfad7cf86d
```

The runs used the evolving shared development branch. New bay positions, reversals and approach times change clearance, transit and handovers. Visitor and wildlife work also landed during the pass. The final park completed 77 handovers, 283 boardings, five safari rides and all five requested jobs.

## Ranger orders from the animal card

A manual `.dispatch` with `.task = .settle` and a dinosaur handle sends an employed ranger through the same vehicle and gate checks. The ranger settles an awake animal in place for 90 game seconds. It can then be moved from a helipad. Automatic rescues still return escapees to a repaired home.

The initial intervention now charges the catalog's $100 Staff work price on both manual and automatic assignments. Guarding a sleeping animal until the gap is repaired costs nothing extra. The optional VET1 record counts paid interventions separately from completed manual jobs, so an interrupted return still balances. The focused ranger and helicopter tests covered treatment, sterilization, a subsequent manual order, repeat refusal, rescue, billing and reload.

## Left

Item 80 supplies owner controls. Use `s.ops.find(h)` with a generation-checked vehicle handle. Pause work, relief and dispatch for a player-controlled driver. A parked truck or jeep points into its bay. `vehicle_garage.forPost` supplies the spot, heading, apron and wall exception for that garage alone. Outside it use the vehicle body against ordinary walls and closed gates. `s.gates.waiting` is part of routed motion, and `vehicle_dock.dock` takes over near the final approach. Leave a vehicle on a real drivable tile and replan from that position when the employee resumes.

For passengers use `bus_service.embark`, `unload` and `vehicle_travel.tour` as the points where capacity and stops change. `operation_validation` audits every occupied seat against its passenger handle. Count an owner seat explicitly if riding alongside visitors. Medical, animal and tour reservations belong to their original party or resident through interruption. A pilot must also account for `dispatch_air` flight status and a carried animal.
