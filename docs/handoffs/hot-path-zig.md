# Hottest GDScript into Zig (grok-12)

Status: done

Profile of one Medium showcase frame on dellpc, then the ports that follow it. Game code at `63305f8` (the claim; the scripts match `38dc4cd`). Godot `4.7.stable.official.5b4e0cb0f`. GPU is the GTX 1660 Ti through `pick_gpu`. Showcase `--preset=1 --crowd=350` (30 dinosaurs, 25–28 livestock, 351 guests). Logs: `~/.cache/dinopark-agents/grok-12/`.

## Done

- Claimed the guest and animal kernel files (`63305f8`).
- Ranked the frame (`979cb18`). Headless `--framecost` is the script ranking. An uncapped windowed probe splits the engine bucket. `tools/profile/instrument.py` ranks functions. Both instrument runs wrapped a copy under `~/.cache/dinopark-agents/grok-12/prof`, never the repository.
- Walking lanes (`Crowd._lane`) now run in `guests.placeWalker`, in row order after the threaded draw (`3b167aa`). `GuestKernel` is version 5. `ASK_PLACE` is still returned, so `guesttest`'s draw comparison is unchanged; `Crowd.place` returns at once when `lane_fresh` says this frame already placed that walker. Queues and rails stay in GDScript. Drawing only.

## Measured

### Systems, headless, uninstrumented

`godot --headless --path . --fixed-fps 60 -- --showcase --preset=1 --crowd=350 --framecost=1500`. On this machine `--fixed-fps 60` did not pad frames to 16.7 ms (mean 5.25), so the headless engine line is real work. 1199 measured frames. `~/.cache/dinopark-agents/grok-12/headless/logs/framecost-showcase.log`.

| System | ms | Of which |
|---|---:|---|
| guests | 1.50 | settle 0.82, tick 0.30, draw 0.28, visitor_renderer 0.11 |
| animals | 1.48 | draw 1.23, tick 0.21, livestock tick 0.03, dinosaur 0.01 |
| staff | 0.45 | draw 0.24, tick 0.15 |
| engine | 0.39 | |
| world | 0.30 | sim 0.08, main 0.07 |
| drawing | 0.27 | clutter 0.11, effects 0.10 |
| vehicles | 0.24 | tick 0.17, draw 0.07 |
| ui | 0.51 | hud 0.43, build_tool 0.04, late 0.03 |
| player | 0.08 | |
| wildlife | 0.01 | |

Mean frame 5.25 ms, median 4.23, max 19.1. Zig job lines inside those (not additive): guest draw 0.08, guest render 0.05, guest step 0.02, guest needs 0.01, dino draw 0.03, dino move 0.02. The kernels are hundredths of a millisecond. The GDScript around them is the cost.

Spikes are thoughts and arrivals landing on one frame, not the kernels: frame 407 park_sim tick 12.6 ms, frame 655 tick 9.0, frame 1275 tick 7.6, frame 903 livestock inner tick 4.4 inside a 5.5 ms park_sim tick.

### Functions, instrumented copy

Wrapping inflates a little and skips `await`, `super`, and `...` params. Unwrapped callees count as the caller's own time. Absolute frame time here is not the baseline (pass 1 mean 4.57 ms, pass 2 mean 5.89 ms).

Pass 1, own time per frame (`prof-run/logs/framecost.log`, 900 frames):

| Own ms | Incl ms | Calls | Function |
|---:|---:|---:|---|
| 0.745 | 0.745 | 18.3 | `dino_model.gd:animate` |
| 0.550 | 0.690 | 11.0 | `visitor.gd:_think` |
| 0.217 | 0.962 | 30.0 | `dinosaur.gd:_pose` (includes animate) |
| 0.160 | 0.160 | 1.0 | `hud.gd:_process` |
| 0.146 | 0.253 | 0.2 | `park_sim.gd:sim_tick` |
| 0.110 | 0.130 | 7.5 | `dinosaur.gd:_live` |
| 0.107 | 0.107 | 0.1 | `visitor.gd:_stepped` (about 1 ms a call; unwrapped arrival work) |
| 0.098 | 0.238 | 1.0 | `park_sim.gd:draw_frame` |
| 0.077 | 0.077 | 11.0 | `visitor.gd:_update_happiness` |
| 0.048 | 0.048 | 7.3 | `crowd.gd:_lane` |
| 0.045 | 0.096 | 8.0 | `crowd.gd:place` (includes `_lane`) |
| 0.034 | 0.034 | 4.1 | `visitor.gd:_passing` |

Smaller: `_thought` own 0.028 / incl 0.735, `_present` 0.020 / 0.044, `_decide` 0.019, `park_sim._think` own 0.019 / incl 0.754, `_check_goal` 0.017, `_look_for_show` 0.017, `_notice_scenery` 0.011, `sim_settle` own 0.007 / incl 0.761. `_rail` 0.003, `_line` ~0.

