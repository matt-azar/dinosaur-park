# Zig staff and vehicle simulation

Status: open

## Done

Codex@cloud-6d6f claimed item-73 in `76cb6c79`. Added staff movement on the staff graph, access to nearby paths, motion with a fixed distance budget and a checked path codec for travel in progress. Walking landed in `9bb84c58`. The posts agent added the role roster, housing assignments and shift clock. The tour_route agent added closed track circuits and safe return trips on open track. The roster and track planner landed in `405fdc6d`. The motor agent implemented fixed-tick vehicle motion, traffic, swept body checks and steering. The guest_arrivals agent built the operations example with a lodge, four road crossings, a depot, two stops and distant attractions. The motor and example landed in `9c751885`. The bus_map agent connected depots, stops, bus lanes and transfers. Added the OPS1 codec for post records, dispatch orders, passengers and vehicle and walking routes. The network and codec landed in `4c35ec0b`. Integrated staffed posts, active housing, public transit, transfers and six-seat guided safari trips. Connected vehicle locations, boarding and release to both registry handles and native guest positions. Added staffing controls and the operations report. The build_ui agent added a J panel, camera tracking for workers and passengers and vehicle interpolation. Live transit and controls landed in `d3b3739c`. The posts agent implemented the relief shifts, paths, handovers and retiring commuters. The tour_route agent implemented cleaners, gardeners, guards, patrols and surveys. Connected both controllers to the running roster, buses and tour drivers.

## Measured

The walking fixture traverses four path edges at 1.7 meters per second, checks the speed on every tick and restarts during the second edge. The attractions park has a 66-cell midline circuit. The largest roster fixture assigns 12,288 posts across 4,096 buildings in a single allocation. In the operations park, the stop-to-stop trip spans 62 road steps or 146 steps on foot. A one-day run with the roster populated has 18 positions on payroll, 12 lodge beds filled, six employees in spare rooms and one clinic medic paid by the clinic. The two-bus service initially met nose-to-nose on a shared curb approach. Coordinating the first departures removed that block. Over 12,405 ticks the test line recorded 74 calls, 67 passenger boardings and zero blocked trips before shift rotations were enabled. With shift changes enabled an 18,561-tick run produced 80 handovers, 79 staff bus boardings, 90 sweeps and 148 completed surveys. Two handovers used the late fallback.

## Choices made

One payroll post owns its bed and dispatch work through the shift change. The registry holds moving staff and vehicles. The host stores their plans separately from the imported traffic records.

## Tests

The walking test root passed all 19 tests. The fixture rejects a missing connection and damaged route with a jump to an unrelated path. Rechecked all five roster tests and seven safari routing tests locally. The posts agent ran its full root in Debug and ReleaseSafe, 42/42 in each. The tour_route agent ran its full root, 247/247. The motor agent passed 16/16 in Debug and ReleaseSafe. Rechecked the nine movement fixtures here including mid-turn resume, clearance at a platform and both directions around a 66-cell loop. Ran all 61 operations commands without a rejection and verified the saved park. The bus_map agent passed 269/269. Rechecked five bus tests including all six directed trips between the two road stops and their depot. The codec rejects missing and unknown worker rows. The intermediate CLI root passed 300 tests. Compared complete event files and save bytes on restart during safari and bus operations. The offscreen staff panel selected from 19 actors and followed passengers, and both panels preserved the save. The build_ui agent ran the 298-test viewer root. Rechecked all eight duty and shift fixtures. The run continued from tick 7,301 using eight threads with events and save bytes identical to the one-thread run.

## Left

Exercise dispatch, treatment and disruption recovery in the example, check releases, then document and verify.
