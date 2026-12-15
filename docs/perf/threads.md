# Threads over the row kernels (workstream H)

Workstream H of `docs/perf-overhaul-plan.md` (contract 4 "Threads", section H), 2026-12-13 night, Matt asleep, cloud only. The guests' and animals' row loops in the native library run across cores, and give the same rows on any number of threads.

In short: it works and is safe (same checksum at 1 and 8 threads over 2,000 ticks, no thread sanitizer reports), but it buys little today, because the loops it spreads are already cheap. At 5,000 guests the library's guest loops are about 0.85 ms a frame on one thread and about 0.65 on four. What is left of a big park's frame is GDScript: guests' thinking, dinosaurs' decisions and posing (see "What would pay" below).

## How it runs

`jobs.each(ctx, n, body)` (`native/src/jobs.zig`) is unchanged for the kernels: `body(ctx, chunk, from, to)` for every chunk of `jobs.CHUNK` (256) rows. Behind it:

- With `jobs.threads` 1 (`--threads=1`, `--deterministic`, the browser build), a job of one chunk, or a job asked for from inside a job, the chunks run in order on the calling thread, as before H.
- Otherwise the job goes in one slot (`Slot`): an atomic that holds the job's number and the next chunk to take. The calling thread and up to `threads - 1` helpers take chunks from it one at a time (a compare-and-swap that also checks the job number, so a helper that wakes late never takes a chunk of the next job). The caller returns once every chunk is done. It never waits for a helper to wake: if none comes, it does all the chunks itself.
- Helpers are tasks on the engine's own `WorkerThreadPool` (`worker_thread_pool_add_native_group_task` from the GDExtension interface, high priority). A helper that finds nothing to do keeps looking for `IDLE_SPINS` (20,000 spin hints, well under a millisecond) so that the next job of the same tick finds it awake, then ends. Its group is let go later (`Pool.reap`), on the main thread.
- What chunks report goes to a list of the chunk's own (`jobs.Lists(T)`, `of(chunk)`), merged afterward in chunk order, which is row order (`merge`). The lists sit a cache line apart (`align(64)`), as do the slot's fields: without that, two threads pushing to neighboring lists made four threads barely faster than two.
- `jobs.quiet()` (all helpers ended and their groups let go) runs before the world is reset (`world.reset`) and when the library is unloaded (`unregister` in `main.zig`): the engine complained at exit of groups still held. `jobs.halt()` (no engine calls) runs at `world.shutdown`.
- `Sim.threads` (default: cores minus 2, at least 1; 1 on the web) is handed to the library by `set_threads`. `MOST` caps a job at 64 threads.

Why the engine's pool and not Zig threads (the plan said Zig threads): a thread started with `std.Thread` in a library built without libc sets up its thread-local block from the executable's start code, which a shared library never runs, and glibc's own code (the engine's allocator among it) cannot run on such a thread. Linking libc into the library just for threads would change how it is built on every platform. The engine's threads are the platform's own and already started, so the library starts no threads. The web build compiles the pool out (`can_thread`).

Counters for tests and measuring: `job_counts()` on the core gives chunks run by the caller, chunks run by helpers and helper wakes. `job_probe(n, reps, threads)` times a made-up job of `n` rows.

## Rules for a body

These keep the result the same on any number of threads (also at the head of `jobs.zig`):

1. A chunk writes only its own rows, or its own slice of an output.
2. It reads another row only if no chunk of the same job writes that row: another kind's rows, rows an earlier job wrote, the spatial index (`Animals.K`, built as the tick begins), or a copy the caller made before the job. Never a row another chunk of the same job may be moving.
3. Anything shared (a kill, two rows meeting, an answer for the script) goes to the chunk's own list, merged afterward, or to a slot a row read in row order afterward.
4. Random numbers come from `rng.at(seed, id, tick, salt)` (`world.random`), never a shared generator.
5. Nothing of the engine's is touched but its allocator (`gd.allocator`, safe on any thread). No engine calls, no Godot objects.
6. A body never calls `each` (it would run in order on that thread, which is safe but not parallel).

## Which loops run as jobs

Reviewed loop by loop, 2026-12-13.

Guests (`native/src/guests.zig`, workstream C):

