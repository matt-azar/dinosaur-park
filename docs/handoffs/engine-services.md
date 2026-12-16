# Standalone staff and transport · item 91
Status: open

Codex@dellpc working under the shared standalone engine claim.

## Done

Compared the standalone roster, shifts, duties, dispatch, routes and OPS1 records with the shipping staff, grounds, medical, security and vehicle controllers. Coordinated visitor incidents, staffing counts, animal care, finance and flight transforms with the other milestone owners.

Implemented patrol proximity and staffed-post coverage, theft charges and prevention, witnessed incidents and eight-second foot responses. Landscapers choose gardens, paths and then verges, walk on open ground and mow on the seasonal clock. Garden records follow lot IDs. Cuts update the live map and the saved MAP1 plane without a graph rebuild. Medic and security carts plan around buildings on dry ground before falling back to staff paths. The public operations inspector shows services and per-site care and prevention.

Added timed emergency causes, saved witnesses and assisted walks, treatment on site, transfer by buggy, failure and guest departure, and guard protection during escapes. Rangers reserve one patient per crew, prioritize escaped carnivores, other loose animals, sickness, requested sterilization and wild livestock. A closed enclosure without a gate blocks ground dispatch. Route motion calls the shared gate controller. A sleeping escapee can be escorted home when the enclosure is repaired and a gate is reachable.

A helipad now supplies a rescue helicopter. The crew compares critical response times with the buggy, gives medical calls priority over unladen wildlife flights, transports the party to a clinic or the mainland and can recover a sleeping animal. Both kinds of flight survive a checkpoint. A medical emergency cancels a walk to a bus or a place in the queue without touching occupied buses. An immediate or untreated visitor fatality promotes any surviving partner and charges the catalog compensation once.

A commuter can now leave a lodge or hotel on a break, or visit a nearby venue on the way home. The stay timer and destination survive reload and a worker going back on shift can turn around. A purchase is included in venue sales, income, wear and total spending. The operations report separately lists outing receipts and active destinations.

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

## Left

Garage movement and notes on the driver and passenger hooks for owner controls. Repeat the focused interrupted-journey replay after those changes.
