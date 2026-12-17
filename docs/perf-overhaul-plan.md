# Performance overhaul plan

> **Shipping reference.** This note records work on earlier revisions. Use the [DP-Zig source map](orientation.md) and [current checks](testing-flags.md) for dev. Older paths and commands refer to the [archived game](versions.md).

Status (2026-12-14): the pass ended on 2026-12-13. This file is its record: the targets, the contracts, and what each workstream did. What is still open is in `docs/perf/handoff.md`.

Written 2026-12-12 (evening) for the large pass Matt asked for: "as much native zig porting of hotspots as possible along with all of the potential improvements you've just outlined". It followed the first native plan (the profile and what the first kernels taught; `docs/native-plan.md`, removed 2026-12-13 as finished, in git history, last at 9f7cca5) and `docs/native.md` (the Zig build).

**Phase 0 is built (workstream A, 2026-12-12 night).** The contracts below are written as they stand in the code, and "What phase 0 built" after them is the short list a phase 1 thread started from. The workstream sections are the plan as it was written. Where one of them and the code differ, the code is right, and `docs/perf/` says what landed.

New rules for this pass (Matt, 2026-12-12, relayed by the coordinator):

- The target is a mid-range PC (about a 6-core CPU and a GTX 1660 or RTX 3050 class card). The mid-range reference machine is Matt's 2019 gaming laptop, `dellpc` (called `omarchy` in notes before 2026-12-14). His older laptop, `mjapc` (i7-10510U, Intel UHD), is the Low preset check, not the goal.
- Frame rates (Matt, 2026-12-12 22:00 UTC): at least 30 fps everywhere, the Low preset on `mjapc` included. 60 fps is the goal on mid-range machines (`dellpc`), mainly for first person (walking, driving, the helicopter, the rifle). Do not chase 60 on weak hardware: tune the presets and LOD distances to these two figures.
- The browser build must never constrain the desktop game. It may lag behind or drop features.
- As much of the simulation's hot code in Zig as is practical.
- The native library is required (Matt, 20:41 UTC). See "Decisions" near the end.

## What the measurements say

- Matt's laptop, Medium, 350 guests: 35.8 ms a frame = GPU 20.8 + drawing on the CPU 6.1 + game logic about 10. Half render scale gained almost nothing, so the GPU cost is triangles and draw calls (about 2 million triangles and 1,000 draw calls on the showcase), not pixels.
- Cloud, headless, showcase with 1,000 guests: about 17 ms of logic a frame, about 13 of it guests. Reserve with 1,416 animals at 4x speed: about 23 ms.
- What the first kernels taught (the reason for the shape of this plan):
  1. A kernel pays when it runs a loop over arrays. Called once per entity from GDScript it gains little: the followers' step is twice as fast in Zig and saved 0.15 ms a frame.
  2. State that lives in engine nodes cannot be batched. A guest's `position` is the node's, so every guest crosses into the library by itself. The drawn state, which we moved into rows, could be batched: the renderer's buffers went from 1.8 to 0.2 ms.
  3. So the large wins need the data to move first (rows in the library), then the loops, then threads over the rows.
- The cloud machine's frame time varies by 2 ms and more between runs. Small gains must be read from per-system timers, not from one frame-time figure.

## The shape of the pass

Four ideas, in the order they unlock each other:

1. **One simulation tick, apart from drawing.** The simulation steps a fixed length of game time a fixed number of times a second. Drawing happens every frame and only eases toward the simulated state. Logic cost stops scaling with the frame rate, runs become repeatable whatever the frame rate, and a tick is a natural unit to hand to worker threads.
2. **Entities as rows.** Guests, livestock and dinosaurs keep their numbers (place, heading, needs, timers, state codes) in rows owned by the native library. A thin GDScript object stays for each one so the rest of the game and the UI read the same names as today.
3. **Kernels over the rows, sharing one native world.** The map (heights, water, walkable, regions, bridges, fences), the spatial index and the animal rows live in one native `World`. Kernels call each other in Zig, never through GDScript. Since 2026-12-13 the guest rows are the guest kernel's own table (`native/src/guest_kernel.zig`), not a part of `World`: guests outlive a park's world by a frame, and the world is let go at each new park. The kernel still reads the ground from `World`'s map.
4. **Threads over the kernels.** A job pool in the library splits row ranges across cores. Results are merged in row order so a run is repeatable.

Beside these: the render thread setting, the geometry and draw-call pass, background loading, and presets retuned for the new target.

## Phases

| Phase | What | Who | Blocks |
|---|---|---|---|
| 0 (done) | Baseline and tools: per-system timers, benchmark profile, deterministic mode, native core contracts | workstream A alone | everything |
| 1 | In parallel: B render thread and loading, C guests as rows, D animals as rows and spatial index, E geometry and LOD, F map kernels, G staff and vehicles onto the tick | one thread each | phase 2 |
| 2 | Threads over the kernels (H), presets retuned (E), whole-game measurement, docs folded together | A and H, then E | merge to master |

Phase 0 had to be on dev before any phase 1 thread that touches the simulation started (B and E, which do not, began beside it). It was small on purpose: it only fixed the contracts the others build on. Phase 1 threads never wait on each other, only on phase 0. Phase 2 starts when C, D and F have their rows and kernels in.

## Contracts

These were fixed by workstream A in phase 0 and are changed afterward only by A, on request. They are written here as built.

### 1. The tick (`scripts/sim.gd`, autoload `Sim`)

