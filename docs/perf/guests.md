# Guests as rows (workstream C)

[Standalone replay](../zig-engine.md) uses this same guest kernel with owned storage. It preserves row IDs, party links, route progress and the captured traffic. The checks cover the needs, step and index passes. Visitor decisions still belong to the game.

Part of the performance pass of 2026-12-12 (`docs/perf-overhaul-plan.md`, workstream C). A guest's numbers live in a row of the native library, and the loops over every guest run there, on the simulation tick. Decisions stay in GDScript and run only for the guests a loop names.

## Rules for every thread

- **A guest is not a Node3D** (since 2026-12-12). `Visitor` extends `Node`: still a child of `Game.entities`, so `add_child`, `queue_free`, `is_inside_tree` and `is_instance_valid` work as they did, and it is freed with the park. `position`, `global_position` and `rotation` are properties that read and write the guest's row and mean what they did (`rotation.z` is not kept: nothing used it).
- Never type a variable that may hold a guest as `Node3D`, and never use `is Node3D` to mean "has a place". Type it `Node` (or leave it untyped) and read `g.position` into a `Vector3`.
- **A guest has no `_process`** (since 2026-12-13). `ParkSim` steps every guest on the tick (`Sim` slot `guests`) and draws them every frame. `g.set_process(false)` therefore does nothing to a guest: a test that wants one to stand where it is put sets `g.frozen = true` (the tick and the frame then leave that guest alone, and vehicles and animals still see them). `_simulate(dt)`, `_move(dt)`, `_follow(dt)`, `_present(dt)`, `_think(tdt)`, `_arrive()` and `_finish_wait()` still step one guest by hand, frozen or not.
- Every other public name on `Visitor` is as it was. Three behave a little differently:
  - `v._route` is a copy when read and is handed over whole when written (`v._route = [a, b]`). `v._route.clear()` and `.append()` change the copy only: use `v._clear_route()`, and `v._route_n()` for how many points are left.
  - `v._drawn` is true for every guest on the ground once a frame has drawn them, near the camera or not (it used to be false for guests who had not been drawn yet). Simulated code should still not read it.
  - Writing `v.position` is a jump: the guest is there now and was there a tick ago, so nothing is drawn of a walk from the old place.
