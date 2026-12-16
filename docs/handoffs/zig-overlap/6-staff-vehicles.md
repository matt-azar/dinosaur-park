# Overlap 6: staff and vehicles (item-73), engine/ vs the shipped game

This is a read-only review of `dev` at `d3b3739c` (2026-12-16). "Game" means the shipped GDScript plus `native/src`. "Engine" means `engine/*.zig`. I checked each claim against the code. Item-73 is still in progress.

**What runs on HEAD.** Only buses and safari tours move. Staff on foot stand at their posts, and ranger, mechanic and medic vehicles stay parked. Nothing sets `Duty.change`, so no handover happens. `operations.request` (dispatch) and `bus_service.takeStaff` have no callers (the handoff's Left). The overlap today is the roster, housing, path search, driving, the tour track and buses. It grows next in dispatch, duties, handovers and medical, which are the parts worth steering.

## Summary

| # | Mechanic | Engine | Game | Port or new | Shared kernels | Keep |
|---|---|---|---|---|---|---|
| 1 | Posts, crews, wages, layoffs | `staff_posts.zig:115`, `economy_payroll.zig:16-130` | `staff.gd:23-41,227-300` | Port. Crew sizes and wages are hard-coded a second time | none | Game's (overlap 5, #10) |
| 2 | Housing order | `staff_posts.zig:178-191` | `staff.gd:339`, `shifts.gd:293` | Port. Cites `_assign_beds` | none | Game's |
| 3 | Shift clock | `staff_posts.zig:37-67` | `shifts.gd:30-41,120-140` | Port of the figures | `rng.zig` | Game's rules, with the engine's per-post offset |
| 4 | Handovers, commuters, outings | records only (`Commute`) | `shifts.gd:144-260`, `commuter.gd` | Not built yet | none | Game's |
| 5 | Staff walking | `staff_walk.zig:36,75,84`; BFS `visitor_path.zig:117` | `staff_walker.gd:198-350` (AStar2D `staff_graph`) | New search over shared points | `graphPoints`/`graphLinks` (bollards, decks) | Game's rules |
| 6 | Duties (sweep, mow, patrol, survey) | `Task` enum only | `cleaner/gardener/guard/surveyor.gd` | Not built yet | none | Game's |
| 7 | Dispatch: rangers, mechanics, security | `operations.zig:43` (no callers) | `staff.gd:974-1076` | New taxonomy | none | Game's |
| 8 | Medical | one medic post per clinic, unused order | `medical.gd`, `medic.gd`, helicopter | Not built yet | none | Game's |
| 9 | Driving, braking, traffic | `vehicle_motion.zig:336` `Motor` | `drive.gd` (2,545 lines) | New design with ported numbers | `bodySweep`, `vehicleFenced`; not `DriveWay` | Game's |
| 10 | Gates for vehicles | static passable edge | `gates.gd`, `Drive._call_gates/_gate_cap/_gate_line` | Simplified | `vehicleFenced` | Game's |
| 11 | Vehicle routes | bus: own Dijkstra `bus_map.zig:212-260` | `park_map.gd:2186` to `route.zig` `.vehicle`/`.bus` | Re-implemented | `busSteps` only | Game's (`route.zig`) |
| 12 | Track centerline | `vehicle_motion.zig:54` | `park_map.gd:2861` | Faithful port | `ground.bendCode` | Merge into one native copy |
| 13 | Tour circuit | `tour_route.zig:82` | `park_map.gd:2917` | New design, better | `vehicleSteps` | **Matt's pick** |
| 14 | Tour boarding | `vehicle_travel.zig:62-143` | `vehicle.gd:1260-1335` | Port with differences | none | Game's |
| 15 | Bus lines | `bus_map.zig:337-460` | `bus_lines.gd:129-310` | Port, plus road components | `busSteps`, `bodyFence` | Game's, plus road components (**Matt's pick**) |
| 16 | Bus trip planner | `bus_map.zig:568-660` | `bus_lines.gd:515`, `_reckon` | Simplified port | none | Game's |
| 17 | Calling, boarding, seats, doors | `bus_driver.zig`, `bus_service.zig:184-249` | `vehicle.gd:1340-1530`, `seating.gd` | Simplified port | none | Game's |
| 18 | Vehicles in the guests' traffic | `population.zig:135` | `park_sim.gd:90,170` | Shared | guest kernel traffic rows | Keep shared |