- `Sim.TICK` is 1/15 game-second (four 60 fps frames at speed 1, one at speed 4, which is the step the headless tests always took). Each frame `Sim` runs as many ticks as the game speed and the real time passed call for, at most `Sim.MAX_TICKS` (8) a frame, so a slow frame cannot spiral: the game falls behind real time instead and the backlog is dropped. Paused, or held (`Sim.hold("loading")` / `Sim.release("loading")`): none.
- A system is any object registered in a slot: `Sim.register("vehicles", self)`. The slots step in the order of `Sim.ORDER` (clock, guests, parties, arrivals, animals, livestock, fishery, wildlife, staff, medical, security, vehicles, research, events, marketing, story, world), every tick. Several systems may share a slot and step in the order they registered. A freed system drops out by itself. `Sim.unregister(self)` takes one out. A new slot is one line in `ORDER`, added by A on request.
- A system has either half or both: `sim_tick(dt)` (simulation: may change state, `dt` is always `Sim.TICK`) and `draw_frame(delta, alpha)` (drawing: reads state, changes only what is drawn). `alpha` is how far the frame is between the last tick and the next, 0 to 1 (1 in a locked run). Each frame `Sim` runs the due ticks, then every `draw_frame` once, all before any node's `_process` (`Sim` is the first autoload and has process priority -1000). Nothing in `_process` or `draw_frame` may change simulated state once a file is converted.
- **Settling: work a tick leaves for the frames after it** (2026-12-13, asked for by workstream C, whose guests' thoughts were the case). A tick's costly decisions need not all run in the frame of the tick, which at speed 1 is one frame in four and would be the long one. A system may queue them in `sim_tick` and offer a third function, `sim_settle(share)`: do `share` (0 to 1) of what is still queued, in the queue's order. `Sim` calls it after a frame's ticks and before the draws with the share that spreads the queue evenly over the frames until the next tick, and with 1.0 on every system before any system steps the next tick, so nothing a tick queued is left when the next begins. It is timed as `<slot> settle` under the system's `COST` line. This is the one way simulated state may change between two ticks, and its rules are:
  - The queue and its order are fixed by the tick. The work must decide the same if it all ran at the end of its own tick, after every system's `sim_tick`.
  - That is how every run that counts ticks goes, locked or `--unlocked`: `Sim.spread` is off there, and under `--deterministic` and `--nospread`, so the share is always 1.0 and a tick's queue is finished in the tick's own frame. Only play spreads. `--spread` turns it on in a `--ticks` run, for the test that proves a system's settling decides the same either way (the same checksum at 30 and 144 fps with `--unlocked --spread` at speed 1).
  - It draws random numbers from a stream of its own (per entity, or the library's `Sim.core.random(id, salt, k)`), never the global generator and never a stream per-frame code shares.
  - It must not read what another system's settling writes: two systems that settle would otherwise see each other half done. A second system that wants to settle and reads the guests' decisions (or the other way round) clears it with A first.
  - Between ticks it may see the drawn places of nodes that are eased (`Eased`), a tick old at most. That is fine for play and never to be relied on: where it matters, read the row or the tick's own place.
  - `Sim.settle()` finishes everything at once. `main._checksum()` calls it, and a save should (so that a save holds a whole tick). Nothing settles while the game is paused or the ticks are held (`Sim.held()` says whether they are).
- A system registers once for the kind, not once an entity: a manager object loops over its entities (or its rows) in `sim_tick`. `Sim.begin(park, seed)` in `main.gd` forgets every system of the park before, so register when the park is built.
- `Game.sim_dt(delta)` stays for unconverted code and returns what it did (`delta * Game.speed`), so files convert one at a time. `Sim.tick` is the tick number, `Sim.now()` the game time in seconds since the park started, `Sim.ticks_frame` how many ticks this frame ran.
- Tests: `--ticks=N` runs N ticks and quits with a `TICKS <n> <checksum>` line, and is what new tests use in place of frame counts (`--simtest=N --ticks=N` keeps the `DAY` lines). It locks the tick to the frame: every frame is one tick for everything, unconverted code included (`Game.sim_dt` returns `TICK`), and with the engine's `--fixed-fps F`, any F, the frame's own delta is a tick's worth of real time too, so the UI and its timers see the same frames. The same seed and tick count then give the same checksum at any `--fixed-fps` (`tickrates` and `tickreserve` in `run_all.sh` compare 30 with 144 and 60 with 50). `--deterministic` locks the same way without a tick count and runs the library's jobs on one thread.
- `--unlocked` with `--ticks` keeps the real pace (ticks follow frame time and speed) and still stops after exactly N. Two frame rates then agree only when nothing per frame changes simulated state, so it is the test a workstream runs on a scene whose code it has fully converted. The unconverted game does not pass it, and not only because of `_process`: an exhibit's marks are measured when something asks (the UI's refresh among others), so they follow the frame rate too. G's acceptance ("a park at 30 and 144 fps gives the same checksum") is this flag once everything is on the tick.
- **How a kind is converted is in `docs/perf/tick-rest.md` ("Rules for every thread", workstream G), and those rules bind every thread:** a node on the tick stands where the simulation has it while ticks run and is only drawn somewhere else (`Eased`: `_ease.ticked()` after the tick moves it, `_ease.draw(alpha)` in `draw_frame`, and the `Restorer` in slot "clock" puts every drawn node back before the next tick); nothing simulated reads what is only drawn; a checksum or a save calls `Eased.restore()` first if it can run between frames; simulated code draws from a random generator of its own seeded from the run (`Sim.seed_of("<name>")`, since 2026-12-13) or from the library's (`Sim.core.random(id, salt, k)`), never the global `randf()`, which per-frame code shares; nothing simulated is keyed on `get_instance_id()`; and a test that steps a system by hand takes it off the tick first (`Sim.unregister(x)`) and calls `sim_tick(dt)`, not `_process`.
- Seeded runs moved once with phase 0, again with workstream G's conversions (2026-12-13) and with the survival kit and missions (same day), and will again whenever a thread adds or removes an object made at startup: several systems spread their timing by `get_instance_id()` (`shifts.gd`, `crowd.gd`, `speech.gd`, `park_sim.gd`), so one more autoload shifts them. Converted code should take its phase from the entity's row id or its own counter, never the instance id.

### 2. Rows and the thin object

- Rows are 64-bit numbers in arrays owned by the library, a fixed set of named fields per kind (`GuestDraw` in `scripts/entities/guest_draw.gd` is the pattern). `native/src/rows.zig` has the table every kind uses: `rows.Table` (`init(width)`, `add()` gives the lowest free id with the row wiped, `remove(id)`, `row(id)`, `all()` and `taken()` to loop over, `clear()`).
- A kind declares its fields once in Zig as `pub const F = enum(usize) { X, Y, ... }` and its class offers `fields()` returning `rows.names(F)`. The GDScript side keeps constants of the same names, and a test calls `Native.fields_differ(kernel, Script)`, which says which names are missing or have another index ("" when they agree).
- An entity keeps a GDScript object with the same public names as today (`position`, `state`, `hunger`, `hidden`...). Fields that moved are properties that read and write the row. Other threads' code and the UI do not change.
- Strings, references to other objects, dictionaries and decisions stay in GDScript on the object. Only numbers and small codes move.
- An id is a row index, stable for the entity's life, reused after it is freed. Rows are wiped on reuse.

### 3. The native world (`native/src/world.zig`)

- One `World` holds what kernels share. `world.get()` is the running park's. `Sim.begin` resets it for each park (`DinoparkNative.reset(seed)`), and `Sim` tells it the tick before the systems step (`begin_tick`), so a kernel reads `world.tick` and `world.seed`.
- A part of the world is a struct in its owner's file with `init(self)` and `deinit(self)`, and three lines in `world.zig` (the field, its `init`, its `deinit`), added by its owner. The first part is `map: Map` (`native/src/map.zig`, F's from now on), holding the height field. D adds the animals (`native/src/animals.zig`: goats, pigs and dinosaurs as rows, the spatial index and the ground they walk). Since 2026-12-13 the guest row tables are not a part of `World`. They belong to the guest kernel (`native/src/guest_kernel.zig`).
- A kernel file exports plain functions over `*World` and slices. Its class file (the binding) only converts arguments. Kernels call each other directly in Zig and never call into the engine.
- GDScript hands map arrays over when they change (`rev` counters, as `Terrain.rev` and `ParkMap.bridge_rev` do today). A class that works on the park's map calls `use_world()` once (`Terrain.join_world()` does it for the park's terrain). Without it a `MapKernel` keeps a private map, which is what the title screen's and the tests' made-up terrains use, so they never disturb the park's.
- Memory: `gd.allocator` (in `gdext.zig`) is a Zig allocator backed by the engine's, for lists and scratch space. Packed arrays (`gd.PackedFloat64Array`, `PackedInt64Array`, `PackedVector3Array`, `PackedByteArray`, ...) are for anything handed to or from the script: read with `items()` (never copies), write with `itemsMut()` (copies first if the script still holds the data). An engine object can be taken as an argument (`gd.Object`) and called through `gd.methodBind` / `gd.callBind`.
- Versions: each native class declares `pub const VERSION: i64` and gets a `version()` method from `registerClass`. `Native.make("MapKernel", 2)` checks that class only and stops the game if it does not match exactly. The `2` is the version at phase 0. Since then MapKernel is 11 (`Terrain.KERNEL`). Raise a class's number, and the number at its `Native.make` call, whenever its methods or what they compute change. There is no shared version number left to collide on (`Native.CORE` is the core class's own, A's).

### 4. Threads (`native/src/jobs.zig`)