Pass 2 wrapped `_think`'s callees. `_think` own time stayed 0.741 (incl 1.046) at 11 calls a frame, so the calls are not the bulk. Own time of the callees: `litter_near` 0.048 (10.7), `untidy_at` 0.042 (10.7), `watched` 0.038 (17.0), `wow` 0.036 (18.6), `sight` 0.028 (24.2), `showing` 0.028 (34.2), `sight_point` 0.027 (24.2), `spectacle` 0.024 (10.4), `viewing_bonus` 0.024 (4.7), `in_hidden_pen` 0.013 (20.9), `guard_near` 0.011, `wild_near` 0.003. The rest of the 0.74 ms is the thought body itself: the animal loop, dictionaries, branches, property reads. `map.sight` is already one Zig call per line; batching it only drops the binding. Litter is a GDScript array in `park_map.gd`, not in the native map.

### The engine bucket, on screen

Probe copy (not the repo), window 932×1005, vsync off, `Engine.max_fps = 0`, render-time measurement on from frame 200 (after the loading screen turns vsync back on). 599 frames. `gpu-probe/logs/framecost-uncapped.log`.

Mean frame 6.78 ms, median 6.34, max 15.2. This is the default showcase camera, not grok-9's walk shot, so it does not replace the 8.3 ms walk baseline.

| Piece | ms |
|---|---:|
| engine (the gap) | 2.98 |
| render CPU | 1.821 |
| frame setup | 0.163 |
| physics server | 0.353 |
| navigation | 0.006 |
| left over (tree, other servers, driver) | ~0.64 |

Render GPU 1.96 ms, beside the CPU, not inside the 2.98. Nodes: 2014 total, 94 processing, 0 physics. Physics 3D active objects 0, collision pairs 0. Headless engine was 0.39 ms, the same non-render leftover without the draw.

`Performance.TIME_PROCESS` averaged 15.97 ms and a raw sample was 0.023 s. It does not match the 6.78 ms clock. The physics monitor (0.000421 s) does match. Trust `Sim`'s clocks and the render CPU/GPU monitors.

An earlier windowed run left vsync on (the loading screen restores it). Mean was exactly 16.67 ms and engine was 10.20 ms, which is the wait for the next refresh, and render CPU/GPU stayed 0 because measurement was never enabled. That run is not the engine split. Its script lines are a capped 60 fps sample only.

grok-9's on-screen engine of 3.33 ms is this shape (about 2 ms of draw CPU plus about 1 ms of tree and an idle physics server), not 3.3 ms of nodes with `_process`. Those nodes are already in the COST lines.

### What of the engine can be cut inside Godot

From this task's files, almost none.

- Processing nodes are already charged to their COST lines.
- The idle physics server (~0.35 ms, nothing in it) would be a `project.godot` change. Left.
- Render CPU and setup are the engine drawing the scene. Fewer RIDs is a scene change in other files.
- The leftover ~0.6 ms is the tree of ~2000 nodes and the servers. Shrinking that is the same kind of change.

### UI rebuild

`hud.gd` is not claimed. `hud._process` is 0.160 ms own, once a frame. The hud node is 0.43 ms headless and 0.50 ms in the uncapped window (0.65 ms when vsync held the frame at 16.7 ms). One instrumented run put 18.8 ms on `ui.hud` at frame 300, the first measured frame, with no Manager window open. The Manager refresh spike from the task is listed here and not chased: the port is the per-entity glue, and `hud.gd` stays untouched.

### Rank, what moves

1. Animal posing. `animate` 0.745 plus `_pose` glue, and animals draw is 1.08–1.23 ms against a 0.03 ms kernel. Hottest. `dinosaur.gd` and `dino_model.gd` are claimed. Left.
2. `Visitor._think`, 0.55–0.74 ms own. Hottest legal target. The animal scan calls `Dinosaur.watched`, `wow`, `showing`, `sight_point`, `spectacle` (claimed file) and writes thoughts. A byte-identical port of that loop is the large one; the calls themselves are only ~0.17 ms.
3. Crowd place, 0.096 ms inclusive, drawing only. `_lane` is most of it. Legal, and `TICKS` should not move.
4. `park_sim` tick and draw glue. Claimed. Left.
5. Livestock decisions. Showcase livestock tick is 0.01–0.03 ms. Not worth a port.

### Lane, same base (`e45649c`)

Stash the port, rebuild GuestKernel 4, measure, restore, rebuild GuestKernel 5, measure again. `TICKS` identical (the line is under Tests). Headless guests draw 0.19 ms to 0.12 ms; mean frame 3.88 ms to 3.89 ms. Three windowed benchmarks at (932, 1005) stay on 7.6–7.7 ms for the whole pass and 8.2–8.7 ms for the walk. The lane was real glue and it was small. The frame is still posing, thoughts, and the engine.

## Choices made

