# Everything else on the tick (workstream G)

Part of the performance pass of 2026-12-12 (`docs/perf-overhaul-plan.md`, workstream G). Everything simulated that is neither a guest nor an animal steps on the simulation tick (`Sim`, `scripts/sim.gd`) and is drawn between ticks: staff on foot, vehicles, the paramedics, the helicopter, security, research, the weather and other events, marketing, the advisers, the balloon, the story, and the game's clock. Guests are workstream C's (`docs/perf/guests.md`), animals workstream D's.

## Rules for every thread

- **A node on the tick stands where the simulation has it while the ticks run, and is only drawn somewhere else.** `Eased` (`scripts/entities/eased.gd`) is the pattern for anything that stays a `Node3D`: the code that moves it runs in `sim_tick` and writes `position` as it always did, then calls `_ease.ticked()`. `draw_frame` calls `_ease.draw(alpha)`, which puts the node between its last two simulated places. Before the first tick of the next frame the `Restorer` (first system in slot "clock") puts every node drawn that way back. So tick code, and anything that reads another node's `position` during a tick, sees simulated places only and needs no change. `Eased.begin()` is called by `main._ready` right after `Sim.begin`, before `Game` registers in the same slot.
- **Nothing simulated may read what is only drawn**: a vehicle's or a medic's `rotation` (the simulation's heading is `_heading`), the body's lean, a guest's `_drawn` flag, a balloon's swing. Where one function answers both the simulation and the camera it asks `Eased.ticking` (true from a frame's first tick to its first draw): `Balloon.eye()`.
- **A checksum or a save reads simulated places.** Call `Eased.restore()` first if it can run between frames (`RestTest.sum` does).
- **Simulated code draws from a random generator of its own**, seeded from the run (`Sim.seed_of("<name>")` or a new one from `Sim.rng("<name>")`; `Sim.stream(name)` for code with no object to keep one in; what the island is, `Sim.island_rng`), never the global `randf()`: code that runs every frame (sound, models, effects) draws from the global one, so the numbers a tick gets from it depend on the frame rate. `Staff.rng` (staff on foot, shifts, jobs), `Events.rng`, `Research.rng`, `Marketing._rng`, `Security._rng`, each `Balloon`'s. Looks (a new employee's profile) may still come from the global one: nothing simulated depends on them.
- **Do not key anything simulated on `get_instance_id()`**: ids depend on what was made before. Converted code uses the home building's origin (`Vehicle._park_cell`) or a counter of its own kind (`Shifts._made`, `StaffWalker._made`).
- **A carried animal** (in the helicopter's sling, on a ranger's truck) is placed by its carrier's tick. Since 2026-12-13 the library draws dinosaurs from rows but skips position interpolation for carried animals. `Vehicle._carry_along` and `Helicopter._carry` set `Eased.rider` so the carrier draws its passenger between ticks. `Eased.restore()` puts both back before the next tick.
- A test that steps a system by hand takes it off the tick first: `Sim.unregister(r)` (`paleo_test.gd` does for its own `Research`), and calls `sim_tick(dt)`, not `_process`.

## What steps where

| Slot | System | What it steps and draws |
|---|---|---|
| clock | `Eased.Restorer` | puts drawn nodes back. Notes the camera's place and the frame's number once a frame (`Eased.eye`, `Eased.frame`) |
| clock | `Game` | the day and the night (`Game.sim_tick`). The title and the loading screen still stop it with `Game.set_process(false)` |
| staff | `Staff` | the half-second round (who is employed, jobs for jeeps and trucks, the guests' report), then every cleaner, landscaper, surveyor, guard, Dave and Paula, then `Shifts` and its commuters. `Staff.draw_frame` draws them all |
| medical | `Medical` | the cases' clocks, crews once a second, every `Medic` and `Helicopter` |
| security | `Security` | scenes and thefts, every `SecurityCart` |
| vehicles | `Vehicle.Fleet` | every jeep, truck, tour car, bus and the reserve's old truck (`Vehicle.all`) |
| vehicles | each `Balloon`, the `EvacFlight` | themselves |
| research | `Research` | expeditions, eggs, projects, studies, labs |
| events | `Events` | weather, lightning, illness, breakdowns, objectives. The lightning's flash fades in `draw_frame` |
| marketing | `Marketing` | reputation, the press |
| story | `Plot`, `Exercises` | the story's look at the park once a game-second (it was once a real second, paused or not), an exercise's storms and judging |
| world | `Manager`, `Paleontologist` (`Advisor`) | the advisers' reviews |

The player stays per frame, in real time: walking, the owner at the wheel of any vehicle (`Vehicle._manual`, `Medic._process`), flying the helicopter and its gun (`Helicopter._process`). A vehicle with `pilot != null` is skipped by its tick and its draw. `Employee` (the people inside a room) only turns to the owner: drawing, per frame.

## How each kind is drawn

- **Vehicles** (`scripts/entities/vehicle.gd`): the place is eased by `Eased`. The simulation's heading is `_heading` and the body's lean `_pitch` / `_roll` (springs, stepped on the tick in `_settle`). `draw_frame` turns and leans the node between the last two ticks' values. A parked vehicle whose springs are at rest skips `_settle` but for every sixteenth tick (the ground under it may change).
- **Bus doors**: the simulation keeps only times. A passenger getting on or off has a start and a length of time worked out from the simulated place he is at (`_walk_on`, `_door_step`), and the bus leaves when the last is done. The drawing (`_door_show`) walks each along his way from wherever he is drawn, in that time. Who sits aboard is drawn again only within `VIEW_NEAR` (132 m) of the camera. Since 2026-12-13 (A) that is `Seating.draw`: a MultiMesh a person type under the body, posed by the person shader (seated ones in `Person.POSE_SIT`), 0.07 ms for a full bus instead of 25 to 87 ms to bake them (`Seating.mesh`, which now makes only the driver in the crew seat).
- **Staff on foot** (`staff_walker.gd`, which `cleaner.gd` extends since 2026-12-13): the node's place is eased and its `rotation.y` is the simulation's facing, which turns at once as before. The body turns and strides smoothly in `draw_frame` (`Gait`). Someone standing still is not drawn afresh at all, and beyond `StaffWalker.FAR` (130 m) from the camera every fourth frame. Workstream E's `PersonBatch` draws all the bodies in view in one call a uniform, and a body it has found out of view, or a hidden one, is not posed or eased at all (`StaffWalker.unseen`): the node then simply stands where the simulation has it.
- **Paramedics and carts** (`medic.gd`): as vehicles, without the lean.
- **Helicopter**: place eased, nose-down tilt, heading and roll between the last two ticks. The rotors turn in `draw_frame`.
- **Balloon**: place eased. The slow turn and the swing are drawing only.

## Found on the way

Measured with temporary timers in this container, showcase park with 1,000 guests. All were there before the tick.

| What | Cost | Now |
|---|---|---|
| A ranger chasing or catching an animal found its whole route again every 1 to 1.5 s | 8 to 12 ms each time on a 200 m route | only when the animal has moved further from the route's end than an eighth of the route's length (`_route_after`) |
| A full bus's seated passengers were made again each time a party got on or off | 87 ms (17,584 triangles) | Near the camera at first. Since 2026-12-13, `Seating.draw` uses instances |
| `Shifts.door` asked the map for a building's door cells about 100 times a game-second | 20 to 90 µs a call | `Shifts.access(b, kind)` keeps them until the paths change |
| `Staff._sync` counted every building once per kind of staff, twice a game-second | 2 to 4 ms | one count (`_census`) |
| Commuters on the way to work found their way again every 2 s | 1.2 ms each | only when the goal has moved (`Commuter._off_goal`) |
| Each cleaner scanned every path cell for litter | 0.12 to 0.15 ms a tick for 20 | one list a game-second for all (`Staff.littered`) |

## Measurements

Cloud container, `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --framecost=3000`, the `COST staff`, `COST vehicles` and `COST world` lines: mean milliseconds a frame at speed 1 over frames 300 to 3,000. Run to run they vary by about 0.1 ms.

| | Before (dev cd07f9b) | After (dev c73c830 and the out-of-view skip) |
|---|---|---|
| Speed 1: staff | 1.11 (commuter 0.55, staff 0.20, cleaner 0.15, gardener 0.15) | 0.52 (staff draw 0.31, staff tick 0.17) |
| Speed 1: vehicles | 0.94 | 0.35 (tick 0.25, draw 0.09) |
| Speed 1: world | 0.38 | 0.25 |
| Speed 1: the three together | 2.43 | 1.12 |
| Speed 4 (`--speed=4`): staff | 2.21 (commuter 0.88, staff 0.78, cleaner 0.25, gardener 0.19) | 1.10 (staff tick 0.70, staff draw 0.31) |
| Speed 4: vehicles | 2.69 | 1.45 (tick 1.10, draw 0.34) |
| Speed 4: world | 0.48 | 0.52 |
| Speed 4: the three together | 5.38 | 3.07 |

Both columns were measured one after the other in the same container on 2026-12-13 (the "before" from a checkout of cd07f9b with its own library). The whole frame was 14.55 ms before and 14.11 after at speed 1, 21.98 and 20.84 at speed 4, but the guests' line moved too in between (workstream C), so read the three lines, not the frame.

At speed 1 a tick is due every fourth frame at 60 fps, so the simulation's share is spread over four frames, and the drawing is what is left every frame: about 40 of the showcase's 74 staff are in the camera's view and walking, 7 µs each to draw. At speed 4 a tick is due every frame and what was gained is the hot spots in the table above.

## Tests

- `tickrest` in `run_all.sh`: `SAME 30 144 --resttest --speed=4 --ticks=6000 --unlocked`. `--resttest` (`scripts/rest_test.gd`) builds a park of staff, vehicles and services with no gate and no animals: one of each building that employs somebody, a bus depot with two stops, a tour loop, damaged fences, litter, a breakdown, a guest's scene and a severe storm. Its checksum (`RestTest.sum`) has the clock, the money, the weather, every vehicle's and walker's place and state, the litter, the fences and the grass, one number a group. The same line at 30 and 144 fps shows that nothing per frame changes what these kinds simulate. The whole-park check waits for guests and animals to be on the tick too.
- `tickrates` (`--demo`, locked) is unchanged and passes.
- The whole suite passed on each push.

## What is left

- **`Drive`** (`scripts/entities/drive.gd`, measured before the 2026-12-14 vehicle collision changes): a rolling vehicle's tick was about 95 µs, four fifths of it in `Drive.drive` (two substeps a tick, lanes, looking out for others). It would port to Zig on workstream F's map (roads, lanes, `road_y`), a vehicle a row. Not started: with 20 to 30 vehicles it is 0.2 to 0.3 ms a frame.
- **Map queries (2026-12-13).** During the pass, `ParkMap.access_cells` cost 20 to 90 µs a call and a vehicle route across the island took 8 to 12 ms. Since then, `ParkMap` caches access by building and kind until the layout or building changes. Vehicle routes use the native search. See the measurements in `map.md`.
- **Drawing staff** is now the larger half of the staff line at speed 1 (0.31 of 0.52 ms): about 7 µs for each walker in view (the ease, the gait, the body's turn, the pose). Rows in the library with one call for all, as the guests have, would take most of it. Not started.
- ~~**`Seating.mesh`** for a full bus near the camera is still 87 ms when it is made: a hitch.~~ Done 2026-12-13 by A: passengers are instances (`Seating.draw`), 0.07 ms a change (`--seattest` prints it).
- **Frame updates.** Since 2026-12-13, `titan.gd` and `fishery.gd` step on the tick in slots `animals` and `fishery`. Per-frame work remains in `interior_guests.gd` (drawing guests indoors: with workstream C), `main._process` (the sky and test drivers), and the player's own timers (`Survival.tick`, `Outpost.tick`, bullets and the spear in flight). The survival kit in a reserve (`snare.gd`, `campfire.gd`, `tracks.gd`) and `missions.gd` were taken onto the tick by workstream A on 2026-12-13 (see "What is on the tick" in `docs/perf-overhaul-plan.md`).
- **`_walk_on` still reads `Visitor._drawn`** ("not on screen: simply aboard"), a drawn flag in a simulated choice. It decides only whether a passenger is walked on or set aboard, the time is the same.
- `Drive` breaks ties between two vehicles by `get_instance_id()` (creation order). It is the same at any frame rate, but changes if anything new is made before the vehicles.

## Choices of mine (unconfirmed)

The 130 m beyond which staff are drawn every fourth frame, 132 m for making a bus's passengers again, 1.6 s for which a passenger who has stopped at the door is still drawn standing, the one-eighth tolerance before a chasing ranger or a commuter finds the way again, the story's look at the park by game time and not real time, and the weather, breakdowns, illness and dig finds coming from generators of their own (every seeded run's weather and finds shifted once).