- Only the library starts threads, only over rows, only inside one kernel call that returns when all are done. No engine object is touched off the main thread.
- A kernel's loop over rows goes through `jobs.each(ctx, n, body)`, which calls `body(ctx, chunk, from, to)` for every chunk of `jobs.CHUNK` (256) rows. The chunk size is fixed, so chunks and their lists do not depend on the number of threads. Each chunk writes only its own rows or its own output slice. Anything shared (a kill, a purchase, a collision between two rows) is written to a per-chunk list (indexed by `chunk`) and applied on the main thread in chunk order afterward, which is row order.
- Random numbers in a kernel come from `world.random(id, salt)` (`rng.at(seed, id, tick, salt)` in `native/src/rng.zig`): a generator of the entity's own for this tick and purpose, the same on any thread in any order. Never from a shared generator. GDScript can draw the same numbers for a reference with `Native.core().random(id, salt, k)`.
- In phase 0 `each` runs the chunks in order on the calling thread. H puts the pool behind it without changing how it is called, so C and D write their loops this way from the start. (H, 2026-12-13: the helpers are tasks on the engine's `WorkerThreadPool`, so the library starts no threads itself; `docs/perf/threads.md`.)
- `Sim.threads` (default cores minus 2, at least 1; `--threads=N`; `Sim.set_threads(n)`) is handed to the library as `jobs.threads`. With 1, or with `--deterministic`, chunks run in order on the calling thread and must give the same rows as with many threads. A test checks that (H).
- The browser build runs with 1.
- Loading has threads of its own, outside the library (workstream B, `Loading` in `scripts/ui/loading_screen.gd`, see `docs/perf/render-thread.md`): readers for textures and files and a worker for a new island. They start and end inside the first `Loading.frame()` of a load, and the tick is held while the loading screen is up (`Sim.hold("loading")`). While they run, the main thread runs nothing but the loading screen. Nobody else starts loading threads beside them: in this engine a main-thread `load()` of a file a reader thread is in the middle of hangs both for good.

### 5. Measuring

- `--framecost=N` prints the mean and the median frame from frame 300 to N, then a `COST` line a system: guests, animals, wildlife, staff, vehicles, world (the map and the park's own node), player, drawing (what the game prepares for the renderer), ui, engine (what the engine does between our scripts: scene tree, physics, rendering) and rest. Each line names its parts (`visitor`, `park_sim`, `dinosaur`, `livestock`...). The lines add up to the mean frame, and `COST sum` says so. Every workstream reports its own line before and after. Since 2026-12-13 `COST spike` lines follow: the five slowest frames, each with its largest parts, and any one system's tick, settle or draw over 4 ms named by its script (`Sim.SLOW_US`). A hitch is a frame over the targets' 33 ms even when the mean is low: look at these too.
- A converted system is timed round its ticks and its draws, under its slot's line (`Sim.SLOT_LINE`). Unconverted nodes are timed by putting each kind in its own process-priority group with a marker node between groups. That keeps the order kinds ran in, with one difference: entities of different kinds under `Game.entities` used to run interleaved in the order they were made, and while measuring they run kind by kind. So a seeded run with `--framecost` is not the same run as without it (`--nomeasure` prints the frame figures without the timers). Measuring costs nothing that shows (11.2 to 12.0 ms with, 11.5 to 11.8 without, on the showcase with 1,000 guests).
- Time spent inside another system's line can be named with `var t := Sim.clock()` ... `Sim.charge("map.sight", t)`. It is listed apart ("of which, inside the lines above") and not added twice. A file whose script should count under another line is one entry in `Sim.SCRIPT_LINE`, added by A on request.
- The benchmark measures the same way and writes "The frame by system" for each preset into its report.
- `./play --benchmark=all` on a real machine is the only GPU figure. The cloud has no GPU. Each rendering change is checked in the cloud for draw calls and triangles (`--rendercount`) and confirmed on Matt's machines.
- The showcase park in a headless test is `--showcase` (`--load=showcase` only worked where a save of that name existed, and now falls back to it).

### What phase 0 built

The list a phase 1 thread starts from. Details are in the contracts above, `scripts/sim.gd`'s header and `docs/native.md`.

| What | Where | For |
|---|---|---|
| `Sim.register(slot, system)`, `sim_tick(dt)`, `draw_frame(delta, alpha)`, `Sim.ORDER`, `Sim.hold` / `release`, `Sim.tick`, `Sim.now()`; since 2026-12-13 `sim_settle(share)`, `Sim.settle()`, `Sim.spread`, `Sim.held()` | `scripts/sim.gd` | B (hold while loading), C, D, G |
| `--nospread`, `--spread` (2026-12-13) | `scripts/sim.gd` | C, and whoever settles next |
| `--ticks=N`, `--deterministic`, `--unlocked`, `--threads=N`, `--showcase` | `scripts/sim.gd`, `main.gd` | every test from now on |
| `--framecost=N` `COST` lines, `Sim.clock()` / `Sim.charge(key, t)`, `Sim.cost()` | `scripts/sim.gd` | every workstream's before and after |
| `Native.make(cls, want)`, `pub const VERSION` a class, `Native.core()`, `Native.stop(why)` | `scripts/util/native.gd`, `native/src/gdext.zig` | C, D, F |
| `World` and its parts, `world.get()`, `world.random(id, salt)` | `native/src/world.zig` | C, D, F |
| `Map` (heights so far), `MapKernel.use_world()`, `Terrain.join_world()` | `native/src/map.zig`, `map_kernel.zig` | F takes these over |
| `rows.Table`, `rows.names(F)`, `fields()`, `Native.fields_differ` | `native/src/rows.zig` | C, D |
| `jobs.each`, `jobs.CHUNK`, `jobs.threads` | `native/src/jobs.zig` | C, D now, H in phase 2 |
| `gd.allocator`, `gd.Object`, `gd.PackedInt64Array`, `gd.PackedVector3Array`, `gd.methodBind` | `native/src/gdext.zig` | C, D, F |
| Tests `refuse`, `ticktest`, `tickrates`, `tickreserve`; the suite builds the library first | `tools/test/run_all.sh` | all |

What phase 0 did not do, on purpose: no system was converted. Every `_process` still stepped as before, and the `COST` lines came from the node groups.

### What is on the tick (2026-12-13)

| Who | What | Notes |
|---|---|---|
| G (finished, dev a1fb249, c73c830, 60a2a05) | Its own files: staff on foot, vehicles, medics, the helicopter, security, research, events, marketing. And files nobody owned, which G converted because they belong with them: `shifts.gd`, `commuter.gd`, `security.gd`, `security_cart.gd`, `advisor.gd` (Dave and Paula), `balloon.gd`, `evac_flight.gd`, `exercises.gd`, `plot.gd`, `gait.gd`, the clock in `game.gd` (`Game.sim_tick`, slot "clock") and two lines in `main.gd` (`Eased.begin()` after `Sim.begin`) | `docs/perf/tick-rest.md`: the rules, what steps in which slot, how each kind is drawn, the hot spots found on the way, `tickrest` (30 against 144 fps, `--unlocked`) |
| A (2026-12-13) | The survival kit's game-time timers, which nobody owned: `snare.gd` (slot "world"; the wait is drawn from `Sim.core.random` for the snare's cell and the tick), `campfire.gd` (slot "world"; the flicker is `draw_frame`), `tracks.gd` (slot "wildlife", after the animals have moved; the look for new prints was every 0.3 s of real time and is game time now, so the prints no longer thin out at speed 4; blood falls by a generator of its own). And `missions.gd` (slot "story"): the mission's clock, the stray's collar and rangers, and reaching the flag | The mission clock counts ticks of 1/15 s, finer than the tenths a time is shown in |
| C (finished 2026-12-13, dev 2cd4d94) | Guests: `ParkSim` steps every guest in slot "guests" through the library (`GuestKernel`), and a guest has no `_process`. A test that wants a guest to stand still sets `guest.frozen = true` (`set_process(false)` does nothing to a guest). The thoughts a tick finds due are queued and settled (contract 1). Far guests are stepped like near ones now, so a staged load no longer changes who is stepped when. Guests draw from `Visitor.rng` (seeded from the run), and `NpcProfile.source` is set to it around a guest's casting. `tickguests` holds them to the same checksum at 30 and 144 fps, `--unlocked --spread`. The kernel keeps the guests sorted by map cell every tick (`ParkSim.people_at`): "guests near a point" for D or G is a native lookup, never a loop over `Game.visitors` | `docs/perf/guests.md` |
| D (dev 4d388c2, f02bdc8; running on 2026-12-13 night) | Goats, pigs and dinosaurs as rows in slot "animals" (`Dinosaur.herd`, registered by `Livestock`; then livestock), one spatial index for "who is near" (`Animals.K`). A dinosaur's needs, walking and its place between ticks are native, its decisions (`_live`) GDScript once a tick. Their own generators (`Animals.rng`, `Livestock.rng`, `Wildlife.rng`), `fishery.gd` (slot "fishery") and `titan.gd` (slot "animals", Moby) on the tick. `tickreserve` holds a reserve to the same checksum at 30 and 144 fps unlocked | `docs/perf/animals.md` |
| A (2026-12-13 night, dev 0aa4943, f3c50a5) | The advisers' reviews in steps: a review on the tick runs `survey_steps()` one check a tick (Dave's whole survey was about 25 ms in one frame, Paula's 12). Bus and safari passengers drawn as instances (`Seating.draw`), not baked at each boarding. A new run seed for each park a player starts (`main._run_seed`; flagged and headless runs keep 12345) | `docs/concepts/advisers-ui.md`, `docs/perf/tick-rest.md` |

Still every frame, on purpose: the player (walking, the owner at the wheel, flying, the rifle's bullets and the spear in flight, his hunger, thirst and sleep in `Survival.tick` and `Needs.step_owner`, the outpost's evacuation timer in `Outpost.tick`), the camera, the UI, sound, and `main._process` (the sky and the test drivers). `interior_guests.gd` only draws the guests indoors from their rows, so it stays per frame too. Nothing simulated is left per frame as of 2026-12-13 night.

## Where the pass stands (2026-12-13 night, A's record)

The pass stopped at 01:20 UTC when Matt neared his usage limit (each thread pushed green and wrote down where it stopped: `docs/perf/handoff.md`), and started again at 04:45 UTC with a thread for each of A, C, D, E and F (and H from 05:32, once C and D had settled), Matt asleep and the threads working on their own. Each thread's file in `docs/perf/` is the place to look first: this table is A's summary as integrator.

| Workstream | State | Next |
|---|---|---|
| A foundation, integrator | The tick, timers, native core, the required library, settling. Tonight: `COST spike` lines in `--framecost` (the slowest frames and the script behind each), the hitches they found (the advisers' reviews a check a tick and Dave's trees-in-the-way check in parts, bus passengers as instances, Guest Services and the balloon looking only near their path cells, the park's first frames after loading 162 to 49 ms, the 46-48 ms dinosaur tick sent to D), a new run seed for each player's park | Whole-game measurement on `dellpc` and `mjapc` (`./play --benchmark=all`, the same runs as E's laptop-runs recipe in `handoff.md`) and the mid-range row of the Baseline. Since 2026-12-13 those runs are done (`docs/perf/rendering.md`, "The pass on real hardware"). Two calls of A's for Matt: routes as a grid A* (F), tracks' prints by game time |
| B loading | Finished. No separate render thread (not possible in Godot 4.7). Loading and the autosave on workers, `SaveSystem.collect()` settles the tick and restores eased nodes. The park's first frames after the loading screen are 49 ms headless on the showcase (A: staff, their vehicles and the minimap made under the loading screen) | A measurement on Matt's machines (`render-thread.md`) |
| C guests | Finished (2cd4d94): guests are rows on the tick, their own random numbers, `tickguests` at 30 and 144 fps | Only if a real benchmark shows guests: "What is left" in `guests.md` (ask Matt before thinking less often) |
| D animals | Stopped for the night (07:10 UTC): dinosaurs, goats and pigs as rows on the tick with one spatial index, their own random numbers, fish and Moby on the tick, `tickreserve` at 30 and 144 fps unlocked. The 46-48 ms tick is gone (the swimmers' water survey shared). Full reserve at 4x: animals 23.3 to about 6.5 ms a frame. 40-day balance runs before and after in `animals.md` | `_live`'s common states into the library, then `_decide`; posing still animals less often; the ecology over 8 seeds (`handoff.md`, D) |
| E drawing | Stopped for the night: buildings and fences by distance, Model detail, staff drawn together, far buildings merged a 128 m block (568 to 354 draw calls on the showcase overview, the viewing buildings merged too), near trees merged by chunk in Zig, mipmaps on the 75 model textures that had none, litter drawn from the path cells (its 4-7 ms rebuilds, found by A, gone), a sixth benchmark shot in first person | The laptop runs on both machines (the recipe is in `handoff.md`, E), then the presets against the 30 and 60 fps targets (`rendering.md`, "Left to do"). Since 2026-12-13 those runs are done and the presets were left as they were (`docs/perf/rendering.md`, "The pass on real hardware") |
| F map | Finished tonight: the map's questions, routes and erosion in the library, graphs rebuilt in steps, the ground's mesh in Zig (load "ground" stage 490 to about 50 ms), the vehicles' grid gone (A approved the one line in `drive.gd`) | The noise part of `Terrain.generate` (`map.md`), only if loading shows it |
| G staff and vehicles | Finished (60a2a05). The bus passengers' hitch is gone (A, 2026-12-13) | `tick-rest.md`, "What is left": `Drive` in Zig, staff drawing as rows, only if they show in the final measurement |
| H threads | Finished: `jobs.each` on the engine's worker pool (not Zig threads, see `threads.md`), per-chunk lists merged in row order, the same rows at 1 and 8 threads (`threadguests`, `threadreserve`), no thread sanitizer reports (`tools/tsan/run.sh`), `dinoShy`'s race fixed. The library's loops were already about 1 ms a frame, so four threads save only 0.2 to 0.4 ms | More cores pay only once guests' thinking, dinosaurs' posing and decisions are in the library (`threads.md`, "What would pay") |

Measured tonight in the cloud container (4 cores, headless, `--fixed-fps 60`, mean / slowest frame): showcase with 1,000 guests at speed 1 3.9 / 18.9 ms at the start of the night and 4.7 / 12.0 ms at its end (dev 3c4efe3, every workstream in, full suite 106 of 106 there); at speed 4 8.2 / 40.4 ms before A's hitch fixes and 7.5 / 15.8 at the end (what is left in its slowest frames is the guests' settling, about 5 ms, and their arrivals, about 5 ms); the full reserve at speed 4 8.9 / 55 ms before D's water survey fix and 10.7 / 17.4 at the end (with the run's animals at 376 dinosaurs and 1,040 goats and pigs; the mean moves with the herds, `animals.md` has D's figures by system). The slowest single part left at speed 1 is the Hud, about 7.7 ms once in 3,000 frames (an adviser's card being posted, not looked into). On Matt's machines nothing is measured yet from tonight. Since 2026-12-13 the benchmark on both machines is in `docs/perf/rendering.md`, "The pass on real hardware".

## Workstreams

Files owned are exclusive: no other workstream edits them. Shared files are listed under "Shared files" below.

### A. Foundation (phase 0, then integrator)

- **Goal:** the tick, the measuring tools, the deterministic mode and the native core that the others build on. Afterward: integrate, keep the suite green, measure the whole.
- **Owns:** `scripts/sim.gd` (new), `scripts/util/native.gd`, `scripts/benchmark.gd`, `native/src/main.zig`, `native/src/gdext.zig`, `native/src/world.zig` (new), `native/src/jobs.zig` (new, phase 2 with H), `native/build.sh`, `tools/test/run_all.sh`, `tools/setup.sh`, `.github/workflows/tests.yml`, `tools/profile/`, `docs/perf-overhaul-plan.md`, `docs/native.md`.
- **Delivers in phase 0 (done, see "What phase 0 built"):** `Sim` with the tick loop driving a list of systems (at first one system that calls the old per-frame code, so nothing changes yet); `--ticks`, `--deterministic`; per-system timers and the new `--framecost` lines; per-class versions in `Native`; `World` with the height field moved into it and `MapKernel` reading it; binding support for passing an engine object and for 64-bit integer arrays if a workstream needs them; the benchmark writing a logic breakdown; a baseline table in this file (cloud logic figures per system, and Matt's benchmark on the mid-range machine).
- **Library required:** A also makes the library required. The game stops at startup with a clear message when the library is missing or a class's version does not match. `--nonative`, `DINOPARK_NONATIVE` and the `guestoff` line of `run_all.sh` go. The GDScript twins that exist (`height_at_gd`, `present_gd`, `follow_gd`, `render_gd`) are no longer called by the game and stay only as references for `--nativetest` and `--guesttest`. `docs/native.md` is updated to say so.
- **Acceptance:** suite green; the game refuses to start without the library, with the message naming `native/build.sh`; `--framecost` lines add up to the frame; a tick-count run prints the same checksum at `--fixed-fps 30` and `60`.
- **Risks:** the tick changes when things happen, so seeded tests shift. Phase 0 keeps the old per-frame path as the default until each file converts, so shifts arrive one workstream at a time. (As it turned out, phase 0 itself shifted seeded runs once, by adding the `Sim` autoload: see the last point of "The tick".)

### B. Render thread and background loading

- **Goal:** drawing preparation overlaps the simulation, and starting a park or loading a save does not freeze the window.
- **Owns:** `scripts/ui/loading_screen.gd`, `scripts/save_system.gd`, `scripts/world/erosion.gd`, the `[rendering]` section of `project.godot`, `docs/perf/render-thread.md` (new).
- **Work:** try the engine's separate render thread setting with the Compatibility renderer and measure it (it may not hold up with OpenGL: if it does not, say so and stop that part); island generation, erosion and save parsing on a worker thread with the staged loading screen fed by progress; building interiors and models loaded ahead with the engine's threaded loader.
- **Contracts:** uses `Sim` only to pause ticks while loading. Does not touch `terrain.gd` (F): asks F for a `generate` that can run off the main thread.
- **Acceptance:** no frame over 100 ms while a park starts (benchmark csv), saves load to the same checksum, suite green.
- **Risks:** the render thread setting is engine behavior we have not tried. Treat it as an experiment with a clear yes or no.

### C. Guests as rows

- **Goal:** a guest's simulated numbers live in rows, and the per-guest loops (needs, timers, following, walking the route, drawing) run as kernels over all guests in a tick. Decisions (`_think`) stay GDScript and run for the few guests a tick that are due.
- **Owns:** `scripts/entities/visitor.gd`, `party.gd`, `crowd.gd`, `guest_draw.gd`, `scripts/park_sim.gd`, `scripts/world/visitor_renderer.gd`, `scripts/guest_test.gd`, `scripts/crowd_test.gd`, `scripts/guest_tests.gd`, `native/src/guests.zig`, `guest_kernel.zig`, `docs/perf/guests.md` (new).
- **Steps:** (1) `Visitor` stops being a node: a plain object with the same names, its place and facing in rows (`position` and `rotation` become properties), drawn only by the renderer as now. (2) Needs, timers and state codes move into rows. (3) Kernels: needs and timers for all, followers for all (party tables in rows), walking a route (routes as arrays of points in the library), drawing as today. Each kernel returns short lists of ids for GDScript to act on (timer ran out, route finished, needs a thought). (4) Convert to `sim_tick` and `draw_frame`.
- **Contracts:** keeps every public name other files read (56 files mention guests). Anything that must change is announced to the coordinator first. Uses `World` for ground and bridges. Leaves chunked row ranges ready for H.
- **Acceptance:** `--guesttest` extended to each kernel against a GDScript reference on made-up guests; suite green; guests line of `--framecost` at 1,000 guests from 7.4 ms (the Baseline) toward 2, and at 5,000 from 39 toward 10.
- **Risks:** the largest change in the pass. Other threads edit the guest inspector and guest pathing: they must rebase onto C, not the other way, and should hold changes to `visitor.gd` while C's step 1 is in flight.

### D. Animals as rows and the spatial index

- **Goal:** livestock and dinosaurs keep place, heading, needs and timers in rows; one spatial index answers every "who is near" question; movement and the herd and threat scans run as kernels.
- **Owns:** `scripts/entities/dinosaur.gd`, `stock.gd`, `water_habitat.gd`, `dino_routine.gd`, `scripts/livestock.gd`, `scripts/wildlife.gd`, `scripts/reserve_test.gd`, `scripts/behavior_test.gd`, `native/src/spatial.zig`, `animals.zig`, `animal_kernel.zig` (new), `docs/perf/animals.md` (new).
- **Steps:** (1) `SpatialIndex` in `World`: a grid rebuilt each tick from the rows, with queries by radius, kind and a filter mask; replace `_look_out`, `Livestock.near`, `dinos_near`, `_nearest_threat`, `_keep_clear`, `_warn_herd`. (2) Livestock rows and kernels (the simplest animal, over a thousand of them): needs, grazing draw-down, movement and separation. (3) Dinosaur rows for place, needs and timers; movement and steering kernels. Decisions (`_decide`, hunting choices, breeding) stay GDScript. (4) Convert to `sim_tick` and `draw_frame`; `DinoModel` draws from eased state.
- **Contracts:** dinosaurs stay nodes (they have models and skeletons), so their place is mirrored: the row is the truth during a tick and the node is set in `draw_frame`. Uses F's cell grids through `World`. Offers the spatial index to C (guests near an animal) and G.
- **Acceptance:** kernel-against-reference tests in `--nativetest`; `--reservetest` and `--behaviortest` green; 40-day reserve runs on four seeds keep every species alive as today (`tools/test/reserve_runs.py`); animals line at 1,416 animals and 4x from 17.3 ms (the Baseline) toward 5.
- **Risks:** reserve balance is sensitive to order and timing. Budget time for re-tuning after the tick lands, and compare populations, not exact lines.

### E. Geometry, draw calls, LOD and presets

- **Goal:** far fewer triangles and draw calls for the same picture, then presets retuned for the new target with the freed budget spent on looks at High and Ultra.
- **Owns:** `scripts/world/park_visuals.gd`, `clutter.gd`, `litter_renderer.gd`, `effects.gd`, `scripts/entities/building.gd`, `dino_model.gd`, `person.gd`, `scripts/util/` (`looks.gd`, `mesh_builder.gd`, `park_art.gd`, `ride_models.gd`, `tex.gd`, `loft.gd`), `shaders/`, `assets/environment/`, `tools/environment/`, `scripts/settings.gd`, `docs/perf/rendering.md` (new).
- **Steps:** (1) Count first: triangles and draw calls by kind on the showcase (buildings, fences, trees near and far, clutter, people, animals, terrain, water). (2) Far meshes for buildings and decorations (a second, simpler mesh past a distance, as fences have). (3) Static scenery of a chunk merged into one mesh a material. (4) Small things culled by distance and size. (5) Dinosaur models: a lower level of detail and slower skeleton updates far away. (6) Presets: Low for Matt's laptop (at least 30 fps there at 350 guests, Matt's floor, not more), Medium and High for the mid-range target (60 fps as the goal on `dellpc`, first person first), Ultra open-ended.
- **Contracts:** none with the simulation. Reads only. Animal model LOD is agreed with D (D owns `dinosaur.gd`, E owns `dino_model.gd`).
- **Acceptance:** showcase overview on Medium under 600 draw calls and under 1 million triangles with before and after pictures that match; Matt's benchmark on both machines.
- **Risks:** looks. Every step ships with a before and after picture.

### F. Map kernels

- **Goal:** the map's arrays and questions live in `World`, so C, D and G ask them natively: sight lines, regions, step tests, path cost fields, crowd cost.
- **Owns:** `scripts/world/park_map.gd`, `terrain.gd`, `scripts/terrain_test.gd`, `scripts/native_test.gd`, `native/src/map.zig`, `map_kernel.zig`, `height_field.zig`, `docs/perf/map.md` (new).
- **Steps:** (1) Cell grids into `World` with `rev` counters at every write site. (2) `sight` (with its cache), `can_step`, `fenced`, `region_of` and the region flood fill, `ground_y` with bridge decks. (3) Batch forms for GDScript callers that remain. (4) Terrain generation and erosion callable off the main thread (for B), erosion in Zig if it is still slow.
- **Contracts:** publishes the Zig function list in `docs/perf/map.md` on its first push, so C and D can code against it at once. Pathfinding on the two path graphs (guests, staff) stays the engine's `AStar2D`. **Changed 2026-12-13 (A's go-ahead on F's recommendation, Matt told):** the dinosaurs' routes move to a grid A* in the library over `Map.canStep`, behind one `ParkMap` method with the result `get_id_path` gave, because the dinosaurs' `AStar2D` (a point a cell) was nearly all of a load's rebuild (135 ms on 256 cells, 418 ms on a 384-cell reserve) and was relinked on every edit. Conditions: the same step costs, so no route costs more than before (a test compares route cost on random pairs), ties broken the same way on any number of threads, the search a plain function over `Map` so H can run it in a job, callers change one line each, seeded runs shift.
- **Acceptance:** each function against its GDScript on the seed 7 island and the showcase, to the bit; `--terraintest` green; map line of `--framecost`.
- **Risks:** low. Many write sites in `park_map.gd` must bump a counter: a test edits the map every way the build tool can and compares kernel and script.

### G. Staff, vehicles and the rest onto the tick

- **Goal:** everything that is not a guest or an animal steps on the tick and draws eased, so the whole game is off per-frame simulation.
- **Owns:** `scripts/staff.gd`, `scripts/medical.gd`, `scripts/research.gd`, `scripts/events.gd`, `scripts/entities/vehicle.gd`, `staff_walker.gd`, `cleaner.gd`, `gardener.gd`, `guard.gd`, `medic.gd`, `helicopter.gd`, `employee.gd`, `surveyor.gd`, `park_manager.gd`, `scripts/marketing.gd`, `docs/perf/tick-rest.md` (new).
- **Work:** split each `_process` into `sim_tick` and `draw_frame`; vehicles ease along their route between ticks. The player (walk mode, driving, flying) stays per frame: input must feel immediate.
- **Acceptance:** suite green; a park at 30 and 144 fps gives the same checksum after the same ticks (`--ticks=N --unlocked`, once C and D are on the tick too; until then on a scene with only G's kinds in it); staff and vehicles lines of `--framecost`.
- **Risks:** medium, wide but shallow. Bus doors and boarding are timing-sensitive.

### H. Threads over the kernels (phase 2)

- **Goal:** the row kernels of C and D run across cores.
- **Owns:** `native/src/jobs.zig` with A; changes inside C's and D's Zig files are made by those threads to H's pattern.
- **Work:** the job pool (Zig threads; macOS links the system library for them), chunked runs of the guest and animal kernels, the per-chunk lists merged in row order, the 1-thread and many-thread comparison test.
- **Acceptance:** same rows with 1 and 8 threads over 2,000 ticks; guests and animals lines scale with cores; no thread sanitizer reports in a debug build.
- **Risks:** data races. The rule that a chunk writes only its own rows is what keeps this safe; review every kernel against it.

## Shared files

| File | Rule |
|---|---|
| `scripts/main.gd` | One-line additions only (a test flag, a system registered). No reformatting, no moving code. Larger changes go through A. |
| `scripts/game.gd` | Constants and data may be added. `sim_dt` and the list of live entities are A's. |
| `project.godot` | B owns `[rendering]`, A owns autoloads. One line a change. |
| `native/src/main.zig` | One `register()` line a class, added by the class's owner, in alphabetical order. |
| `tools/test/run_all.sh` | One line a test, added by its owner at the end of its group. |
| `CLAUDE.md` | A only, at the end. Each workstream writes its own file in `docs/perf/`. |
| `docs/testing-flags.md` | Append only. |

## Working on the one branch

- All work on `dev`, as always: pull before starting, rebase right before each push, no other branches.
- Push small and often (a step that leaves the suite green), so others rebase over little. Never hold a large change for hours.
- Before each push: `godot --headless --path . --import`, then `tools/test/run_all.sh -q` and the workstream's own tests (`-k`); the whole `tools/test/run_all.sh` before the push that ends a step (2026-12-13, see "Testing" in `CLAUDE.md`). The library is required, so there is no second run without it. A pure kernel (numbers in, numbers out) still gets a GDScript reference in its test. Rows, batches and anything threaded are written once, in Zig.
- A rebase conflict in a file you do not own: take theirs, then re-apply your one line. Never resolve by rewriting another workstream's code.
- A need from another workstream (a field, a function, a rule change) goes to that thread as a message, and to A if it changes a contract. Do not edit their file.
- Guest code is frozen for every thread but C while C runs (Matt, 20:41 UTC): `scripts/entities/visitor.gd`, `guest_draw.gd`, `party.gd` and `scripts/world/visitor_renderer.gd`. A thread that needs a change there sends it to C.
- Seeded results shift with the tick (accepted by Matt). A test that pinned a day-by-day line is rebased on the new figures by the workstream that moved it, and reserve balance is compared by outcome (species alive, populations in range over four seeds), not line by line.
- If the suite is red on `dev` after a pull and the cause is not yours, tell A and carry on with what is unaffected.
- Every measurement in a reply names the scene, the flags and the system line it came from.

## Baseline

Logic by system, measured by workstream A on 2026-12-12 night in a cloud container (4 cores, headless, `godot --headless --path . --fixed-fps 60 -- <flags> --framecost=1500`, mean ms a frame over frames 300 to 1,500, nothing converted to the tick yet). These are the "before" figures of each workstream's line. The cloud varies by about half a millisecond between runs on the first row and more on the others, so compare lines, not totals.

| Scene | Flags | Mean frame | Median | Guests | Animals | Wildlife | Staff | Vehicles | World | Drawing | UI | Engine |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Showcase, 1,000 guests, 1x | `--showcase --crowd=1000` | 11.57 | 10.91 | 7.43 | 1.17 | 0.00 | 0.87 | 0.80 | 0.30 | 0.27 | 0.44 | 0.25 |
| Showcase, 5,000 guests, 1x | `--showcase --crowd=5000` | 44.27 | 43.56 | 39.32 | 1.29 | 0.00 | 0.98 | 1.04 | 0.34 | 0.40 | 0.52 | 0.32 |
| Reserve, 376 dinosaurs and 1,040 livestock, 4x | `--reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4` | 19.85 | 19.13 | 0.09 | 17.28 | 0.20 | 0.09 | 0.01 | 0.15 | 0.11 | 0.62 | 1.25 |

- Guests at 1,000: `visitor` 6.72, `park_sim` 0.62, `visitor_renderer` 0.09. At 5,000: `visitor` 35.75, `park_sim` 3.26, `visitor_renderer` 0.31. The cost is the per-guest script step, and it grows in step with the number of guests (7.4 ms a thousand at 1,000, 7.9 at 5,000). That is C's line.
- Animals in the reserve: `dinosaur` 9.27 (376 of them, 25 µs each a frame), `livestock` 8.00 (1,040, 7.7 µs each). That is D's line. The reserve's larger engine share (1.25) is the scene tree moving 1,400 nodes.
- Staff in the showcase: `commuter` 0.41, `staff` 0.18, `cleaner` 0.12, `gardener` 0.12. Vehicles: `vehicle` 0.78. Those are G's lines.
- The map has no line of its own yet: its cost is inside its callers' lines. F names it with `Sim.charge("map.sight", t)` and the like, which lists it under "of which" without counting it twice.
- The cloud figures near the top of this file (about 17 ms with 13 of it guests, and 23 ms for the reserve) are from the morning's profile, on older code and another container, and are not comparable with this table. The laptop's headless figures below (18.9 and 32.1 ms) are both 1.6 times these, which is the difference between the two CPUs.
- `--load=showcase` loads nothing where there is no save of that name (a fresh cloud thread), which gave a 0.45 ms frame of an empty island. Use `--showcase`.

Benchmarks on real machines (`./play --benchmark=all`). The benchmark report now also carries "The frame by system" for each preset, so the next run on either machine splits logic from drawing.

| Machine | Result |
|---|---|
| Mid-range, `dellpc` (Matt's 2019 gaming laptop, a Dell G5 5590) | Low 87.6 fps, Medium 81.2, High 78.2, Ultra 74.8 on its GTX 1660 Ti at 1920 x 1080 (below) |
| Laptop, `mjapc` | Low 27.9 fps, Medium 20.9, High 14.4, Ultra 10.0 (below) |

Mid-range baseline, 2026-12-12 (`dellpc`: Dell G5 5590, i7-9750H with 6 cores and 12 threads, GeForce GTX 1660 Ti 6 GB on NVIDIA's driver 620.85.02 beside an Intel UHD 630 on Mesa 26.3.1, 16 GB, Linux 7.3.6 with Hyprland, the game through Xwayland, a 1920 x 1080 screen, mains power, "performance" profile, native library loaded). It is in the class the rules name, not above it, so the targets need no margin. Benchmark fullscreen at 1920 x 1080 on the GTX 1660 Ti, 350 guests, vsync off, dev b19737c (the code before phase 0):

| Preset | fps | 1% low | mean ms | GPU ms | draw CPU ms | draw calls | triangles |
|---|---|---|---|---|---|---|---|
| Low | 87.6 | 36.7 | 11.4 | 2.8 | 2.6 | 737 | 961k |
| Medium | 81.2 | 31.9 | 12.3 | 3.6 | 2.9 | 841 | 1,652k |
| High | 78.2 | 30.9 | 12.8 | 5.2 | 3.1 | 984 | 2,463k |
| Ultra | 74.8 | 23.3 | 13.4 | 7.6 | 3.5 | 1,348 | 3,667k |

- CPU bound at every preset, the opposite of `mjapc`: the card's own time is 2.8 to 7.6 ms of an 11.4 to 13.4 ms frame and it is 35 to 70% busy. The frame is the game logic (8.4 ms headless with 350 guests) plus the drawing's CPU share (2.6 to 3.5 ms) and about a millisecond more. So on this machine fewer triangles alone buy little: the frame rate comes from the logic lines (C, D, G) and from the drawing's CPU share (draw calls, E).
- The frame by system on Medium (phase 0's benchmark, cd07f9b, 11.95 ms): guests 3.14, animals 1.42, staff 1.27, vehicles 1.00, ui 0.80, world 0.36, drawing 0.26, player 0.05, engine 3.66 (the engine's own work and the drawing).
- Run to run about 3 fps: a second run gave 87.3, 83.3, 77.1 and 73.1 fps, and phase 0's code (cd07f9b, through the plain `./play`) 85.6, 83.7, 78.7 and 71.9, so phase 0 cost nothing here. The CPU package peaks at 95 to 100 C in every run (this laptop's cooling is at its limit): from the Medium or High pass in the two b19737c runs, already in the Low pass in the phase 0 runs. Ultra alone, started at 61 C, was at 95 C within half a minute and no faster (71.4 fps).
- Started alone (`--benchmark=3`) Ultra draws 1,688 calls a frame against 1,348 as the last pass of `=all`, more in every shot, with the same triangles within 6%. Something is drawn in fewer calls, or not at all, once the presets have been stepped through. For E to look at before trusting draw-call figures across passes.
- Run it fullscreen (`./play --fullscreen -- --benchmark=all`). In a half-screen tiled window (932 x 1005) the same code ran slower with less than half the pixels (Low 75.7 fps against 85.6, with the guests, animals, staff and engine lines 12 to 17% longer). On 2026-12-13 Hyprland (0.57.2, Omarchy 4.6.1) ignored `--fullscreen` and tiled the window beside the others on the workspace. Check the report's `Window` line: it must say 1920 x 1080. If it does not, make the game fullscreen with Super+F, or with `hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = "address:<the window's address>" })'` while the loading screen shows (the address is in `hyprctl -j clients`).
- Hybrid graphics: until 2026-12-12 a plain `./play` started on the Intel chip here, because Godot's own search for a dedicated card does not reach NVIDIA's driver. On the chip the benchmark gives Low 48.2 fps, Medium 28.9, High 18.7, Ultra 12.0 (GPU 19 to 81 ms a frame: GPU bound, like `mjapc`). `./play` now picks the card ("Hybrid graphics" in `docs/concepts/performance.md`). `godot --path .` by itself still starts on the chip, so measure through `./play`.

Logic headless on `dellpc` by system (cd07f9b, the flags of the cloud table above, mean ms a frame over frames 300 to 1,500, the first run of each; `player` is 0.07 to 0.08 in each):

| Scene | Mean frame | Median | Guests | Animals | Wildlife | Staff | Vehicles | World | Drawing | UI | Engine |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Showcase, 1,000 guests, 1x | 17.40 | 16.45 | 11.40 | 1.60 | 0.00 | 1.31 | 1.22 | 0.43 | 0.38 | 0.64 | 0.35 |
| Showcase, 5,000 guests, 1x | 63.17 | 61.85 | 56.65 | 1.59 | 0.00 | 1.38 | 1.45 | 0.44 | 0.55 | 0.67 | 0.35 |
| Reserve, 376 dinosaurs and 1,040 livestock, 4x | 27.12 | 26.24 | 0.12 | 23.76 | 0.28 | 0.13 | 0.01 | 0.18 | 0.14 | 0.90 | 1.52 |

- About 1.4 to 1.5 times the cloud's lines: one core of this laptop is slower than the cloud container's. Guests cost 11.4 ms a thousand at 1,000 and 11.3 at 5,000 (`visitor` 10.34 and 51.77). Animals in the reserve: `dinosaur` 12.70, `livestock` 11.05.
- Before phase 0 (b19737c, no timers, `--load=showcase` with the save in place): 350 guests 8.35 ms, 1,000 guests 17.3 and 16.8 (two runs), 2,000 guests 25.6, 5,000 guests 57.3, the reserve at 4x 28.2 and 28.1 (two runs to frame 2,400) and at 1x 14.2. On phase 0's code the 5,000-guest frame measured 63.2 and 60.3 ms with the timers and 61.3 without (`--nomeasure`), and the 1,000-guest frame 16.2 without: runs differ by about 3 ms at 5,000 guests, so phase 0 costs a few milliseconds there at most.

The two target scenes on screen on `dellpc` (cd07f9b, High, fullscreen on the GTX 1660 Ti, vsync off, the starting camera, `--framecost`). To repeat: `./play --fullscreen --disable-vsync -- <flags>` with a data folder of its own (`XDG_DATA_HOME` set to a scratch folder, because `--preset` is saved to the settings). These runs used `godot --path .` with NVIDIA's two variables set by hand, which `./play` now does, and `-s probe.gd` before the `--` for the GPU columns (the script is in the raw archive):

| Scene | Flags | fps | Mean frame | Median | Largest line | Engine | GPU ms | draw CPU ms | draw calls | triangles |
|---|---|---|---|---|---|---|---|---|---|---|
| Showcase, 2,000 guests | `--showcase --crowd=2000 --preset=2 --framecost=1500` | 26.1 | 38.3 | 32.1 | guests 26.5 (`visitor` 24.8) | 4.2 | 9.1 | 3.3 | 1,135 | 3,409k |
| Reserve, 366 dinosaurs and 1,024 livestock at the end, 4x | the reserve's flags with `--preset=2 --framecost=2400` | 17.7 | 56.4 | 51.8 | animals 47.9 (`dinosaur` 24.2, `livestock` 23.7) | 5.2 | 14.4 | 3.1 | 425 | 927k |

- Against the 60 fps goal (16.7 ms a frame): everything but the guests is 11.9 ms in the showcase, so the guests line has to come from 26.5 ms to about 5. Everything but the animals is 8.5 ms in the reserve, so the animals line has to come from 47.9 ms to about 8.
- On screen the reserve's animals line is twice the headless one (47.9 against 23.8) because at 18 fps a frame steps 0.23 game-seconds at 4x, against 0.067 at a fixed 60 fps. A fixed tick does not take that away by itself: a tick is the headless step (0.067 game-seconds, 23.8 ms of animals here), a frame at 60 fps and 4x is one tick, and below 60 fps a frame runs several (3.4 at 18 fps, up to `Sim.MAX_TICKS`). So the figure D has to bring to about 8 ms is the tick's 23.8 (from the code and the two runs, not measured).
- The same two scenes before phase 0 (b19737c): 37.1 ms (27.0 fps) and 54.0 ms (18.5 fps). On Medium before phase 0: the showcase with 1,000 guests 19.3 ms (51.9 fps, vsync on: GPU 5.6, draw CPU 3.2, 1,035 draw calls, 1,716k triangles, and 19.9 ms with vsync off), the reserve at 4x 46.0 ms (21.7 fps, vsync on: GPU 10.2, draw CPU 2.7, 300 draw calls, 714k triangles, and 45.3 ms with it off). The showcase with 1,000 guests on High 20.3 ms (49.3 fps).
- Every on-screen reserve run has one frame of 0.8 to 1.0 s after frame 300 (the `max` of `FRAMECOST`: 959, 803, 839 and 952 ms). The headless runs' worst is 0.11 s.
- GPU, draw CPU, draw calls and triangles of these `--framecost` runs come from a script kept outside the project (`godot -s`: it loads the main scene and reads the `RenderingServer` figures the benchmark reads). Its mean frame agrees with `FRAMECOST` to 0.05 ms. Everything measured, with the logs, is in the project's library (`/mnt/project-files/`) as `baseline-omarchy.md` and `baseline-omarchy-raw.tar.gz`.

Laptop baseline, 2026-12-12 (dev ae8f5b2, native library loaded). mjapc is Matt's laptop (i7-10510U, Intel UHD, 12 GB, Mesa 26.3.1, mains power, "performance" profile), not a mid-range desktop: the mid-range machine is `dellpc`. Benchmark window 1896 x 1030, 350 guests, vsync off:

| Preset | fps | 1% low | mean ms | GPU ms | draw CPU ms | draw calls | triangles |
|---|---|---|---|---|---|---|---|
| Low | 27.9 | 10.2 | 35.8 | 22.5 | 6.7 | 745 | 955k |
| Medium | 20.9 | 7.1 | 47.9 | 42.5 | 8.7 | 880 | 1,668k |
| High | 14.4 | 5.1 | 69.3 | 63.3 | 9.0 | 1,057 | 2,475k |
| Ultra | 10.0 | 3.5 | 100.1 | 93.1 | 10.1 | 1,381 | 3,651k |

- GPU bound at every preset: GPU plus draw CPU is the whole frame, so logic cannot be split out of this run.
- The morning's Medium run in a 941 x 1030 window had GPU 20.8 ms and 28.5 fps. Twice the pixels, about twice the GPU time, so on this GPU the cost follows pixels at full width, unlike the earlier half-render-scale test. Recheck render scale at full width in phase 0.
- Logic headless on the laptop: showcase with 1,000 guests 18.9 ms mean (cloud about 17), reserve with 376 dinosaurs and 1,040 livestock at 4x 32.1 ms (cloud 23.1).
- On screen at Medium with `--framecost` (starting camera, vsync on; the benchmark has no crowd or reserve option): showcase with 1,000 guests 52.5 ms (19 fps), reserve 88.0 ms (11 fps).

Targets for the end of the pass (Matt, 2026-12-12 22:00 UTC, which replace the 45 fps on Low written here before):

- At least 30 fps everywhere, the Low preset on the laptop (`mjapc`) with 350 guests included. Low measures 27.9 fps there today (35.8 ms a frame), so it is short by about 2.5 ms. (Our reading of "everywhere": every scene and mode on a machine at the preset meant for it, not Ultra on the laptop.)
- 60 fps as the goal on the mid-range machine (`dellpc`), mainly for first person (walking, driving, the helicopter, the rifle): High with 2,000 guests in the showcase, and a full reserve (1,500 animals) at 4x speed.
- Do not chase 60 on weak hardware. Where a choice trades the laptop's frame rate above 30 against looks or play on the mid-range machine, the mid-range machine wins (from Matt's rule of 20:12 UTC: the laptop is a Low reference, not the target).

## Decisions (Matt, 2026-12-12 20:41 UTC: "Yes to all")

1. **The native library is required** on every platform. The browser build uses its own build of it, on one thread, and may lag or lack features. GDScript references are kept only in tests, for the pure kernels. Workstream A makes the switch in phase 0.
2. **The mid-range reference is Matt's desktop, `mjapc`.** A thread can benchmark it directly. The laptop is kept as the Low preset check. `mjapc`'s CPU and graphics card are not recorded here yet: the first benchmark file names them, and A writes them into the Baseline table. If it is well above the mid-range class in the rules, say so to Matt, because the targets would then need a margin. **Correction, 2026-12-12 evening:** the first benchmark on `mjapc` shows it is Matt's laptop (i7-10510U, Intel UHD), not a desktop. Its figures are the laptop row of the Baseline. The mid-range reference machine is Matt's 2019 gaming laptop, `dellpc` (Matt named it that evening; notes called it `omarchy` until 2026-12-14).
3. **Seeded results shift.** Day-by-day test lines and reserve populations will not match old runs. Tests are rebased on new figures and balance is compared by outcome.
4. **Guest code is frozen** for other threads while workstream C moves guests off nodes.
5. **Frame rates** (Matt, 22:00 UTC): at least 30 fps everywhere, Low on `mjapc` included. 60 fps is the goal on mid-range machines (`dellpc`), mainly for first person. Do not chase 60 on weak hardware.

## Thread prompts

Each prompt assumes the thread reads `CLAUDE.md`, runs `tools/setup.sh`, and reads this file first.

**A. Foundation**
> Read docs/perf-overhaul-plan.md. You are workstream A (Foundation), phase 0. Build the contracts under "Contracts": the `Sim` autoload with the fixed tick driving a list of systems (the old per-frame code as its only system at first, so behavior is unchanged), `--ticks` and `--deterministic`, per-system timers with the new `--framecost` lines, per-class versions in `Native`, `native/src/world.zig` holding the height field with `MapKernel` reading it. Fill in the Baseline table from the cloud. Edit only the files A owns and the shared files by their rules. Make the library required as your section says. Suite green before each push to dev. Run `./play --benchmark=all` on `mjapc` for the baseline if you can reach it, otherwise ask Matt for one run. Reply when phase 1 threads can start, with the baseline table.

**B. Render thread and background loading**
> Read docs/perf-overhaul-plan.md. You are workstream B. First try the engine's separate render thread setting under the Compatibility renderer and report plainly whether it works and what it gains (cloud: does it run and pass the suite; the fps figure needs Matt's benchmark). Then move island generation, erosion and save loading off the main thread behind the staged loading screen. Edit only the files B owns. Write docs/perf/render-thread.md. Acceptance and risks are in your section.

**C. Guests as rows**
> Read docs/perf-overhaul-plan.md, docs/native.md and scripts/entities/guest_draw.gd (the pattern). You are workstream C. Move guests off engine nodes and their simulated numbers into rows in the native library, in the four steps of your section, pushing after each. Keep every public name other files read on `Visitor`. Decisions stay GDScript. Each kernel gets a GDScript reference and a comparison in `--guesttest`. Edit only the files C owns. Report the guests line of `--framecost` at 1,000 and 5,000 guests after each step. Write docs/perf/guests.md.

**D. Animals as rows and the spatial index**
> Read docs/perf-overhaul-plan.md, docs/native.md and docs/concepts/reserve.md. You are workstream D. Build the spatial index in the native world and replace the who-is-near scans, then move livestock and then dinosaurs' place, needs and timers into rows with movement kernels, in the steps of your section. Decisions stay GDScript. Edit only the files D owns. Keep `--reservetest` and `--behaviortest` green and compare 40-day reserve runs on four seeds before and after. Report the animals line of `--framecost` in the 1,416-animal reserve at 4x. Write docs/perf/animals.md.

**E. Geometry, draw calls, LOD and presets**
> Read docs/perf-overhaul-plan.md and docs/concepts/performance.md. You are workstream E. Count triangles and draw calls by kind on the showcase first and post the table. Then cut them in the steps of your section, each with a before and after picture. Edit only the files E owns. At the end retune the presets for the mid-range target with Low for the laptop. GPU figures come only from `./play --benchmark=all` on `dellpc` (the mid-range reference) and `mjapc` (the Low check): run it there directly when a step is ready, or ask Matt for a run. Write docs/perf/rendering.md.

**F. Map kernels**
> Read docs/perf-overhaul-plan.md and docs/native.md. You are workstream F. Move the map's cell grids into the native world with change counters at every write, then port `sight`, `can_step`, `fenced`, regions and `ground_y` with bridge decks, each to the bit against its GDScript in `--nativetest`. Publish the Zig function list in docs/perf/map.md in your first push: workstreams C and D code against it. Make terrain generation callable off the main thread for workstream B. Edit only the files F owns.

**G. Staff, vehicles and the rest onto the tick**
> Read docs/perf-overhaul-plan.md. You are workstream G. Split each `_process` in the files G owns into `sim_tick` and `draw_frame` under the tick contract, one file a push, vehicles easing along their route between ticks. The player stays per frame. A park at 30 and 144 fps must give the same checksum after the same ticks. Write docs/perf/tick-rest.md.

**H. Threads over the kernels** (phase 2)
> Read docs/perf-overhaul-plan.md, docs/perf/guests.md and docs/perf/animals.md. You are workstream H. Build the job pool in native/src/jobs.zig under the threads contract, then with the owners of the guest and animal kernels run them in chunks across cores. Prove 1 thread and 8 threads give the same rows over 2,000 ticks. Report how the guests and animals lines scale with cores.
