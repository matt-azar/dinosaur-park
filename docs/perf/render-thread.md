# Render thread and loading off the main thread

Workstream B of the performance pass (`docs/perf-overhaul-plan.md`), 2026-12-12. Two questions: does the engine's separate render thread work with this game, and can a park start and a save load without the window standing still. The code is in `scripts/ui/loading_screen.gd` (`Loading`) and `scripts/save_system.gd`. Every figure here is from the cloud container (4 processors, no GPU: headless, or on screen under xvfb with the renderer in software, as each figure says; Godot 4.7 stable), which is about 1.6 times as fast as the old laptop at game logic. None of it has been measured on Matt's machines yet.

## The separate render thread: no

`rendering/driver/threads/thread_model` stays at Safe (the default). `[rendering]` in `project.godot` is unchanged.

- **What it is.** With Separate (`--render-thread separate` on the command line, the same thing as the project setting) the engine prepares and submits a frame's drawing on a thread of its own while the game's logic runs the next frame.
- **It crashes.** The engine itself prints at startup that the mode "is experimental" and "can lead to project crashes or instability". It does. On screen (xvfb, `--rendering-driver opengl3`) with `--render-thread separate`: `--demo` crashed 2 runs of 2 at the first frame that shows the HUD, `--title` 1 of 1 (`FATAL: Index p_index = 0 is out of bounds (size() = 0)` in `cowdata.h`, then the crash handler). `--demo --frames=20 --nohud --screenshot=...` ran and saved its picture, so the 3D side alone works.
- **Why.** Narrowed with a project of one node: a plain `Label` crashes 3 runs of 6, a `Button` with text now and then, `ColorRect`, `Panel`, a `StyleBox`, polygons and `draw_string` never, and Safe never. The text server draws glyphs into an atlas image and hands that same image to the texture update. With a separate render thread the upload runs later, on the other thread, while the main thread goes on writing glyphs into the image (`TextServerAdvanced::_font_draw_glyph` in the engine's source at the 4.7 commit). It is a race inside the engine. Nothing in the project can avoid it short of drawing no text.
- **The suite** was not run with the setting on: headless there is no renderer for a second thread to drive, and on screen it dies at the HUD.
- **What it would have gained.** A frame would cost about the larger of logic and drawing instead of their sum. On the old laptop at Medium a frame is 35.8 ms: GPU 20.8, drawing on the CPU 6.1, game logic about 10 (`docs/concepts/performance.md`, "Measured on the laptop"). So at best the 6 ms of drawing preparation would overlap the 10 ms of logic: 35.8 ms to about 30, 28 fps to about 33, if the GPU were not the limit, which there it is.
- **Where that gain comes from instead.** Phase 2 of the plan (workstream H) runs the simulation's rows on worker threads, which shortens the logic part itself and does not need this setting. Look at the render thread again when the engine drops the "experimental" warning, with the one-node test above: a `Label`, on screen, `--render-thread separate`, six runs.

## Loading: what runs where

A park is still built by `main._ready` in the stages of `Loading.STAGES`, a frame drawn between stages. New on 2026-12-12: while the loading screen is up, other threads do the work that used to make single long frames. Only staged loads (on screen, or `--staged`) start them. A load in one go (headless, tests, `--screenshot`) starts none and runs exactly as before. A build without threads (the browser's) starts none either.

| Work | Before | Now |
|---|---|---|
| The six texture painters (`Tex.ground`, `surface`, `foliage`, `scales`, `water_normal`, `clouds`) | main thread, frames of 300 to 350 ms on screen | one thread, one painter after another (they share `Tex._cache`, so never two at once) |
| Tree meshes, the forest atlases, the crowd's people, livestock (stage "systems") | `load()` on the main thread, one frame of 610 to 660 ms | read ahead by the reader threads |
| A saved park's building models, vehicles and dinosaur models (stage "park") | `load()` as each is first met, a dozen frames of 110 to 390 ms | read ahead: the list comes from the save (`SaveSystem.wanted`) |
| The owner's model (stage "office") | `load()`, part of a frame of 210 to 260 ms | read ahead |
| A new island (`Terrain.generate` with erosion) | main thread, one frame of 0.6 to 0.8 s on 256 cells | a `WorkerThreadPool` task, on a `Terrain` of its own, begun the moment the load starts when the park is a plain new one. `main` calls `await Loading.island(terrain, cells, seed)` in place of `terrain.generate`, which hands the heights over with `terrain.load_heights` |

### The rule

**The main thread runs no game code while a painter or a reader is at work.** They start at the first `Loading.frame()` of the load, and `Loading._work_run` stays there, turning frames with the screen moving, until they are done. Only then does `main._ready` go on, and it finds the textures painted and every listed file in the engine's resource cache, so its own `load()` of the same path returns at once. The island's task is the one exception: it touches nothing but its own `Terrain`, so it runs on beside the stages until `Loading.island` asks for it.

Why so strict (all of it read in the engine's source at the 4.7 commit, and each seen happen):

- **A reader needs the main thread to keep turning frames.** In this renderer only the main thread makes GPU resources. A file read on another thread queues its rendering calls and stops at each one that returns a value until the main thread empties the queue. A mesh with a shader material stops once more at its end, until the main thread's deferred calls have run, which is once a frame. `Loading._wait_frame` is a frame, `RenderingServer.force_sync()` and a rest of 1.5 ms.
- **The main thread must never ask for a file a reader is in the middle of**, or for a shader or texture that file brings with it (`environment_art.gdshader` comes with 99 of the models). The engine then has the main thread wait for the reader without emptying that queue, each waits for the other, and the loading screen never ends. The list of what to read is a guess at what the park will ask for, so the one sure way is that the main thread asks for nothing until every reader is done. An earlier version of this code held each stage only for the files that stage needed, with the readers running beside the stages. It worked in every run, and would have hung the first time anyone moved a `load()` to an earlier stage.
- **The painters write `Tex._cache`**, which the main thread reads.
- **Nothing is lost by it.** A reader that has finished a mesh waits for the main thread's next frame anyway, so reading beside a stage that takes 200 ms in one step did not move.

Other things that are the way they are for a reason:

- **Painters and readers are `Thread` objects, not `WorkerThreadPool` tasks.** The engine's loader takes the id of the pool task a `load()` runs in for its own bookkeeping. It can use that id up, so that the pool answers "Invalid Task ID" when the game waits for its own task (seen: an endless stream of that error when the game was closed in the middle of a load). It can make one reader wait for the whole of another. And it leaves a load token behind for every file read, reported as "ObjectDB instances leaked" when the game closes. A plain thread calling `ResourceLoader.load()` is the loader's long-standing path and has none of that. `ResourceLoader.load_threaded_request` was not used either: the engine runs those as low-priority pool tasks, which get three tenths of the pool, one thread on four processors.
- **How many.** On screen: one painter and a reader for each processor but two (the main thread's and the island's), six at most. Headless (the tests): one thread that paints and then reads. The headless renderer's storages are not made for two threads creating textures, shaders or meshes at once (the real renderer's are), and with three readers a headless run now and then printed "Attempting to use an uninitialized RID".
- **Closing the window in the middle of a load.** A game that quits under a reader can hang on its way out, because the reader waits for a frame that never comes. So while the workers run the window's close button does not quit at once (`auto_accept_quit` off): the workers are told to stop, which they do at their next file, and then the game quits (`--loadclose` tests it). If the game is ended some other way at that moment (`--quit-after`), `Loading._work_end` keeps the rendering queue moving for up to a second and then leaves a reader that is still waiting to the engine, which lets it go as it shuts down.
- **What to read** (`Loading._wanted`). Always: `ParkVisuals.TREE_KEYS`, `forest_views.png`, `forest_normals.jpg`, `PARK_PARTS` (fence and path parts), `bollard.res`, the livestock and the vulture, everything in `assets/people/`, the owner's model. For a save: every `assets/environment/*.res` named after a building type in the save or after one plus a suffix (`restaurant_tiki.res`), the extras in `ALSO` (models a building brings that are not named after it: its vehicle, the Welcome Center), and each species' `assets/models/<model>.glb`. A model missing from the list is loaded by the park as before, in a longer frame, and `--loadtime` names it (`LOADWORK ... not read ahead: ...`). **A new building whose model is not named after its type gets a line in `ALSO`.**
- **`Loading.Work`** is all the threads share: the list of paths, the resources read (kept alive until the screen has faded, by when the park holds them), the island's heights, and how many threads are still at work. They touch only this object, never a node.
- **The tick.** The screen holds the simulation with `Sim.hold("loading")` from the moment it covers the window until `Loading.done`.
- **The same park.** The island a worker raises is the island `Terrain.generate` makes on the main thread, to the bit (`--loadtest` compares them). Nothing else the workers do changes what is built, only when the files are read.

## Measurements

Cloud container (4 processors), **on screen** under xvfb at 1280 x 720 with the real renderer in software, two runs each. On screen is what counts: headless uses one worker thread (above). "Slow frames" are frames over 100 ms while the loading screen is up (`LOADFRAMES`, without the park's own first three frames, which software rendering makes 0.4 to 1.8 s whatever is done here). "Before" is the same build with `--nothreads`.

| Scene and flags | | Total | Slow frames | The longest of them |
|---|---|---|---|---|
| New park, 256 cells: `--cells=256 --loadtime --simtest=6` | before | 3.16 to 3.24 s | 10 | island 606 to 617 ms, systems 608 to 633 |
| | now | 2.20 to 2.66 s | 7 | ground 283 to 297 |
| Showcase park: `--showcase --loadtime --simtest=6` | before | 5.96 to 6.08 s | 25 to 27 | systems 611 to 658 |
| | now | 4.81 to 5.21 s | 17 or 18 | fences 284 to 334 |

The showcase now: `LOADWORK textures 328 ms, island 0 ms, 130 files read in 2218 ms by 2 threads; stages waited 1126 ms; not read ahead: none`. The 2.2 s of reading is thread time that used to be the main thread's, in long frames. On a machine with more processors there are more readers (six on eight threads) and the wait is shorter.

Headless (`--staged`, one worker thread, so the wait is longer): a new 256-cell park 2.3 s with 2 slow frames (survey 224 ms, office 113), the showcase 5.2 s with 8 (survey 190, park 204, six fence chunks of 103 to 137). Before any of this, headless: 2.85 to 3.3 s with 5 slow frames (island 694 to 807 ms) and 5.0 to 5.5 s with 15 (systems 547).

**After the frame breaks inside `main._restore` and round the menu, and the cap on the gap between frames** (2026-12-13, on the dev of that night with the fence, guest and map work of workstreams E, C and F in it; two runs each):

| Scene and flags | Total | Slow frames while the screen is up |
|---|---|---|
| Showcase, on screen: `--showcase --loadtime --simtest=6` | 4.14 to 4.58 s | 3 or 4: survey 224 to 332 ms, office 140 to 142, and one of gates 139, park 109, ground 101 |
| New park, 256 cells, on screen: `--cells=256 --loadtime --simtest=6` | 2.88 to 3.14 s | 2: survey 167 to 176, office 100 to 119 |
| Showcase, headless: `--showcase --staged --loadtime --simtest=60` | 4.46 to 4.64 s | 1: survey 244 to 278 (then two first frames of 128 to 181) |
| New park, 256 cells, headless: `--cells=256 --staged --loadtime --simtest=60` | | 1: survey 202 |

Two things made the difference. The breaks cut the "park" and "office" frames. And the screen used to let a slice of work grow to six times what a frame took to draw (up to 400 ms), so that drawing never cost more than a seventh of a load: under software rendering, where a frame of the screen takes 25 to 30 ms, that made slices of 150 to 200 ms, which is what most of the 15 to 18 slow frames on screen were. Frames now come no further apart than `GAP_MS` (75 ms, drawing included, so with a step that overruns they stay under 100). The price is more frames: 0.4 s on the new park in software rendering, and close to nothing where a frame of the screen draws in a few milliseconds (the 3D view is off while it is up).

**On dev 664cdc2** (2026-12-13 00:30 UTC), with the map's graphs rebuilt in steps (workstream F) and the menu's Controls tab made when first shown (4d764cb), two runs each with the same flags:

| Scene | Total | Slow frames while the screen is up |
|---|---|---|
| Showcase, on screen | 4.11 to 4.38 s | 1 or 2, a different stage each run: ground 101 ms, park 100, gates 166 |
| New park, 256 cells, on screen | 2.79 to 3.17 s | 1: ground 186 in one run, textures 168 in the other |
| Showcase, headless | 3.73 to 4.67 s | none (then first frames of 100 to 169 ms) |
| New park, 256 cells, headless | 2.29 s | none (first frame 71 ms) |

Headless the bar is met while the screen is up. On screen what is left is one stray frame a run, never the same stage twice, with two reader threads and the software renderer sharing four processors.

None of this has been measured on Matt's machines. `--loadtime` on a real GPU is the figure that counts, and `--nothreads` gives the "before" on the same machine.

## What is left, and whose it is

The acceptance in the plan is no frame over 100 ms while a park starts. While the loading screen is up it is met headless in the cloud, and on screen one stray frame a run is left (above). What is not met is the park's own first frames, once the screen has gone. How each long frame went:

| Frame | Was | Now | By |
|---|---|---|---|
| "survey" | 165 to 330 ms: `map.load_dict` and `map.rebuild_all()` in one step | steps of 14 ms at most (`map.rebuild_staged`) | F, dev 664cdc2 |
| "fences" | six to eight frames of 105 to 330 ms on the showcase | none over 100 | E drew the chunks lighter (2026-12-12), and the gap cap |
| "park" on a save | one to three frames of 130 to 290 ms | none headless, a stray 100 on screen | B with A's go-ahead: `main._restore` lets a frame through before and after `map.ensure_regions()` (65 ms) and between dinosaurs (168 ms for the showcase's), as it did between buildings |
| "office" | 110 to 142 ms: the HUD (31 ms) and the menu (114 ms) in one step | under 100 | B: a frame between them and one after (`Loading.part(fraction, true)`). The menu's Controls tab (55 ms of it) is made when first shown, dev 4d764cb |
| "ground" | three to five frames of 150 to 300 ms on screen | a stray 100 to 186 on screen | the gap cap: it was the old slice rule, not the renderer. `terrain._build_chunk` is in the library since 2026-12-13 (F: 12.5 ms a chunk to 0.43) |
| The park's first frames | 70 to 270 ms headless | 100 to 170 ms headless (two of them). On screen 0.7 to 1.5 s, then 0.35 to 0.56 s twice, which is software rendering drawing the park for the first time | 2026-12-13 night (A): 162 to 49 ms headless on the showcase (`--showcase --staged --loadtime`). The staff's first `_sync` (their vehicles and walkers made, about 70 ms) and the medics' crews now run under the loading screen in a frame of their own (in "build", now 80 to 120 ms over its frames), and the minimap is painted a slice of rows a frame there (`Minimap.paint_ahead`; its whole first paint was about 60 ms in the first frame). On screen not measured |
| "ground" (F) | | | 2026-12-13: the ground's mesh in the library (`ground.zig`), the stage 490 to about 50 ms on 256 cells |

Also open:

- **Erosion in Zig.** A new island still takes its 0.6 to 0.8 s (256 cells) or 1.7 s (384), now on a worker with the screen moving, and the "island" stage waits for whatever is left of it. `scripts/world/erosion.gd` is arithmetic over the height field with its own random numbers, a good fit for the native library, and would make the wait vanish and the title's island previews quick. It must give the same island to the bit or every seeded test moves.
- **Painters side by side.** The six painters take 300 to 400 ms one after another. A lock round `Tex._cache` (E's file) would let them run on separate threads.
- **Save parsing was left on the main thread.** Measured on the showcase save (2.66 MB): reading the file 8 ms, `JSON.parse_string` 25 ms, the base64 fields 4 ms. That is under the bar, and its callers in the title and menu are written to get the park back at once. What was worth fixing was that Continue parsed the newest save twice (once to show it, once on the press): `SaveSystem.latest` now keeps the park it read and hands it out again if the file has not changed.

## Saving

A save holds the game still while the park is gathered, turned into text and written: 58 to 62 ms on the showcase park just after loading (headless, three saves in a row), more with a full crowd. The autosave comes by itself in the middle of play, so that was a hitch at every day's end.

- `SaveSystem.save(slot, name, later)`: with `later` (the autosave passes it) the park is gathered on the main thread as before, then a copy is turned into text and written by a `WorkerThreadPool` task. Measured the same way: 18 ms on the main thread, the other 43 to 55 ms on the worker.
- The save counts as made when `save` returns. `SaveSystem.settle()` waits for the write and finishes the bookkeeping, and everything that reads, lists, deletes or writes a save calls it first (`exists`, `list`, `save`), so nothing can see a half-written file. The file is still written beside the old one and moved into place.
- The game waits for a pending write when it closes (`Loading._exit_tree`, and at the window's close request).
- A save made by hand (the menu, F5) is unchanged: it is written at once.
- `--loadtest` checks that the file a worker writes is the file written at once.
- A save holds a whole tick (2026-12-13, asked by workstream A): `SaveSystem.collect()` begins with `Sim.settle()`, which finishes what the last tick left for the frames after it (the guests' thoughts, whose queue is not saved), and `Eased.restore()`, which puts nodes drawn between ticks back where the simulation has them (`docs/perf/tick-rest.md`). Both run on the main thread, before the copy goes to the worker. `Sim.settle()` is not `SaveSystem.settle(slot)`, which waits for a pending write. The autosave fires inside the clock's tick, the first system of a tick, when nothing is queued.

## A staged load could change what happens later (guests fixed, dinosaurs not yet)

Found while checking that a staged load gives the same park as a load in one go, with `--ticks` (the `TICKS` checksum of workstream A):

- `--cells=128 --ticks=400` and `--reserve --cells=128 --ticks=300`: the same line staged and in one go.
- `--showcase --ticks=400`: in one go the same line 3 runs of 3. Staged it matched 2 runs of 4 with workers, and without them (`--nothreads`) 3 of 3 in one batch and 0 of 2 in another.

So it is not the workers. Guests and dinosaurs spread their thinking over frames by `Engine.get_process_frames()` (`visitor.gd:441`, `dinosaur.gd:723, 925, 950, 3377`), and a staged load draws a number of frames that depends on how fast the machine was. The park that is built is the same (`--savetest --staged` passes: a saved park reloads to the same checksum). What differs is which guest thinks on which frame afterward. It goes away when those files count ticks (`Sim.tick`) or row ids instead, which workstreams C and D are doing. Until then a test that needs the same result twice loads in one go, as all of them do.

Since dev dce0f24 (2026-12-13, workstream C) guests step on the tick in the library and far guests are stepped like near ones, so that cause is gone: on dev 71469e4 `--showcase --ticks=400` gives the same `TICKS` line in one go, staged (3 runs of 3) and staged with `--nothreads`. `dinosaur.gd` still spreads its thinking by the frame counter (lines 724, 926, 951, 3437), which is workstream D's to move, so the rule for tests stays until then.

## Flags and tests

- `--loadtime`: `LOADTIME` (each stage's time and the total), `LOADFRAMES` (frames while loading, the longest, and every one over 100 ms with its stage), `LOADWORK` (what the workers did, how long the load waited for them, models the park loaded that were not read ahead).
- `--nothreads`: a staged load with no workers, everything on the main thread as before.
- `--staged`: stage the load headless.
- `--cells=128 --staged --loadtest` (`loadtest` in `run_all.sh`): the workers ran, every listed file was read, the island a worker raised is `Terrain.generate`'s to the bit and is the one the park stands on, and a save written by a worker is the save written at once. Prints `LOADTEST PASS`.
- `--demo --staged --loadclose` (`loadclose` in `run_all.sh`): the window is closed while the workers are at it. They stop and the game quits. Prints `LOADCLOSE PASS`. A hang here fails by the suite's time limit.
- `--demo --savetest=600 --staged` (`stagedsave` in `run_all.sh`): a park saved and loaded through a staged load with workers comes back to the same checksum.
- On screen, by hand: `xvfb-run ... godot --path . --display-driver x11 --rendering-driver opengl3 -- --showcase --loadtime --simtest=6`, and the same with `--loadclose` or the engine's `--quit-after 8`. The suite is headless, where there is one worker thread, so a change to the readers is also run this way.

## For code other threads write

- Nothing but the loading screen may run on the main thread while its painters and readers work. Do not start a load from a thread of your own beside them, and do not add work to `Loading.frame()`'s first call.
- `Terrain.new().generate(cells, seed)` must stay safe on a worker thread, on a `Terrain` that is not in the tree, and must create nothing in the rendering server (the title's island preview relies on it too). Only the park's own terrain joins the shared native world (`Terrain.join_world`).
- `Tex`'s painters must not touch nodes or anything but their own images and `Tex._cache`.
- Anything long that a load does in one step shows as a frozen loading screen. Break it with `if Loading.part(fraction): await Loading.frame()`. `Loading.part` says yes once the slice is used up (33 ms, more where a frame is slow to draw, never so much that frames come over 75 ms apart), so it costs nothing to call often. Just before a step that is long and cannot be cut, `Loading.part(fraction, true)` lets a frame through whatever the time. In a load in one go (headless tests) both return false and nothing is awaited, so checksums do not move. A function that gets such a line becomes a coroutine: await it at every call site.
- A model the park loads that `--loadtime` lists under "not read ahead" belongs in `Loading._wanted`.
