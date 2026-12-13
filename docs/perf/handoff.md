# Performance pass: handoff (2026-12-13)

The pass of 2026-12-12 stopped part way when Matt neared his usage limit. This file tells the next agent in each thread how to carry on. Each workstream's thread wrote its own section. Where a section and the workstream's notes file differ, the notes file and the code are right.

## Start here (every thread)

1. `git checkout dev && git pull`, then `tools/setup.sh` (Godot, the pinned Zig, the native library, the import). After any later pull: `native/build.sh` if `native/src` changed, and `godot --headless --path . --import` if scripts were added. Without the import new `class_name` scripts give parse errors and a run can hang.
2. Read `CLAUDE.md`, then `docs/perf-overhaul-plan.md`: "Contracts" (the tick, rows, the world, threads, measuring), "Where the pass stopped" (the state of every workstream) and your workstream's section, which lists the files you own. Then your file in `docs/perf/`.
3. `tools/test/run_all.sh` must say every test passed before you change anything (96 of 96 on dev 71469e4). `-k PATTERN` runs a part, `NO_BUILD=1` skips the library build.

Rules that bind every thread:

- One branch, `dev`. Pull before starting, commit and push finished work without asking, rebase right before each push. No other branches, no pull requests.
- Stay in the files your workstream owns. For a change in another's file, ask its thread or the integrator (A). Shared files (`main.gd`, `project.godot`, `run_all.sh`, `CLAUDE.md`, the plan) are A's, apart from one-line additions the plan allows.
- Simulated code steps in `sim_tick(dt)` of a system registered with `Sim.register(slot, self)` and draws in `draw_frame(delta, alpha)`. Nothing per frame changes simulated state. The one exception is settling (`sim_settle(share)`, plan contract 1), with its rules.
- `docs/perf/tick-rest.md`, "Rules for every thread": `Eased` for nodes drawn between ticks, a random generator of your own seeded from the run (never the global `randf()` in simulated code), nothing keyed on `get_instance_id()`, tests call `sim_tick` after `Sim.unregister`.
- The native library is required and has no GDScript fallback. A class's `VERSION` in Zig and the number at its `Native.make` call change together.
- A guest is not a node (`docs/perf/guests.md`). For "who is near" among animals ask `Animals.K` (`docs/perf/animals.md`). Code that writes `ParkMap`'s arrays directly tells the library (`docs/perf/map.md`, `MAP FAIL`).
- Nobody starts loading threads beside the loading screen's own (`docs/perf/render-thread.md`).
- Measure with `--framecost=N` (`COST` lines by system) before and after, and write the figures in your notes file. Cloud frame times are noisy by about 2 ms, so compare the per-system lines. In a cloud thread use `--showcase`, not `--load=showcase`.
- New tests count ticks (`--ticks=N`). A fully converted scene must give the same checksum at two frame rates with `--unlocked` (`SAME 30 144 ...` in `run_all.sh`). Seeded runs shift when startup objects change. Matt accepted that: compare balance by outcome.
- Targets (Matt): at least 30 fps everywhere, Low on the old laptop `mjapc` included. 60 fps is the goal on the mid-range machine `omarchy`, mainly in first person. The browser build never constrains the desktop game.
- American spelling everywhere. New notes go in `docs/`, not `CLAUDE.md`.

## A foundation and integration

Done: the tick (`scripts/sim.gd`), per-system timers, `--ticks` / `--deterministic` / `--unlocked`, the native core (`world.zig`, `jobs.zig`, `rng.zig`, `rows.zig`), the required library, settling, and the survival kit and missions on the tick. Notes: the plan's contracts and `docs/native.md`.

Next, in order:

