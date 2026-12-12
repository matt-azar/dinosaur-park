# Native code for the simulation's hot spots: profile and plan

2026-12-12, at Matt's ask ("do some profiling and initial planning", "is C++ the clearly best option or would Zig be a viable candidate?"). Planning only: nothing is ported yet. All figures are from the cloud container (4 cores, headless, `--fixed-fps 60`, game logic only, no drawing), two runs side by side, so read them to about 10%. On Matt's laptop the benchmark of 2026-12-12 (Medium, 350 guests) gave 35.8 ms a frame: GPU 20.8, drawing CPU 6.1, game logic about 10 (`docs/concepts/performance.md`). So there the logic is under a third of the frame at 350 guests, and native code can win back at most that third. It matters most at 1,000 guests and in a full reserve, where logic grows and drawing mostly does not.

## Short answer

1. **C++ (godot-cpp) or Zig with a thin binding of our own: both work, on the desktop and in the browser** (see The spike). The first version of this plan said C++ clearly, because the existing Zig bindings are not ready. That is still true of them, but the kernels need so little of Godot that 277 lines of our own are enough. Rust was not tried: its web build needs a nightly toolchain.
2. **Not everything slow needs native code.** About a fifth of the big reserve's frame is three plain GDScript faults (a scan over every dinosaur, two counts over every animal), which a GDScript change removes in an hour with no new toolchain. Do those first.
3. **Port kernels, not classes.** The gain comes from moving small numeric loops (height lookups, neighbor searches, movement) that run thousands of times a frame, called in batches. Decisions (`_think`, `_decide`) change every week and should stay in GDScript.
4. **It will not fix the laptop's frame rate by itself**: at 350 guests the GPU is the larger share there. It is the fix for big crowds, full reserves and the fast game speeds.
5. **Expected:** 1,000 guests from about 17 ms a frame to about 10, the 1,400-animal reserve at speed 4 from about 32 ms to about 14. These are estimates from the measured shares, not measurements.

## Progress (2026-12-12, evening)

- **Language: Zig** (Matt, 2026-12-12, after the spike), with our own thin binding. The build, setup, CI and the fallback are in `docs/native.md`; the web library needs no Emscripten. Where this file says "C++" for a kernel, read Zig.
- **Step 0 is done** (dev 4f9b3c8, GDScript only): `Dinosaur.hunters()` lists the carnivores once per change and the threat scans (`_nearest_threat`, `_guard_brood`) walk it, `is_carnivore()` reads a field, `Livestock.count` and `Wildlife.count` keep their answers until an animal is set up, removed or dies (`Dinosaur.changes`, `Stock.changes`). Reserve with 1,416 animals, mean frame: speed 4 29.0 to 23.1 ms, speed 1 13.8 to 12.5. `--framecost` now prints a true mean from frame 300 (it printed a moving average of the last 50 frames or so, which is why these differ from the tables below).
- **Step 1, first part, is done:** `Terrain.height_at` asks `MapKernel` when the library is there (`height_at_gd` is the reference and the fallback). 234 ns a lookup through the game's own call against 1,023 in GDScript, the same to the bit, also after every kind of terrain edit (`--nativetest`). At about 800 to 1,100 lookups a frame that is 0.6 to 0.9 ms a frame. The frame time itself varies by 2 ms and more between runs on the cloud machine, so the saving is worked out from the lookup, not read off `--framecost`.
- **What that shows:** the other lookups of step 1 (`is_water`, `is_walkable`, `region_of`, `in_bounds`) are a line or two of GDScript each, about as cheap as the call into the library, so porting them one call at a time gains nothing. They pay only inside a native loop that would otherwise call them thousands of times. So the rest of step 1 is folded into steps 2 and 3: the next piece is the spatial index (reserve) or the guests' batch movement (showcase), each using the map arrays natively.
- The kernel shares the script's `heights` array until the script next writes it, so every writer in `Terrain` ends in `_after_edit` or `_mark_all_dirty`, which hand the kernel the heights again. Code that writes `terrain.heights` directly must do the same.