- Stay out of `dinosaur.gd`, `dino_model.gd`, `park_sim.gd`, `hud.gd`, `map.zig`, `map_kernel.zig`, `shaders/water.gdshader`, `scripts/util/tex.gd`. The animal-posing port and any edit to the thought methods on `Dinosaur` wait on those claims.
- The lane is the hottest glue that can move without those files. `Visitor._think` is hotter, and its animal scan calls `Dinosaur.watched`, `wow`, `showing`, `sight_point` and `spectacle`. Porting that loop would be a second copy of those methods or an edit of the claimed file. It stays.
- `placeWalker` keeps `ASK_PLACE` set. Clearing the bit would skip the script call entirely, and it would also make `guesttest` (not in the claim) reject the draw lists. The script call remains and returns immediately for a walker the kernel just placed.
- The lane hash is Godot's `hash()` of an int (Thomas Wang's 64-to-32 mix), checked against the engine for the salts the lane uses. `sin` is Zig's, as the rest of the guest draw is: the crowd test's margins are tenths of a meter, not bits.
- A follower reads the leader's row. That runs after `jobs.each`, on the calling thread, in row order, so it is not a race and it matches the old `Crowd.place` order.
- `docs/native.md` and `docs/orientation.md` still say `GuestKernel` 4. Those files are not this task's. Left.
- Profile the showcase at 350 guests so the guest count matches grok-9. The camera is the showcase's own, not the benchmark walk.
- Engine split lives in a disposable probe (`grok-12/probe`), not a repository change. Vsync and render measurement are forced from frame 200 because `loading_screen.gd` restores vsync when the load ends.
- Headless `--framecost` ranks scripts. The uncapped GPU probe ranks the engine. PROF ranks functions and is inflated by the wrappers.
- Do not turn physics off in `project.godot` from this task.
- Do not edit `hud.gd`. The Manager spike stays on the list.
- `walkStep`, `slideAlong` and `shuffle` were not edited. The byte-for-byte pair is dev `e45649c` with the port stashed (GuestKernel 4, `native/build.sh linux`) and with it (GuestKernel 5, rebuilt). The `TICKS` lines match. Commits after that pair through `1fd53d1` are handoff text only, so they do not move the checksum. An earlier snapshot of `979cb18` printed the same `TICKS` line. Its window benches are not this pair: the fence art landed between them, and that snapshot's whole-frame means were about 10.9 ms against 7.7 ms here.

## Tests

Same base, dev `e45649c`, showcase `--preset=1 --crowd=350`. The port was stashed and the ReleaseFast library rebuilt for the before runs, then restored and rebuilt for the after runs. GPU lock and suite lock held for the whole pair. Logs: `~/.cache/dinopark-agents/grok-12/cmp/`.

`TICKS` before and after, identical:

`TICKS 400 browsed=14 dead=0 died=0 habits=2184516603 staff=4,2,1,2,10,10,2,6,1,1 grass=2184.57 gardens=19 manager=Dave/0 money=1039483 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10577.8 needs=408.67 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=28`

Headless `--framecost=900` (599 measured frames). Mean 3.88 ms before, 3.89 ms after (median 3.00 both, engine 0.27 both). Guests draw 0.19 ms before, 0.12 ms after. `jobs.guest draw` stayed 0.06 ms: the lane left GDScript and the Zig pass did not show up as a longer job. The whole frame did not move.

`./play --benchmark=1` three times, window (932, 1005), GTX 1660 Ti, vsync off. All-shot mean ms: before 7.61, 7.71, 7.69; after 7.66, 7.68, 7.73. Walk mean ms: before 8.18, 8.54, 8.53; after 8.31, 8.65, 8.61. Guests draw ms: before 0.23, 0.28, 0.28; after 0.20, 0.24, 0.26. `jobs.guest draw` 0.08 ms in every run. Inside the noise of the frame.

`guesttest` and `crowdtest` passed on the port before that pair. The quick tier passed 17 of 17 after it. The locked full suite passed 117 of 117 (`run.rKczxU`), including `threadguests` and `crowdtest`.

The headless cost still shows a hud spike with no Manager window open (frame 300, `ui.hud` 6.8 ms on the before run). `hud.gd` was not edited.

## Left

- Animal posing (`dino_model.animate`, `dinosaur._pose`) is the hottest per-entity work and sits in claimed files.
- `Dinosaur.watched` / `wow` / `showing` / `sight_point` / `spectacle` are what the guest animal scan spends its call time on. They also write `watch_raw`, `watch_clear`, `watch_show` and hidden-pen notes, which are script fields, not row fields.
- `park_sim.gd` owns the per-id loops around the kernels. A port has to make those loops not fire (stop returning the ask bit), not edit that file.
- `map.zig` is claimed. Litter and untidy ground stay in GDScript (`park_map.gd`, `grounds.gd`), about 0.09 ms together.
- Idle physics server ~0.35 ms. `project.godot` is outside this task.
- `docs/native.md` and `docs/orientation.md` still say GuestKernel 4. This task does not edit them. The scripts' `GuestDraw.KERNEL` and the Zig `VERSION` are 5.
- Livestock showcase cost is noise.
- Animal queues and rails (`Crowd._line`, `Crowd._rail`) are still GDScript. Together they were about 0.003 ms in the profile.
