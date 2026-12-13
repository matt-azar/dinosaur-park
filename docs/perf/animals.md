# Animals as rows and the spatial index (workstream D)

Part of the performance pass of 2026-12-12 (`docs/perf-overhaul-plan.md`, workstream D). Every goat, pig and dinosaur has a row of numbers in the native world, one spatial index over all of them answers "who is near", and the loops over every animal run in the library. Decisions stay in GDScript and run only for the animals that are due.

## Rules for every thread

- **Ask the index, do not loop over `Game.dinosaurs` or `Game.livestock.animals` for "who is near".** `Animals.K` (`scripts/entities/animals.gd`) is the park's `AnimalKernel`:
  - `Animals.K.count_near(x, z, r, kinds, need, skip)`: how many animals within `r` meters of a point. `kinds` is `Animals.K_DINO`, `K_GOAT`, `K_PIG` or `K_STOCK` (both), or-ed. `need` and `skip` are index bits (`Animals.E_...`): every bit of `need` set and none of `skip`. A living carnivore within 30 m: `count_near(x, z, 30.0, Animals.K_DINO, Animals.E_CARNIVORE, Animals.E_DEAD | Animals.E_CARRIED) > 0`.
  - `Animals.K.dinos_near(x, z, r, need, skip)`: the rows of the dinosaurs there, and `Animals.dino_of(row)` the `Dinosaur` (null if it has gone). `Animals.stock_of(row)` is the `Stock` of a goat's or pig's row.
  - The index is as of the start of the tick (`AnimalKernel.begin_tick`, called by `Livestock.sim_tick` in slot "livestock"): code that runs later in the tick sees where animals stood when it began. A test that moves an animal by hand and then asks calls `Animals.refresh()` first.
  - Index bits: `E_DEAD`, `E_CARRIED`, `E_CARNIVORE`, `E_IN_WATER`, `E_ASLEEP`, `E_DOZING`, `E_HUNTING`, `E_STALKING`, `E_GUARD`, `E_FLEEING`, `E_MALE`, `E_GROWN`, `E_AFTER_STOCK` (hunting a goat or pig), `E_BASKING`, `E_MOVING`, `E_WILD` (a goat or pig outside any exhibit).
- **A goat or pig (`Stock`) is still a `Node3D`, but its fields are its row.** `position` may be written by anyone (the kernel takes a moved node in at the next tick). `a.place(p)` puts one down at once, on the ground, and is what new code should use. Every public name is as it was. `heading` set from outside snaps (no easing from the old one).
- **Free a goat or pig with `a.remove()`**, never a bare `queue_free()`. (A freed one is still dropped from its row by itself, but lists that held it are not told.)
- **The grazing grid is the library's.** `Livestock.pasture(cell)` and `graze(cell, kg)` are as they were. Code that wants a patch bare or the whole grid calls `Livestock.set_patch(block, left)`, `regrow_all()`, `grass_bytes()` (a byte a block, 255 = full) or `bare_patches(under)`: there is no `_pasture` dictionary to write.
- Seeded reserve and park runs shifted once with this change (the order animals sense and decide in, see "What changed in behavior").
- **Simulated animal code draws from `Animals.rng`, never the global `randf()`** (2026-12-13, the rule of `tick-rest.md`). It is seeded from the run (`Animals.run_seed("animals")`, from `main._run_seed`) when `Livestock` starts; `Livestock.rng`, `Wildlife.rng` and Moby's `_rng` are seeded the same way under names of their own. Drawing (posing, dust, splashes) keeps the global one. A test that wants the same animals every time calls `Animals.seed_all(n)` (the global seed and `Animals.rng` alike). `Animals.pick(array)` is `pick_random()` on the animals' generator.

## How it is built