| Loop | As a job | Notes |
|---|---|---|
| `needs` | yes | Row-local. |
| `step` (solo, then by vehicle, then followers) | yes, each pass a job | Followers read their leader's row, which the follower pass does not write (leaders step in the earlier pass). Edge case, not seen: a reused guest id could make a follower's leader itself a follower, which would read a row the same pass writes. C's `Party` rules should rule that out; if a race report ever names `followStep`, look there. |
| `draw` | yes | Row-local, writes its own slice of the draw buffer. |
| `index`, answers to the script, `render` | no | Build shared structures or hand arrays to the engine. Cheap (0.03 and 0.2 ms at 5,000). |

Animals (`native/src/animals.zig`, workstream D):

| Loop | As a job | Notes |
|---|---|---|
| `dinoNeeds` | yes | Row-local. Events to per-chunk lists, merged into `d_events`. |
| `dinoMove` (`walkOne`) | yes | Was a race: `dinoShy` (giving ground to the dinosaurs it is about to walk into) read the other dinosaurs' live `x`, `z` while their chunks moved them. Now `dinoMove` copies every dinosaur's place into `d_was` before the job, and `dinoShy` reads that inside it. Outside `dinoMove` (a test stepping one by hand, the script's `dino_shy`) it still reads where they stand. The thread sanitizer found the old read (`dinoShy` against `walkStep`). |
| `stockMove` | yes | Row-local apart from its answers (`plans`), now per-chunk lists. |
| `stockSense` | **no, on one thread** | Not row-local: a goat that sees a hunter writes other goats' rows (state, scare timer, hops, threat, anchor), pushes to shared lists (`hunt`, `recs`), counts `steps` and fills the region cache lazily. Making it a job means splitting it into a read pass (what each row sees, written to its own row) and an apply pass. D's call; it costs 0.13 ms on a full reserve. |
| `buildIndex`, `dinoDue`, `dinoDraw`, `stockRender` | no | Build the index or hand arrays to the engine. Together about 0.15 ms on a full reserve. |

`dino move` stays at about 0.15 ms whatever the threads: most of it is the binding reading and writing engine nodes around the loop (`dinoPull`, `dinoPush` in `animal_kernel.zig`), which is main-thread work.

The race fix shifted seeded runs (a dinosaur now steers round where the others stood as the walking began, not where those earlier in row order had just moved). Two tests depended on exact places and were made robust, not loosened: `reservetest`'s grazing check takes grass or leaves (an Edmontosaurus browses a quarter of its meals, by `Animals.rng`, so which one it took moved with the seed), and `dinotest`'s ambush part first clears the pond's exhibit of what the earlier parts left there (an Allosaurus stood in the Deinosuchus's way to the water).

## Tests