1. Check that what A asked of others landed: `Sim.settle()` and `Eased.restore()` at the start of `SaveSystem.collect()` (B's file), `park_sim.gd` on `sim_settle` with a `tickguests` test (C). If a thread is gone, make the change yourself and run the suite.
2. Keep the plan's "What is on the tick" and "Where the pass stopped" tables true as threads push. Answer requests for new slots in `Sim.ORDER` and for changes to contracts.
3. Two calls of A's that Matt has not confirmed: dinosaurs' routes as a grid A* in the library (F, conditions in the plan under F), and tracks' prints by game time. Ask him once when he is back.
4. When C and D are done, start H (below), then the whole-game measurement: `./play --benchmark=all` on `omarchy` and on `mjapc`, and fill the empty mid-range row of the plan's Baseline. Tune presets to the targets with E.
5. Last: convert what is left per frame only if it shows in `COST` lines (`titan.gd` and `fishery.gd` go with D, `interior_guests.gd` with C). The player's own timers stay per frame on purpose.

## B loading (finished)

Notes: `docs/perf/render-thread.md`. A separate render thread is not possible with this renderer in Godot 4.7, and that is settled. Textures, files and a new island load on worker threads behind the loading screen, and the autosave is written by a worker. Tests: `--loadtime`, `--loadtest`, `--loadclose`, `--nothreads`.

Done since: `SaveSystem.collect()` begins with `Sim.settle()` and `Eased.restore()` (step 1 of A's list), and the showcase gives the same `TICKS` line after a staged load as after a load in one go. While the loading screen is up no frame is over 100 ms headless in the cloud, and one stray frame a load is left on screen under software rendering.

Left: the park's first frames after the loading screen goes (100 to 170 ms headless), which shrink as C, D and E finish, and a measurement on Matt's machines (`./play --showcase --loadtime`, and `--nothreads` for the "before"). See "What is left, and whose it is" there. No new thread is needed unless those frames remain after the others land.

## C guests

## D animals

## E drawing

Notes: `docs/perf/rendering.md` (every step with its figures, and "Left to do", which is the list below in more words). Files E owns are in the plan's section E, plus `scripts/world/building_draw.gd`, `scripts/world/person_batch.gd`, `scripts/util/mesh_lod.gd`, `scripts/util/layer_stack.gd`, `scripts/render_count.gd` and `native/src/draw_kernel.zig`.

Done and on dev (8cb1597 and before): the count by kind (`--rendercount`), buildings and fences by distance, the Model detail setting, staff on foot in one MultiMesh, adviser faces as pictures, grass built within a time budget, far buildings merged into one mesh a 128 m block. Showcase, Medium, 350 guests, overview: 568 draw calls and 1.29M triangles at the start, 354 and 0.91M now. The plan's acceptance (under 600 and 1M) is met. On `mjapc` after the first two steps: Low 42 fps, Medium 31, High 24, Ultra 15.

Next, in order:

1. **The trial on `mjapc` that did not finish.** The engine draws every opaque surface twice (a depth pass outside the draw-call counts) and filters model textures anisotropically. Run `./play --benchmark=0` and `--benchmark=1` in four variants, twice, in the order A B C D A B C D: A as is, B `rendering/driver/depth_prepass/enable=false`, C `rendering/textures/default_filters/anisotropic_filtering_level=0`, D both. A variant is an untracked `override.cfg` in the project root holding a `[rendering]` section with those lines. First look for an `override.cfg` the stopped session may have left on the laptop and delete it. Then A and B at Medium, High and Ultra on `omarchy`. If the depth pass loses on both machines, ask A to turn it off in `project.godot` and set the filtering by preset in `settings.gd`.
2. The block merge on real hardware: benchmark before (96e8820) and after, the time `BuildingDraw._part` takes while loading (0.4 s for 35 models in software rendering, mostly reading textures back), a look at far buildings at 30 m on Low (256-pixel layers).
3. The viewing platform, tower, dome and dome entrance are not merged (25 of 164 buildings on the showcase): find the material of their plain parts in `RideModels.deck`.
4. Near trees by chunk the same way (62 to 126 draw calls on Medium, about one a tree, and again in the shadow and depth passes): one mesh a chunk with the eight tree textures in one `LayerStack` (it holds RGB today: trees need alpha).
5. Mipmaps on the 75 model textures imported without them (`assets/environment/*.import`).
6. Presets retuned to the targets, `./play --benchmark=all` on both machines, the final table in `rendering.md`.

How to measure: `--rendercount --rcquick --nohud` under `xvfb-run` gives true draw calls and triangles in the cloud (the command is at the top of `rendering.md`), `--rcshots=DIR` the pictures, `--rctime` milliseconds by kind on a real card only. Frame rates come only from `./play --benchmark` on Matt's machines, reached by Remote Control.

Traps:

- `--preset=N` and `--benchmark` save settings as the player's own. On Matt's machines always run with a folder of its own: `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME` set to a temporary folder.
- Never run two renders at once in the cloud, nor one beside `run_all.sh`. Do not edit scripts while the suite runs.
- A flag like `--frames=N` without `--screenshot` does not quit the game.
- Packed arrays are shared on assignment in GDScript: `.duplicate()` before writing into a copy.
- A MultiMesh needs a box of its own or it is never culled. The importer's models have one distant level only.
- A running Remote Control session cannot be sent a message. To give it a new task, stop it and start one with new instructions.
- Figures marked "ours" in `rendering.md` (the Model detail ranges, grass budgets, layer sizes) are not Matt's: say so when they come up.

Prompt for the next thread:

> Read docs/perf/handoff.md ("Start here" and "E drawing"), docs/perf/rendering.md and the plan's section E. You are workstream E (drawing) of the performance pass, picking up where it stopped on 2026-12-13. Work through "Next, in order" in the handoff's E section, starting with the depth pass and filtering trial on mjapc and omarchy. Edit only E's files, measure each step with `--rendercount` before and after, keep pictures that match, run `tools/test/run_all.sh` before every push to dev, and write each step with its figures into docs/perf/rendering.md.

## F map

## G staff, vehicles and the rest (finished)

Notes: `docs/perf/tick-rest.md`. Staff on foot, vehicles, medics, the helicopter, security, research, events, marketing, the advisers, the balloon, the story and the clock step on the tick. `--resttest` and `tickrest` (30 against 144 fps) hold it.

Left, none of it urgent ("What is left" there): `Drive` in Zig on F's map (a vehicle a row, about 0.3 ms a frame today), staff drawing as rows, the 87 ms hitch when a full bus's passengers are baked, a cache for `ParkMap.access_cells` (F's file). Start a thread for these only if the staff or vehicles line stands out in the final measurement.

## H threads (not started)

Wait until C's and D's loops are in rows (D's dinosaurs above all). The plan's section H and contract 4 are the brief. `jobs.each` in `native/src/jobs.zig` already runs every kernel loop in fixed chunks of `jobs.CHUNK` rows on one thread, and `--threads=N` and `Sim.core.set_threads` exist.

Starting prompt:

> You are workstream H of the performance pass in matt-azar/dinosaur-park (branch `dev`). Read `docs/perf/handoff.md`, then `docs/perf-overhaul-plan.md` (contract 4 "Threads" and section H), `docs/native.md`, `docs/perf/guests.md` and `docs/perf/animals.md`. Goal: the guest and animal row kernels run across cores. Build a job pool in `native/src/jobs.zig` (Zig threads, no libc beyond what macOS needs for threads) behind the existing `jobs.each`, so kernels do not change their calls. A chunk writes only its own rows. Anything a chunk reports goes in a per-chunk list, merged in row order afterward. Random numbers come from `rng.at(seed, id, tick, salt)`, never a shared generator. Review every loop in `guests.zig` and `animals.zig` against that rule and list the ones that break it for their owners to fix. `--deterministic` and `--threads=1` stay on one thread. Add a test to `tools/test/run_all.sh` that runs a guests scene and a reserve for 2,000 ticks with 1 and 8 threads and requires the same checksum, and run a debug build under the thread sanitizer. Measure the guests and animals `COST` lines at 1, 2, 4 and 8 threads on 5,000 guests and on a full reserve, and write the figures in a new `docs/perf/threads.md`. Keep the web build working on one thread. Push to `dev` only with the whole suite green.
