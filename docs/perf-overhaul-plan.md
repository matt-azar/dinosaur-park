# Performance overhaul plan

Written 2026-12-12 (evening) for the large pass Matt asked for: "as much native zig porting of hotspots as possible along with all of the potential improvements you've just outlined". Plan only. Nothing here is built yet. It follows `docs/native-plan.md` (the profile and what the first kernels taught) and `docs/native.md` (the Zig build).

New rules for this pass (Matt, 2026-12-12, relayed by the coordinator):

- The target is a mid-range PC (about a 6-core CPU and a GTX 1660 or RTX 3050 class card). The reference machine is Matt's desktop, `mjapc`. Matt's laptop becomes the Low preset check, not the goal.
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
3. **Kernels over the rows, sharing one native world.** The map (heights, water, walkable, regions, bridges, fences), the spatial index and the rows live in one native `World`. Kernels call each other in Zig, never through GDScript.
4. **Threads over the kernels.** A job pool in the library splits row ranges across cores. Results are merged in row order so a run is repeatable.

Beside these: the render thread setting, the geometry and draw-call pass, background loading, and presets retuned for the new target.

## Phases

| Phase | What | Who | Blocks |
|---|---|---|---|
| 0 | Baseline and tools: per-system timers, benchmark profile, deterministic mode, native core contracts | workstream A alone | everything |
| 1 | In parallel: B render thread and loading, C guests as rows, D animals as rows and spatial index, E geometry and LOD, F map kernels, G staff and vehicles onto the tick | one thread each | phase 2 |
| 2 | Threads over the kernels (H), presets retuned (E), whole-game measurement, docs folded together | A and H, then E | merge to master |

Phase 0 must be on dev before any phase 1 thread starts. It is small on purpose (a few hours): it only fixes the contracts the others build on. Phase 1 threads never wait on each other, only on phase 0. Phase 2 starts when C, D and F have their rows and kernels in.

## Contracts

These are fixed by workstream A in phase 0 and changed afterward only by A, on request.

### 1. The tick (`scripts/sim.gd`, autoload `Sim`)

- `Sim.TICK` is a fixed length of game time (start at 1/15 game-second, tune by measurement). Each frame `Sim` runs as many ticks as the game speed and the real time passed call for, up to a cap a frame (`Sim.MAX_TICKS`, so a slow frame cannot spiral). Paused: none.
- Systems step in one fixed order, listed in `Sim.ORDER` (guests, parties, animals, wildlife, staff, vehicles, research, events...). A system registers `sim_tick(dt)`.
- An entity has two halves: `sim_tick(dt)` (simulation: may change state) and `draw_frame(delta, alpha)` (drawing: reads state, changes only what is drawn). `alpha` is how far the frame is between the last tick and the next. Nothing in `_process` may change simulated state once a file is converted.
- `Game.sim_dt(delta)` stays for unconverted code and returns what it does today, so files convert one at a time.
- Tests: `--ticks=N` runs N ticks and quits, replacing `--fixed-fps 60` and frame counts in new tests. The same seed and tick count give the same run at any frame rate.

### 2. Rows and the thin object

- Rows are 64-bit numbers in arrays owned by the library, a fixed set of named fields per kind (`GuestDraw` in `scripts/entities/guest_draw.gd` is the pattern). Field indexes are constants in one GDScript file and one Zig file per kind, kept in step, checked by a test that compares them through a `fields()` method of the kernel.
- An entity keeps a GDScript object with the same public names as today (`position`, `state`, `hunger`, `hidden`...). Fields that moved are properties that read and write the row. Other threads' code and the UI do not change.
- Strings, references to other objects, dictionaries and decisions stay in GDScript on the object. Only numbers and small codes move.
- An id is a row index, stable for the entity's life, reused after it is freed. Rows are wiped on reuse.

### 3. The native world (`native/src/world.zig`)

- One `World` struct holds what kernels share: the height field, cell grids (water, walkable, region, bridge, fence edges), the spatial index, and the row tables of each kind. `main.zig` owns the single instance.
- A kernel file exports plain functions over `World` and slices. Its class file (the binding) only converts arguments. Kernels call each other directly in Zig.
- GDScript hands map arrays over when they change (`rev` counters, as `Terrain.rev` and `ParkMap.bridge_rev` do today). Kernels never call into the engine.
- Versions: each native class has its own `version()`; `Native.make(cls, want)` checks that class only. No shared `VERSION` number, so workstreams do not collide on it.

### 4. Threads (`native/src/jobs.zig`)