- **Guests, the drawn half** (Matt picked "guests' movement in one batch", 18:35 UTC): `GuestDraw` (`scripts/entities/guest_draw.gd`) keeps what is drawn of each guest in a row of numbers, in the native `GuestKernel` when the library is there. `Visitor._present` hands its last part (the drawn place following the simulated one, legs, facing) to `GuestDraw.present`, and `VisitorRenderer` gets its buffers from `GuestDraw.render`. `Visitor.draw_pos`, `stride` and the rest are now views on the row. In the instrumented profile of the showcase with 1,000 guests the renderer went from 1.76 to 0.16 ms a frame and the guests' own step from 14.4 to 13.1: about 2 ms a frame together, less than the 3 hoped for, because most of `_present`'s cost turned out to be its questions (on a deck? at play? on a seat?), not its sums. Those questions are now skipped for guests who are walking (GDScript). Side by side on the cloud machine the whole frame reads about 18.2 before and 17.6 after, inside the run-to-run noise there.
- **What is left for guests** (the simulated half, not started): per guest a frame, `Visitor._process`'s own bookkeeping (1.5 ms for 1,000 calls), `_simulate` (2.0: needs, timers), `_follow` (2.2: a party member keeping its place by the leader), `_move` (0.6) and `_think` (2.2, decisions, stays GDScript). Moving `_follow` and the needs into the kernel means the simulated position and needs live in rows too, which every part of `visitor.gd` reads. That is the larger, riskier half.

