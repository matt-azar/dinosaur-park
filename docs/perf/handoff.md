# Performance pass: handoff (2026-12-13)

The pass paused when Matt neared his usage limit and ended on 2026-12-13. This file records the work and remaining ideas. For current assignments and file claims, see `docs/handoffs/`. Each workstream's thread wrote its own section. Where a section and the workstream's notes file differ, the notes file and the code are right.

## Start here (every thread)

1. `git checkout dev && git pull`, then `tools/setup.sh` (Godot, the pinned Zig, the native library, the import). After any later pull: `native/build.sh` if `native/src` changed, and `godot --headless --path . --import` if scripts were added. Without the import new `class_name` scripts give parse errors and a run can hang.
2. Read `CLAUDE.md`, then `docs/perf-overhaul-plan.md`: "Contracts" (the tick, rows, the world, threads, measuring), "Where the pass stands" (the state of every workstream) and your workstream's section, which lists the files you own. Then your file in `docs/perf/`.
3. The full suite passed 96 of 96 at `71469e4`. On 2026-12-14 the `TESTS` table in `tools/test/run_all.sh` has 116 entries including the vehicle body test (`c6e0727`). Run the quick tier (`tools/test/run_all.sh -q`) and relevant tests (`-k PATTERN`) after each change, then the full suite before finishing a step (see "Testing" in `CLAUDE.md`). `NO_BUILD=1` skips the library build.

### Rules used during the pass

- One branch, `dev`. Pull before starting, commit and push finished work without asking, rebase right before each push. No other branches, no pull requests.
- Stay in the files your workstream owns. For a change in another's file, ask its thread or the integrator (A). Shared files (`main.gd`, `project.godot`, `run_all.sh`, `CLAUDE.md`, the plan) are A's, apart from one-line additions the plan allows.
- Simulated code steps in `sim_tick(dt)` of a system registered with `Sim.register(slot, self)` and draws in `draw_frame(delta, alpha)`. Nothing per frame changes simulated state. The one exception is settling (`sim_settle(share)`, plan contract 1), with its rules.
- `docs/perf/tick-rest.md`, "Rules for every thread": `Eased` for nodes drawn between ticks, a random generator of your own seeded from the run (never the global `randf()` in simulated code), nothing keyed on `get_instance_id()`, tests call `sim_tick` after `Sim.unregister`.
- The native library is required and has no GDScript fallback. A class's `VERSION` in Zig and the number at its `Native.make` call change together.
- A guest is not a node (`docs/perf/guests.md`). For "who is near" among animals ask `Animals.K` (`docs/perf/animals.md`). Code that writes `ParkMap`'s arrays directly tells the library (`docs/perf/map.md`, `MAP FAIL`).
- Nobody starts loading threads beside the loading screen's own (`docs/perf/render-thread.md`).
- Measure with `--framecost=N` (`COST` lines by system) before and after, and write the figures in your notes file. Cloud frame times are noisy by about 2 ms, so compare the per-system lines. In a cloud thread use `--showcase`, not `--load=showcase`.
- New tests count ticks (`--ticks=N`). A fully converted scene must give the same checksum at two frame rates with `--unlocked` (`SAME 30 144 ...` in `run_all.sh`). Seeded runs shift when startup objects change. Matt accepted that: compare balance by outcome.
- Targets (Matt): at least 30 fps everywhere, Low on the old laptop `mjapc` included. 60 fps is the goal on the mid-range machine `dellpc`, mainly in first person. The browser build never constrains the desktop game.
- American spelling everywhere. New notes go in `docs/`, not `CLAUDE.md`.

## A foundation and integration

Done: the tick (`scripts/sim.gd`), per-system timers, `--ticks` / `--deterministic` / `--unlocked`, the native core (`world.zig`, `jobs.zig`, `rng.zig`, `rows.zig`), the required library, settling, and the survival kit and missions on the tick. Notes: the plan's contracts and `docs/native.md`.