- Only the library starts threads, only over rows, only inside one kernel call that returns when all are done. No engine object is touched off the main thread.
- A job splits a row range into fixed chunks. Each chunk writes only its own rows or its own output slice. Anything shared (a kill, a purchase, a collision between two rows) is written to a per-chunk list and applied on the main thread in row order afterward.
- Random numbers in a threaded kernel come from a seed made of the entity's id and the tick number, never from a shared generator.
- `Sim.threads` (setting, default cores minus 2, at least 1). With 1, or with `--deterministic`, chunks run in order on the calling thread and must give the same rows as with many threads. A test checks that.
- The browser build runs with 1.

### 5. Measuring

- `--framecost=N` prints, beside the mean, the median and a line a system (guests, animals, wildlife, staff, vehicles, map, drawing prep), from timers `Sim` keeps round each system's tick. Every workstream reports its own line before and after.
- `./play --benchmark=all` on a real machine is the only GPU figure. The cloud has no GPU. Each rendering change is checked in the cloud for draw calls and triangles (the `RENDER` line) and confirmed on Matt's machines.

## Workstreams

Files owned are exclusive: no other workstream edits them. Shared files are listed under "Shared files" below.

### A. Foundation (phase 0, then integrator)

- **Goal:** the tick, the measuring tools, the deterministic mode and the native core that the others build on. Afterward: integrate, keep the suite green, measure the whole.
- **Owns:** `scripts/sim.gd` (new), `scripts/util/native.gd`, `scripts/benchmark.gd`, `native/src/main.zig`, `native/src/gdext.zig`, `native/src/world.zig` (new), `native/src/jobs.zig` (new, phase 2 with H), `native/build.sh`, `tools/test/run_all.sh`, `tools/setup.sh`, `.github/workflows/tests.yml`, `tools/profile/`, `docs/perf-overhaul-plan.md`, `docs/native.md`.
- **Delivers in phase 0:** `Sim` with the tick loop driving a list of systems (at first one system that calls the old per-frame code, so nothing changes yet); `--ticks`, `--deterministic`; per-system timers and the new `--framecost` lines; per-class versions in `Native`; `World` with the height field moved into it and `MapKernel` reading it; binding support for passing an engine object and for 64-bit integer arrays if a workstream needs them; the benchmark writing a logic breakdown; a baseline table in this file (cloud logic figures per system, and Matt's benchmark on the mid-range machine).
- **Library required:** A also makes the library required. The game stops at startup with a clear message when the library is missing or a class's version does not match. `--nonative`, `DINOPARK_NONATIVE` and the `guestoff` line of `run_all.sh` go. The GDScript twins that exist (`height_at_gd`, `present_gd`, `follow_gd`, `render_gd`) are no longer called by the game and stay only as references for `--nativetest` and `--guesttest`. `docs/native.md` is updated to say so.
- **Acceptance:** suite green; the game refuses to start without the library, with the message naming `native/build.sh`; `--framecost` lines add up to the frame; a tick-count run prints the same checksum at `--fixed-fps 30` and `60`.
- **Risks:** the tick changes when things happen, so seeded tests shift. Phase 0 keeps the old per-frame path as the default until each file converts, so shifts arrive one workstream at a time.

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
- **Acceptance:** `--guesttest` extended to each kernel against a GDScript reference on made-up guests; suite green; guests line of `--framecost` at 1,000 guests from about 13 ms toward 3; 5,000 guests run.
- **Risks:** the largest change in the pass. Other threads edit the guest inspector and guest pathing: they must rebase onto C, not the other way, and should hold changes to `visitor.gd` while C's step 1 is in flight.

### D. Animals as rows and the spatial index

- **Goal:** livestock and dinosaurs keep place, heading, needs and timers in rows; one spatial index answers every "who is near" question; movement and the herd and threat scans run as kernels.
- **Owns:** `scripts/entities/dinosaur.gd`, `stock.gd`, `water_habitat.gd`, `dino_routine.gd`, `scripts/livestock.gd`, `scripts/wildlife.gd`, `scripts/reserve_test.gd`, `scripts/behavior_test.gd`, `native/src/spatial.zig`, `animals.zig`, `animal_kernel.zig` (new), `docs/perf/animals.md` (new).
- **Steps:** (1) `SpatialIndex` in `World`: a grid rebuilt each tick from the rows, with queries by radius, kind and a filter mask; replace `_look_out`, `Livestock.near`, `dinos_near`, `_nearest_threat`, `_keep_clear`, `_warn_herd`. (2) Livestock rows and kernels (the simplest animal, over a thousand of them): needs, grazing draw-down, movement and separation. (3) Dinosaur rows for place, needs and timers; movement and steering kernels. Decisions (`_decide`, hunting choices, breeding) stay GDScript. (4) Convert to `sim_tick` and `draw_frame`; `DinoModel` draws from eased state.
- **Contracts:** dinosaurs stay nodes (they have models and skeletons), so their place is mirrored: the row is the truth during a tick and the node is set in `draw_frame`. Uses F's cell grids through `World`. Offers the spatial index to C (guests near an animal) and G.
- **Acceptance:** kernel-against-reference tests in `--nativetest`; `--reservetest` and `--behaviortest` green; 40-day reserve runs on four seeds keep every species alive as today (`tools/test/reserve_runs.py`); animals line at 1,416 animals and 4x from about 20 ms toward 6.
- **Risks:** reserve balance is sensitive to order and timing. Budget time for re-tuning after the tick lands, and compare populations, not exact lines.

### E. Geometry, draw calls, LOD and presets

- **Goal:** far fewer triangles and draw calls for the same picture, then presets retuned for the new target with the freed budget spent on looks at High and Ultra.
- **Owns:** `scripts/world/park_visuals.gd`, `clutter.gd`, `litter_renderer.gd`, `effects.gd`, `scripts/entities/building.gd`, `dino_model.gd`, `person.gd`, `scripts/util/` (`looks.gd`, `mesh_builder.gd`, `park_art.gd`, `ride_models.gd`, `tex.gd`, `loft.gd`), `shaders/`, `assets/environment/`, `tools/environment/`, `scripts/settings.gd`, `docs/perf/rendering.md` (new).
- **Steps:** (1) Count first: triangles and draw calls by kind on the showcase (buildings, fences, trees near and far, clutter, people, animals, terrain, water). (2) Far meshes for buildings and decorations (a second, simpler mesh past a distance, as fences have). (3) Static scenery of a chunk merged into one mesh a material. (4) Small things culled by distance and size. (5) Dinosaur models: a lower level of detail and slower skeleton updates far away. (6) Presets: Low for Matt's laptop (must reach 45 fps there at 350 guests), Medium and High for the mid-range target, Ultra open-ended.
- **Contracts:** none with the simulation. Reads only. Animal model LOD is agreed with D (D owns `dinosaur.gd`, E owns `dino_model.gd`).
- **Acceptance:** showcase overview on Medium under 600 draw calls and under 1 million triangles with before and after pictures that match; Matt's benchmark on both machines.
- **Risks:** looks. Every step ships with a before and after picture.

### F. Map kernels

- **Goal:** the map's arrays and questions live in `World`, so C, D and G ask them natively: sight lines, regions, step tests, path cost fields, crowd cost.
- **Owns:** `scripts/world/park_map.gd`, `terrain.gd`, `scripts/terrain_test.gd`, `scripts/native_test.gd`, `native/src/map.zig`, `map_kernel.zig`, `height_field.zig`, `docs/perf/map.md` (new).
- **Steps:** (1) Cell grids into `World` with `rev` counters at every write site. (2) `sight` (with its cache), `can_step`, `fenced`, `region_of` and the region flood fill, `ground_y` with bridge decks. (3) Batch forms for GDScript callers that remain. (4) Terrain generation and erosion callable off the main thread (for B), erosion in Zig if it is still slow.
- **Contracts:** publishes the Zig function list in `docs/perf/map.md` on its first push, so C and D can code against it at once. Pathfinding stays the engine's `AStar2D`.
- **Acceptance:** each function against its GDScript on the seed 7 island and the showcase, to the bit; `--terraintest` green; map line of `--framecost`.
- **Risks:** low. Many write sites in `park_map.gd` must bump a counter: a test edits the map every way the build tool can and compares kernel and script.

### G. Staff, vehicles and the rest onto the tick

- **Goal:** everything that is not a guest or an animal steps on the tick and draws eased, so the whole game is off per-frame simulation.
- **Owns:** `scripts/staff.gd`, `scripts/medical.gd`, `scripts/research.gd`, `scripts/events.gd`, `scripts/entities/vehicle.gd`, `staff_walker.gd`, `cleaner.gd`, `gardener.gd`, `guard.gd`, `medic.gd`, `helicopter.gd`, `employee.gd`, `surveyor.gd`, `park_manager.gd`, `scripts/marketing.gd`, `docs/perf/tick-rest.md` (new).
- **Work:** split each `_process` into `sim_tick` and `draw_frame`; vehicles ease along their route between ticks. The player (walk mode, driving, flying) stays per frame: input must feel immediate.
- **Acceptance:** suite green; a park at 30 and 144 fps gives the same checksum after the same ticks; staff and vehicles lines of `--framecost`.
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
- Before each push: `godot --headless --path . --import`, then `tools/test/run_all.sh`. The library is required, so there is no second run without it. A pure kernel (numbers in, numbers out) still gets a GDScript reference in its test. Rows, batches and anything threaded are written once, in Zig.
- A rebase conflict in a file you do not own: take theirs, then re-apply your one line. Never resolve by rewriting another workstream's code.
- A need from another workstream (a field, a function, a rule change) goes to that thread as a message, and to A if it changes a contract. Do not edit their file.
- Guest code is frozen for every thread but C while C runs (Matt, 20:41 UTC): `scripts/entities/visitor.gd`, `guest_draw.gd`, `party.gd` and `scripts/world/visitor_renderer.gd`. A thread that needs a change there sends it to C.
- Seeded results shift with the tick (accepted by Matt). A test that pinned a day-by-day line is rebased on the new figures by the workstream that moved it, and reserve balance is compared by outcome (species alive, populations in range over four seeds), not line by line.
- If the suite is red on `dev` after a pull and the cause is not yours, tell A and carry on with what is unaffected.
- Every measurement in a reply names the scene, the flags and the system line it came from.

## Baseline (phase 0 fills this in)

| Scene | Flags | Total logic | Guests | Animals | Wildlife | Staff and vehicles | Map | Drawing prep |
|---|---|---|---|---|---|---|---|---|
| Showcase, 1,000 guests, 1x | `--load=showcase --crowd=1000` | | | | | | | |
| Showcase, 5,000 guests, 1x | `--crowd=5000` | | | | | | | |
| Reserve, 1,416 animals, 4x | `--reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4` | | | | | | | |
| Benchmark, mid-range PC | `./play --benchmark=all` | not yet: `mjapc` turned out to be the laptop (below) | | | | | | |
| Benchmark, laptop (mjapc) | `./play --benchmark=all` | Low 27.9 fps, Medium 20.9, High 14.4, Ultra 10.0 (below) | | | | | | |

Laptop baseline, 2026-12-12 (dev ae8f5b2, native library loaded). mjapc is Matt's laptop (i7-10510U, Intel UHD, 12 GB, Mesa 26.3.1, mains power, "performance" profile), not a mid-range desktop: the mid-range row still needs its own machine. Benchmark window 1896 x 1030, 350 guests, vsync off:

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

Targets for the end of the pass, on the mid-range machine (see Decisions 2): 60 fps on High with 2,000 guests in the showcase, and a full reserve (1,500 animals) at 4x speed at 60 fps. On the laptop: 45 fps on Low with 350 guests.

## Decisions (Matt, 2026-12-12 20:41 UTC: "Yes to all")

1. **The native library is required** on every platform. The browser build uses its own build of it, on one thread, and may lag or lack features. GDScript references are kept only in tests, for the pure kernels. Workstream A makes the switch in phase 0.
2. **The mid-range reference is Matt's desktop, `mjapc`.** A thread can benchmark it directly. The laptop is kept as the Low preset check. `mjapc`'s CPU and graphics card are not recorded here yet: the first benchmark file names them, and A writes them into the Baseline table. If it is well above the mid-range class in the rules, say so to Matt, because the targets would then need a margin. **Correction, 2026-12-12 evening:** the first benchmark on `mjapc` shows it is Matt's laptop (i7-10510U, Intel UHD), not a desktop. Its figures are the laptop row of the Baseline. The mid-range reference machine is still to be named by Matt.
3. **Seeded results shift.** Day-by-day test lines and reserve populations will not match old runs. Tests are rebased on new figures and balance is compared by outcome.
4. **Guest code is frozen** for other threads while workstream C moves guests off nodes.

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
> Read docs/perf-overhaul-plan.md and docs/concepts/performance.md. You are workstream E. Count triangles and draw calls by kind on the showcase first and post the table. Then cut them in the steps of your section, each with a before and after picture. Edit only the files E owns. At the end retune the presets for the mid-range target with Low for the laptop. GPU figures come only from `./play --benchmark=all` on `mjapc` (the reference): run it there directly when a step is ready, or ask Matt for a run. Write docs/perf/rendering.md.

**F. Map kernels**
> Read docs/perf-overhaul-plan.md and docs/native.md. You are workstream F. Move the map's cell grids into the native world with change counters at every write, then port `sight`, `can_step`, `fenced`, regions and `ground_y` with bridge decks, each to the bit against its GDScript in `--nativetest`. Publish the Zig function list in docs/perf/map.md in your first push: workstreams C and D code against it. Make terrain generation callable off the main thread for workstream B. Edit only the files F owns.

**G. Staff, vehicles and the rest onto the tick**
> Read docs/perf-overhaul-plan.md. You are workstream G. Split each `_process` in the files G owns into `sim_tick` and `draw_frame` under the tick contract, one file a push, vehicles easing along their route between ticks. The player stays per frame. A park at 30 and 144 fps must give the same checksum after the same ticks. Write docs/perf/tick-rest.md.

**H. Threads over the kernels** (phase 2)
> Read docs/perf-overhaul-plan.md, docs/perf/guests.md and docs/perf/animals.md. You are workstream H. Build the job pool in native/src/jobs.zig under the threads contract, then with the owners of the guest and animal kernels run them in chunks across cores. Prove 1 thread and 8 threads give the same rows over 2,000 ticks. Report how the guests and animals lines scale with cores.