- `threadguests`: `SAME 60:--threads=1 60:--threads=8 --showcase --crowd=1500 --ticks=2000 --rowsum`. `threadreserve`: the same with `--reserve --stock --stockx=4 --livestock=65 --speed=4`. Both must print the same checksum line. `SAME` in `run_all.sh` now takes `FPS:--flag` tokens: the flag goes with that run only. A checksum that differs only while other tests are running, and matches when this one runs alone, is not always a row race: GDScript that salts a simulated choice with `Object.get_instance_id()` changes when the engine's worker pool allocates while the main thread creates guests. Seat blocks, how long a guest stays indoors, and which way a dinosaur circles a campfire use a saved number instead (`Visitor._n`, a dinosaur's `number`).
- Instance ids kept on purpose (grok-10, 2026-12-15): identity keys and cache fingerprints (`Seating.key`, `Vehicle._show_aboard`'s staff key, `places`, thoughts, eye slots, `InteriorGuests._bodies`), `Drive`'s deadlock yield (the creation order of two vehicles), `BusLines.Line.id` (the depot's id, so a plan names its line across a rebuild in one session; not in a row) and `Speech.staff_lines` (not in the checksum). A hazard left: `seed_guests` places `--crowd` parties with the global `randi()`; give it a stream of its own if the global call count ever moves between thread counts. After the fix `threadguests` had no disagreement in 5 pairs under load and `threadreserve` none in 4 (the `TICKS` lines: `git show ff1ee9e:docs/handoffs/determinism-leaks.md`).
- `--rowsum` (`scripts/thread_test.gd`, loaded only for the test, one line in `main._checksum`): the checksum is every guest row's fields, then every live dinosaur and goat or pig row (`rows_sum` on the core), the counts and the money. It is stricter than the park checksum: a race shows up within a few hundred ticks (a planted one did, differently on each run).
- `--nativetest`: jobs on 2, 4 and 8 threads write what one thread does (`job_probe` at 300, 5,000 and 100,000 rows), helpers really ran chunks (`job_counts`), and `JOBS` lines time the probe at 1, 2 and 4 threads. The core's self test checks the per-chunk lists merge in row order.
- Thread sanitizer: `tools/tsan/run.sh NAME [flags]` builds a debug library with `-fsanitize-thread` into a copy of the project and runs it there (how and why at the head of the script). Run 2026-12-13 on the final code: `--nativetest`, a full reserve 400 ticks at 4 threads and the showcase with 1,500 guests 300 ticks at 4 threads, no reports. The racy `dinoShy` gave four reports, so the setup does see races.

## Measured

Cloud container, 4 cores (Xeon), headless, `--fixed-fps 60`, `--framecost=1500`, ms a frame (mean). One thread is the code before H (the chunks in order). 8 threads not measured: the container has 4 cores.

5,000 guests, `--showcase --crowd=5000`:

| Threads | Frame | `guests` line | guest draw | guest step | guest needs | guest index | guest render |
|---|---|---|---|---|---|---|---|
| 1 | 11.41 | 8.09 | 0.41 | 0.19 | 0.02 | 0.03 | 0.21 |
| 2 | 11.21 | 8.01 | 0.34 | 0.12 | 0.03 | 0.04 | 0.26 |
| 4 | 10.83 | 7.82 | 0.27 | 0.07 | 0.03 | 0.04 | 0.26 |

Of the `guests` line, settling (`_think`, GDScript) is 5.15 ms at every thread count and drawing 1.9 to 2.1.

Full reserve, `--reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4` (376 dinosaurs, 1,040 goats and pigs):

| Threads | Frame | `animals` line | stock move | stock sense | dino move | dino needs | index |
|---|---|---|---|---|---|---|---|
| 1 | 9.25 | 6.54 | 0.23 | 0.13 | 0.15 | 0.01 | 0.10 |
| 2 | 9.29 | 6.58 | 0.19 | 0.13 | 0.16 | 0.03 | 0.11 |
| 4 | 9.13 | 6.48 | 0.15 | 0.13 | 0.15 | 0.03 | 0.11 |

Of the `animals` line, `animals tick` (dinosaurs' decisions, `_live`) is 2.6 ms, `animals draw` (posing the models, `dino_model.gd`; headless has no camera, so every dinosaur is posed) 2.5 and `livestock tick` 1.3.

The probe (`JOBS` in `--nativetest`, idle machine): 600 rows 7.2 / 5.8 / 5.1 µs at 1 / 2 / 4 threads, 5,000 rows 58.6 / 36.5 / 24.7, 50,000 rows 571 / 334 / 209. A job costs the caller about 2 µs to hand out, so loops of a few hundred cheap rows (`dinoNeeds`) gain nothing and lose a few microseconds. With the machine loaded (the test suite runs four games on four cores) helpers get no CPU and a helper that took a chunk and was then put to sleep holds the caller up: the probe was 2 to 5 times slower there. In the game `Sim.threads` leaves two cores free for that reason.

## What would pay

The library's loops are now about 1 ms of a 10 to 11 ms frame in either scene. Threads cannot make the rest faster while it is GDScript on the main thread. In order of what they would save:

1. Guests' thinking (`settle`, 5.2 ms at 5,000): C's "What is left" in `guests.md`. In the library it would be a job like the others.
2. Dinosaurs' posing (`animals draw`, 2.5 ms on a full reserve): the pose math of `dino_model.gd` per bone in the library, in a job, handing the engine one bone buffer. Only dinosaurs near the camera are posed in the game, so measure with a camera first.
3. Dinosaurs' decisions (`animals tick`, 2.6 ms): D's plan of moving `_live` states into the library a state at a time.
4. `stockSense` as a read pass and an apply pass (0.13 ms, small).

Each of those, once in the library, should follow the rules above from the start, and `threadguests` / `threadreserve` will catch a slip.

## Choices made without Matt (2026-12-13)

- The engine's worker pool instead of Zig threads (the plan's wording), for the reason above.
- `dinoShy` inside `dinoMove` reads where the dinosaurs stood as the walking began. Seeded runs shifted (Matt accepted seed shifts for the pass); `reservetest` and `dinotest` were made robust to it.
- `stockSense` left on one thread, listed for D.
- `IDLE_SPINS` 20,000, `CHUNK` unchanged at 256 (a smaller chunk for heavy loops gained nothing measurable).