Done on 2026-12-13 night (second A thread): what A asked of others landed (B's `collect()`, C's settling, random stream and `tickguests`, D's random numbers and `tickreserve` unlocked). `--framecost` prints `COST spike` lines, the five slowest frames each with its largest parts, naming the script of any one system's tick, settle or draw over 4 ms (`Sim.SLOW_US`; an inner class is named by the file that registered it). The hitches they showed are fixed: Dave's review (about 25 ms in one tick) and Paula's (12 ms) run one check a tick (`Advisor.survey_steps`), bus and safari passengers are instances (`Seating.draw`, 25 to 87 ms a boarding to 0.07), and the whole-park share of untidy grass reads a kept list of path blocks. With 5,000 guests, Guest Services staff picking a guest (8 ms) and the balloon looking for riders (6 ms) went through every guest: they look only at the path cells near them now (`PathCells`, through `ParkSim.people_at`). The litter renderer's 6 ms rebuilds (a pass over every map cell) were sent to E, who fixed them (2887888). D's 46-48 ms dinosaur tick (each swimmer surveying the island's water) is D's fix. A player's park gets a new run seed (`main._run_seed`, D's request). F's removal of the vehicles' grid approved. H started once C and D had settled and finished the same night (c9a9a0a, Core 5: the job probe, `rows_sum`, the engine pool's groups let go before exit); the whole suite was 106 of 106 on the merged head. The park's first frames after the loading screen (162 ms headless on the showcase) are 49 ms: the staff's and medics' first `_sync` (their vehicles, about 70 ms) and the minimap's first painting (about 60 ms) are done under the loading screen (`main`, before `_prebuild`).

Next, in order:

1. Keep the plan's "What is on the tick" and "Where the pass stands" tables true as threads push. Answer requests for new slots in `Sim.ORDER` and for changes to contracts.
2. Two calls of A's that Matt has not confirmed: dinosaurs' routes as a grid A* in the library (F, conditions in the plan under F), and tracks' prints by game time. Ask him once when he is back. Also mine, unconfirmed: the run seed rule (any flag keeps 12345, a player's park gets a new seed, not saved with the park).
3. Done 2026-12-13 for `dellpc` (dev 843f8f8) and `mjapc` Low (e2be245): see `rendering.md`, "The pass on real hardware, and the presets". Once, before: the whole-game measurement, `./play --benchmark=all` on `dellpc` and on `mjapc` (E's laptop-runs recipe in E's section is the same run; one pair of runs serves both), and fill the empty mid-range row of the plan's Baseline. H landed on 2026-12-13 night; E's presets are tuned from those runs. Look at `--framecost`'s `COST spike` lines on those machines too: a hitch over 33 ms misses the target even when the mean meets it. At the end of the night in the cloud (dev 3c4efe3) the showcase's slowest frame was 12.0 ms at speed 1 and 15.8 at speed 4, the full reserve's 17.4.
6. A Hud frame of about 7.7 ms once in 3,000 (speed 1, the showcase, frame 2,880): probably an adviser's card being posted. Not looked into.
4. Done 2026-12-13 night: Dave's `Exhibit.blockers` runs in parts (at most 1.7 ms a tick, same answers) and Paula's `Exhibit.cover_cells` sorts in the engine (10 to 5.5 ms) and is kept until the map changes. What is left over 4 ms in the advisers is a park's first review only (see `docs/concepts/advisers-ui.md`).
5. C offered guests in `main._checksum`'s general line (they are only in `tickguests`' today): it would hold saves to guests' places and timers to the bit. Not tried.

## B loading (finished)

Notes: `docs/perf/render-thread.md`. A separate render thread is not possible with this renderer in Godot 4.7, and that is settled. Textures, files and a new island load on worker threads behind the loading screen, and the autosave is written by a worker. Tests: `--loadtime`, `--loadtest`, `--loadclose`, `--nothreads`.