## Notes

**1 to 3, roster, housing, shifts.** Faithful ports: crews 2/2/1/2/2/2/2/3/1/1, tour 120 and lab 300, rounded salaries over crew, `unfilled` clamped, one lab post at the first finished lab, two guards before the cart, advisers' beds first, then lodges in build order, free hotel rooms two to a room, then the mainland. The shift clock matches too: 06:00 and 14:00, ±2.5% spread, 120 s patience, a 0.2-day lead cap. Two small differences. The engine hashes the spread from the post key, the game from `Shifts._made`, which is not saved. The engine's is more stable and invisible to players. The game orders drivers by hire (`st.vehicles`), the engine by building.

**5, staff walking.** Both sides take points and links from the native map, so bollard and deck rules are shared. The searches are not: the engine runs a BFS, the game Godot's AStar2D. Both give shortest step counts, with different ties. The engine lacks:
- `path_near`: the same fenced region, within 16 cells. The engine's `walk.access` takes the nearest staff cell within 8, with no region check, so a door can attach to a path behind a fence;
- off-path legs by `dino_path`, and the landscapers' detour rule (path only if at most 1.5 × the open way + 8 cells);
- commuters crossing open ground when no path joins;
- waiting at a curb (`Drive.in_the_way`) and stepping aside (`make_way`).

The engine's commuter walks at 1.6 m/s (`bus_service.zig:31,117`); the game's `Commuter.WALK` is 1.8.

**7 and 8, dispatch and medical.** The engine's `request` takes player-issued orders: `inspect` (not in the game), `repair` of buildings not in use (no fences), `care` of exhibited dinosaurs, `security` at restaurants and resorts (45 s) and `medical` (150 s). The game builds jobs automatically, in priority order: rangers treat and tranquilize on request, then loose carnivores, other loose animals, sick, spay, catch; mechanics fix broken fences, broken buildings, damaged fences. It assigns by drive zone, and medical has MINOR 150 s, CRITICAL 90 s and CLINIC_REACH 180.

**9 to 11, driving.** `Motor` follows cell centers, rounds bends with 4 chords, turns at most 3 rad/s, brakes one tick early by a closed form (`approach`) and sweeps its body with the native `bodySweep`. Profiles come from `Vehicle._ready`, `_accel_rate`, `_brake_rate` and `Medic.setup`. The 4 s creep at 1.2 m/s and the bus ignoring riders at its stop are ported. `Drive` adds a bicycle model with wheelbase and lock, pure pursuit, right-hand lanes and the verge, passing, reversing, docking, `DriveWay` turns (a native kernel the engine does not call), gates that open and are waited for, and fence clearance and squeezing. `Traffic.scan` loops over every registry row per vehicle (`vehicle_motion.zig:187-190`), against the spatial-index rule. The engine routes buses with its own Dijkstra and an outside-lane weight. It needed a special case for two-bus shuttles meeting nose to nose (`bus_driver.zig:98-110`), which the game handles with lanes and the line hold (SPACING 0.6, HOLD_MOST 20 s).

**12 and 13, the tour track.** `trackPoint` equals `track_point`: a wide track's shared corner, then a 2-cell radius on bends. The game's `tour_route` walks greedily and ignores fences, gates and bridge direction, so it can take a spur and reverse without driving the loop. The engine searches depth-first, backs out of dead ends, closes a circuit when there is one and respects `vehicleSteps` and bridge axes. It is clearly better, but existing tours would change: Matt's pick.

