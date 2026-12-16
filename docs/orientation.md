# Orientation for agents new to the repository

For any agent starting work here (Codex, Grok Build, a fresh Claude thread). Written 2026-12-14 and checked against the code on `dev` at `6ffe3a6`. Read it once in your first session; after that, read only the section you need. The rules themselves are in `CLAUDE.md` (the one rulebook, read it in full every session) and are only summarized here. Where this file and the code differ, the code is right: fix this file in the same push.

Contents: 1 the game · 2 first hour · 3 a frame and a tick · 4 nodes and rows · 5 the native library · 6 startup and modes · 7 saves · 8 where things live · 9 recipes · 10 drawing and performance · 11 tests · 12 tools, assets and builds · 13 working with Matt · 14 where the work stands · 15 known stale spots in the docs

## 1. The game

An original dinosaur park game: same genre as classic park builders, nothing taken from any existing game or film. Godot 4.7, the Compatibility (OpenGL) renderer, full 3D. The graphics should be as good as the hardware targets allow (section 10), with one cohesive artistic identity (Matt, 2026-12-14). About 116,000 lines of GDScript in 239 files (59 of them headless tests, 22,000 lines) and a native library in Zig (`native/`) that holds the hot loops.

Modes (`Game.mode()`):

| Mode | What it is | Entered by |
|---|---|---|
| park | Build and run a park: guests, staff, money, research, advisers (Dave the manager, Paula the paleontologist), the island's story | title menu, `--demo` (free showcase-like park for tests), `--scratch` (starter park bought at full price, for economy tuning), `--showcase` (the shipped save) |
| exercise | Short park challenges with goals. Matt is not interested in these right now: spend no effort or questions on them | title menu, `--exercise=ID` |
| reserve | No guests: an island's wild ecology (herds, hunting, breeding), with the owner on foot surviving (rifle, axe, fires, huts) | title menu, `--reserve` (`--stock` releases starting herds) |
| mission | A reserve-based run with a goal, first person as the owner and third person as an animal, speed capped at 1 | title menu, `--mission=ID` |

The desktop game is the product. A browser build exists as a reduced edition and never constrains the desktop game (section 12).

## 2. First hour

