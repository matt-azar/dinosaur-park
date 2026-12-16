# Animals as rows and the spatial index (workstream D)

Part of the performance pass of 2026-12-12 (`docs/perf-overhaul-plan.md`, workstream D). Every goat, pig and dinosaur has a row of numbers in the native world, one spatial index over all of them answers "who is near", and the loops over every animal run in the library. Decisions stay in GDScript and run only for the animals that are due.

## Rules for every thread

- **Ask the index, do not loop over `Game.dinosaurs` or `Game.livestock.animals` for "who is near".** `Animals.K` (`scripts/entities/animals.gd`) is the park's `AnimalKernel`:
  - `Animals.K.count_near(x, z, r, kinds, need, skip)`: how many animals within `r` meters of a point. `kinds` is `Animals.K_DINO`, `K_GOAT`, `K_PIG` or `K_STOCK` (both), or-ed. `need` and `skip` are index bits (`Animals.E_...`): every bit of `need` set and none of `skip`. A living carnivore within 30 m: `count_near(x, z, 30.0, Animals.K_DINO, Animals.E_CARNIVORE, Animals.E_DEAD | Animals.E_CARRIED) > 0`.
  - `Animals.K.dinos_near(x, z, r, need, skip)`: the rows of the dinosaurs there, and `Animals.dino_of(row)` the `Dinosaur` (null if it has gone). `Animals.stock_of(row)` is the `Stock` of a goat's or pig's row.
  - The index is as of the start of the tick (`AnimalKernel.begin_tick`, called through `Livestock.begin_tick` by `Dinosaur.Herd` in slot "animals" before the livestock tick): code that runs later in the tick sees where animals stood when it began. A test that moves an animal by hand and then asks calls `Animals.refresh()` first.
  - Index bits: `E_DEAD`, `E_CARRIED`, `E_CARNIVORE`, `E_IN_WATER`, `E_ASLEEP`, `E_DOZING`, `E_HUNTING`, `E_STALKING`, `E_GUARD`, `E_FLEEING`, `E_MALE`, `E_GROWN`, `E_AFTER_STOCK` (hunting a goat or pig), `E_BASKING`, `E_MOVING`, `E_WILD` (a goat or pig outside any exhibit).
- **A goat or pig (`Stock`) is still a `Node3D`, but its fields are its row.** `position` may be written by anyone (the kernel takes a moved node in at the next tick). `a.place(p)` puts one down at once, on the ground, and is what new code should use. Every public name is as it was. `heading` set from outside snaps (no easing from the old one).
- **Free a goat or pig with `a.remove()`**, never a bare `queue_free()`. (A freed one is still dropped from its row by itself, but lists that held it are not told.)
- **The grazing grid is the library's.** `Livestock.pasture(cell)` and `graze(cell, kg)` are as they were. Code that wants a patch bare or the whole grid calls `Livestock.set_patch(block, left)`, `regrow_all()`, `grass_bytes()` (a byte a block, 255 = full) or `bare_patches(under)`: there is no `_pasture` dictionary to write.
- Seeded reserve and park runs shifted once with this change (the order animals sense and decide in, see "What changed in behavior").
- **Simulated animal code draws from `Animals.rng`, never the global `randf()`** (2026-12-13, the rule of `tick-rest.md`). `Livestock._init` calls `Animals.reseed()`, which sets the existing generator's seed to `Sim.seed_of("animals")`. This hashes the stream name and run seed. `Sim.rng("animals")` would create a fresh generator with that same seed. Livestock, wildlife and Moby use separate streams named `livestock`, `wildlife` and `titan`. Drawing (posing, dust, splashes) keeps the global one. A test that wants the same animals every time calls `Animals.seed_all(n)` (the global seed and `Animals.rng` alike). `Animals.pick(array)` is `pick_random()` on the animals' generator.

## Watch rows

Pool-5, 2026-12-16. The native world keeps one `Watch` alongside each dinosaur's movement row. It resets the entry on reuse. `GuestKernel.observe` accumulates raw weight, visible weight and weight adjusted for the show, in that order. The properties on `Dinosaur` read and write those exact totals for saves, decay and exhibit cards. The save format and the physical rows that `--rowsum` checks have not changed.