Done since: `SaveSystem.collect()` begins with `Sim.settle()` and `Eased.restore()` (step 1 of A's list), and the showcase gives the same `TICKS` line after a staged load as after a load in one go. While the loading screen is up no frame is over 100 ms headless in the cloud, and one stray frame a load is left on screen under software rendering.

Left: the park's first frames after the loading screen goes were 100 to 170 ms headless, 49 ms on the showcase since A's change of 2026-12-13 night (staff, their vehicles and the minimap made under the loading screen). Left: a measurement on Matt's machines (`./play --showcase --loadtime`, and `--nothreads` for the "before"). See "What is left, and whose it is" there. No new thread is needed unless those frames remain after the others land.

## C guests

Notes: `docs/perf/guests.md` (read it whole: the rules, the row, the tests, the measurements). Owned files are listed under workstream C in the plan.

State (2026-12-13, second thread): guests are rows in the library (`GuestKernel`, `native/src/guests.zig` and `guest_kernel.zig`, version 4). `ParkSim` is the "guests" system: `sim_tick` runs the kernel's loops (needs, step, index), `sim_settle` thinks the guests who are due, `draw_frame` draws. `Visitor` has no `_process` and is not a Node3D. Guests draw their random numbers from `Visitor.rng` (seeded by `ParkSim._ready` from the run), never the global generator, and `NpcProfile.source` is set to it around a guest's casting (null for everyone else, so staff are unchanged). `tickguests` (`SAME 30 144 --guestticks --speed=1 --ticks=2400 --unlocked --spread`) gives the same checksum at both rates, and fails on the guests' code of before (a node in its scene draws the global generator every frame). `--guesttest` compares `deck_step` with `deck_gd` (4e-16). Guests line (`--showcase --crowd=N --framecost=1500`, `COST guests`): 11.13 to 2.31 ms at 1,000 guests and 61.25 to 9.66 at 5,000 in the first thread's container, 1.65 to 1.86 and 7.79 to 7.30 in the second's (faster; the second thread's work was not meant to change the cost). The plan's targets are met. Suite 98 of 98.

Also done by the second thread: Matt's bus stop error (2026-12-13: after demolishing a Bus Stop, `Visitor._plan_bus` stopped in its sorts and `Staff.stop_walk_cell` with the freed stop). `Staff` drops a stop from `bus_route` as it leaves the tree (`_watch_stop`, a few lines in G's finished `staff.gd`) and `_plan_bus` skips freed stops. `--demo --stopgonetest` (dev 5633646).

Next, in order:

1. Only if guests still show in a real benchmark (`./play --benchmark` on `dellpc` and `mjapc`, A's whole-game runs): the ideas under "What is left" in the notes. Thinking once a game-second at speed 1 changes behavior, so ask Matt first.
2. Dinosaurs have been rows since 2026-12-13. Offer D and G the kernel's guests-by-cell list (`cell_count`, `cell_ids`, `ParkSim.people_at`) for "guests near a point". Leave chunked loops as they are for H (`jobs.each`, a chunk writes only its own rows).
3. If A wants it: guests in `main._checksum`'s general line (they are only in `tickguests`' today). That holds saves to guests' places and timers to the bit, which has not been tried.

Traps:

- When changing the guest kernel's interface or results, bump `GuestKernel.VERSION` and `GuestDraw.KERNEL` together, and keep `F` in `guests.zig` and the constants in `guest_draw.gd` in the same order. Only `--guesttest` calls `Native.fields_differ` to check the field order.
- New guest code that rolls dice uses `Visitor.rng`, never `randf()`. A test that pins guests with `seed(n)` sets `Visitor.rng.seed` as well. `tickguests` catches a slip only if the scene reaches that code.
- `Visitor.in_sim` and `look_about()`: inside ParkSim's tick, settling and frame the lists of animals and buildings are a tick old. Outside they are rebuilt at every call. A new place that guests look up belongs in `look_about`.
- A function named like a member fails to parse with only "Could not parse global class Visitor" in the import log. `godot --headless --path . --check-only --script scripts/entities/visitor.gd` names the line.
- `(dict[key] as PackedInt32Array).append()` appends to a copy. A script override of `set_process` is not reached by typed callers: tests hold a guest still with `frozen = true`.
- Other files' tests call `_simulate`, `_present`, `_think`, `_arrive`, `_finish_wait`, `_notice_scenery` on one guest. Those names must keep working by hand.
- Do not type a guest as Node3D anywhere. `position` is a row read (about 85 ns): read it once a function.
- Seeded runs shift whenever the guests' draws change, and the animals' with them (they share the global generator with whatever else is left on it). Compare by outcome, as Matt accepted.

Measure: `godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --framecost=1500` (and `--crowd=5000 --framecost=900`), the `COST guests` line. For a function-by-function profile copy the repository and run `tools/profile/instrument.py` on the copy with a filter (its header says how).

Starting prompt (only once a real benchmark shows guests are worth more work):

> You continue workstream C (guests) of the performance pass in matt-azar/dinosaur-park. Read `docs/perf/handoff.md` ("Start here" and "C guests"), `docs/perf-overhaul-plan.md` (contract 1 with "Settling", and workstream C) and `docs/perf/guests.md`. Run `tools/setup.sh` and the suite first. The benchmark figures that sent you here are in the plan's Baseline. Take the ideas under "What is left" in `guests.md` largest first, without changing what a guest decides unless Matt has said yes, each measured with `--framecost` before and after and held by `--guesttest` and `tickguests`. Work on `dev` only, edit only workstream C's files apart from what the section allows, run the whole suite before each push, and update `docs/perf/guests.md` and this section when you stop.