| File | What |
|---|---|
| `native/src/spatial.zig` | `SpatialIndex`: a grid of 16 m squares over the map, rebuilt from the rows at the start of each tick. Each entry has a place, a kind (dinosaur, goat, pig), its row and the `E_` bits. `near` walks the squares a circle touches |
| `native/src/animals.zig` | the row tables (`Stock`, `Dino`), the pasture grid, and the kernels as plain functions over the world: `stockSense` (what each animal due a decision sees), `stockMove` (every animal's movement, turning, gait, hunger and thirst), `keepClear`, `makeRoom`, `rejoin`, `eat`, `findWater`, the queries, `stockRender` (the MultiMesh buffers) |
| `native/src/animal_kernel.zig` | `AnimalKernel`, the class the script calls: it only converts arguments, hands places to the nodes that moved and takes in nodes other code moved or freed |
| `scripts/entities/animals.gd` | `Animals`: the constants of the rows, flags, states and records (`check()` compares them with the library's own lists), `K`, row to object (`stock_of`, `dino_of`), `sync` (the moment's weather, vehicles and dinosaurs handed over once a tick) |
| `scripts/entities/stock.gd` | `Stock`, the thin object: properties over the row, and the decisions (`_choose`) |
| `scripts/livestock.gd` | `Livestock`, the system in slot "livestock": the tick (`_step`), drawing (`draw_frame`), herds, feeders, carcasses and vultures, saving |

The world's `animals` part is reset by `Sim.begin` with the rest of the world, so rows never outlive a park. `Animals.kernel()` hands tuning constants (`Stock`'s) to the library again after each reset.

### A tick of the herds (`Livestock._step`)

