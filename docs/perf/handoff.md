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

Left: the two save lines in step 1 of A's list, and the park's first frames after the loading screen goes (100 to 170 ms headless), which shrink as C, D and E finish. See "What is left, and whose it is" there. No new thread is needed unless those frames remain after the others land.

## C guests

## D animals

## E drawing

## F map

## G staff, vehicles and the rest (finished)

Notes: `docs/perf/tick-rest.md`. Staff on foot, vehicles, medics, the helicopter, security, research, events, marketing, the advisers, the balloon, the story and the clock step on the tick. `--resttest` and `tickrest` (30 against 144 fps) hold it.

Left, none of it urgent ("What is left" there): `Drive` in Zig on F's map (a vehicle a row, about 0.3 ms a frame today), staff drawing as rows, the 87 ms hitch when a full bus's passengers are baked, a cache for `ParkMap.access_cells` (F's file). Start a thread for these only if the staff or vehicles line stands out in the final measurement.

## H threads (not started)

Wait until C's and D's loops are in rows (D's dinosaurs above all). The plan's section H and contract 4 are the brief. `jobs.each` in `native/src/jobs.zig` already runs every kernel loop in fixed chunks of `jobs.CHUNK` rows on one thread, and `--threads=N` and `Sim.core.set_threads` exist.

Starting prompt:

> You are workstream H of the performance pass in matt-azar/dinosaur-park (branch `dev`). Read `docs/perf/handoff.md`, then `docs/perf-overhaul-plan.md` (contract 4 "Threads" and section H), `docs/native.md`, `docs/perf/guests.md` and `docs/perf/animals.md`. Goal: the guest and animal row kernels run across cores. Build a job pool in `native/src/jobs.zig` (Zig threads, no libc beyond what macOS needs for threads) behind the existing `jobs.each`, so kernels do not change their calls. A chunk writes only its own rows. Anything a chunk reports goes in a per-chunk list, merged in row order afterward. Random numbers come from `rng.at(seed, id, tick, salt)`, never a shared generator. Review every loop in `guests.zig` and `animals.zig` against that rule and list the ones that break it for their owners to fix. `--deterministic` and `--threads=1` stay on one thread. Add a test to `tools/test/run_all.sh` that runs a guests scene and a reserve for 2,000 ticks with 1 and 8 threads and requires the same checksum, and run a debug build under the thread sanitizer. Measure the guests and animals `COST` lines at 1, 2, 4 and 8 threads on 5,000 guests and on a full reserve, and write the figures in a new `docs/perf/threads.md`. Keep the web build working on one thread. Push to `dev` only with the whole suite green.