## D animals

Notes: `docs/perf/animals.md` (rules for every thread, how it is built, behavior shifts, measurements, the balance runs, "Where it stopped"). Files: `scripts/entities/animals.gd` (`Animals`: the kernel `Animals.K`, the field constants, the animals' generator `Animals.rng`), `dinosaur.gd`, `stock.gd`, `scripts/livestock.gd`, `scripts/wildlife.gd`, `scripts/animal_test.gd`, `native/src/animals.zig`, `animal_kernel.zig`, `spatial.zig`.

State (2026-12-13, 07:10 UTC): goats, pigs and dinosaurs are rows in the library and step on the tick, with a generator of their own, and a reserve runs the same at any frame rate. Livestock is whole native; a dinosaur's needs, walking and drawing between ticks are native, its decisions GDScript once a tick. One spatial index for all three kinds. Full reserve at 4x: animals 23.3 ms a frame before the pass, about 6.5 now. The 46-48 ms reserve hitches are gone (a shared survey of the swimmers' water). `--animaltest` holds the library to GDScript written in the test. Balance: 40-day runs before and after match in kill rates; goats and pigs ran away after the move, so a reserve's goats and pigs now breed slower as they fill the island's grass (`Livestock.breed_pace`, ours, unconfirmed by Matt). Suite green.

Next, in order (more words in `animals.md`, "Where it stopped"):

