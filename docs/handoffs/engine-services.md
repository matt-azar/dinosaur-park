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

`d8bd33c` restored the Staff window around the shipping five-column table, the crew bars, the live wage bill and the lodge, hotel and commute totals. `c3c1822` added vehicle handoff, direct work, crew transfer and resumption under owner control. The follow-up links six roster pages, a live route inset, order controls, working repair quotes and inspection of paused, reloaded transit.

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

## Owner driving, shifts and the staff window

An owner occupies the existing vehicle, with no extra seat taken from a party. `vehicle_manual.take` hands over an active job, its cargo and rider links. Automatic assignments and handovers pause until release. The driver resumes from the actual vehicle position. If the owner drove off the route, a short connecting path takes the vehicle back to its own road or safari loop. A permanently blocked trip uses normal interruption handling and refunds. A helicopter can only be taken from its pad, apart from handing the controls back after a pilot call.

`vehicle_jobs.pick` supplies both the prompt and the checked action. Staff and owners share treatment, handling, repairs and case outcomes. A bus opens the doors after half a second stopped at a served stop with an exchange. Safari boarding uses the existing ticketed queue. H passes an available medical call or rescue to the pilot while the player remains aboard, then restores the controls. A patient may cross the map boundary and reach mainland care. Flight, manifests and open orders survive saving there.

The Pay page uses the current end-of-day projection. Shifts shows the two workers sharing each post, time to relief, housing and outings. Vehicles offers follow and take-over controls, with the remaining route highlighted on the live island. Dispatch separates emergency calls and real ranger requests. Repairs shows wear and the current rates, including instant contractors. Transport follows each connected depot, call sequence, passenger count and safari loop. The additional tabs and compact route map are implementation choices. The baseline is `scripts/ui/hud.gd` and the game staff, job and vehicle controllers.

A paused save with a full route manifest initially showed zero bus lines and no safari loop because the operating graphs awaited the first tick. `staff_roster.ensureRoutes` derives only the omitted route tables. The regression checks stop 33 and the tour station before ticking, and requires an identical game digest before and after inspection.

Run `zig test -fno-llvm -OReleaseSafe --dep park -Mroot=operation_test.zig -Mpark=../native/src/standalone.zig --test-filter "owner manual"` in `engine`. The focused checks passed for a live repair through takeover, care and full billing, guest transport beyond two sea edges, carrying an animal through reload, a live station queue and releasing the controls as the first command after loading. A separate command run covered a bus carrying three, arrival on the intended side of the route and a pending pilot transfer. The offscreen viewer `--staff-test` passed with 20 actors and 3 aboard. Live roster checks at 900 by 580 and 1280 by 720 covered all pages, scroll limits, dispatch, contractor charges, drive actions and a stable digest through navigation.

## Talking with a crew

On foot, F talks to a worker or a vehicle crew and E takes the controls. A stopped shuttle or safari jeep offers F to ride in the spare seat. The walking prompt uses the bound keys. Encouragement follows `Player.work_boost` and gives the selected crew 30% more work per game second for two minutes. It covers walking, driving, garage manoeuvres, flying and timed work. Driving manually, emergency deadlines, traffic holds and payroll stay on their own clocks. The roster shows the remaining bonus. A second chat renews it. The focused owner check starts a repair, talks twice, saves during work and confirms the repair takes 69 to 70 ticks instead of 90. The expiry remains unchanged through reload.

## Passenger service

At a served stop, use the interaction key to wait. Looking around leaves the owner in line. Walking, jumping, returning to the map or using the key again cancels. A waiting owner occupies the stop for construction checks. A driver taking riders picks the owner up at the curb in the spare seat, including on a loaded line. The interaction key at another stop returns the owner to that platform. An interrupted route or driver heading home disembarks the owner before parking. The walking prompt follows the player's controls.

A tour station now offers the same action as the stopped jeep. Following `Vehicle._tour`, a station starts after ten seconds with paying guests, earlier if full or after four seconds with the owner. A solo lap uses no paying seat and automatically returns the owner to the path. Previously an owner travelling alone could wait forever. The longer wait for small guest-only groups can change replay digests in parks with safari tours.

The focused `owner passenger` checks include cancelled and saved waits, demolition and relocation while occupied, the subsequent bus ride, disembarking from a paused reload and a solo safari before and after a checkpoint. The interrupted road, live guest queue, manual handback and crew encouragement checks passed alongside them.

## Guard patrols

The guard and cart now include loose, awake high-security herbivores and the active story giant in their rounds. The shipping reference is `Staff.threat_for`. Guest fright has a narrower animal check. Foot patrols choose distinct visible guests, recheck every second and stay within four metres. The cart checks every three seconds and can help a guard at the same scene. Both drop the assignment when the threat ends. The two focused guard checks exercise an ordinary herbivore, a loose and then sleeping brachiosaur, the giant, moving and hidden guests and a separate scene resolved by a foot officer.

## Staff and bus doors

Following `Vehicle._call_at`, guests get the first choice of places. A party too large for the remaining seats stays together for the next bus, while smaller parties can still use those places. Staff board next. On an automatic bus a commuter walks around the vehicle to its front door at 2.2 m/s, waits for the 0.6 second opening, rides out of sight and steps down at the open door. People getting off start a quarter-second apart. The driver holds the door for people crossing and preserves the curb heading. `bus_doors.openness(s, duty)` supplies the live opening fraction to the renderer. The roster and transport page distinguish a walk to the stop, waiting, the doorway and a seat. Bus crew handover stays on hold through all of them.