- **Followers** (Matt picked "port followers to Zig now", 19:36 UTC): `Visitor._follow`'s sums are `GuestDraw.follow` (kernel `follow`). 0.6 µs a follower against 1.3, about 270 followers a frame: about 0.1 to 0.2 ms a frame. Small, for a reason worth keeping in mind for every later step: **a guest's simulated position is the node's own `position`**, which the library cannot hold, so each follower still crosses into the library once and reads its place back. A true batch (one call a frame for all guests) needs guests that are not nodes, or a kernel that sets node positions itself through the engine's method pointers. Three GDScript fixes went in beside it (a follower's slot counted without building a list, one `is_follower` a step, `sim_dt` inline).
- **Where guests stand after both halves:** of about 13 ms a frame the guests cost at 1,000 (instrumented), what is left is GDScript that decides or keeps books for one guest at a time: `_think` 2.2, `_simulate` 2.0, `_present`'s questions 1.7, `_process` itself 1.5, `_follow`'s state copying about 1.5. None of it is arithmetic a kernel can take without the guest's fields moving into rows.

## The spike (2026-12-12, later the same day)

Matt asked what would make Zig viable and said yes to trying it. `native/spike/` now holds one kernel (`Terrain.height_at`, single and batch) written twice, a small Godot project that checks both against the GDScript, and `build.sh`. Nothing in the game uses it.

| | C++ (godot-cpp) | Zig 0.17.1 (our own thin binding) |
|---|---|---|
| Same answers as GDScript, 200,000 points on and off the map | bit for bit | bit for bit |
| Linux, batch | 16 ns a lookup (GDScript 1,020 to 1,130: about 60 times) | 18 ns |
| Linux, one call a lookup | 170 ns | 140 ns |
| Web (headless Chromium, the official single-threaded template with extension support), batch | 36 ns (GDScript 1,700) | 57 ns |
| Loads in the whole game's web export | yes | yes |
| Library size, Linux / web | 286 KB / 1,015 KB | 67 KB / 6 KB |
| First build | 1 minute for Linux, 8 for the web (godot-cpp's 1,000 generated files, 4 cores), seconds after | 3 seconds each |
| Other platforms | not tried | Windows, macOS (both chips) and ARM Linux libraries built from here in 3 s each (built only: none was loaded) |
| Code | kernel 28 lines, glue 60 | kernel 29 lines, glue 44, binding 277 (`gdext.zig`) plus `gde.zig`, made from Godot's header by `zig translate-c` |

What it settled:

- **The web export works for both**, which was the one real unknown. The official 4.7 templates include the single-threaded build with extension support (`web_dlink_nothreads_release.zip`). The whole game exported that way starts in headless Chromium with both libraries loaded, in the same time as today's build (351 s against 354 to frame 320 in software rendering). The export grows by about 10 MB (the engine's `index.side.wasm` is 44 MB where `index.wasm` was 39.5). Not tried: Firefox, Safari, a real GPU, itch.io itself.
- **Zig is viable.** The thin binding is enough for kernels over packed arrays, and Zig objects link as an Emscripten side module with one `emcc` line.
- **The cost of Zig showed up exactly where expected.** Three things in the binding had to be fixed against Zig 0.17, which is newer than anything I knew (`@typeInfo` of a function, `std.meta.Tuple` gone, in an hour). And one against Godot 4.7: the binding first mixed the 4.7 class registration with the older object constructor, and every kernel object leaked (a reference count of 2) until it used `classdb_construct_object3`. godot-cpp hides that kind of change; with our own binding it is ours to find. The comparison project now checks the count.
- The engine's web build used Emscripten 4.0.20. The spike linked with 4.0.11 and loaded, but the real build should pin 4.0.20.
- `ziglang.org` is blocked from cloud threads. Zig comes from PyPI instead (`uv run --with ziglang==0.17.1 python -m ziglang`), which is the Zig project's own package.

So the choice is now taste and upkeep, not feasibility. C++: nothing of ours to maintain between Godot versions, most examples, slow first build, a 1 MB web library. Zig: tiny and fast to build, cross-compiles everywhere from one machine, but the 277-line binding and the pinned Zig version are ours to keep working, and it only covers numbers and packed arrays (which is all this plan needs).

## What was measured

Two scenes, each without instrumentation for the frame time and with timers round a few dozen functions for the shares (`tools/profile/instrument.py`, see the end).

| Scene | Frame, speed 1 | Frame, speed 4 |
|---|---|---|
| Showcase park, 1,000 guests (`--load=showcase --crowd=1000`) | 16.8 ms | 23.4 ms |
| Reserve, 384 cells, 376 dinosaurs + 1,040 goats and pigs (`--reserve --cells=384 --stock --stockx=4 --livestock=65`) | 11.9 ms | 32.2 ms |

60 fps is 16.7 ms for logic and drawing together, so both scenes are over budget before anything is drawn. (The showcase was 18 ms on 2026-12-10, the same within the noise.)

### Showcase park, 1,000 guests (ms a frame, time including what each calls)

| Where | Speed 1 | Speed 4 | What it is |
|---|---|---|---|
| `Visitor._process`, all | 9.4 | 13.1 | 1,000 calls a frame, 460 of them simulated (far guests every fourth frame) |
| of it `_present` | 2.7 | 3.2 | drawing place, lanes, gait: arithmetic and height lookups |
| of it `_follow` | 1.6 | 1.7 | followers closing on their slot |
| of it `_think` | 1.7 | 4.1 | decisions, needs, sight (32 to 63 calls a frame) |
| of it `_move` | 0.6 | 0.5 | route following |
| `Dinosaur._process` (28) | 1.2 | 1.5 | |
| `VisitorRenderer._process` | 0.8 | 1.1 | fills the MultiMesh buffers |
| Vehicles | 0.8 | 2.3 | `Drive` steps in game time |
| `ParkSim` (with `_separate`) | 0.5 | 0.8 | |
| Commuters, cleaners, gardeners | 0.7 | 1.3 | |
| Everything else in scripts | about 1 | about 1 | |
| Engine (nodes, transforms, audio) | about 2 | about 2 | not ours to port |

### Reserve, 1,416 animals (ms a frame)

| Where | Speed 1 | Speed 4 | What it is |
|---|---|---|---|
| `Dinosaur._process`, all (376) | 9.1 | 15.5 | |
| of it `_decide` | 1.5 | 5.3 | 8 to 30 calls a frame |
| of that `_nearest_threat` | 1.0 | 3.3 | **scans all 376 dinosaurs per call**, 130 microseconds each |
| of it `_move` / `_move_step` | 1.9 | 3.3 | stride checks against the grid |
| of it `DinoModel.animate` | 1.7 | 2.1 | skeleton poses near the camera |
| of it `_update_needs`, `_act`, `_look_out` | 1.8 | 2.8 | |
| `Livestock._step`, all | 2.8 | 10.6 | |
| of it `Stock._decide` | 1.3 | 7.4 | 20 to 106 calls a frame, with `_keep_clear` 1.8 and `_look_round` 1.1 |
| of it `Stock._move` | 0.4 | 1.1 | |
| `Wildlife._process` | 0.6 | 2.4 | herds, breeding, records |
| `Livestock.count`, `Wildlife.count` | 0.5 | 2.1 | **a loop over every animal, 15 times a frame** |

### Leaf functions under all of it

The full pass (every function wrapped) shows what the big functions spend their time in: small map helpers called thousands of times a frame. Per frame in the reserve at speed 4: `Terrain.vh` 3,170 calls, `ParkMap.in_bounds` 2,870, `world_to_cell` 2,710, `Dinosaur.cell` 1,590, `is_water` 970, `is_walkable` 900, `height_at` 790, `region_of` 670, `ground_y` 580, and `Dinosaur.is_carnivore` 12,350 (a dictionary lookup and a string compare each, from the scans). The showcase is the same picture with `height_at` 1,080 and `ground_y` 875 a frame.

Each of these is a few lines, so nearly all its cost is GDScript's call and bytecode overhead. Measured apart on this machine, the same code in GDScript and in C:

| Kernel | GDScript | C (`-O2`) | Ratio |
|---|---|---|---|
| `Terrain.height_at` (two-triangle interpolation, four `vh` calls) | 1,072 ns a call | 7 ns | about 150 |
| Nearest of 400 with a test, on packed arrays | 11.1 µs a query | 0.2 µs | about 55 |

So the "10 to 50 times" in the earlier note is fair for loops and low for call-heavy code. The second row also shows something that needs no native code: the game's own scan walks node objects at about 0.35 µs an element, where the same scan over packed arrays in GDScript is 0.03.

### Pathfinding is already native

Routes come from the engine's `AStar2D` (`ParkMap.visitor_graph`, `dino_graph`, `vehicle_grid`). `route_to` and `vehicle_route` together were under 0.3 ms a frame in both scenes. There is nothing to port there. The costs are in what happens every frame between routes.

## What to do, in order

Each step stands alone and is measured before the next. Gains are estimates from the tables.

| Step | What | Language | Gain, showcase s1 / reserve s4 | Risk |
|---|---|---|---|---|
| 0 | Fix the three faults: `_nearest_threat` (and `_warn_herd`, `_guard_brood`) search the `_look_out` squares or a kept list of living carnivores instead of every dinosaur; `Livestock.count` and `Wildlife.count` keep running totals; `is_carnivore` reads a bool set at spawn | GDScript | 0 / 5 to 6 ms | low |
| 1 | `MapKernel`: the height field and the cell grids (`height_at`, `ground_y`, `road_y`, `is_walkable`, `is_water`, `region_of`, `can_step`, `sight`) in one native object that shares the map's packed arrays, with batch calls ("heights for these 500 points") | native | 1.5 to 2 / 2 to 3 ms | low: pure functions of arrays, easy to test against the GDScript |
| 2 | `SpatialIndex`: one native grid of every guest, dinosaur and goat, rebuilt each frame from position arrays, answering "who is within r of p, of kind k". Replaces `_look_out`'s squares, `Livestock.near` / `dinos_near`, `_keep_clear`, `_look_round`, `ParkSim._separate`, `crowd_cost` | native | 0.5 / 4 to 5 ms | medium: many call sites |
| 3 | Batch movement: positions, routes and gait of guests (`_present`, `_follow`, `_move`) and of livestock and dinosaurs (`Stock._move`, `_move_step`) advanced for all in one native call over arrays, GDScript reading results back | native | 4 to 5 / 4 ms | high: entity state moves into arrays; do guests first, they are the simplest and the largest |
| 4 | `VisitorRenderer` and livestock drawing fill their MultiMesh buffers natively from the same arrays | native | 0.7 / 0.5 ms | low once step 3 exists |
| not planned | `Visitor._think`, `Dinosaur._decide`, `Stock._decide`, `Wildlife` herds and breeding | stay GDScript | | these are the rules of the game and change with every ask; they get cheaper anyway once steps 1 and 2 make what they call cheap |

Totals if all of it lands: showcase about 17 to about 10 ms at speed 1, reserve about 32 to about 14 at speed 4 (about 12 to about 6 at speed 1).

Step 0 should be done now, whatever is decided about native code. Step 1 is the right first native piece: small, pure, and it proves the build, the web export and CI before anything depends on them.

### How a kernel is built so it stays safe

- **Every kernel keeps its GDScript version** as the reference and the fallback: `if ClassDB.class_exists("MapKernel")` use it, else the script. So the game runs without the library (a new thread before it has built it, a platform we have no binary for), and a test compares the two on the same inputs, as `--asktest` already does for Dave's brain and its Python reference.
- **Same results to the bit.** GDScript floats are 64-bit and `Vector3` components 32-bit. The native code must use the same widths at each step, or the seeded tests (`--reservetest`, `--behaviortest`, `--simtest` day lines) drift. The comparison test is what catches this.
- **Cross the boundary seldom.** A call into an extension costs about as much as a small GDScript call, so one native `height_at` per call site saves little: the batch forms are where the 50 to 150 times shows.
- **No Godot nodes in native code.** Kernels take and return packed arrays and plain numbers. That keeps them a few hundred lines each, with no engine API surface to keep up with.

## Language

| | C++ (godot-cpp) | Rust (godot-rust/gdext) | Zig |
|---|---|---|---|
| Binding | Official, in the Godot organization, tracks every release; 4.7 supported | Community, active, "usable" by its own word, small breaking changes between versions; follows new Godot versions with a short lag | godot-zig / gdzig: work in progress by their own READMEs, last seen targeting Zig 0.13 and Godot 4.3, no releases |
| Language stability | Stable | Stable (but see web) | Pre-1.0, breaking changes each release |
| Web (our itch.io build, single-threaded) | Supported by the official build: Emscripten side module, `threads=no`, export with Extensions Support | Experimental: nightly Rust, `-Zbuild-std`, a pinned Emscripten, a separate no-threads feature, panics abort the game | Unproven; nobody ships it |
| Desktop cross-builds | SCons or CMake; Linux, Windows (MinGW or `zig cc`), macOS | cargo, easy for Linux and Windows, macOS needs a mac runner or osxcross | Best in class, but only matters if the binding works |
| Build cost | godot-cpp compiles in a few minutes once, cached after | Similar | Small |
| Agents maintaining it | Most examples and docs are C++; the engine's own source is the reference | Good, fewer Godot examples | Few examples, API moving |
| Safety | Manual memory, but kernels over arrays allocate almost nothing | Strongest | Middling |

(Written before the spike, which showed Zig's web build works with a binding of our own: read "Zig" in this table as the existing community bindings.) **C++ was the clear choice on paper** because of the web build. The browser game is a shipped deliverable, it is single-threaded, and C++ is the only one of the three whose web path is the engine's own. Rust's safety matters most in large object-heavy code, which is exactly what this plan keeps in GDScript; for 300-line numeric kernels it buys little and costs a nightly toolchain on the web. Zig's language would suit kernels well, but its Godot binding is not ready and both it and the language are moving targets, which is the wrong thing to hand to threads that start with no memory.

Where Zig is useful: `zig cc` as the cross-compiler for the C++ (Windows and Linux binaries from one Linux CI job, no MinGW setup). That is worth trying in step 1. Writing kernels in Zig behind a C interface with a C++ shim would work too, but it is a second toolchain for no gain I can name.

### What native code costs the project

- **A build step.** Today a thread clones and runs. With an extension, `tools/setup.sh` must build it (or fetch a cached binary from the project files), and the fallback above covers threads that skip it.
- **Binaries.** Linux, Windows and web at least (macOS if wanted). They should be built by CI and kept out of git, or committed under `bin/` if Matt would rather pull and play: about 1 to 3 MB each.
- **The web export changes.** Extensions Support must be turned on in the preset, which uses the engine's dynamic-linking web template (`web_dlink_nothreads_release.zip`). The spike showed it works in Chromium and costs about 10 MB. Still to try: Firefox, Safari and itch.io itself.
- **Two versions of each kernel** to keep in step, by the comparison test.

## Suggested first three pieces of work

1. Step 0 in GDScript, with before and after frame times on the reserve scene. Half a day.
2. Done: the spike (above). Matt chose Zig; the build, setup, CI, the web export and the fallback are in place (`docs/native.md`). Left: try Firefox.
3. `MapKernel` with its comparison test, then measure. Two days.

## Re-measuring

    cp -a . /tmp/prof && python3 tools/profile/instrument.py /tmp/prof '(:_process$|visitor\.gd:(_simulate|_present|_think|_follow|_move)$)'
    cd /tmp/prof && godot --headless --path . --import
    godot --headless --path . --fixed-fps 60 -- --load=showcase --crowd=1000 --framecost=1500
    godot --headless --path . --fixed-fps 60 -- --reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4 --framecost=2400

`--load=showcase` needs `assets/parks/showcase.json` copied to `user://saves/showcase.json`. `--stockx=N` stocks the reserve N times over (new with this plan). Without a regex every function is wrapped: use that pass for names and call counts only, since it doubles the frame time and overstates small functions. The frame times in the first table are from the repository itself, not the instrumented copy.

## Sources for the language comparison

- godot-cpp: https://docs.godotengine.org/en/4.7/tutorials/scripting/cpp/about_godot_cpp.html
- Web export and Extensions Support: https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_web.html
- godot-rust web export (experimental, nightly): https://godot-rust.github.io/book/toolchain/export-web.html and https://github.com/godot-rust/gdext
- Zig bindings: https://github.com/godot-zig/godot-zig and https://ziggit.dev/t/help-wanted-with-godot-zig-binding-development/10618