**14, tour boarding.** The game waits for 6 guests, or 10 s after the first party (4 s with the owner), whole parties only. The engine boards parties as they come and leaves 4 s after the first.

**15 to 17, buses.** Ported: GROUP 24, ROAD 1.35, DWELL 9, CHANGE 8, RIDE_WEIGHT 0.5, nearest-depot stops, the tree of lines, 2-opt, BUS_ROOM 22, the 4 s dwell, BUS_WALK 60, STOP_WALK 40, slack 1.05. Missing: measured legs, room and waits (LEARN 0.25), a wait that counts the queue ahead, guest slack growing as energy falls, seats, doors and the aisle (riders jump aboard). Added: lines only within one road network the whole bus fits (`bus_map.zig:154-195,406-420`). The game's `_rebuild` groups by distance alone. Matt's pick.

## Tests

- **Engine unit tests:** `staff_walk` 1, `staff_posts` 5, `tour_route` 7, `vehicle_motion` 9, `bus_map` 5, `operation_records` 1, `economy_payroll` 4, `visitor_path` 5 (bollards included). `staff_roster`, `bus_driver`, `bus_service`, `vehicle_travel` and `operations` have none; they run only through `engine/examples/operations.json` (the handoff: 61 commands, byte-equal events and saves).
- **Game** (`run_all.sh`): lodgetest, shifttest, stafftest, staffbustest, bollardtest, cleantest, grasstest, securitytest, medtest, flytest, bustest, buslinetest, busfencetest, stopgonetest, garagetest, roadtest, bridgetest, vehiclebody, seattest, drivetest (the owner driving), and tickrest (the same checksum over every vehicle and walker at 30 and 144 fps).
- No test compares the two sides.

## What item-73 should do with the rest of its work

1. **Port named game rules; design none.** Handovers per `Shifts._run_post` and `_hand_over`: meet within 3 m (18 m at a vehicle); after 120 s, hand over where the newcomer stands, never at a stop or aboard; swap a vehicle's crew only when `_vehicle_free`; lead `distance × 1.4 / 1.8`. Commuters at 1.8 m/s. Outings with 0.3, 0.15 and 90 cells, or none.
2. **Replace `request` with the game's jobs**: `_ranger_jobs`, `_maintenance_jobs`, `_assign` with drive zones, medical 150, 90 and 180. Drop `inspect` and player orders. A job the engine cannot see (fence damage, sickness) goes under Left.
3. **Duties**: port Cleaner (1.7 m/s, sweep 0.6, `Staff.littered`), Gardener (40 cells, mow 5 s, tend 7 s, the detour rule), Guard (70 cells) and Surveyor (60 cells, 6 s), or record that they stay at their posts.
4. **Use the shared kernels**: route jeeps, trucks and medics with `routes.zig` `Search.find(.vehicle)`, the search the game uses. Do not grow `Roads.route`; offer the lane weighting to Matt as a `route.zig` change. Give staff access the region check and radius 16.
5. **Freeze `Motor`**: no reversing, docking or gate states, since `Drive` is the one to move to native (`docs/perf/tick-rest.md`). Only swap the all-rows scan for a spatial query, and list `Drive`'s missing behaviors under Left.
6. **Raise the engine's own choices with Matt in the handoff** (tour circuit, road components, per-post offset) instead of shipping them silently. Bring tour boarding to 10 s and whole parties.
7. **Move pure map functions to `native/src`**: `trackPoint`, and the tour circuit if Matt picks it, beside `ground.bendCode` with a `--nativetest` reference, so `park_map.gd`'s copy can go. That needs the game's TICKS unchanged and the quick tier passing.
8. **Add cross-checks**: the demo park's roster and housing against `lodgetest` and `stafftest` figures, and its tour route against `ParkMap.tour_route`.