Staff keep a place reserved between the curb and the interior. The saved trip records this as `.boarding` or `.alighting` and the registry holds the person's actual position. Validation reconciles reservations with both the carrier and the seated manifest. The movement limit is 45 seconds. An overlong staff ride ends at the next stop after 300 seconds. Owner control completes any pending crossing immediately before moving the vehicle.

The occupied shuttle test resumes a worker halfway to the door with a paying party already aboard, tests an immediate owner takeover, then checks a second resume on the way off against the uninterrupted digest. Additional checks cover lost stops, staff priority, an interrupted vehicle, transfers after staffing changes, the ride timeout and the owner as a passenger.

## Getting to work

Staff on a break or changing shifts use the building's actual perimeter. A paved approach wins. Otherwise the worker uses dry ground near the paths, adding three cells to the distance score for road tiles as in `Shifts.door`. The per-building cache is rebuilt with the roster and stays out of saves. Paths include staff bollards. Short ground sections join and leave the nearest path on the same side of the fences. A worker with no paved connection considers a shuttle before walking the dry route. The bus planner uses 1.8 m/s for staff and a maximum 40-cell approach at either end. Gardeners prefer paths unless they would travel more than 1.5 times the direct route plus eight cells.

The staff tests now separate a missing patch of pavement from an actual fence. A dry gap allows an on-time handover. A barrier makes the employee wait for a repair or record a late change. Tests also cover reaching the path from the grass, short and long landscaping detours, changed destinations, repair, saved commutes and hotel staff.

The operations replay exercises a real automatic fence repair as well as scheduled work. The bill check counts completed patches independently and applies the catalog repair rate to each. All 29 focused checks passed for shifts, landscaping, outings and an occupied shuttle. The complete operations replay matched after eight-thread restarts through tick 18561. It reached 74 handovers, seven tours, 309 boardings, five manual orders, $1,030 of staff work and a $250 interrupted tour refund.

## Passenger door and aisle

On a crew or player-driven shuttle, guests reserve a place as soon as the driver calls. A family waiting at the same stop gets a compact block where possible, with the sixteen bench seats taken before the six aisle places. Individual walkers go around the vehicle as necessary, climb the step and turn along the aisle. The timing and local geometry come from `Vehicle._walk_on` and `_walk_off`. The back rows and window seats board first. Those nearest the front leave first, then wait together beside the door. The driver waits for the party's last member before releasing that group to walk on or transfer. The next party can reserve those same places at once. Its members start walking when the last departing guest clears the steps.

`OPS1` stores optional `SEAT` and `EXIT` records per carrier, including seat identities, curb coordinates and starting ticks. The roster shows seats reserved on the next leg. A departing party stays attached to the vehicle for the walk without using up seats on that leg. This keeps seats and timing stable through a stop, a camera change and a save. A guest in transit is always a hidden rider in the registry, drawn exactly once from the carrier. A commuter on the pavement is still a visible worker and has no seated copy. The viewer uses the same fixed-step path as the simulated door timeout and interpolates the walk between ticks.

The mixed-party regression checks a saved manifest and rejects an incorrect direction. Taking the wheel during boarding finishes the crossing without billing another guest. Resuming while passengers step off preserves the uninterrupted digest. The operations replay with the longer dwell reached tick 18561 with 76 handovers, five tours, 271 boardings, five orders and a $100 interrupted-tour refund. The independent workshop check now separates an actual ranger response to the opened breach from the $130 in fence and building charges.

The driving regression uses the same park and real steering commands along the 124 m shuttle road. Two parties exchange at the second platform. A resumed wait yields the same digest as uninterrupted play. Leaving early from the same save releases the first group at the correct stop and carries the new group without an extra boarding. The steps close when everyone has finished. A commuter and a guest can start down separately, as in `Vehicle._call_at`.

## Adviser rounds

Dave at headquarters and Paula at the fossil lab follow `ParkManager.sim_tick` and `_go_out`. The first desk stay takes up to six seconds. Each adviser checks their current reports in priority order for a reachable path within ten cells of a reported location and less than 60 cells from the office. With no such report, the adviser samples reachable paths within 30 cells. Sampling just those paths avoids missing a small local network on the original eight random draws from the whole park.

Advisers walk at 1.6 m/s, turn for eight seconds at 0.4 radians/s, return to the office and spend 25 seconds at the desk. A missing path leaves an adviser on site until it is repaired. A disconnected office keeps the adviser inside. These are permanent jobs, with no dispatch charge or short-term work bonus. The roster, walking prompt, visible model and spoken answer follow the current duty. The existing duty, path and heading records preserve the trip.

The focused test sent Dave to a broken shop, spoke to him on the path, timed the inspection and desk stay and matched the park digest after a mid-inspection save. It also removed and replaced the office path while he was out. The operations replay passed through tick 18561 with 75 handovers, seven tours, 278 boardings, five manual orders and a $100 refund.

## Left

The combined viewer owns manual movement and controls. The emergency command to let everyone off beside a path away from a bus stop still clears the bus at once. Staff walk to the doorstep and appear seated as they reach it, without a separate standing-to-sitting animation. Shift relief gestures are visual polish.