1. `git checkout dev && git pull`, read `CLAUDE.md`, then `docs/handoffs/ACTIVE.md` and claim your area (rule in `CLAUDE.md`, "Working beside other agents").
2. `tools/setup.sh`: Godot 4.7 into `~/.local/opt` linked as `~/.local/bin/godot`, `./play` linked as `dinopark` (only if that link is missing or broken, so it stays on Matt's checkout), Zig 0.17.1 (from a PyPI wheel, sha256 checked, Linux x86_64 and aarch64), `native/build.sh`, then `godot --headless --path . --import`, which fails on any script error. A minute with a warm cache, a few minutes the first time. Rerunning skips what is done. Cache: `$DINOPARK_CACHE`, else `/mnt/project-files/tool-cache` in a Claude cloud container, else `~/.cache/dinopark`. `--meshopt` and `--speech` add the model and voice tools (section 12).
3. `./play --demo` opens a test park on screen. `./play` alone opens the title menu. `./play` rebuilds the native library when `native/src` is newer than it and reimports when any file is newer than the last import.
4. `tools/test/run_all.sh -q` (18 tests) must pass before you change anything.
5. After a pull that changed `native/src`, run `native/build.sh`. After a pull that added scripts, run `godot --headless --path . --import`: without it a new `class_name` gives parse errors and a run can hang.

Where you run decides what you may do: an agent on Matt's computers works in a clone of its own, never in his checkout, and runs benchmarks only with user folders of its own; a cloud container does code, headless tests and docs, and its frame times are not measurements. The details and commands: `docs/handoffs/assignments.md`, "Local and cloud".

## 3. A frame and a tick

The one idea to get right first: **simulation and drawing are separate**.

- The `Sim` autoload (`scripts/sim.gd`) steps the simulation in fixed ticks of `TICK` = 1/15 game-second, as many a frame as real time times `Game.speed` calls for, at most `MAX_TICKS` = 8 (a longer backlog is dropped). Speeds are 0, 1, 2 and 4. `Game.hold()` / `release()` pause for dialogs.
- A simulated system calls `Sim.register(slot, self)` once and implements `sim_tick(dt)`. Slots run in `Sim.ORDER`: clock, guests, parties, arrivals, animals, livestock, fishery, wildlife, staff, medical, security, vehicles, research, events, marketing, story, world (parties and arrivals are empty today). Within a slot, systems run in the order they registered.
- After the ticks, every registered system's `draw_frame(delta, alpha)` runs, `alpha` being how far the frame is between the last two ticks. Drawing runs while paused too.
- **Nothing per frame changes simulated state.** Exceptions that stay per frame: the player's own body and input, the camera, the UI, and two test drivers in `main.gd` (`--research`, `--scratch`). `Game.sim_dt(delta)` is a frame's game time for that per-frame code.
- **`Eased`** (`scripts/entities/eased.gd`): a node moved on the tick calls `_ease.ticked(yaw)` after moving, and `draw_frame` calls `_ease.draw(alpha)`, which places it between its last two simulated places (a jump over 6 m is a teleport). Simulated code never reads a drawn place: `Eased.restore()` (and `Animals.restore()`) put nodes back at their simulated places at the start of each tick and before a checksum or save.
- **Random numbers.** Simulated code never calls the global `randf()`. Each system owns a generator seeded from the run: `Sim.rng(name)`, `Sim.stream(name)`, `Sim.island_rng(name)` (from the island seed), and kept ones such as `Visitor.rng`, `Animals.rng`, `Wildlife.rng`, `Staff.rng`. Drawing-only generators (effects, poses, textures) are separate and never touch the simulation's. Never key anything on `get_instance_id()`. The run seed is 12345 for any flagged or headless run, new for a player's park, `--rng=N` overrides it.
- **Locked runs.** `--ticks=N` (and `--deterministic`) run exactly one tick a frame, stop at tick N and print `TICKS <n> <checksum>`. `main._checksum()` covers dinosaurs, the map, money, research, staff, grass and the reserve's herds and nests, not guests or vehicle positions (`--rowsum` covers guest rows). A converted system must give the same `TICKS` line at two frame rates (the `SAME 30 144 ...` tests).
- **Settling** (`sim_settle(share)`): only `ParkSim` uses it, to spread guest work across frames. Its rules are contract 1 in `docs/perf-overhaul-plan.md`.

The full rules for a new system: `docs/perf/tick-rest.md`, "Rules for every thread".

## 4. Nodes and rows

| Thing | What it is | Stepped by | Drawn by |
|---|---|---|---|
| Guest | `Visitor extends Node` (not 3D) over a row of 58 floats in the guest kernel (`GuestDraw`, `scripts/entities/guest_draw.gd`). No `_process` | `ParkSim`, slot guests | `VisitorRenderer`: one MultiMesh per body type, blob shadows |
| Dinosaur | `Dinosaur extends Node3D`, fields over a row in the animal kernel (`dget` / `dset`) | `Dinosaur.herd`, slot animals | `DinoModel` (rigged GLB, bones posed in code) |
| Goat, pig | `Stock extends Node3D` over a row (`sget` / `sset`) | `Livestock` | its own mesh |
| Staff on foot | `StaffWalker` and subclasses (`Cleaner`, `Gardener`, `Guard`, `Surveyor`, `Commuter`), nodes using `Eased` | `Staff` | Person meshes |
| Vehicles | `Vehicle`, `Medic`, `SecurityCart`, `Helicopter`, `Balloon`, nodes | `Vehicle.Fleet`, slot vehicles | their meshes, `WheelSet` |
| Litter | One float per cell in the native map. `ParkMap.litter` returns a snapshot | `Staff` / cleaners | `LitterRenderer` |

- **Who is near:** for animals ask the spatial index, `Animals.K` (`count_near`, `dinos_near`, `Animals.dino_of`), never loop over every animal for that. For guests, `ParkSim.people_at(cell)`.
- **The map** (`ParkMap`, `scripts/world/park_map.gd`) mirrors its arrays into the native library. Code that writes those arrays directly must tell the library, or a check prints `MAP FAIL` (`docs/perf/map.md`).
- Freed nodes: read nodes kept in arrays or dictionaries through `Game.live(x)` (null if freed) before typing them. Assigning a freed node to a typed variable stops the function.

## 5. The native library

- **Source** (`native/src/`): `gdext.zig` (a thin binding of our own, no godot-cpp), `main.zig` (the core class `DinoparkNative` and class registration), the shared core `world.zig`, `rows.zig`, `jobs.zig`, `rng.zig`, then the map (`map.zig`, `map_kernel.zig`, `upkeep.zig`, `height_field.zig`, `erosion.zig`, `route.zig`, `ground.zig`), guests (`guests.zig`, `guest_kernel.zig`), animals (`animals.zig`, `spatial.zig`, `animal_kernel.zig`) and drawing helpers (`draw_kernel.zig`, `tree_kernel.zig`).
- **Build:** `native/build.sh [--safe DIR] [linux|linux-arm|windows|macos|web|desktop|all]` (default linux) writes the shipped ReleaseFast library into `bin/` (git-ignored, never committed) and `bin/dinopark.gdextension`; `--safe DIR` writes a checked ReleaseSafe one into DIR instead, which `run_all.sh` builds and loads for every test but `dinotest` (`FAST=1` runs all on `bin/`; see `docs/native.md`, the build table). Zig is pinned at 0.17.1 in two places that must match: `native/build.sh` and `tools/setup.sh`. The web target is a side module built without Emscripten.
- **Required, no fallback.** `Native.make("Class", version)` (`scripts/util/native.gd`) never returns null. A missing library, missing class or version mismatch prints `NATIVE FATAL ...` and quits (the `refuse` test checks this).
- **Versions** (2026-12-16): core 5, `AnimalKernel` 17 (`Animals.VERSION`, watch rows), `GuestKernel` 8 (`GuestDraw.KERNEL`, animal views, poses and decision budgets), `MapKernel` 16 (`Terrain.KERNEL`, building outlines and swept vehicle turns), `DrawKernel` 1, `TreeKernel` 2 (literals at their `make` calls). When a class's methods or results change, raise its `VERSION` in Zig and the number at its `Native.make` call in the same commit.
- **GDScript references for tests only:** `scripts/map_ref.gd` (`MapRef`), `GuestDraw.*_gd`, `Erosion.run_gd`. `--nativetest` checks millions of library answers against them, so a change to a map rule is made in both `map.zig` and `map_ref.gd`.
- **Threads.** `jobs.each` splits a loop into chunks of 256 rows run on the engine's `WorkerThreadPool` (the library starts no threads). `Sim.threads` is cores minus 2 (1 on the web, `--threads=N`, `--deterministic` forces 1). A chunk writes only its own rows, reads others only if no chunk writes them, collects shared results in per-chunk lists merged in row order, and draws random numbers only from `rng.at(seed, id, tick, salt)`, so any thread count gives the same rows (`--rowsum`, the `threadguests` and `threadreserve` tests). Thread sanitizer: `tools/tsan/run.sh NAME [flags]`.
- More: `docs/native.md` (layout, why Zig, CI), `docs/perf/threads.md`.

## 6. Startup and modes

- `project.godot`: main scene `scenes/main.tscn` (an empty node), autoloads in order `Sim`, `Game`, `Settings`, `Audio`, `Loading`, `Achievements`. `Sim` loads the native core first.
- `scripts/main.gd` builds everything in code. `_ready` parses flags (`--k=v` into `_args`), hands off to the title screen when wanted, picks the save to load, seeds the run, then builds in the loading screen's stages: textures and environment, the island (`Terrain`, generated on a worker), the map (`ParkMap`), the systems (visuals, renderers, `Research`, `Events`, `Staff`, `Medical`, `Security`, `Marketing`, `Livestock`, `Fishery`, `Wildlife`, `Titan`, `Plot`, `Manager`, `Paleontologist`, `ParkSim` last), the park (`_restore` of a save, or a new entrance), the camera, build tool, Hud, menu and player, then the mode's builder (`_build_demo`, `_build_scratch`, `_build_exercise`, `_build_mission`) and the test hooks.
- Gotcha: `Game.mission` and `Game.exercise` are set only in the build stage, so while systems are being created `Game.mode()` reads "reserve" in a mission and "park" in an exercise.
- **Mode rules.** Ask `Game.has(&"rule")`, never a new `Game.reserve` or mission check. `Game.RULES` (`scripts/game.gd`) maps each rule to its modes: money, guests, staff, park_events, advisers, marketing, staff_talk, achievements for park and exercise; story and giant for park only; saving for all but missions; survival, kit, stealth, wary, nights, hunts_give_up, wild_build, all_research for reserve and mission; ailments and outpost for reserve only. A mechanic that differs by mode gets a line there (`docs/concepts/game-modes.md`). One implementation per mechanic across modes: `docs/shared-mechanics.md` records what has been merged.
- **Money** goes through `Game.spend` (refuses when short), `charge` (may go into debt) and `earn`, each with a finance category (operating ones in `INCOME_CATEGORIES` and `RUNNING_CATEGORIES`). `--simtest` and `--savetest` check every day's books and print `LEDGER FAIL` if money moved any other way. Never write `Game.money` outside tests.

## 7. Saves

- JSON in `user://saves/<slot>.json` (on Linux `user://` is `~/.local/share/godot/app_userdata/Dinosaur Park/`). The first line is a head (name, summary, time, version, park id, cells), so the save list reads fast. Writes go to a `.tmp` file renamed into place.
- `SaveSystem.collect()` settles the tick and restores eased nodes, then gathers each system's `to_dict()`: terrain, map, game, buildings, dinosaurs, research, events, staff, security, marketing, livestock, fishery, wildlife, plot, manager, paleo, exercise. **Guests are not saved.** `main._restore` gives each system its `from_dict`.
- `SaveSystem.VERSION` is 10. Versions 2 to 9 are migrated step by step on load, older or newer ones are refused. A change to the format raises the version and adds a migration step. New state goes into its owner's `to_dict()` / `from_dict()` and, if it matters, `main._checksum()`.
- Unlimited named slots, `autosave` at each day's end (gathered on the main thread, written on a worker), export and import as text (import never overwrites), missions never save. Loading on screen is staged behind the loading screen (`--staged` headless).
- Tests: `savetest` (checksum across a save and reload), `stagedsave`, `migratetest` (a real version 2 save, `tools/test/fixtures/v2_park.json`), `slottest`, `loadtest`, `loadclose`. Run the whole suite after any change to saves.
- `assets/parks/showcase.json` and `mission_summit.json` are Matt's own edited saves: never regenerate or overwrite them unless he asks.

## 8. Where things live

Paths under `scripts/` (`e/` = `entities/`, `w/` = `world/`, `ui/` = `ui/`). `CLAUDE.md`, "Layout", has more detail on several of these.

| Area | Files |
|---|---|
| Island, terrain | `w/terrain.gd` (generator, height field), `w/erosion.gd`, `w/rocks.gd`, `w/grounds.gd` (grass length, gardens), `season.gd` |
| Grid, paths, roads, fences | `w/park_map.gd` (`ParkMap`: cells, paths, roads, track, regions, path graphs, `VIS_CHUNK` 32), `w/fence_part.gd`, `w/gates.gd`, `w/bollards.gd` |
| Drawing the world | `w/park_visuals.gd` (trees and fences per chunk, far forest), `w/clutter.gd`, `w/effects.gd`, `w/building_draw.gd` (far buildings), `w/litter_renderer.gd`, `w/visitor_renderer.gd`, `main._update_sky` |
| Guests | `e/visitor.gd`, `e/guest_draw.gd`, `park_sim.gd` (arrivals, stepping), `e/party.gd`, `e/crowd.gd`, `e/needs.gd`, `e/taste.gd`, `bus_lines.gd`, `shop_items.gd` |
| Staff | `staff.gd` (crews, jobs, payroll), `shifts.gd`, `e/staff_walker.gd` and subclasses, `e/jobs.gd`, `security.gd`, `e/park_manager.gd` (Dave on foot) |
| Vehicles | `e/vehicle.gd`, `e/drive.gd` (`Drive`: steering, `manual()` for the player), `e/garage.gd`, `e/seating.gd`, `e/wheel_set.gd`, `e/rotorcraft.gd`, `e/helicopter.gd`, `e/medic.gd`, `medical.gd` |
| Dinosaurs | `e/dinosaur.gd`, `e/dino_model.gd`, `e/dino_feet.gd`, `e/dino_routine.gd`, `e/water_habitat.gd`, `e/flight.gd`, `e/predation.gd`, `e/breeding.gd`, `e/herds.gd`, `e/nest.gd`, `e/carcass.gd`, `e/animals.gd` (rows, `Animals.K`), `wildlife.gd` (ecology, `ECO` figures), `exhibit.gd` |
| Livestock, fish | `livestock.gd`, `e/stock.gd`, `fishery.gd` |
| Research | `research.gd`, `paleontologist.gd` |
| Events, marketing, story | `events.gd` (weather: test `Events.is_stormy()`), `marketing.gd`, `plot.gd` (journal, story goals), `e/titan.gd` (the giant), `staff_story.gd`, `speech.gd` |
| Advisers | `advisor.gd` (base), `manager.gd` (Dave), `paleontologist.gd` (Paula), `dave.gd` + `dave_brain.gd` (typed questions), `ui/portrait.gd` |
| The owner | `e/player.gd` (walk mode, pack), `e/owner_body.gd`, `e/survival.gd`, `e/ailments.gd`, `e/rifle.gd`, `e/axe.gd`, `e/spear.gd`, `e/snare.gd`, `e/camp.gd`, `e/campfire.gd`, `e/strike.gd`, `e/outpost.gd` |
| Interiors | `w/interior.gd` (`ROOMS`, `COUNTERS`, `ROLES`), `w/interior_guests.gd`, `e/employee.gd` |
| Missions, exercises | `missions.gd`, `mission_bot.gd`, `exercises.gd`, `runs.gd`, `goal_mark.gd`, `dev_edits.gd` |
| Saves, achievements | `save_system.gd`, `achievements.gd` |
| UI | `ui/hud.gd` (status, dock windows `_fill_*`, build bar `_make_categories`, inspector, advice cards), `ui/menu.gd` (Esc menu and title tabs, `Menu.CONTROLS`), `ui/ui_kit.gd` (`UiKit`: tables, bars, `modal`, `clear`), `ui/title.gd`, `ui/minimap.gd`, `ui/loading_screen.gd`, `ui/survival_hud.gd`, `build_tool.gd`, `camera_rig.gd` |
| Input, settings | `keys.gd` (`Keys.ACTIONS`), `settings.gd` (`PRESETS`, saved in `user://settings.cfg`), `audio.gd` |
| Looks | `util/looks.gd` (the few shared materials), `util/tex.gd` (painted texture arrays), `util/mesh_builder.gd` (code-built meshes), `util/park_art.gd` (imported meshes), `shaders/` (`common.gdshaderinc`: globals, `srgb_to_lin`, `tex_to_lin`, `hemi`) |

**Data** is constants in `scripts/game.gd`: `SPECIES` (in research order), `BUILDINGS` (56 types), `DIG_SITES`, `PALEO`, `TECH`, `OBJECTIVES`, `RULES`. A building entry always has `name, kind, cost, upkeep, size, color, desc` and may have `serves`, `price`, `also`, `items` (shop items, read by `ShopItems`), `salaries`, `unique`, `hidden`, `scenery`, `taste`, `any_side`, `walks`, `tend`, `garage`, `balloon`.

The largest files, to read in parts: `main.gd` 5,300 lines, `ui/hud.gd` 4,900, `e/dinosaur.gd` 4,100, `e/visitor.gd` 3,700, `w/park_map.gd` 3,200, `build_tool.gd` 2,400, `e/player.gd` 2,200.

## 9. Recipes

Before writing a mechanic, look for one that already does the job and extend it (`docs/shared-mechanics.md`).

- **A building type.** An entry in `Game.BUILDINGS`. Its `kind` in `Hud._make_categories`, and in `Staff.CREW` / `WALKERS` / `ROLE_NAMES` if staffed. A model branch in `Building._make_mesh` (`mb.add_art(type)` for an imported model, or an `_m_` builder in code; a model not named after the type goes in `ParkArt.BUILDING_ART` and `Loading.ALSO`). If research gates it, a `TECH` entry's `"unlocks"`. A room or counter in `Interior.ROOMS` / `COUNTERS` / `ROLES`, or the open-air list in `main._interior_test` (`--buildings --interiortest`). Its build-menu picture (`--bakeicons --only=ID`, checked by `--icontest`). Its names in Dave's `ALIASES` (`tools/dave/questions.py`, then retrain, `docs/dave.md`). Notes: `docs/concepts/buildings.md`, `building-art.md`.
- **A species.** A `Game.SPECIES` entry in research order, an `embryo_<sp>` in `PALEO`, its weight at a dig site, its figures in `Wildlife.ECO`. The model through fal, `tools/rigging/fit.py` and `rig.py` (`docs/models.md`), then `DinoModel.WARMTH` / `BODY` / `GRAZE_PITCH` / `GAITS`, `Audio.CALLS`, `saw_<sp>` speech lines, Dave's aliases, a picture. `--demo --bakehits` after any mesh change. Notes: `docs/concepts/dinosaurs.md`, `research.md`.
- **A mode rule.** A line in `Game.RULES`, read with `Game.has(&"rule")`. `--menutest` fails if code names a rule that is not in the table.
- **A key.** An entry in `Keys.ACTIONS` (`id: [label, [contexts], [KEY_...]]`), read with `Keys.hit(keycode, id)` / `Keys.held(id)`, named in text with `Keys.short(id)` / `Keys.label(id)`, and a row in `Menu.CONTROLS`. Never test a keycode directly. `--demo --keytest`.
- **A setting.** A `var` and its name in `Settings.KEYS` (or `AUDIO_KEYS`); a graphics option also in `GRAPHICS` and every `PRESETS` entry. An `_option()` row in the menu tab that calls `Settings.set_value`, and a listener of `Settings.changed` that applies it (`main._apply_settings`, `Audio.apply_settings`, `BuildingDraw.apply_settings` ...). Anything new and costly goes behind a setting.
- **A test.** Section 11.
- **Player-facing text.** American spelling, no semicolons, "carnivore" and "herbivore", direct and short. One guest is "he" or "she" (`he()`, `him()`, `his()`), never "they". A spelling fix to a spoken line also updates `assets/speech/index.json` and the clip's hash in `tools/speech/manifest.json`.

## 10. Drawing and performance

- **Targets** (Matt): 60 fps on a mid-range PC, the reference being Matt's gaming laptop `dellpc` (i7-9750H, GTX 1660 Ti; older notes call it `omarchy`), mainly in first person. At least 30 fps everywhere, the Low preset on the old laptop `mjapc` (i7-10510U, Intel UHD) included. Do not chase 60 on weak hardware. Measured 2026-12-13 (`docs/perf/rendering.md`): `dellpc` Low 211, Medium 169, High 152, Ultra 110 fps over the first five shots; `mjapc` Low 72.6 fps, 1% low 34.1.
- **Presets** (`Settings.PRESETS`, Medium the default): shadows, msaa, render scale, view distance (240, 380, 560, 850 m), clutter (grass cards 0, 45, 70, 100 m: Low has none), water, effects, glow, surface detail (detail textures and bump maps), model detail (level-of-detail thresholds, near radii, foot placement off at Low).
- **The look**: the few shared materials of `Looks`, painted texture arrays from `Tex`, low-poly meshes, merged meshes and MultiMesh. Anything spread over the map is chunked and culled (trees and fences per 32-cell chunk, clutter per 16). The Compatibility renderer's traps (no depth fog, colors converted in shaders, flipped back-face normals, ambient light done in shaders) are in `CLAUDE.md`, "Rules".
- **Measuring**: `./play --benchmark[=all|N]` on real hardware (six camera shots, report in `user://benchmarks/`), `--framecost=N` (`COST` lines per system and `COST spike` lines for the slowest frames), `--rendercount` (draw calls and triangles kind by kind), `tools/profile/instrument.py` (times every function in a copy of the project). A cloud container renders in software (about 2 fps): fine to check that something draws, useless for frame rates, so compare per-system `COST` lines there.
- Screenshots in a container: the `xvfb-run` command in `CLAUDE.md`, "Testing" (keep runs near 130 frames, one at a time).

## 11. Tests

- **Which to run** (`CLAUDE.md`, "Testing"): after each change `tools/test/run_all.sh -q` plus your area's tests (`-k 'name1|name2'`); the whole suite (128 tests) before the push that finishes a piece of work and after any change to saves, the tick or the native library's contracts. CI runs the whole suite on `dev` every night (07:00 UTC) and on demand.
- **The runner.** `run_all.sh [-q] [-j N] [-k PATTERN] [-u] [godot]` builds the native library (skip with `NO_BUILD=1`), runs tests in parallel (cores, at most 8, about 0.9 GB each), longest first by `tools/test/durations.txt` (`-u` rewrites it), each with its own `XDG_*` folders so no test touches real saves or settings. A test passes on exit status 0, its PASS line present and no `FAIL` or `SCRIPT ERROR` in its log. Before the tests it imports the project if `.godot/global_script_class_cache.cfg` is missing or older than any `.gd`, and stops if that import fails. Logs: `${TMPDIR:-/tmp}/dinopark-tests/run.XXXXXX/<name>.log` (a folder per run, printed at the end; over 1 MiB of output fails a test). Limit 900 s a test. The script's exit status is the number of failures.
- **A `TESTS` line** is `name | game flags | PASS pattern` (the pattern defaults to `NAME PASS`). Special flags: `SCENE path` (a scene by itself), `SAME F1 F2 flags` (the same `--ticks` run at two frame rates must print the same `TICKS` line; `60:--threads=1` adds a flag to one run), `REFUSE` (must stop with `NATIVE FATAL`), `SHELL path` (a repository script).
- **Writing one.** A test is a node script `scripts/<name>_test.gd` (short example: `scripts/lodge_test.gd`): `_init(main)` keeps the main node, it acts at given frames or ticks, prints `NAMETEST PASS` or `NAMETEST FAIL: ...` and calls `get_tree().quit(0 or 1)`. Hook it in `main._ready` with `if _args.has("nametest"): add_child(_test_script("name_test").new(self))`, never by class name (named scripts compile at every start of the game). List the flag in `main.gd`'s header and in `docs/testing-flags.md` or the area's notes, add the `TESTS` line, run `-u` once. New tests count ticks (`--ticks=N`, `Sim.tick`), not frames. A test that relies on the global generator seeds its own stages (`Animals.seed_all(n)`).
- A short test spends about 4.5 s compiling scripts and 3 s building its park, so a new check that needs the same park belongs in an existing test.
- **Balance runs** (not pass/fail): `python3 tools/test/reserve_runs.py --days 40 --seeds 1-4 -j 4` (reserve ecology, summary in `$TMPDIR/dinopark-reserve`); economy against `--scratch`, never `--demo`.
  Use a separate `--out DIR` for each comparison. The tool writes `summary.md` and `days.csv` even when a seed fails or times out. Check the exit status and each day's `runs` count. Daily figures include valid days from interrupted logs. Extinctions and average kills use only complete runs of equal length. If all seeds fail before day one, the CSV contains just the header. Use `python3 tools/test/reserve_runs.py --summarize DIR` to rebuild reports from all numbered seed logs there. For old logs without failure markers the longest intact run sets the comparison length.
- **Reading CI** from a Claude cloud container: `gh api repos/matt-azar/dinosaur-park/commits/<sha>/check-runs` and `.../check-runs/<id>/annotations` (each failing test is an annotation; logs are the `test-logs` artifact). Elsewhere the Actions tab works.

## 12. Tools, assets and builds

| Tool | What it does |
|---|---|
| `dinopark-agents` (`tools/agents/agents.sh`) | Matt's command for the agents on both PCs: what they are doing, `start`, `stop`, `stop now`, `watch` |
| `tools/agents/setup.sh` | One command that sets up the watcher, herdr and the status pane on `mjapc` and `dellpc`, from either; run it again to update them |
| `tools/agents/status.sh` | Shared claims, each agent’s latest commit in 24 hours, backlog counts, the next four open items and live watcher runs |
| `tools/setup.sh` | Godot, Zig, native library, import. `--meshopt` (meshoptimizer for model tools, then `source ~/.config/dinopark/env`), `--speech` (Kokoro voice model), `--all`, `--no-import`, `--no-native` |
| `tools/test/` | `run_all.sh`, `durations.txt`, `reserve_runs.py`, `fixtures/` |
| `tools/environment/` | fal model pipeline: `model.py NAME` (reference image, then mesh, fit, `clean.py`, import, pack into `assets/environment/NAME.res`; stops after the reference until run again), `generate.py`, `prompts.json` (the art direction), `README.md` |
| `tools/rigging/` | `fit.py` (fit a fal dinosaur), `rig.py` (bind to the runtime skeleton), `check.tscn` (the `rigtest`) |
| `tools/people/`, `tools/landscape/` | crowd and owner meshes (needs Blender), the distant tree atlas |
| `tools/sound/`, `tools/music/`, `tools/speech/` | synthesized sounds, menu music, spoken lines (`lines.json`, `manifest.json` hashes so unchanged clips are skipped). `docs/sound.md` |
| `tools/dave/` | trains Dave's question classifier (`assets/dave/`). `docs/dave.md` |
| `tools/desktop/build.sh [--only linux\|windows\|macos] [--push]` | desktop exports into `export/desktop/` (needs Godot's export templates), `--push` through butler to itch.io. `docs/desktop-build.md` |
| `tools/web/build.sh` | browser export and zip in `export/`. `docs/web-build.md` |
| `tools/profile/`, `tools/tsan/` | function timing in a project copy, thread sanitizer |
| `tools/store/` | store shots and the itch.io cover (`--shots=...`, `cover.py`) |

`tools/agents/setup.sh` does all of this on both machines. Keep one `dinopark-agents` workspace per host in herdr. Leave the watcher’s local run tabs in place and open a separate pane beside them. From the clone on `dellpc`, run `tools/agents/status.sh --host mjapc`. Omit `--host` for local runs only or repeat it for more machines. Each remote host needs working noninteractive SSH and a known host key. A failed connection gets one line and the other hosts still appear.

The pane refreshes every five seconds. Use `--every 15` to slow it down, `--once` for one snapshot, `--repo PATH` to read another clone and Ctrl-C to stop. It fetches `origin/dev` without checking out files. Claims include cloud work. Their ages come from the last commit that changed each line. The runs section reads each host’s `~/.local/state/dinopark-agents/` (override with `DINOPARK_AGENTS_STATE` on that host). Only live watcher processes appear, with elapsed time, tab if present and the last log line.

The status pane warns when a ranked item has conflicting owners, a claim is missing from either list, or agents claim overlapping paths. Use the item ID first in the area field and put repository paths in backticks. The check recognizes folders and a single brace group such as `scripts/{staff,shifts}.gd`. Older claims without item IDs still reserve their paths. Review warnings for shared files by hand.

Matt asked about unresolved claims on 2026-12-16 UTC (item-45). The pane warns separately about two hours without a signed commit on dev and a missing live run on a host it can read. A watcher run can switch items, so the pane checks its agent name. It also flags owners on open or waiting items and open handoffs whose linked items are done or gone. Include the item ID in a handoff title so the pane can still identify it after the backlog entry goes away. Check the evidence before releasing a claim.

The watcher first reserves the item with a fast-forward push from a temporary Git index. A competing push cannot start a second worker on that snapshot. The clone's files and index are untouched. The prompt must match the exact token on the provisional claim, then replace it with file ownership before any edits. Only the dispatching watcher can return its exact, untouched reservation after a failed launch. A dirty clone needs review. Use the [backlog rules](handoffs/assignments.md#how-work-reaches-you) for manual claims, retries and stale claims.

The watcher counts starts in each agent's `.started` file. If a watched run ends with a claim still in its name, `.resume` records one pending or attempted recovery. That run counts toward the start limit and can continue unfinished edits in its clone. A quick failure still pauses the agent until an explicit `tools/agents/watch.sh --retry AGENT`. A claim left after recovery gets a warning and needs review. Run `python3 tools/agents/test_watch.py` and `python3 tools/agents/test_claims.py` to check both tools in isolated repositories.

Add `--metrics` to `tools/agents/status.sh --once --host mjapc` to see seven days of local and reachable remote counters. They come from `dispatch.tsv` and `suites.tsv` in the watcher state directory. Launch counts include attempts. A race is a concurrent update on dev. Repeated inputs count stable runs with identical source, binaries, tool versions, platform and selected tests. Intentional reruns also count. Suite lock time is measured by `tools/test/suite.sh` on shared machines. There is no lock in cloud runs.

To check a proposed claim locally, stage both handoff files and run `tools/agents/status.sh --check-claims`. It reads the Git index without fetching or contacting other hosts. Exit 0 means the lists agree, 1 reports conflicts and 2 means the check could not read the lists. Another agent can still push first. Rebase onto the latest `dev`, resolve any competing claims and confirm your push succeeded before editing code.

Python tools run through `uv run --with ...`.

**fal models.** In a Claude cloud container the network proxy adds the fal key. Anywhere else export your own `FAL_KEY`. Spend on models Matt asked for, ask him before any other. Only the reduced, game-size model is committed: the dense source GLB and the reference image are kept outside git (`/mnt/project-files/art-sources/` and `art-refs/` for Claude threads; elsewhere keep them outside the repository and say where in your handoff). Art direction: `docs/concepts/building-art.md`, `tools/environment/README.md`.

**Assets.** `assets/environment/` (imported meshes and textures), `assets/models/` (12 rigged dinosaurs plus `.hits` hit shapes from `--bakehits`), `assets/people/`, `assets/icons/build/` (baked menu pictures), `assets/sounds/`, `assets/speech/` (3,600 clips), `assets/dave/`, `assets/parks/` (Matt's showcase and Summit Run saves), `assets/staff/` and `assets/outpost/` (hand-written story data). Generated assets are rebuilt with their tools, never edited by hand.

**Not committed:** `bin/` (native builds), `export/`, `.godot/`, `*.import` (except the listed asset ones), `native/.zig-cache/`, `tools/speech/cache/`, `override.cfg`. No git LFS: keep committed files small (the largest is 4.4 MB).

**Builds.** Export presets: Web, Linux, Windows, macOS. The browser build has no voices, no threads, islands up to Medium (192 cells, `Edition.WEB_MOST_CELLS`) and other cuts (`--asweb` makes the desktop game behave like it). itch.io limits: web 200 MB a file, 500 MB unpacked, 1,000 files; downloads 1 GB a file. The browser build never constrains the desktop game: a feature may be missing or slower there.

## 13. Working with Matt

Matt owns the game and decides gameplay. These are his standing rules beyond `CLAUDE.md`'s:

- **Be proactive and assertive.** When there is clearly a better way to get what he is after than the literal reading of his ask, say so up front and recommend it.
- **Decide what can be undone, ask about what cannot.** Commit and push to `dev` without asking. Ask first before anything that cannot be undone or leaves the repository (merging to master, publishing builds, spending on fal for something he did not ask for).
- **Choices are put in player terms.** When asking him to choose, describe what the player would see and feel, not code terms. One question with a recommendation beats a list. Record the calls you made without him under "Choices made" in your handoff.
- **Writing.** Story text is plain and unsentimental (the owner's journal is a terse log of facts and decisions), never melodramatic. Dialog is not reworded.
- **Economy** is due for one large re-tuning pass later: leave starter income alone unless asked.
- **Exercises:** no effort or questions on them for now.
- **Missions** start in third person as an animal and first person as the owner. V switches views.
- **Merging `dev` into master** happens only when Matt asks: one pull request from `dev`, with a merge commit (not squash) so `dev` stays an ancestor.
- **Size work to one deliverable** (a few hours), push in working stages, write the handoff file, and stop at a clean point rather than carrying a long session on. Never stop part way with failing tests.

## 14. Where the work stands (2026-12-16)

- [Active claims](handoffs/ACTIVE.md) and the [ranked backlog](handoffs/assignments.md#backlog) give current ownership and prerequisites. The [integration review](perf/parallel-review.md) covers the December 16 changes. [Vehicle checks](testing-flags.md#vehicle-overlap-checks) include the remaining pedestrian diagnostic.
- **Handoffs:** `docs/handoffs/`, one file per piece of work that is open or finished and not yet reviewed (`tools/agents/handoffs.sh` lists them; how they are folded into the docs: `docs/handoffs/README.md`).
- Use the [performance notes](perf/handoff.md) for the original December 12–13 measurements. The [current port list](perf/zig-todo.md) and [guest measurements](perf/guests.md) distinguish changes that saved time from those whose timing remains inconclusive.
- **Shared mechanics:** the merge series and Matt's open gameplay choices are in `docs/shared-mechanics.md`.
- **Release:** `master` was last merged from `dev` on 2026-12-14 (PR 36). The browser zip and the itch.io cover are built. Desktop builds for itch.io go through `tools/desktop/build.sh --push` (`docs/desktop-build.md`). Building or publishing either waits for Matt's word.

## 15. Known stale spots in the docs

The list found while writing this file was fixed on 2026-12-14 (Codex and Grok Build, dev 906d9ca to 3293299). What is left:

- About 30 older tests count frames, not ticks. Fine for them, but new tests count ticks.
- Older handoffs in git and commit messages call `dellpc` `omarchy`.

## Agent tool checks from December 15–16, 2026

- **Open for Matt.** Refresh both installed copies with `tools/agents/setup.sh` from updated dev for item-45 recovery, item-53 reservations and metrics. Installing the watcher alone on each host with `tools/agents/watch.sh --install` leaves the status pane untouched. Check the two-host herdr layout with `tools/agents/status.sh --host mjapc`.
- Matt requested the shared pane on December 15 at 18:50 UTC. Codex@cloud-35d9 chose a single revision per refresh, a warning on cached data, a six-second SSH limit and the final 4 KiB of each log with terminal controls stripped. Editing a claim resets its displayed age. The staged check cannot see competing unpublished changes. Codex@dellpc's recovery checks read the first eight lines of handoffs and allow a shared note to stay open while any linked item is unfinished.
- For reserve reports, Codex@cloud-35d9 checked island 7 with `python3 tools/test/reserve_runs.py --days 1 --seeds 1,2 -j 2 --out DIR`. The two day-one herbivore counts were 71 and 69, mean 70. A one-second limit returned 1 with no daily rows. Offline summaries cannot detect a batch of old logs all cut cleanly at the same earlier day. Repeat the fixtures with `python3 -B tools/test/test_reserve_runs.py`.