1. `Animals.sync`: the hour (night, dark, storm), moving vehicles and every dinosaur's place and state go to the library (`Dinosaur.surface`, see "Dinosaurs for now").
2. `begin_tick`: nodes other code moved or freed are taken in, each row remembers where it stood (for drawing between ticks), rows let go are freed, the index is built.
3. Once a second: carcasses and vultures, the herds' grounds. Every 0.3 s: which dinosaurs hunt livestock.
4. `stock_sense(dt)`: for each animal whose half-second is up the library looks about once and fills a record of 28 numbers (`Animals.R_...`: the nearest hunter, a scare, herd mates' center and count, crowding, food and water here, people and vehicles near, a rival). **All have looked before any decides.**
5. `Stock._choose(recs, o, self)` decides for each from its record and sets a goal, a state or an action through the kernel (`stock_head_for`, `stock_flee`, `stock_eat`, `stock_drink`, `stock_rejoin`, ...). Decisions are the old `_decide`, with every scan replaced by a field of the record.
6. `stock_move(dt)`: every animal moves, turns, eats down its needs and ages. It answers the few that need the script: 1 = plan a way round (`Stock._plan`, the path graph), 2 = it gave up.

A goal, an anchor, a threat and a herd's center are flat (x, z). The getters answer a `Vector3` with y 0 (or `Vector3.INF` for none), and distances to them are flat.

### Drawing

`Livestock.draw_frame(delta, alpha)` asks `stock_render` for each kind's MultiMesh buffer: every animal within `SHOW_REACH` of the camera, between where it stood when the tick began and where it ended, by `alpha`. Nothing simulated is written. The buffers grow in blocks of 64 instances so the MultiMesh is seldom made anew. While the game is paused `pull()` takes in nodes moved by hand (the picture flags).

### Dinosaurs (second part, 2026-12-13)

A `Dinosaur` stays a `Node3D` with its model. Its place is the node's and the row's alike: the library walks it and places the node, and takes in where other code puts the node (further than 6 m in a tick counts as set down, nothing is drawn across it). `hunger`, `thirst`, `health`, `age`, `growth`, `lame`, `_heading`, `_speed` and the timers (`beaten`, `fight_cool`, `_hunt_rest`, `_raid_rest`, `_prowl_t`, `_shun_t`, `_struck_t`, `_stagger`) are properties over the row. `state`, `dead`, `carried`, `sick`, `stalking`, `male` and `_target` are the script's, written through to the row by their setters. `_fill_row()` hands over what seldom changes (speeds, rates, lifespan, girth): after `setup`, a load and `Wildlife.inherit`.

`Dinosaur.Herd` (`Dinosaur.herd`, slot "animals", registered by `Livestock._ready`) is the system. A tick:

1. `Livestock.begin_tick`: the moment and the vehicles go to the library, nodes moved or freed are taken in, the index is built. (`Eased.restore()`, first in slot "clock", has first put back every dinosaur drawn between two places: `Animals.restore()`.)
2. `dino_needs(dt)`: hunger, thirst, age, growth, health and the timers of every dinosaur (`needsOne`). It answers the few the script must act on: grown enough to resize the model (`_resize`), or at the end of its health or days (`die`).
3. `dino_due(dt, Sim.tick, eye, fwd, far, cam)`: who gets a step of its own script (`sim_tick`, then `_live`: decisions, what its state does, water, flight) and with how much time. Everyone every tick, but one out of view in a reserve every third tick, and a carcass once a second. "Out of view" is worked out here from the camera as it stands at the tick (`Animals.watched`, the same levels `dino_draw` gives), never from what the last frame drew, so a run is the same at any frame rate (`--unlocked`). In the first `Dinosaur.VIEW_FROM` (30) ticks nobody is out of view: the camera rig places the camera after the first tick or two, at a time that depends on the frame rate.
4. `_move` no longer walks: it hands the library the first two waypoints of `_route` and how it goes (`dino_go`, `dino_stand`). `dino_move(dt)` then walks every dinosaur on its feet (`walkStep`: steering round others through the index, weight, strides checked against fences with the map's `mayStep`) and answers waypoints reached and ways blocked (`_moved`). `_route` stays the script's array.
5. Stepped by hand (`d._process(dt)`, `d._move(dt)`, which tests use) one animal does all of this for itself at once (`dino_needs_row`, `dino_move_row`). The engine never calls `_process` (`set_process(false)` in `_ready`).

A frame: `dino_draw` works out how closely each is watched and the time to pose it by, places the nodes of those in view between where the tick began and ended, and the script poses only those (`_pose`). `rotation.y` is drawn state, `_heading` the simulation's.

The index's bits of a dinosaur follow from its row (`dinoBits`). Questions asked outside the dinosaurs' tick (`_nearest_threat`, `_warn_herd`, `_around` from a test or a shot heard) make the index anew first (`Dinosaur._fresh`). `Wildlife` steps in slot "wildlife" (`sim_tick`).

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

## Where it stopped (2026-12-13) and what is next

Done and on dev: everything above, the whole suite green (96 of 96).

Not done, in the order worth doing:

1. **The 40-day reserve runs after the change were not made.** The before runs are summarized here: seeds 1, 2 and 4 ended day 40 with 85/56, 59/41 and 134/58 herbivores/carnivores and the livestock hunted out; seed 3 ran to the 1,500 cap on Thescelosaurus. Run `python3 tools/test/reserve_runs.py --days 40 --seeds 1-4` (about 40 minutes each, in parallel) and compare by outcome: every species alive as before, no explosion. Re-tune if the tick moved the balance.
2. **A kernel-against-reference test** (`--animaltest`): `Animals.check()` (the constants) exists but is not run by any test yet. Add `scripts/animal_test.gd` with one line in `main.gd` and one in `run_all.sh`: `check()`, then `needsOne` and `walkStep` against the old GDScript (`git show cfa9655:scripts/entities/dinosaur.gd`, `_update_needs`, `_move_step`).
3. **Random numbers**: the animal scripts still draw from the global `randf()`. For runs that are the same at any frame rate they need a generator of their own seeded from the run (`docs/perf/tick-rest.md`), and the tests' `seed(...)` calls with it.
4. `_decide` is the dearest thing left in the script: `_guard_brood` still walks every hunter, `Wildlife._rivals`, `breeding_block` and `_breed` walk `Game.dinosaurs`. `Stock._cover_near` and `_fresh_ground` are GDScript.
5. Posing (`DinoModel.animate`, about 40 microseconds) is E's file. Standing and sleeping animals could be posed less often from `dino_draw`.
6. `scripts/entities/titan.gd` and `scripts/fishery.gd` still step by the frame (nobody's files).
7. Threads (workstream H): `dinoNeeds`, `dinoMove` and `stockMove` are loops over rows with no engine calls inside and are the ones to chunk.
8. `docs/concepts/livestock.md` and `dinosaurs.md` still name functions that are gone (`_hear_alarm`, `_look_out`, `_move_step`).