At less than half visibility a positive-weight look also records the animal's cell. `Watch.note` ignores places within two grid steps of the last, keeps only the latest visit to a given cell and retains eight cells. Dave asks for this short list through `Dinosaur.hid_cells`. It is a copy and is not saved. Use whole-list assignment in a test. The guest regression checks the side effects separately from the movement checksum.

## How it is built

| File | What |
|---|---|
| `native/src/spatial.zig` | `SpatialIndex`: a grid of 16 m squares over the map, rebuilt from the rows at the start of each tick. Each entry has a place, a kind (dinosaur, goat, pig), its row and the `E_` bits. `near` walks the squares a circle touches |
| `native/src/animals.zig` | the row tables (`Stock`, `Dino`), the pasture grid, and the kernels as plain functions over the world: `stockSense` (what each animal due a decision sees), `stockMove` (every animal's movement, turning, gait, hunger and thirst), `keepClear`, `makeRoom`, `rejoin`, `eat`, `findWater` (through `bank`, the bank finder dinosaurs share), the queries, `stockRender` (the MultiMesh buffers), and since 2026-12-14 a dinosaur's body against the fences (`bodyOf`, `bodyTo`, `freeBody`) |
| `native/src/body_route.zig` | Short routes around fence posts and along narrow banks. Each `Plan` holds a step and any retreat and turn it needs. `Motion.toward` applies the same limits when testing the first stride and taking it. |
| `native/src/animal_kernel.zig` | `AnimalKernel`, the class the script calls: it only converts arguments, hands places to the nodes that moved and takes in nodes other code moved or freed |
| `scripts/entities/animals.gd` | `Animals`: the constants of the rows, flags, states and records (`check()` compares them with the library's own lists), `K`, row to object (`stock_of`, `dino_of`), `sync` (the environment and moving vehicles handed over once a tick) |
| `scripts/entities/stock.gd` | `Stock`, the thin object: properties over the row, and the decisions (`_choose`) |
| `scripts/livestock.gd` | `Livestock`, the system in slot "livestock": the tick (`_step`), drawing (`draw_frame`), herds, feeders, carcasses and vultures, saving |

The world's `animals` part is reset by `Sim.begin` with the rest of the world, so rows never outlive a park. `Animals.kernel()` hands tuning constants (`Stock`'s) to the library again after each reset.

### A tick of the herds (`Livestock._step`)

1. `Animals.sync`: `Livestock.begin_tick` sends darkness, reserve mode, the grass clock, the exposed player's position and moving vehicles to the library. Dinosaur state already lives in rows.
2. `begin_tick`: nodes other code moved or freed are taken in, each row remembers where it stood (for drawing between ticks), rows let go are freed, the index is built.
3. Once a second: carcasses and vultures, the herds' grounds. Every 0.3 s: which dinosaurs hunt livestock.
4. `stock_sense(dt)`: for each animal whose half-second is up the library looks about once and fills a record of 28 numbers (`Animals.R_...`: the nearest hunter, a scare, herd mates' center and count, crowding, food and water here, people and vehicles near, a rival). **All have looked before any decides.**
5. `Stock._choose(recs, o, self)` decides for each from its record and sets a goal, a state or an action through the kernel (`stock_head_for`, `stock_flee`, `stock_eat`, `stock_drink`, `stock_rejoin`, ...). Decisions are the old `_decide`, with every scan replaced by a field of the record.
6. `stock_move(dt)`: every animal moves, turns, eats down its needs and ages. It answers the few that need the script: 1 = plan a way round (`Stock._plan`, via `map.dino_path`), 2 = it gave up.

A goal, an anchor, a threat and a herd's center are flat (x, z). The getters answer a `Vector3` with y 0 (or `Vector3.INF` for none), and distances to them are flat.

### Drawing

`Livestock.draw_frame(delta, alpha)` asks `stock_render` for each kind's MultiMesh buffer: every animal within `SHOW_REACH` of the camera, between where it stood when the tick began and where it ended, by `alpha`. Nothing simulated is written. The buffers grow in blocks of 64 instances so the MultiMesh is seldom made anew. While the game is paused `pull()` takes in nodes moved by hand (the picture flags).

### Dinosaurs (second part, 2026-12-13)

A `Dinosaur` stays a `Node3D` with its model. Its place is the node's and the row's alike: the library walks it and places the node, and takes in where other code puts the node (further than 6 m in a tick counts as set down, nothing is drawn across it). `hunger`, `thirst`, `health`, `age`, `growth`, `lame`, `_heading`, `_speed` and the timers (`beaten`, `fight_cool`, `_hunt_rest`, `_raid_rest`, `_prowl_t`, `_shun_t`, `_struck_t`, `_stagger`) are properties over the row. `state`, `dead`, `carried`, `sick`, `stalking`, `male` and `_target` are the script's, written through to the row by their setters. `_fill_row()` hands over what seldom changes (speeds, rates, lifespan, girth): after `setup`, a load and `Wildlife.inherit`.

`Dinosaur.Herd` (`Dinosaur.herd`, slot "animals", registered by `Livestock._ready`) is the system. A tick:

1. `Livestock.begin_tick`: the moment and the vehicles go to the library, nodes moved or freed are taken in, the index is built. (`Eased.restore()`, first in slot "clock", has first put back every dinosaur drawn between two places: `Animals.restore()`.)
2. `dino_needs(dt)`: hunger, thirst, age, growth, health and the timers of every dinosaur (`needsOne`). It answers the few the script must act on: grown enough to resize the model (`_resize`), or at the end of its health or days (`die`).
3. `dino_due(dt, Sim.tick, eye, fwd, far, cam)`: who gets a step of its own script (`sim_tick`, then `_live`: decisions, what its state does, water, flight) and with how much time. The camera arguments stay so the call does not change, and they are not read: where the camera looks must not change who steps, and neither must a graphics preset (`presetpark` and `presetreserve`). A park steps every living dinosaur every tick. A reserve steps every living dinosaur every third tick, staggered by its number (`turn = tick + number`, `turn % 3`). Those keep `stag` and a lease of 3, so they keep walking the current way between decisions. An animal that is busy is due every tick instead, with lease 1: hunting (a stalk or a chase, both `State.HUNT`; the strike from the water, `State.AMBUSH`; a carnivore feeding on a kill, `State.EAT`), fleeing, fighting, swimming (`State.SWIM`, and swimming back to shore, `State.RETURN_BANK`), or within 40 m of the owner on foot (`player_on` and a flat distance; the notice distances live only in GDScript, `OWNER_NOTICE` 22 and `OWNER_WARY` / `OWNER_HUNGRY` 45, so 40 m stands in for them). A carcass is due once a second (`turn % 15`). The first `Dinosaur.VIEW_FROM` ticks follow the same rule, because the schedule does not wait for a camera. Drawing still uses `Settings.view_distance()` and `Animals.watched`. The camera rule this replaced (grok-27, 2026-12-15) stepped every animal inside 850 m or in front of the camera every tick, so on a 94-dinosaur reserve Low's animals tick rose from 1.06 to about 1.8 ms, the same as Ultra, and who was "out of view" still depended on where the camera looked. Measured after this schedule (2026-12-15), headless, 376 dinosaurs and 144 livestock, frames 300 to 800: the animals line fell from 18.00 ms to 15.61 ms, and `animals tick` from 7.34 ms to 4.41 ms. Low and Ultra (`--preset=0` and `--preset=3`) printed the same reserve `TICKS` line.
4. `_move` no longer walks: it hands the library the first two waypoints of `_route` and how it goes (`dino_go`, `dino_stand`). `dino_move(dt)` then walks every dinosaur on its feet (`walkStep`: steering round others through the index, weight, strides checked against fences with `mayStep` for the center and, since 2026-12-14, `bodyStep` or `sweepAmong` for the whole body, after setting one found over a fence down clear, `freeBody`) and answers waypoints reached and ways blocked (`_moved`). `_route` stays the script's array. What moves a dinosaur outside its walk (wading, swimming, a lunge, a nudge, facing something) calls `dino_body_move(row, x, z, dx, dz, heading)` through `Dinosaur.body_move`: the same `bodyTo` step, the row taking the place, heading and bends, the answer the share of the move made, for the node. Both set the row's `fence_seen` (1 + the fence edges within reach), which tells the drawing whether to ask about the bends (`Dinosaur._drawn_bend`). See "A dinosaur's whole body" in `docs/concepts/movement.md`.
5. Stepped by hand (`d._process(dt)`, `d._move(dt)`, which tests use) one animal does all of this for itself at once (`dino_needs_row`, `dino_move_row`). The engine never calls `_process` (`set_process(false)` in `_ready`).

A frame: `dino_draw` works out how closely each is watched and the time to pose it by, places the nodes of those in view between where the tick began and ended, and the script poses only those (`_pose`). `rotation.y` is drawn state, `_heading` the simulation's.

The index's bits of a dinosaur follow from its row (`dinoBits`). Questions asked outside the dinosaurs' tick (`_nearest_threat`, `_warn_herd`, `_around` from a test or a shot heard) make the index anew first (`Dinosaur._fresh`). `Wildlife` steps in slot "wildlife" (`sim_tick`).

**Reserve state checks.** On December 15, 2026, Codex@dellpc replaced the last four numeric comparisons in reserve stepping with `EAT`, `SWIM`, `RETURN_BANK` and `AMBUSH` (item-50, `613478f`). Keep both `DS` tables aligned with `Dinosaur.State`. `Animals.check()` verifies the extra names returned by `names(12)` since AnimalKernel 14. The schedule and saved numbers stayed the same. Using `--ticks=600 --deterministic` on the showcase and on `--reserve --stock`, both pairs of checksums matched, including animal hashes 4059697592 and 2827119012. Repeat `animaltest` and `presetreserve` after changing either table.

### Walking and drinking at fences (AnimalKernel 15)

`Animals.footwork` grows with the dinosaur rows. Each worker writes only its own animal's plan. The search uses a local set of fence sections and allocates nothing on a tick. `Map.fitAmong` supplies the bends that make a standing pose possible. `Map.sweepAmong` checks the path to it. The walker checks the actual stride again against the current map. `dino_turning(row)` lets a chase keep the same route through a retreat and turn when the goal and graph have stayed the same. See "Turning beside a fence" in `docs/concepts/movement.md`.

A new or reused row starts with an empty plan. The 73 dinosaur fields no longer include the old backing and spinning timers. Only the existing poses, including neck and tail bends, go into the save. On load the route and plan are rebuilt.

`dino_find_water(row, x, z, region, near, busy, bad_x, bad_z, refused)` passes the body and refused cell indices to `Animals.bank`. It only tests poses at cells that could beat the best choice so far. `dino_drink_edge(row, x, z)` uses the same `Ground.drinkEdge` on arrival. `dino_has_water(row, region)` asks `bank` to stop at the first usable bank. It skips herd preferences and temporary refusals when checking the enclosure. A drinkable edge needs open water and a pose facing it, allowing the head to turn. Goats and pigs still use the same bank finder without the pose check. `--demo --fencestucktest` checks both a long unsuitable bank and one remaining usable side of a small pond.

### Swimming water (AnimalKernel 13)

On a cache miss, `WaterHabitat.survey` asks `AnimalKernel.water_survey(region, reserve)` for pairs of cell indices. Each water cell points to the next cell toward its bank. The first predecessor is the bank itself. The script restores the dictionary in that order, since seeded choices index its keys. As before, all swimmers in a region share the dictionary and its keys until the map graph changes.

`native/src/water_survey.zig` reads the world map's settled shore and fence data. It floods east, west, south, north in the same order as `ParkMap.DIRS4`. The output holds the queue. A component open to the map edge or to another mainland bank is discarded but stays marked as visited. A private island is allowed only when its unfenced water neighbors all belong to this component. A bridge excludes a cell from swimming. Reserves skip sea starts.

`--reserve --stock --animaltest` compares the original GDScript with the new path, including conversion, dictionary order, shared caches and a fence edit. The release build on the cloud machine took 47.57 ms in script and 5.89 ms with Zig for 3,644 water cells (median of five uncached surveys, fixed 60). These are survey times, with no saving expected on cache hits. The park and reserve `--swimpreytest` cases also check the return paths against `scripts/water_survey_ref.gd`.

## Forming herds after a crowded release

Item-55, Codex@cloud-a883, December 16. The ceiling test releases most of a thousand animals on one spot. `Livestock._band` used to resolve nearly a million neighboring rows to nodes and calculate distances even for animals without a herd and herds that were already full.

`a7b07940` builds a row mask only when it finds an animal that needs a herd. It marks members of herds with room, marks new members as they join and removes all members when a herd fills. `stock_near` still supplies living animals of the same kind in the same region and in the same order. Strictly smaller distance wins, so the first zero ends the search. The small-herd merge and split passes are unchanged. Rebuild the mask on each call because regions, members and row ownership can change.

Run `tools/test/run_all.sh -j 1 -k '^dinotest '`. A temporary trace around the whole of `_band` on Linux ReleaseFast measured the first thousand-animal grouping at 1,095,093 µs before and 40,620 µs after. The part before merging and splitting fell from 1,088,501 to 35,092 µs. The same run's 120-step mean fell from 9.778 to 1.000 ms. Those are single samples on a shared machine. The largest step can still exceed one frame. See [loaded runs and budgets](test-reliability.md).

For a parity check, at the end of each `_band` append each animal’s number, region and band to a `PackedInt32Array` in array order. Compare the size and Godot hash after every call in `--demo --dinotest` at fixed 60 fps. The before and after traces matched at all 1,442 calls, including row reuse and the crowded split. The first 1,000-animal array hashed to 2528314778. This checks the assignment order independently of the timing threshold.

## What changed in behavior

Accepted under "seeded runs may shift, judge by outcomes" (Matt, 2026-12-12):

- Every goat and pig moves every tick. The old far-away coarse steps (a third of the far herd a frame) are gone, and `coarse` does nothing.
- All sensing in a tick happens before any deciding, so two animals deciding in the same tick do not see each other's new choice until the next.
- Herd mates are found through the index (order by square), not by walking the herd's list.
- Distances to goals, anchors and threats are flat. On steep ground an animal reaches a goal a little sooner.
- After the script plans a way round, the animal sets off on the next tick.

## Files outside D's list

`scripts/world/graze_marks.gd` and `scripts/dino_routine_test.gd` (nobody's) wrote the `_pasture` dictionary directly. They now call `set_patch`, `grass_bytes`, `regrow_all` and `bare_patches`. `scripts/entities/animals.gd` is new and D's.

## Measurements

Cloud container (4 cores), the full reserve: `godot --headless --path . --fixed-fps 60 -- --reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4 --framecost=1500` (376 dinosaurs, 1,040 goats and pigs, one tick a frame), mean milliseconds a frame.

| Step | Animals | Dinosaurs | Goats and pigs | Whole frame |
|---|---|---|---|---|
| Before (dev cd07f9b) | 23.26 | 12.50 | 10.74 | 27.01 |
| 1. Goats and pigs in rows, on the tick, the index (dev cfa9655) | 15.19 | 11.98 | 3.20 | 18.69 |
| 2. Dinosaurs on the tick, needs, walking and drawing in the library, scans through the index | 6.77 | 5.28 (tick 3.08, draw 2.20) | 1.43 | 9.63 |

One run each, and the container varies by about a millisecond. Of the 6.8 ms: about 2.2 is posing the skeletons of the dinosaurs in view (`DinoModel.animate`, workstream E's), about 1.5 the dinosaurs' decisions (`_decide`), about 1.5 the rest of their script a tick (`_live`, `_act`, the routine), 1.4 the goats' and pigs' decisions.

## Second session (2026-12-13, 04:45 to 07:10 UTC)

All on dev, the whole suite green:

- F's two lines: `Dinosaur._route_to` and `Stock._plan` call `map.dino_path(a, b)` (589e5ce).
- The animals' own generator (`Animals.rng`, see the rules above), `scripts/fishery.gd` and Moby (`titan.gd`) on the tick (Moby in slot "animals", drawn eased between ticks), and a reserve that runs the same at any frame rate: `tickreserve` in `run_all.sh` is now `SAME 30 144 --reserve --stock --speed=4 --ticks=1500 --unlocked`. Three things stood in the way: the checksum read where dinosaurs were drawn, not where they stood (`Eased.restore()` now puts them back, `main._checksum` calls it), out of view was the last frame's (now the camera at the tick), and the camera was placed after the first tick or two depending on the frame rate (`Dinosaur.VIEW_FROM`).
- The 46-48 ms dinosaur ticks A found on the full reserve (634970e): each Deinosuchus or Spinosaurus going for its first swim surveyed all the island's water by itself (`WaterHabitat.survey`, about 43 ms each). The survey is now one for each region and map version, shared by every swimmer (`_surveys`), and walks the map's arrays instead of asking the map cell by cell (about 20 ms, once). The slowest frames left in a 1,500-frame run are 16 to 37 ms, several systems landing on one frame, none above 12 ms alone.
- `--animaltest` (`scripts/animal_test.gd`, in `run_all.sh`): `Animals.check()`; every living dinosaur's needs stepped once by `dino_needs` against `needsOne` written out in GDScript, with animals set up to starve, go thirsty, be sick, sleep, be lame, despair and die (identical); a herbivore walking three waypoints against `walkStep` written out (2e-5 m apart: places come back as 32-bit vectors), then running into a fence it must not pass; the index against a plain count at 300 points and 7 filters (exact).
- The stale names in `docs/concepts/` are gone.

### Balance after the change (40-day reserve runs)

`python3 tools/test/reserve_runs.py --days 40 --seeds 1-4` (island 7). Herbivores/carnivores and goats and pigs on day 40:

| Seed | Before (cd07f9b) | After the move (589e5ce) | Now, with the ceiling below (500c982) |
|---|---|---|---|
| 1 | 85/56, 4 | 82/47, 50 | 26/35, 0 |
| 2 | 59/41, 0 | 308/114, 1,039 | 322/148, 147 |
| 3 | 1,207/76 on day 37 (Thescelosaurus 1,074), 143 | 376/60, 1,009 | 175/96, 215 |
| 4 | 134/58, 0 | 90/53, 237 | 109/57, 144 |

The before runs give the figures of the first session exactly. Kills per hunter a day (days 1-36, all seeds) did not move: Allosaurus 0.23 before and 0.25 after, Deinosuchus 0.27 and 0.33, Deinonychus 0.08 and 0.10, Tyrannosaurus 0.35 and 0.28. What moved is the goats and pigs: before, the hunters wiped them out in three seeds of four; after the move they got past their first weeks in all four, and then nothing held them down (they did in seed 3 before too, once they survived). At 1,000 and more they fill the reserve's one ceiling (1,500, shared with the dinosaurs and their eggs) and stop the dinosaurs breeding. So in a reserve a female now breeds slower as goats and pigs fill `WILD_SHARE` of the island's pasture (`Livestock.breed_pace`, 347 on 256 cells: see `docs/concepts/livestock.md`, the figure is ours). With it, day 40 has 0 to 215 and none ran away.

The reserve swings either way in both the old and new code: hunters win in some seeds (seed 1 now: Edmontosaurus, Thescelosaurus and Deinonychus gone by day 38) and prey booms in others (Thescelosaurus 1,074 in seed 3 before, Edmontosaurus 212 in seed 2 now). Thescelosaurus died out in three runs of four now, and was down to 0 to 5 in three of four before. That is the ecology's balance, not this pass's, and wants its own pass over more seeds.

### Measured

The full reserve (the command above), this session's code against the first session's (89ba57b), run alternately on the same container: animals 6.89 and 5.84 ms a frame before, 6.21 and 7.26 now. The container swings by more than this session changed: the mean was not its aim. Where the dinosaurs' time goes now, from `tools/profile/instrument.py` on the same run (wrapped, so about 1.5 times the real figures): `_pose` 2.6 ms (148 animals posed a frame), `_live` 1.1 ms of its own and 3.9 with what it calls (219 a frame), `Livestock._step` 0.6 (2.2 with the goats' and pigs' decisions, `Stock._choose` 0.55 of its own for 130 a frame), `_act` 0.43, `_decide` 0.34 of its own (31 a frame, 1.2 with what it calls), the routine 0.56, `_move` 0.17, `_guard_brood` 0.14, `breeding_block` 0.25 with what it calls.

## Where it stopped (2026-12-13, 07:10 UTC) and what is next

Not done, in the order worth doing:

1. `_live`'s state machine for the common states (grazing, wandering, resting, drinking) into the library: the dearest script left (3.9 ms wrapped). Then `_decide`. Hunting last. `dinoNeeds`, `dinoMove` and `stockMove` run as H's jobs: a new loop follows `docs/perf/threads.md`.
2. Posing (`_pose` and `DinoModel.animate`, E's) is the largest part of the animals' frame: an animal asleep or standing could be posed every other frame at distance level 1 and up. A look to judge, not a figure: E's or Matt's call.
3. The reserve's ecology over 8 seeds (hunters win in some runs, prey booms in others, before and after this pass). Matt's own plan of 2026-12-11 was to pull the hunters back.
4. `stockSense` is left on one thread by H (it writes other rows): split it into a read pass and an apply pass if it ever matters (0.13 ms). Anything new moved into the library should be written as a `jobs.each` body by `docs/perf/threads.md`'s rules.