1. `_live`'s common states (grazing, wandering, resting, drinking) into the library, then `_decide`; hunting last. Measure with `--framecost` and `tools/profile/instrument.py`, and run `--animaltest`, `tickreserve` and the reserve runs after each.
2. Posing still animals less often (E's `DinoModel`; a look to judge).
3. The reserve's ecology over 8 seeds: hunters win in some runs and prey booms in others, before and after the pass.
4. H made `dinoNeeds`, `dinoMove` and `stockMove` jobs (`docs/perf/threads.md`). `stockSense` stays on one thread: a read pass and an apply pass if it ever matters. New library loops follow H's rules for a body.

Traps:

- Simulated animal code draws from `Animals.rng` (or `Livestock.rng`, `Wildlife.rng`), never the global `randf()`; drawing keeps the global one. A test seeds with `Animals.seed_all(n)`.
- Nothing simulated may depend on the last frame: out of view is worked out at the tick from the camera (`Animals.watched`), and the checksum is taken after `Eased.restore()`. `tickreserve` (`SAME 30 144 --unlocked`) catches a slip.
- The index is as of the start of the tick. Outside a tick (tests, the inspector, a tool) call `Animals.refresh()` first, or `Dinosaur._fresh()`, or a query returns animals where they stood a tick ago.
- The field constants in `animals.gd` (`D_`, `DF_`, `GO_`, `DS_`, `DE_`) must match the Zig structs. Only `--animaltest` calls `Animals.check()` to compare field names, indices and flag values. Change the struct, the constants and `VERSION` (Zig and `Animals.VERSION`) together.
- A dinosaur's `_process` is off. It is kept only as a step by hand for tests. Do not turn it on, and do not write a row-backed property (hunger, health, `_heading`, ...) per frame.
- `rotation.y` and the node's `position` between ticks are drawn state, set by `dino_draw`. Simulated code reads `_heading` and the row.
- `_route` stays the script's. The library is handed its first two waypoints (`dino_go`) and reports what it popped (`_moved`). After `_route_to` the route's length changes: read it again.
- Remove a goat or pig with `Livestock.remove()`, never `free()`. `Livestock.carcasses` (and `bodies`) can hold freed objects: check `is_instance_valid` before typing one.
- A carried animal is drawn by its carrier (`Eased.rider`, G's). The kernel skips position interpolation for carried dinosaurs.
- After a setup, a load or `Wildlife.inherit`, call `_fill_row()` or the row keeps the old figures.

Measure: `godot --headless --path . --fixed-fps 60 -- --reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4 --framecost=1500` and read the `COST` lines for animals, livestock and wildlife, not the frame total.

Starting prompt:

> Continue workstream D (animals) of the performance pass in `matt-azar/dinosaur-park`. Read `docs/perf/handoff.md` ("Start here" and "D animals"), then `docs/perf/animals.md`, and follow the rules there: one branch `dev`, your own files only, the native Zig library required. Run `tools/setup.sh` and the quick tier first. Then do the "Next" list of "D animals" in order, starting with `_live`'s common states in the library. After each step run `--animaltest`, `tickreserve` and the quick tier, measure with `--framecost` on the full reserve (run the old commit alternately with the new: the container swings by a millisecond or more), write the figures in `docs/perf/animals.md`, rebase and push to `dev`. Before the last push, run the whole suite and `tools/test/reserve_runs.py --days 40 --seeds 1-4`. Report measured before and after.

## E drawing

Notes: `docs/perf/rendering.md` (every step with its figures, and "Left to do", which is the list below in more words). Files E owns are in the plan's section E, plus `scripts/world/building_draw.gd`, `scripts/world/person_batch.gd`, `scripts/util/mesh_lod.gd`, `scripts/util/layer_stack.gd`, `scripts/render_count.gd` and `native/src/draw_kernel.zig`.

Done and on dev (8cb1597 and before): the count by kind (`--rendercount`), buildings and fences by distance, the Model detail setting, staff on foot in one MultiMesh, adviser faces as pictures, grass built within a time budget, far buildings merged into one mesh a 128 m block. Showcase, Medium, 350 guests, overview: 568 draw calls and 1.29M triangles at the start, 354 and 0.91M now. The plan's acceptance (under 600 and 1M) is met. On `mjapc` after the first two steps: Low 42 fps, Medium 31, High 24, Ultra 15.

Done on 2026-12-13 (the night pass, `rendering.md` steps 8 to 12): near trees merged by chunk (55 to 105 fewer draw calls a shot, the shadow pass about halved), mipmaps on the 75 model textures without them, the viewing platform, tower and dome entrance in the far blocks, litter drawn from the path cells (its 5.6 to 6.8 ms rebuilds gone, A's finding), and a sixth benchmark shot, `walk`, the owner in first person, with walk mode's sun shadow warmed under the loading screen (the first step into walk mode was a 4.5 s frame in software rendering, 1.9 s now, 0.7 s once the engine's shader cache holds it).

**The laptop runs** (both machines, by Remote Control; about 5 minutes a run, laptop idle, the game on a workspace of its own):

    cd <checkout> && git pull           # ./play rebuilds the native library itself
    T=$(mktemp -d)
    run() { XDG_DATA_HOME=$T/data XDG_CONFIG_HOME=$T/config XDG_CACHE_HOME=$T/cache ./play --benchmark=all "$@"; }
    run                    # A: as on dev
    run --nomergetrees     # B: near trees as before step 8
    run                    # A again, for the noise
    ls "$T/data/godot/app_userdata/Dinosaur Park/benchmarks/"   # one .txt (+ .csv, pictures) a run

Read from each report: the `first five` line of each preset (the same five shots as every older report, so it compares with `mjapc` Low 42.3 / Medium 30.9 / High 24.1 / Ultra 15.2 and `dellpc` 87.6 / 81.2 / 78.2 / 74.8 from 2026-12-12), the `walk` line (first person: the targets are 30 fps on Low on `mjapc`, 60 on `dellpc`), and `The first time into first person` (the first run in a fresh folder has no shader cache, so it is the worst case a player sees once; the later runs show it with the cache). A against B is the tree merge; mipmaps, the far viewing buildings and litter have no switch, so they show only against the older reports. Copy the three reports to project files `perf-rendering/`.

Next, in order:

1. Done 2026-12-13: the laptop runs and the presets (`rendering.md`, "The pass on real hardware, and the presets"). `dellpc` first five Low 211 / Medium 169 / High 152 / Ultra 110 fps, walk 157 to 209 at every preset; `mjapc` Low 72.6, 1% low 34. Presets unchanged: both targets met with room to spare. The tree merge stays (3.5 to 7.8% faster on `dellpc`). On Hyprland the benchmark's window tiles unless made fullscreen by hand (`dellpc`).
2. **The trial on `mjapc`** ran on 2026-12-13 (results in `rendering.md`, "The depth pass and filtering trial"): neither setting changes fps at Low or Medium. The Low rerun on an idle laptop (dev e2be245) settled it: depth pass off gains 0.43 ms only in views from above and nothing in first person, so it stays on. Done; still open only A and B on `dellpc` if wanted. How it was run: The engine draws every opaque surface twice (a depth pass outside the draw-call counts) and filters model textures anisotropically. Run `./play --benchmark=0` and `--benchmark=1` in four variants, twice, in the order A B C D A B C D: A as is, B `rendering/driver/depth_prepass/enable=false`, C `rendering/textures/default_filters/anisotropic_filtering_level=0`, D both. A variant is an untracked `override.cfg` in the project root holding a `[rendering]` section with those lines. The laptop's checkout was left clean (no `override.cfg`). Then A and B at Medium, High and Ultra on `dellpc`. If the depth pass loses on both machines, ask A to turn it off in `project.godot` and set the filtering by preset in `settings.gd`.
3. On real hardware while there: the block merge's time while loading (`BuildingDraw._part`, 0.4 s for 35 models in software rendering) and a look at far buildings at 30 m on Low (256-pixel layers); a tree merge's time (`RCOUNT ... longest merge`, 1.5 ms in the cloud); whether video memory is short on `mjapc` (if so, let the merged trees' simple meshes go nearer, `_tree_levels`).
4. VRAM compression of the model textures: a choice for Matt (`rendering.md` step 9), measured on the laptop first.
5. The rest of the first step into walk mode on a first run: a warm-up that draws each material once in both shadow kinds under the loading screen (`ShaderWarm` does the sun shadow only).
6. Smaller ones (`rendering.md` "Left to do" 6): a plain far level for fences, small things culled by distance, slower skeletons far off (with D), vehicles (G's file).

How to measure: `--rendercount --rcquick --nohud` under `xvfb-run` gives true draw calls and triangles in the cloud (the command is at the top of `rendering.md`), `--rcshots=DIR` the pictures, `--rctime` milliseconds by kind on a real card only. Frame rates come only from `./play --benchmark` on Matt's machines, reached by Remote Control.

Traps:

- `--preset=N` and `--benchmark` save settings as the player's own. On Matt's machines always run with a folder of its own: `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME` set to a temporary folder.
- Never run two renders at once in the cloud, nor one beside `run_all.sh`. Do not edit scripts while the suite runs.
- A flag like `--frames=N` without `--screenshot` does not quit the game.
- Packed arrays are shared on assignment in GDScript: `.duplicate()` before writing into a copy.
- A MultiMesh needs a box of its own or it is never culled. The importer's models have one distant level only.
- A running Remote Control session cannot be sent a message. To give it a new task, stop it and start one with new instructions.
- Godot 4.7's Compatibility renderer passes a shader only bytes / 4 values of a CUSTOM channel (two of four half floats, one of four bytes): use float channels (`rendering.md`, step 8).
- The renderer counts a MultiMesh's triangles once, not once an instance.
- Walk mode draws with another kind of sun shadow (orthogonal) than the park view (splits), and each material's shader compiles again for it: anything that switches shadow kinds, or a new material first seen in first person, costs a stall the first time (`ShaderWarm`, `rendering.md` step 12). The engine caches compiled shaders in `user://shader_cache`, so a run in a fresh user folder always pays it once.
- Figures marked "ours" in `rendering.md` (the Model detail ranges, grass budgets, layer sizes) are not Matt's: say so when they come up.

Prompt for the next thread:

> Read docs/perf/handoff.md ("Start here" and "E drawing"), docs/perf/rendering.md and the plan's section E. You are workstream E (drawing) of the performance pass, picking up where it stopped on 2026-12-13. Work through "Next, in order" in the handoff's E section, starting with the laptop runs and the presets (item 1). Edit only E's files, measure each step with `--rendercount` before and after, keep pictures that match, run `tools/test/run_all.sh` before every push to dev, and write each step with its figures into docs/perf/rendering.md.

## F map

Notes: `docs/perf/map.md` (the Zig function list, the rules, every measurement with its flags, the choices, and "Where this stopped"). On dev since 54aacdc, suite 96 of 96 at that stage.

Done:

- The library keeps its own copy of the map (cells, fences, heights) in the one `World` (`native/src/map.zig`) and is told of every write. Every question of `ParkMap` and `Terrain` (`ground_y`, `can_step`, sight, `region_of`, `raycast`, `access_cells` ...) is one call into it, with the old names and answers. `access_cells` is remembered, so the cache G's section asks for exists.
- The GDScript originals live only in `scripts/map_ref.gd` (`MapRef`), which `--nativetest` holds the library to, to the bit.
- A new island's rain erosion is in Zig (`native/src/erosion.zig`), bit for bit the old islands. `Terrain.generate` on 256 cells went from about 600 ms to 137.
- Routes are in the library (`native/src/route.zig`): an A* over the map's own cells for dinosaurs, stock, off-path staff and vehicles. The dinosaurs' engine graph is gone, so `rebuild_all` on the showcase went from 214 ms to 14 and a fence edit no longer relinks a graph. `ParkMap.dino_path(from_id, to_id)`, `vehicle_path`, `dino_steps(c)`. Guests' and staff paths stay the engine's AStar2D.
- The graphs that remain are rebuilt in steps (`await map.rebuild_staged(part)`), so loading has no long frame from them.

Second session (2026-12-13, 04:45 to 05:40 UTC), all on dev:

- D changed its two lines to `map.dino_path(a, b)`, and the `DinoRoutes` shim (`dino_graph`) is gone.
- The ground's mesh is in the library (`native/src/ground.zig`, `MapKernel` version 9 at the time, 11 since 2026-12-14): `Terrain._build_chunk` is one call that returns the five arrays, byte for byte what the GDScript made (`MapRef.ground_chunk`, compared chunk by chunk in `--nativetest`). 12.5 ms a chunk to 0.43; a load's "ground" stage 490 to about 50 ms (256 cells), 1,040 to 85 (384), 609 to 40 (showcase). `ParkMap._cell_surface` and `bend_code` are the library's answers too (the bend cache is gone), and `built` = 2 marks a building that opens the ground (`Map.hole`).
- The vehicles' engine grid is gone: `Drive._solid` asks `map.is_drivable` (A agreed).

Next, in order:

1. For H: `route.find` (and `ground.build`, if it ever matters) inside jobs. Regions must be settled first (`Map.settle()`), on the main thread.
2. These map timings came from the development container. For the whole-game runs completed on 2026-12-13, see the hardware results in `rendering.md`.
3. Not recommended: the noise of `Terrain.generate` in Zig. It runs only on worker threads (the loading screen's, the title's island preview) and finishes well inside the textures stage, so a player never waits on it. Reasons in `map.md`, "Recommended, not done".

Not confirmed by Matt (listed under "Choices made here" in the notes): the library's own copy told of each write, no sight cache (every look is the true line), `MAP FAIL` failing a test, originals in a test-only file, the rebuild in steps, and routes as a grid A* (A approved it, Matt has not seen it). Routes are never longer than the engine's were but often pass through other cells, so seeded runs shifted.

Traps:

- A map rule is changed in two places, `native/src/map.zig` and `scripts/map_ref.gd`, never in `park_map.gd`. `--nativetest` and `--showcase --nativetest` then compare about 7 million answers and 3,000 routes a map.
- `MapKernel.VERSION` in `native/src/map_kernel.zig` and `Terrain.KERNEL` in `terrain.gd` change together (11 since 2026-12-14). Other scripts use `Terrain.KERNEL`, never a number.
- Code that writes `ParkMap`'s arrays directly (tests mostly) must call `map.touch()`, `map.bridge_rev += 1`, or `_tree_changed(c)`. A drift check every 32 ticks and at exit prints `MAP FAIL`, which fails the test.
- `Terrain.new()` and `generate()` run on a loading worker: no rendering-server or scene-tree calls in them (`--cells=128 --staged --loadtest`).
- Route costs are kept as two integers (straight steps and diagonal steps) so that ties break the same on every machine and thread. Do not turn them into floats.
- Not in the library: rocks, litter, which building stands on a cell, fence health, the tour route. Since 2026-12-13 the library mirrors hand-built gates, and since 2026-12-14 it also tracks open gates and checks bodies against fences. A kernel that needs one asks for it to be mirrored first.
- `built` is 0, 1, or 2 where a building opens the ground (`ParkMap._built_code`). Code that sets `bld[i]` itself sets `built[i]` with it, or the drift check prints `MAP FAIL`.
- Do not edit `scripts/` or `native/` while the suite runs in the same folder (run it on a copy). `--bench` runs do not quit: use `timeout`. After a pull that touched `native/src`, a run with `NO_BUILD=1` dies with `NATIVE FATAL`.

How to measure:

- One question or route: `timeout 120 godot --headless --path . -- --showcase --nativetest` prints `ns` lines for each question (script call and kernel) and route timings (near, across the land, no way, one fence edit). The same without `--showcase` uses a new island.
- The rebuild: `timeout 120 godot --headless --path . -- --showcase --bench` and `-- --reserve --cells=384 --bench` print graphs and regions in ms.
- A new island: `godot --headless --path . -- --terraintest` prints `generate` in ms by size, and the hashes.
- The frame: `--showcase --crowd=1000 --framecost=1500` and a full reserve at speed 4, only against a "before" copy of the repo run in turn, since cloud frame time drifts by the hour.

Starting prompt:

> You are workstream F (the map) of the performance pass in matt-azar/dinosaur-park (branch `dev`). Read `docs/perf/handoff.md` ("Start here" and "F map"), then `docs/perf/map.md` and section F of `docs/perf-overhaul-plan.md`, which lists the files you own (`scripts/world/park_map.gd`, `scripts/world/terrain.gd`, `scripts/map_ref.gd`, `scripts/native_test.gd`, `scripts/terrain_test.gd`, `native/src/map.zig`, `map_kernel.zig`, `route.zig`, `erosion.zig`, `ground.zig`, `height_field.zig`, `docs/perf/map.md`). Run the suite first, it must say 96 of 96. Then do the "Next" list of the F section in order (after the second session of 2026-12-13 it is mostly for when H threads the kernels: routes inside jobs). For every change: keep `MapRef` as the reference, extend `--nativetest` so it compares the new call with the old code, raise `MapKernel.VERSION` and `Terrain.KERNEL` together, keep `--terraintest`'s six island hashes unchanged, write the before and after figures with their flags in `docs/perf/map.md`, and push to `dev` only with the whole suite green and no `MAP FAIL`. Do not edit files of other workstreams beyond the one-line changes the plan allows. Tell Matt which choices were yours.

## G staff, vehicles and the rest (finished)

Notes: `docs/perf/tick-rest.md`. Staff on foot, vehicles, medics, the helicopter, security, research, events, marketing, the advisers, the balloon, the story and the clock step on the tick. `--resttest` and `tickrest` (30 against 144 fps) hold it.

Left, none of it urgent ("What is left" there): `Drive` in Zig on F's map (a vehicle a row, about 0.3 ms a frame during the pass) and staff drawing as rows. Instanced seating fixed the 87 ms bus hitch on 2026-12-13 (`--seattest`). Start a thread for these only if the staff or vehicles line stands out in the final measurement.

## H threads (finished, 2026-12-13 night)

Notes: `docs/perf/threads.md` (how jobs run, the rules for a body, the loop-by-loop review, the tests, the thread sanitizer recipe, the figures).

- `jobs.each` hands chunks to helpers on the engine's `WorkerThreadPool` (not Zig threads: a libc-less library cannot run glibc code on threads it starts). The caller takes chunks too and never waits for a helper to wake. Per-chunk lists (`jobs.Lists`) merged in row order. Web, `--threads=1` and `--deterministic` run in order on one thread.
- As jobs: guests' `needs`, `step` (each pass), `draw`; dinosaurs' `dinoNeeds`, `dinoMove`; goats' and pigs' `stockMove`. Left on one thread: `stockSense` (writes other rows: D's to split into a read pass and an apply pass if it ever matters, 0.13 ms), the index builds and the loops that hand arrays to the engine.
- One race fixed in D's file: `dinoShy` read other dinosaurs' live places inside `dinoMove`. It now reads `d_was`, their places as `dinoMove` began. Seeded runs shifted; `reservetest` (grass or leaves) and `dinotest` (the ambush part clears the pond's exhibit first) were made robust to it.
- Tests: `threadguests`, `threadreserve` (1 vs 8 threads, 2,000 ticks, `--rowsum`), `--nativetest`'s job probe. `tools/tsan/run.sh` runs the game under the thread sanitizer: no reports on the final code.
- Measured (4-core container): the library's loops were already about 1 ms a frame at 5,000 guests or on a full reserve, and four threads take 0.2 to 0.4 ms off that. The frames are 10 to 11 ms, and what is left is GDScript: guests' thinking (5.2 ms at 5,000), dinosaurs' posing (2.5) and decisions (2.6). Those moved into the library, as jobs, are what would make more cores pay.