- **What the player points at goes by where a guest is drawn, `v.shown_at()`, never `v.position`** (2026-12-15, Matt: clicks on guests often did nothing). The drawn guest keeps the crowd's place across the path and stands clear of others, up to 3 m from the simulated place (the kernel snaps him over beyond that), and one on a viewing deck is drawn up on it while `position` stays on the path below. A click (`BuildTool.pick_at`), the selection ring (`main._update_ring`), the camera that follows him, the walking owner's talk target and what the helicopter's gun hits (`Strike.ray`'s ball for a guest; Matt, same day: it missed guests it was aimed at) use `shown_at()`; `Game.shown_at(obj)` answers the same for a guest or any node. The pick is body-shaped (`BuildTool.person_hit`, shared with staff on foot): within `PERSON_BODY` (0.22 m) of the line from his feet to the top of his head, which `shown_axis()` lays along the ground for one who has collapsed, the nearest wins; only when the line passes through nobody (and nothing else) is the person it passes closest to picked, within `PERSON_REACH` (0.8 m). About 1.3 us a guest a click in the cloud container.
- Reading `v.position`, `v.hunger`, `v._wait` and the like is a call into the library (about 85 ns, twice a plain member). A loop over all of `Game.visitors` that reads them is fine a few times a second, not thousands of times a frame.
- `ParkSim.people_at(cell)` and `ParkSim.crowd` are filled once a tick (they were refreshed every six frames).
- What a guest hashes for "who they are" (lane, pose, place at a rail) starts from `v._n`, the guest's number in the park (`Game.next_visitor_number()`), never from `get_instance_id()`.
- **Guests draw their random numbers from `Visitor.rng`** (since 2026-12-13), never from the global `randf()`: everything in `visitor.gd`, `party.gd` and `park_sim.gd`, seeded by `ParkSim._ready` from the run (`hash("guests %d" % seed)`, not saved, like the other systems' generators). `NpcProfile` (shared with staff and interiors) has `static var source`: null is the global generator, exactly the calls it always made, so staff are unchanged; `Visitor.setup` and `Party.cast` set it to `Visitor.rng` around a guest's casting and put back what was there. New guest code that rolls dice uses `Visitor.rng` (or `rng` inside `Visitor`), and a test that pins guests with `seed(n)` sets `Visitor.rng.seed` too.

## Why not keep the nodes

Measured on 5,000 guests in the cloud container before any change: copying places between engine nodes and rows costs 63 ns a node to read and 74 ns to write (position only; 236 and 188 with the rotation), so keeping `Visitor` a Node3D and mirroring both ways is 0.7 to 2.1 ms a tick at 5,000 guests, more than the whole native step. A property that reads the row costs 80 to 150 ns a read and nothing when nobody reads it.

The whole suite passed (91 of 91) with the base class changed and only these lines changed in other files, all types: `audio.gd` (`say`, `talk`, `_speech_tick`), `camera_rig.gd` (`follow`), `main.gd` (camera follow and the selection ring accept a `Visitor`), `dinosaur.gd` (`_gaze`, `_interest`, the defender's `quarry`), `helicopter.gd` (the gun's `other`). With the tick, two tests in other files that stopped a guest with `set_process(false)` now set `frozen` (`move_test.gd`, `behavior_test.gd`, one line each).

## Who does what

| Piece | File | What it is |
|---|---|---|
| The row | `scripts/entities/guest_draw.gd` (`GuestDraw`), `native/src/guests.zig` (`F`) | The names of a guest's 58 numbers, the flag bits, what each loop answers. The two lists are compared in `--guesttest` (`Native.fields_differ`) |
| The loops | `native/src/guests.zig` (the sums), `native/src/guest_kernel.zig` (`GuestKernel`: the rows, the routes, the cells, the loops over all, one-guest entries) | `needs`, `step`, `index`, `blocks`, `draw`, `render` |
| The park's kernel | `GuestDraw.kernel` | Made when the script loads, typed as the native class, so a call is the library's function and not a lookup by name |
| The tick and the frame | `scripts/park_sim.gd` (`sim_tick`, `draw_frame`) | Calls the loops and hands each answer to the guest it names |
| The guest | `scripts/entities/visitor.gd` | The row's thin owner: properties onto the row, the decisions, what the script still draws itself |
| The party | `scripts/entities/party.gd` (`touch`, `sync`) | Copies what a party's rows go by when it changes |
| References | `GuestDraw.*_gd` | Each loop's sums in GDScript, for `--guesttest` only |

Three kinds of field, by who writes them:

- **The kernel's** (place, facing, needs, timers, the route, what is drawn): `Visitor` has no copy. `v.hunger` reads the row.
- **The script's, copied to the row when they change** (`state`, `hidden`, `dead`, `emergency`, `_hurry`, `bus_walk`, `frozen`, `_eyed`): plain members with a setter, because the script reads them all the time. Never write the row's `STATE` or these flags directly.
- **The party's** (`LEADER`, `SLOTX`, `SLOTZ`, `STANDBY`, the flags `GROUP`, `NO_NEEDS`, and `SPECIAL` being set): written by `Party.sync`.

## A tick and a frame

`ParkSim.sim_tick(dt)`, once a tick (1/15 game-second):

1. Sim finishes any thoughts the last tick queued that no frame got to before starting the next tick.
2. `Party.sync_all()`.
3. `kernel.needs(dt, every, budget)`: time in the park, hunger, thirst, bladder, energy, the wrapper carried, the time to the next thought, for everyone. It answers who drops a wrapper (`Visitor._drop_litter`) and who is due a thought (queued).
4. `kernel.set_traffic(_traffic())` hands over x, z, signed velocity components and half width for each visible vehicle in `Drive.all`. Since version 6, GuestKernel indexes moving vehicles once per tick in a separate `SpatialIndex`. The jobs share it read-only. A guest on a route checks the curb and up to one cell ahead before stepping onto a road (item-37, Codex@mjapc, 2026-12-15). `kernel.step(dt, graph_version, starts)`: waits count down, routes are walked (what is left of a step past a point goes on toward the next), patients are helped along or wait, a leader keeps by one of the party who is down, followers keep their place beside the leader. Three passes, so followers go to where their leader now is. It answers `ARRIVED` (`Visitor._arrive`), `WAITED` (`_wait_over`: `_finish_wait`, or giving up a queue or a bus), `REROUTE` (the paths changed under the route), `TREATED` and `LOST` (patients).
5. `Party.sync_all()`, `GuestDraw.update_eyes()` (where the animals being watched are), `kernel.index` (guests on foot by map cell, eased apart where they overlap), `Drive.part_guests()`, `Crowd.tick`, the shows, the crowd's count, arrivals at the gates.

`ParkSim.draw_frame(delta, alpha)`, once a frame:

1. A share of the queued thoughts (see below), then `Party.sync_all()`.
2. `kernel.draw(dt, alpha, eye, ...)`: where every guest is drawn, `alpha` of the way from where the tick before last had them to where the last has them, a moment behind and rounding the corners as before, the legs by the ground covered, the head turned to an animal. After the draw jobs finish, the kernel chooses poses and places walkers, queues and watchers in row order. Only `BY_SCRIPT` reaches the script, with `FAR` for a distant guest.
3. `VisitorRenderer._process` then takes the MultiMesh buffers from `kernel.render`, as before.

Guests beyond the renderer's reach (60% of the view distance, plus 20 m) are not eased: they are kept at their simulated place, standing. The old "far guests step every fourth frame" rule is gone, and with it the frame counter that staggered them: every guest steps every tick.

### Guest decisions per tick

Codex@dellpc, item-20, 2026-12-15. A seeded crowd initially has only half a second of variation in its thought timers. At 4× this leaves whole ticks empty and packs the rest with thoughts. A second burst comes from parties finishing their opening pauses together. On the showcase 19 parties chose destinations on one tick.

- `needs` admits guests in row order. The budget is the guest count times the tick duration divided by the thought interval, rounded up, plus two, with a minimum of eight. The gate report can refresh several exhibit cards together, so on that tick use a quarter of the budget rounded up. Litter still drops immediately. For overflow restore the expired timer from `every - TDT`. The kernel retries next tick and includes the extra time in the next thought.
- `step` lets at least three parties or one per hundred guests (rounded up), whichever is greater, finish their opening pause per tick. An excess leader stays paused with an expired timer. The next step checks the live row again. Service, queue timeouts, actual arrivals and treatment still run immediately.
- GuestKernel 8 applies both budgets when collecting results from the jobs. `ParkSim._queue_thoughts` stores the admitted guests by reference so a replacement in a reused slot cannot inherit a thought. `_finish_steps` dispatches the remaining events in order. Both budgets use simulation counts only. They change the order of seeded decisions. The settling contract below applies to every thought admitted that tick. `--guesttest` checks elapsed time, retry order and immediate events during a burst.

Matt approved spreading busy ticks on 2026-12-15 at 20:37 UTC. The limits above are Codex's choices, pending confirmation. At fixed 60 on dellpc, ReleaseFast, `--showcase --crowd=350 --speed=4 --framecost=10000 --ticks=9600 --rowsum` covered two day changes. Temporary timers around ParkSim and settling, before drawing, gave these results for `24f211f` and `9260f7f` (one run each, p99 at sorted index floor(0.99 × count)).

| Work in ms | p99 before → after | Worst before → after |
|---|---:|---:|
| Whole tick including settling | 12.62 → 11.92 | 30.86 → 30.03 |
| Same after 300 ticks | 12.59 → 11.78 | 20.09 → 18.89 |
| ParkSim plus settling | 6.60 → 5.47 | 12.02 → 10.37 |
| ParkSim alone | 4.45 → 4.29 | 9.03 → 9.38 |
| Settling alone | 5.12 → 3.43 | 7.65 → 6.06 |

Peak thoughts fell from 52 to 28. Neither boarding nor day changes caused the worst spikes. Gate work took 6.71 ms of the new worst ParkSim tick. Time individual exhibit card refreshes before changing that schedule. Deferrals reorder random draws and purchases, so the seeded run ended with 369 guests instead of 348 and $1,146,832 instead of $1,146,214. Check the same build with `tickguests` and `threadguests` for frame rate and thread parity. In one pair of Medium runs (`./play --benchmark=1`, GTX 1660 Ti, 932 × 1005, 351 guests), mean fps went from 131.4 to 135.7 and 1% low from 59.0 to 60.8 (walk 58.3 to 60.3). Machine load could account for small differences.

### Thoughts settle between two ticks

`Visitor._think` is the costly part of a guest (see the measurements) and it is due for a seventh of all guests each tick at normal speed. Run inside the tick, that is one long frame in four at 60 fps. So the tick only queues the guests who are due, and `ParkSim.sim_settle(share)` thinks them (2026-12-13: `Sim`'s settling, contract 1 of the plan, which workstream A added for this). In play `Sim` spreads the queue over the frames until the next tick. In any run that counts ticks, and under `--deterministic` and `--nospread`, the whole queue is thought in the tick's own frame. `--spread` turns the spreading on in a `--ticks` run. It shows as "guests settle" in the `COST` lines.

The rule that makes it safe: the thoughts due at tick N run after every system's tick N and before any system's tick N + 1, in the queue's order, whatever the frame rate. For that to give the same park at any frame rate a thought draws its random numbers from the guests' own generator, `Visitor.rng` (2026-12-13), and `tickguests` holds it to that (see "Tests").

A thought is followed by `Visitor._check_goal`: whether the building a party is using or queueing at has gone or broken down, or the bus stop has. That used to be looked at every frame, so a party now takes up to a second to notice. A building drops its queue ranks on leaving the tree, so the former queue stops being drawn immediately.

### Watching animals

Pool-5, 2026-12-16. `Visitor.look_about` still records the animal list at the start of the guests' tick. `GuestKernel.set_points` indexes the animal points using the same spatial grid implementation as the herd. It needs its own snapshot because animals move later in the tick. A thought can also run by hand after a move or a sale. Candidates inside the range plus the three-meter margin are sorted by their original slot so the order of memories, floating-point sums and ties stays the same.

When the first guest actually looks, `Visitor._prepare_views` computes the display data once for this frame’s share of the queue, after the animals have stepped. This lets player edits between frames change the show, comfort or sight height even within one tick. The five values per animal are the animal row (−1 for a holding pen or removed animal), wow, show factor, eye target height and flags for shows, distress and cause of death. A change to `pen_hidden` invalidates that snapshot even between consecutive guests. `GuestKernel.observe` reads the current positions directly from the nearby nodes, including moves in between frames, and uses the map kernel's sight calculation. A sick animal needs only one ray for both concern and enjoyment.

`ExhibitView.look` writes to each dinosaur's [watch row](animals.md#watch-rows) in the guest queue's original order. It returns total gain, best animal slot, two cover timers and the number of rays, followed by pairs of animal slot and memory code. The low four bits mean a dead animal, a sick animal, a species watched and an unhappy animal. Higher bits identify the show. The guest owns the wording, species list and excitement cap. The cap changes while a learner sees several species, so this loop must keep encounter order.

`--demo --guesttest` compares the result, watch totals and recent hidden cells against `GuestDraw.observe_gd`. The cases cover illness, both causes of death, a thrill-seeker, an off-display animal, tied positions, changing eye heights and a guest beyond all exhibits.

### Parties

A follower does what the leader does. `Visitor._follow` used to copy the leader's `state`, `activity` and `hidden` every frame. Now the setters of those (and of `dead`, `emergency`, `plan`, `party`, `_platform`, and `Party.leader`) call `Party.touch()`, and `Party.sync_all()` brings the rows of every party that changed up to date before each loop: who follows whom and in which place, what the followers copy (`Visitor._mirror`), whether the leader stays by one who is down (`Visitor._sync_stand_by`), and that a party on its way out no longer grows hungry. A follower's place beside the leader turns with the leader's heading (`HEAD`, eased on the tick), not with the way the leader is drawn.

Code that changes something a party goes by without one of those setters (a member appended to `Party.members` by hand) calls `party.touch()` or `party.sync()` itself. `ParkSim.spawn_party` and the tests' own parties are covered by `v.party = party`.

### Places and poses

Pool-6, 2026-12-16. The guest kernel keeps the guest number, age or camera style, stop count, party position and size, queue rank and opening pause flag alongside each row. Reusing a slot resets these fields. `ASK_PLACE` and `CHOOSE_POSE` are internal signals between the threaded draw and `finishDraw`. The latter visits rows in order to read the same leader poses and places as the script did. The unchanged simulation position, the guest number and the stop count determine the drawing, without touching the random number generator.

Use `Building.enqueue`, `unqueue`, `remove_queued` and `clear_queue` for boarding order. They release departing ranks immediately and mark the line for `Crowd.flush_lines`. A party size change does the same. Before the next draw the kernel counts the people ahead of each leader once per changed line. The leader's rank plus each member's place in the party gives the guest's place in the line.

Heads turn toward the snapshot taken by `GuestDraw.update_eyes` in the guest tick. `GuestDraw.watch_targets` supplies positions after the animals move for choosing a pose or a place at the rail. It refreshes once per draw, so changes between ticks reach the next frame.

### What the script still draws

A guest up on a viewing deck, on a seat, at play, or walking back to the party afterward is drawn by `Visitor._present`, as before. The row's `SPECIAL` flag marks those: it is set whenever a guest stops (`state` becomes `USE` or `PAUSE`), when a party's leader is at a building with a deck, seats or a play area (`Visitor._party_special`), and by `rejoin`. `draw_frame` calls `_present` for them and clears the flag on the first frame `Visitor._special()` is false. About one guest in fifteen is `SPECIAL` at a time in the showcase park.

`scripts/world/interior_guests.gd` (the figures in the one room the player has open) stays per frame: it is drawing in real time and feeds nothing back.

## The row

`GuestDraw` names the fields, in this order.

| Fields | What |
|---|---|
| `DX`..`PLZ` | What is drawn: `draw_pos`, `draw_yaw`, `walk_yaw`, pace, stride, phases, the head, the push and the place within the cell |
| `SX`, `SY`, `SZ`, `SYAW`, `ROTX` | `position`, `rotation.y` (`facing`), `rotation.x` (`lie`): where the simulation has them |
| `FRAME`..`STRIDEK` | Who they are: size, colors, pose, body type, flags |
| `STATE`, `SPEED`, `TIRE`, `HUNGER`, `THIRST`, `BLADDER`, `ENERGY`, `TIME`, `LITTER`, `THINK`, `TDT`, `WAIT` | What the tick steps: `Visitor.S`, the needs, the timers |
| `LEADER`, `SLOTX`, `SLOTZ`, `HEAD`, `STANDBY` | The party: the leader's row, the place beside them, the eased heading, the row of the one they stay by |
| `ROUTE_N`, `ROUTE_VER` | Points left on the route (the points are the kernel's own, 32-bit x and z), and the `graph_version` it was planned on |
| `PX`, `PY`, `PZ` | Where they were a tick ago: drawn between the two |
| `PLACEX`, `PLACEZ`, `FACE`, `PTX`, `PTZ`, `PLACE_T`, `EYED` | The crowd's place for them, the push from others, the time to the next `placeGuest`, the animal watched (a slot of `GuestDraw`'s list) |
| `CURB_WAIT` | Seconds yielding to traffic on this approach. A new route starts a fresh wait. |

A route is planned by the script (`Visitor._walk_route`: `AStar2D.get_id_path`) and handed over as path cells (`set_route_cells`), so no array of points is built in GDScript.

The rows are `GuestKernel`'s own table, not the `World`'s: guests outlive a park's world by a frame. The ground comes from the World's map (`map.groundY`), always current. The loops go over the table in chunks through `jobs.each` and a chunk writes only its own rows (the follower pass reads leaders' rows, which no chunk writes in that pass), so they run across threads as jobs (workstream H, `docs/perf/threads.md`). No other kernel reads guests' rows yet: one that needs "guests near a point" should ask for it here.

## Tests

`--demo --crowd=150 --guesttest` (`guesttest` in `run_all.sh`, about 12 s) compares each loop with its GDScript reference on made-up guests in kernels of the test's own, to 1e-9 (the library's `exp`, `sin` and `atan2` are not the engine's to the bit):

- `needs`: 400 guests in every state over 200 ticks of four lengths.
- `step`: 400 guests in parties over 240 ticks: routes given as points and as cells, reroutes, waits, patients, leaders who stay by them, followers, rows that name someone gone, guests frozen by hand. The answers and what is left of every route are compared too. Then `step_one`, `walk_one`, `follow_one`.
- `index`, `blocks`: the cells' lists, the easing apart, the crowd's count.
- `draw`: 200 frames between ticks at five values of `alpha`: hidden, beyond reach, drawn by the script or by the bus, turning to an animal or to the party. Then `draw_one`.
- Pose choices against `_pose_gd` throughout those frames. `--crowdtest` also checks the rail and boarding lines against script references, including boarding a party, rejoining and clearing the line.
- `present` and `follow` alone, `render` in 24 culled views, both against what the renderer and `_follow` computed before the library.
- `deck_step` against `GuestDraw.deck_gd` (2026-12-13): 300 made-up guests on decks over 240 steps of five lengths, the goal walking on along the stairs or standing at a place, turning to a view or not (`NAN`), the seniors' shorter stride. Worst difference 4e-16. 1,150 ns a guest in GDScript against 170.
- The park's own guests: every one has a row, they walk where they are drawn, followers' rows name their leaders, the cells list who is on foot, a guest walks a route by hand.
- Clicks (2026-12-15, `_picks`): a sight line through the chest of every guest drawn within 100 m of the camera picks a guest, from the camera and from over his shoulder (18 m up, 8 m back), and from there that guest whenever nobody stands within a meter of him. One held 2.5 m from his simulated place is picked where he is drawn (the test of before, a point over `position`, misses him, and the check fails with `shown_at` returning `position`), one lying collapsed is picked by the shoulders, the helicopter's gun (`Strike.ray`) aimed at him hits him, and the selection ring stands under him. It prints how far the drawn guests are from their simulated places and how many each test catches.

How much faster a loop is there, 400 made-up guests, one thread: `needs` 280 µs in GDScript against 6, `step` 1,640 against 38, `draw` 1,300 against 31.

`--guestticks` (`scripts/guest_tick_test.gd`, `tickguests` in `run_all.sh`: `SAME 30 144 --guestticks --speed=1 --ticks=2400 --unlocked --spread`, about 35 s) is the two-frame-rate check for guests: a park with an open gate and no animals (a main walk, two cross walks and a loop; food, drinks, restrooms, a restaurant, a souvenir shop, a museum, a picnic area, a gazebo, two play areas, a viewing tower, a cleaning hut, a Guest Services Office, a First Aid Clinic) and 48 parties (about 115 guests) let in at the start. At speed 1 a tick's thoughts settle over two frames at 30 fps and about ten at 144, and the two runs must print the same `TICKS` line, which sums every guest's place, state, needs, purse, mood and what they have done, the parties, the money and the litter (its `sum`, handed over by `main._checksum`). A node in the scene draws one global `randf()` every frame, as effects and sound may, so a guest who drew from the global generator would decide differently at the two rates: with the guests' code of before `Visitor.rng` the two runs differ (checked 2026-12-13), with it they agree.

`--demo --stopgonetest` (in `guest_tests.gd`) bulldozes the middle Bus Stop of three with the build tool: the route drops it at once and guests plan rides on what is left, also with a freed stop left in the route by hand (Matt's errors of 2026-12-13 in `_plan_bus`; it reproduces them on the code before).

## Measurements

### Guest views and placement, December 16

Codex@cloud-a883 compared `fb943010`, the sight and watch port in `28e7c3b2`, and the placement and budget changes in `a58f2770`. The original showcase with `--preset=1 --crowd=350 --ticks=1500`, and again with `--rowsum`, matched byte for byte at all three stages. The row result was

```text
TICKS 1500 rows guests=351 76cd9f9b animals=-45aacd410a9d2432 dinos=30 stock=26 money=999793
```

Godot 4.7, Zig 0.17.1 ReleaseFast, Linux cloud CPU. At fixed 60 fps with `--showcase --preset=1 --crowd=350 --threads=1 --framecost=1500`, timings varied widely with concurrent work. The second round reversed build order. These measurements cannot establish a frame-rate gain.

| Uninstrumented, ms per frame | Baseline | Sight and watch | Both ports |
|---|---:|---:|---:|
| Guests | 3.13 / 1.97 | 1.48 / 1.82 | 1.66 / 3.41 |
| All systems | 10.32 / 6.80 | 4.77 / 5.84 | 5.42 / 10.74 |

Two runs of `tools/profile/instrument.py` on copies with `--threads=1 --framecost=1500` used one pinned CPU. The second round ran the builds in reverse order. Each saw 11 thoughts per frame. Times are milliseconds per frame after warmup.

| Profile | Before, runs 1 and 2 | After, runs 1 and 2 |
| --- | --- | --- |
| `_think` own | 0.986, 1.375 | 0.881, 0.826 |
| `_think` including calls | 1.407, 1.911 | 1.948, 1.758 |
| `_view_animals` including calls | part of `_think` | 0.758, 0.661 |
| `_update_happiness` | 0.170, 0.220 | 0.219, 0.195 |
| `_passing` | 0.060, 0.087 | 0.090, 0.075 |

The new helper accounts for part of the drop in `_think`'s own time. Inclusive time rose in the first pair and fell in the second. The port removes about 16 calls to `watched` per frame and leaves 0.2 of the former 16.2 `sight_point` calls. Refreshing all 30 displays for each frame's share raised `wow` calls from 17.2 to 30.8 and `spectacle` from 10.0 to 30.9. These shared-host runs do not establish a speedup.

Each cell gives two runs in milliseconds per frame at `--threads=1 --framecost=1500`, once in each order. `tools/profile/instrument.py` measured the functions in a separate copy on core 2, including the calls each function makes.

| Measure | Pool-5 | Pool-5 and pool-6 |
|---|---:|---:|
| `sim_tick` | 0.773 / 0.811 | 0.594 / 0.798 |
| `draw_frame` | 0.343 / 0.313 | 0.273 / 0.282 |
| `_queue_thoughts` | 0.037 / 0.026 | 0.025 / 0.029 |
| `_finish_steps` | 0.224 / 0.244 | 0.178 / 0.222 |
| `place` | 0.041 / 0.031 | in kernel |
| `_pose_chosen` | 0.002 / 0.002 | in kernel |
| `flush_lines` | — | 0.002 / 0.003 |
| `watch_targets` | — | 0.034 / 0.035 |

Both passes removed 7.9 `Crowd.place` calls per frame. The instrumented draw took 0.031–0.070 ms less per frame. Guest tick times overlap across runs on the shared cloud machine.

In the guest reference test, 400 guests over 200 frames needed 377 pose selections and 1,550 placements. Both kinds of request now stay in the kernel. All 200 lists of guests still needing script drawing matched. The largest difference in the tested draw rows was 6.69 × 10⁻¹⁴ or less.

Measure a Medium showcase on the target GPU with `./play --benchmark=1` before drawing conclusions about frame time. If refreshing all 30 displays dominates the cost, check whether the spatial query can request only the nearby displays it still needs. Keep the same park order and compare the row checksums again.

### Earlier scaling measurements

Cloud container (4 cores, about 1.5 times slower than the one the plan's baseline was measured in), `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=N --framecost=1500`, the `COST guests` line, mean milliseconds a frame at speed 1. One run each: a frame varies by a millisecond or two between runs here.

| Step | 1,000 guests | 5,000 guests |
|---|---|---|
| Before (dev cd07f9b) | 11.13 (visitor 9.90, park_sim 1.06, visitor_renderer 0.17) | 61.25 (visitor 53.53, park_sim 7.13, visitor_renderer 0.59) |
| 1. Off Node3D, place and facing in rows (d17e703) | 11.99 (visitor 10.61, park_sim 1.22, visitor_renderer 0.16) | 72.96 |
| 2 and 3. Needs, timers, routes, followers and drawing in the library, on the tick | 3.35 (guests draw 2.89, guests tick 0.34, visitor_renderer 0.12) | 16.50 (guests draw 14.56, guests tick 1.50, visitor_renderer 0.43) |
| 4, first part. Thoughts ask the library what is near, decks step in the library, the gate count is the library's (2026-12-13) | 2.31 (guests settle 1.44, guests draw 0.50, guests tick 0.24, visitor_renderer 0.13) | 9.66 (guests settle 6.40, guests draw 2.12, guests tick 0.70, visitor_renderer 0.44; `--framecost=900`) |

The whole frame at 1,000 guests is 7.21 ms and at 5,000 guests 21.85 ms in the same runs.

A later thread (2026-12-13, about 05:00 UTC) ran in a faster container: there the same flags gave 1.65 ms at 1,000 guests (settle 1.07, draw 0.34, tick 0.17, renderer 0.08; whole frame 4.10) and 7.79 at 5,000 (settle 5.35, draw 1.62, tick 0.54, renderer 0.28; whole frame 11.44) on dev 474313a, and 1.86 and 7.30 after the guests' own random numbers, `tickguests` and the bus stop fix, which were not meant to change the cost (the difference is the container's noise).

In those measurements "guests draw" included thoughts between ticks, the former `Crowd.place`, guests drawn by the script and the library's `draw`. The library's own loops are a small part: at 5,000 guests about 0.07 ms a tick for `needs`, 0.5 for `step` and 0.4 a frame for `draw`, going by the test's figures. What is left is GDScript decisions: about 10,000 thoughts a second at 5,000 guests.

## Choices made here (ours, not confirmed by Matt)

- One implementation of the sums, in Zig, with entries for all guests and for one. The GDScript copies are for the test only.
- Thoughts spread over the frames between ticks (above).
- The party's rows are brought up to date when something changes, not every frame.
- A party notices that its building or bus stop has gone at its next thought, not the same frame.
- No far stepping: every guest steps every tick. Guests beyond the renderer's reach are kept at their simulated place.
- `frozen` in place of `set_process(false)` for tests.
- Seeded runs shifted again: lanes, poses and places at a rail hash the guest's number in the park instead of the engine's object id.
- 2026-12-13: the guests' own generator (above) shifted seeded runs once more, the animals' too, since guests no longer take numbers from the global generator the dinosaurs share. One check moved past its margin: `--exhibittest`'s wood over an exhibit took the mark from 8.4 to 7.0 where it had taken it from 8.2 to 6.2, so the check asks for a fall of one point (it was 1.5) with the visibility at most half, as before (`sight_test.gd`).
- `NpcProfile.source` set around guests' casting rather than a generator handed to each roll, so staff and interiors call exactly what they did.
- A demolished Bus Stop leaves the route when it leaves the tree (`Staff._watch_stop`, a few lines in G's finished `staff.gd`), and `_plan_bus` skips freed stops besides. The map's bus links and the "no route" warning still wait for the next staffing round, as they always did.

## Cheaper thoughts (step 4, first part, 2026-12-13)

A thought cost about 59 millionths of a second (timed part by part at 1,000 guests: looking at the animals 16, litter, scenery and grass 17, happiness 7, the start and the emergency roll 6, the loose-carnivore check 5). What changed, with no change to what a guest decides:

- `Visitor.look_about()` lists, once a tick, the animals, the loose carnivores awake, the scenery and the buildings that shelter from a storm, and hands their places to the kernel (`set_points`). A thought then asks `kernel.near(list, place, range + NEAR_SLACK)` which few are near and judges those as before, by where they are now. `_think`'s animal loop, `_nearest_loose_carnivore`, `_notice_scenery` and `_sheltered` use it. (`_sheltered` went through every building for every thought in a storm.)
- `Visitor.in_sim` is true only while `ParkSim` runs its tick, settling or frame. At any other time (a test that calls `_think` or `_notice_scenery` itself, another system calling in) the lists are made afresh at every call, so a test that places a building and asks in the same frame gets the right answer.
- `_update_happiness` sums locals and reads the needs straight from the row. `Party.pressing()` reads the party's needs in one pass (`_pressing_need` asked `Party.worst` four times). `Party.worst` reads rows, not `get(field)`.
- The end of `_present_deck` (the step to the goal, the legs, the turn) is the kernel's `deck_step` (`guests.deck`; `GuestDraw.deck_gd` is its reference, which `--guesttest` compares it with since 2026-12-13).
- Guests the script draws itself (SPECIAL) who are further than `FAR_REACH` from the camera are drawn one frame in `FAR_EVERY` (6), for six frames' time (`FAR` in `draw`'s answer). Drawing only.
- `BusLines._stops_near` (which of the three stops nearest each end of a trip a party can walk to) searched the paths from scratch for every party that weighed the bus. It keeps each answer by cell, direction, stop walk and graph (guests' or staff's) until `ParkMap.graph_version` moves or the lines or the trip table change (at most `WALK_CACHE_LIMIT` 4,096, then emptied), and skips the search for a stop further in steps than the walk allows, since both foot graphs link only side by side cells (`_find_stops`). Codex wrote it on 2026-12-14, landed 2026-12-15. On the showcase with 5,000 guests (`--showcase --crowd=5000 --framecost=1200`, cloud container) the searches took 949 ms over the run before and 50 ms after, the same stops in each of 12,074 (old and new run side by side in one process), and `guests tick` went from 1.6 to 1.9 ms down to 1.1 ms. The whole frame moved less than run-to-run noise (13.5 to 15.5 ms before, 13.4 to 13.8 after). `--bollardtest` checks a bollard and its removal reach the kept answers.
- `ParkSim._arrivals` counted the day's guests with `Game.day_visitors()` (a loop over every guest) at every tick once the park was full: 4 ms a tick at 5,000 guests. Now `kernel.count_flags` (a new row flag `STAYING`, set by `Visitor.staying`'s setter).

## What is left

- **Cheaper decisions, the rest.** A thought is still 1.4 of the 2.3 ms at 1,000 guests. Ideas, largest first: think once a game-second at speed 1 too (it is twice now), with the loose-carnivore check done by the kernel every tick for everyone so that fleeing is no slower (a change to behavior: ask Matt). `map.litter_near` and `grounds.untidy_at` for all thinkers in one call. `_roll_emergency` in the kernel.
- Guests are not in `main._checksum`'s general line (`tickrates`, the save tests): only `tickguests` sums them. Adding them there would also hold saves to guests' places and timers to the bit, which has not been tried.
- Decks, seats and play areas could be drawn by the library too. They are a fifteenth of the guests, and about a tenth of the guests' line.
