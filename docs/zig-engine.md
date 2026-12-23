# Dinosaur Park engine and source map

[Build, run and view a park](game-guide.md). The headless executable can start an island from a seed, load a real demo or showcase, advance time, choose routes for guests and animals, query the ground and save the resulting world. The optional SDL3 viewer uses that same state. The [shipping reference](versions.md) is preserved separately.

See the [standalone roadmap](standalone-roadmap.md) for the five completed milestones and release qualification. The [clean build guide](standalone-build.md) covers source-only builds, the title parks, packaging and reinstallation. The [feature inventory](engine-parity.md) links each system to its checks and limitations.

## Standalone source layout

[Dinosaur Park](versions.md) builds at the repository root. [build.zig](../build.zig) declares the build steps. [build.zig.zon](../build.zig.zon) declares the package, Zig 0.17.1 minimum and zero external Zig package dependencies. The shipping reference is preserved on [shipping/godot](versions.md).

| Directory | Responsibility |
|---|---|
| [core](../src/core) | Local reusable code. The typed command queue, PNG decoder, GLB reader and model data compile using only Zig and its standard library. |
| [integration](../src/integration) | The 15 Hz clock policy, catalog validation, pack format, resource ownership and desktop lock. These retain game formats and limits. |
| [game](../src/game) | Simulation order, game events, progression, dinosaurs, wildlife, visitors, staff, buildings, economy, research, vehicles, missions, survival, player, advisers and authored openings. |
| [world](../src/world) | Island generation, world grid, routes, terrain tools, weather and gate behavior. |
| [presentation](../src/presentation) | Park visuals, rendering, animation, audio and platform sessions. The rendering layer still knows the park's visual rules. |
| [ui](../src/ui) | Management windows, HUD, office desktop and games, shared text and controls. |
| [saves](../src/saves) | Park records, checkpoints, slot identity and recovery. The [0.3 importer](import-saves.md) (`src/import_park.zig`) is used by Load park and the `importer` tool. |
| [tests](../src/tests) | Cross-system benchmarks and test roots. Most focused tests live beside the code they cover. |
| [kernels](kernels.md) | Local `park` module. Map queries, routes, jobs, storage, RNG, animals, guests and pose math. |

The local core is a first extraction boundary. Some low-level code remains mixed with game policy, particularly the map, entity registry, financial categories and renderer. Move each general capability after separating those policies and comparing both hosts.

From the repository root run `zig build test-core` to compile the isolated root. Its module has no game imports or SDL. The same check is required by `zig build test`, which the normal engine test runner invokes. Keep new reusable code reachable from [the isolated root](../src/core/root.zig) and put game decisions in the consumer.

## Repository layout

| Path | Purpose |
| --- | --- |
| [src/main.zig](../src/main.zig), [src/view.zig](../src/view.zig), [src/web.zig](../src/web.zig) | Headless simulator, desktop viewer and browser entry points |
| [data/](../data) | Editable catalog, generated rules, model metadata, scenarios and examples |
| [assets/](../assets) | Artwork, models, audio, staff, dialogue, fonts and licenses |
| [tools/](../tools) | Local launchers, offline import, asset preparation, packaging and automation |
| [tests/](../tests) | End-to-end scenarios, headless suite and fixtures. Internal Zig tests and viewer instrumentation live with their modules in src and data. |

Run `zig build`, `zig build test-core` or `zig build test` here. The [launcher](../view) prepares the desktop SDK and assets. See the [play guide](game-guide.md) and [build guide](standalone-build.md).

The simulator and hosts import `park` from [src/kernels/standalone.zig](../src/kernels/standalone.zig) and `content` from [data/root.zig](../data/root.zig). The latter provides the shared catalog types and embeds approved inputs from its own module directory. The game defines settings validation in [integration](../src/integration/settings.zig) because it depends on the simulation clock. The kernel and core modules stay independent of the hosts.

## Compile-time checks and lookups

On December 17, 2026, Codex implemented three changes at Matt's request. Run `zig build test` after editing these layouts.

- [Player slots](../src/saves/slots.zig) use one ordered list of integer fields for reading and writing. Both DPSLOT versions retain the 264-byte header. The compiler checks its size and the tests check known checksums to catch swapped fields of the same width.
- [Dinosaur growth](../src/game/dinosaurs/dinos.zig) reads and writes nine consecutive collision dimensions in the [animal row](../src/kernels/animals.zig). The compiler checks the type and position of each dimension before the code can use the row as an array.
- [HUD icons](../src/ui/font.zig) use a static map from name to texture rectangle built from the [generated atlas](../src/viewer/atlas.zig). The test walks the original grid in order. Unknown names still draw nothing.

## Geonomos: the core apart from the game

Production uses the [local kernels](kernels.md), [core](../src/core/) and game modules. The core must build and test without game code. Keep species, content, simulation rules, missions and presentation specific to Dinosaur Park here. Run `zig build test-core` for the independent core.

[Geonomos](handoffs/geonomos.md) remains a separately tested candidate. Record exact revisions, compatibility evidence, license review and rollback in the ledger. Flag changes to `src/kernels/rng.zig`, Zig 0.17.1 or the `park` import before integration. Keep local implementations and production dependencies unchanged until Matt approves adoption and removal.

## Choosing which behavior to keep

Use [Godot 0.3.1](versions.md) for prices, feature scope, art, layout and interactions. Follow the same task in both games. Reproduce the issue before changing a rule, assess the effect on the player and document intentional improvements in [engine changes](engine-changes.md). For changes within the current game, compare seeded runs, command results, events and [checkpoint bytes](testing-flags.md). Reproducing an old implementation or file format is optional.

## Launch into a park

Run `tools/view.sh` for the [standalone title](game-guide.md#start-at-the-title). A single window retains its art and device between visits. The title has a live animal exhibit and no simulation. The island picker samples the real terrain generator on one worker, discards superseded previews and passes the exact unsigned seed and size into creation. Once a park is chosen, the session owns the checkpoint storage and the simulation. Returning to the title releases that session, stops its workers and clears resident poses and scenery. Continue and Load share the player slot store.

A normal park uses the research locks and opens with the adviser welcome. Sandbox is an explicit choice. A reserve starts paused for a choice of stocking. Select missions at the title. The [challenge controller](../src/game/missions/scenario.zig) owns the rules, briefing, clocks and results. Missions do not write in-progress park slots. The separate [profile](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-achievements.md) keeps achievements and fastest official times.

## Start from a seed

[Island creation](../src/world/island.zig) uses the game catalog and seed. The [heightfield](../src/world/generation/terrain.zig) uses warped noise, a tilted mountain range, a basin and a coastal shelf. A gently sloping approach leads inland from the south shore. The four corner heights decide which cells contain water. Native region flooding separates the sea from fresh water. The [climate](../src/world/generation/climate.zig) ranks the ground from dry to lush, so every island has savanna, meadow and forest in steady shares. [Plants](../src/world/generation/forest.zig) grow in layers by climate, altitude, slope and distance to the sea, and contend for room tallest first. Each cell has separate random streams for placement and shape. The save keeps the climate (`CLM1`) as soil dampness only. The [ground a player sees](../src/presentation/soil.zig) also reads the trees and heights of the moment, so a planted wood greens dry grass and a raised mountain turns to rock. The result is repeatable within a build. The terrain formula is independent of Godot’s FastNoiseLite implementation.

[The map writer](../src/world/world_grid.zig) records the source layers and computes ground, road and region samples on the settled map. A new park starts at tick zero with a fresh registry, no entrance and no residents. Its `DPSAVE02` checkpoint includes a `CAT1` section with the original JSON after `DIN1`. Loading checks the map scale, water level, size and animal clock against the saved catalog. Earlier captures and `DPSAVE01` files still run without a catalog.

## Reading historical captures

Use `tools/run.sh starter --save starter.save` or `tools/run.sh showcase --save showcase.save` for a current park. The following format describes trusted reference captures from the [shipping snapshot](versions.md). That revision contains the exporter. The current game builds its parks directly from seeds and recipes.

`DPARK002` starts with an eight-byte identifier and three little-endian u64 values for seed, tick and graph version. Each section has a four-byte tag and u32 payload length. A SHA-256 digest covers all previous bytes. Readers check the envelope, order, sizes and a 128 MiB file limit. The digest detects damage. Use files from trusted sources.

| Section | Captured inputs | Standalone work |
| --- | --- | --- |
| MAP1 | Height grid, water, roads, paths, bridges, barriers, gates and probes | Load the native map, rebuild derived data and check heights and reach |
| RTE1 | Endpoints, travel modes, weights and expected answers | Run A* and check path cells, cost and number expanded |
| SCN1 | Tree, rock and building placements, shapes, dimensions and color | Place models or their stand-ins in the optional viewer |
| ENT1 | Typed handles, staff, vehicles, passengers and group links | Check membership, reuse empty rows and project traffic |
| GST1 | Guest rows, remaining routes, traffic, tuning and reference events | Run needs, movement, following, separation and crowd indexing |
| DIN1 | Dinosaur rows, plans, feeder access, tuning, livestock, pasture and reference events | Update the herd, move animals and choose new behavior |

The first `DPARK001` captures have only MAP1, RTE1 and GST1. The CLI can still replay them. DIN1 can also read the first dinosaur captures made without its livestock data (LIV1, or LIV2 since grass has its own clock).

## What is shared?

The [park module](../src/kernels/standalone.zig) uses [owned buffers](../src/kernels/owned.zig) and a Zig worker pool across the game. A search result expires on the next query. Keep one search object per worker and dispose of it before replacing the map.

One process runs one world at a time. The host keeps the input buffer alive for immutable map and scenery sections, releases the guests and animals and shuts down the native world after use. The viewer interpolates positions and draws the skeletons without making decisions for the simulation.

### Reference replay and autonomous steps

`verify` exercises 60 ticks of guest and animal kernels. Guest verification holds vehicle traffic fixed. Dinosaur verification replays movement commands on detached rows. The checker compares event order and samples positions, fields, turns and remaining routes at ticks 1, 15, 30, 45 and 60. These checks guard shared code when changing a host or the scheduler. They do not require new Zig decisions to imitate every game decision.

`run`, `pace` and the viewer use [Simulation.step](../src/game/simulation/simulation.zig).

1. Advance the 15 Hz clock. In a generated park, update staff, vehicles and passengers. Rebuild traffic from visible vehicle records. Run guest needs, movement and indexing. In a generated park, leaders choose destinations for the whole party. Imported walkers prefer less crowded cells 8–16 steps away. Fences, bollards, crossings and bridge direction constrain movement.
2. Advance animal needs, hunger, thirst, age and growth. Schedule decisions and use seed, identity, tick and purpose for repeatable choices. Execute body-aware routes, remember blocked destinations, find water, sleep, eat, hunt or scavenge. The animal code also handles live feeder supply, livestock flight, grazing and carcass decay.
3. Synchronize the registry with the new guest and dinosaur positions. After every hunter has finished eating, release depleted carcasses, clear references and invalidate their handles. Event and route counters describe this invocation. They do not affect future decisions.

A hungry dinosaur once pursued the same animal for 232 seconds until it died. The standalone simulator uses the game's `Wildlife.CHASE` and `HUNT_REST` values in parks too. A stalk and chase share 32 seconds across route changes. A failed hunter can drink and scavenge during its 45-second recovery. Severe thirst interrupts a pursuit only when thirst is also above hunger, matching 0.3.1.

[Clock.frame](../src/integration/clock.zig) accumulates elapsed nanoseconds multiplied by speed and tick rate. Each billion units starts a tick. Pause preserves the pending fraction. Stall recovery runs at most eight ticks per frame, discards excess whole ticks and retains the fraction.

[Jobs](../src/kernels/jobs.zig) partitions work into fixed groups of 256 rows. The standalone pool reuses Zig threads across ticks. The caller and each active helper take an initial chunk. They share the remaining chunks and merge results in row order. The caller waits for all completions before changing state or reusing buffers. Nested work runs in order.

## Checkpoints and lifetimes

[Standalone saves](../src/saves/save.zig) start with `DPSAVE01` for imported parks and `DPSAVE02` for generated parks. Both use `DPSAVE03` after accepting commands. They store the map, a CLK1 section with fractional tick, speed and pause state, scenery, entity pools and current guest and animal state. They omit the reference answer streams. Live routes, active body turns, feeder timers and pasture changes survive a restart. After writing and synchronizing a temporary file, the CLI publishes it without replacing any existing name. A save can move to a new machine without the original capture. Normal player saves do not use this format.

The [registry](../src/game/simulation/entities.zig) uses kind, slot and generation. Guest and dinosaur slots are native row numbers. Removing a resident clears links to the expired handle. Reuse takes the lowest available slot with a new generation. An exhausted generation retires its slot. The loader checks that typed links, guest motion, herd positions, visible traffic and occupied rows agree. A stale handle cannot remove a new occupant. [Population](../src/game/simulation/population.zig) handles admission, hatching, removing residents and unloading a vehicle.

## Boundaries

- Generated parks run decisions, room bookings, paid service, dispatch, repairs, safari routes, bus trips and balloon flights. A historic capture can preserve positions and links without the booking, work and route records needed to reconstruct a whole visit. Use a generated park for gameplay checks.
- [Wildlife](../src/game/wildlife/) shares movement, senses and growth between parks, [reserves](../src/game/survival/reserve.zig) and playable animals. The standalone records also keep family, breeding, fishing, flight, injury, escape and hunting state. For aimed contact, the simulation owns the relevant animal poses and both executables use the prepared triangle data.
- Every animal has an attack ([strike](../src/game/dinosaurs/strike.zig), item-167): carnivores bite, the others kick, gore, swing the tail, rear or thrust a tusk, for the played animal and the AI alike. Herbivores fight back (Matt, 2026-12-20). A guard stands against a hunter. A grown herbivore of a tonne or more charges a carnivore under a tonne and at most a quarter of its body mass that hunts its kind within 8 to 12 m, scaled with its size, or passes within 5 to 7 m in two of three one-minute spells, instead of fleeing it, and watches one farther off ([herd](../src/game/dinosaurs/herd.zig) `undersized`, `alert`, `contest`). A grown parent tending its nest rushes any carnivore within 12 m of the clutch of up to 2.5 times its own mass and only faces a bigger one ([brood](../src/game/dinosaurs/brood.zig) `intruded`, `daunting`). Each keeps at it for at most 14 s, while it keeps 40% health and until the carnivore flees or leaves, then rests 20 s (`fight_cool`) before taking the initiative again. A struck carnivore is driven off as a beaten hunter (`herd.repel`).
- With the model pack, the viewer draws the island, vehicles, residents, equipment and furnished rooms. The diagnostic path without models is useful for geometry checks. Full graphics comparisons need the model pack and [live benchmark](game-guide.md#measure-live-frame-rates). The [rendering handoff](handoffs/engine-rendering.md) records hardware results and remaining qualification.

## Running the engine regression tests

Run `tools/standalone.sh headless NEW_DIRECTORY` for a clean simulator. `tools/standalone.sh viewer ANOTHER_DIRECTORY --software --tests` adds the renderer and the CPU suites using the portable input adapter. For historical host comparisons run `tests/run_all.sh -k "^engine "` from the repository root. The full suite and its nightly CI job run this same entry. It builds the checked CLI once, checks that `data/game.json` and `rules.zig` match `data/source.json` and the rigs and that the resource pack is reproducible (`tools/resources.sh --check`), runs the headless scenarios (`tests/{economy,visitors,operations,construction,commands,edit,island}.sh`, a few seconds together), captures both parks in isolated profiles with the selected Godot binary, checks replay, thread counts, pacing and restarts with `tests/check.sh`, then verifies reproducible art exports and rigs with `tools/models.sh --check`. No window or GPU is required. Use `tools/run.sh test` for fast local iteration with a warm compiler cache.

The [original December 16 results](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/zig-engine.md#december-16-checks) refer to earlier versions. Use the [test guide](testing-flags.md) and [performance benchmarks](perf/standalone.md) for current work.

## Resource packs

The [pack writer](../src/integration/pack.zig) walks an explicit selection under a trusted root, refusing symlinks in directories or files. It measures the inputs, allocates once for the final pack and reads directly into place. The [store](../src/integration/resources.zig) owns those bytes in memory. Its sorted index supports binary search by exact logical path. Lookups return borrowed slices valid until the store is destroyed. A caller can hold the store for the lifetime of a scene and release decoded resources before closing it.

`DPASSET1` starts with the eight-byte magic and a little-endian u32 count. Each entry holds a u16 name length, a u8 kind, a reserved zero byte, a u32 payload size, the relative name and the payload. Names use ASCII letters, digits, underscores, hyphens, periods and forward slashes. Reject hidden components, traversal, names differing only in case, duplicates and incorrect byte order. The suffix determines the expected kind. The reader checks the SHA-256 trailer over everything preceding it and rejects trailing bytes. Limits are 65,535 entries, 512 bytes per name, 128 MiB per file and 512 MiB total. Asset decoders still need to validate their own inputs.

## Daylight and surfaces

One triangle at the far plane draws the sky after terrain and before the transparent model pass. Reconstructing the view direction from the camera rows keeps the cloud layer aligned with the landscape. The terrain and model shaders fade to the same gradient at the viewing angle, keeping distant treetops cool above the warm horizon. The sun follows the shadow direction. See [the first sky comparison](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-sky.md).

Generated parks now derive sunlight from the same fractional day as the ledger. Sun elevation peaks at 55 degrees. The sun crosses 180 degrees in azimuth, fading all the way to twilight before the day wraps. Direct light, shadows, reflections, the sky and distant haze agree. Reference captures lack a trading day and keep their original daylight. Water and clouds move with the simulation clock, including when the park pauses. Weather and deep reserve nights are pending.

Terrain uses the [shared ground mesher](../src/kernels/ground.zig) for material weights, connections and lane markings. The vertex alpha carries a packed integer for opaque ground. The [surface shader](../src/viewer/shaders/ground.glsl) paints in meters and fades subpixel details. The last range in the static geometry buffer carries [water](../src/viewer/shaders/water.glsl) with signed depth at each terrain corner. Drawing this range after solid models lets the bed and shallow animals show through. The water uses a sky reflection, with no reflected model pass. A ray-plane intersection fills in the distant sea beyond the last terrain cell without extending the simulation map.

The viewer keeps one set of dinosaur bones, poses and vertices. Eligible single-material skins have an additional index range for distant views. Screen coverage switches detail, with hysteresis to keep a small camera adjustment from toggling it every frame. Shadow casters are clipped against the sun's footprint separately. Shadow quality chooses between off, 2048, 3072 and 4096 pixels across. The viewer plants deterministic meadow clumps in small spatial groups, culls them by camera and distance, and bends their tips on the simulation clock. Plant placement uses the existing park.rng.at API and does not advance simulation randomness. [Graphics choices and measurements](handoffs/engine-rendering.md).

## View resolution

The default Medium path draws directly to the native target. For scaling, glow or antialiasing the 3D pass uses matching color and depth samples, resolves if needed and composites to the window before drawing the interface. Shadow resolution stays independent. Rebuild targets on size and sample changes. Each tree can use a smaller grid cut from the same atlas. Projected size with hysteresis controls the transition. See [large island measurements](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-graphics.md).

## Models and animation

A portable model pack uses the same `DPASSET1` container as the source resources. [Build it once](game-guide.md#use-the-games-models) with `tools/models.sh`. The [builder](../data/models.py) stages editable GLBs and maps and writes the building lookup. The [HUD tool](../tools/standalone/art/hud.py) builds the font atlas, office, Solitaire and pinball artwork. It retains the people's weighted part identifiers, the clothing masks and the game's color data. The pack also carries the original dinosaur GLBs and their albedo, normal and occlusion/roughness/metallic maps. A standalone viewer reads the chosen pack from `--models` or `PARK_MODELS`. The source launcher also checks the build cache and can run the export. The headless simulator never loads a renderer or art pack.

[The viewer's library](../src/presentation/models.zig) keeps a cache keyed by logical model path, including failures. It decodes the [GLB](../src/core/assets/glb.zig) and [PNG](../src/core/assets/png.zig) data on first use. Indices and vertices go to the GPU, then the temporary geometry is released. Textures share uploads and mipmaps. The scene builds fixed placements from scenery, buildings and the fence grid. Editing rebuilds the placement list. Each draw selects the visible instances, transforms joints and batches the surfaces for the sunlight and color passes. A missing model warns once and uses procedural geometry. The [comparison pictures](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-models.md) use the same park, tick and camera with the pack enabled and disabled.

[Each dinosaur rig](../src/presentation/animation/dino_rig.zig) binds the named bones, the two locomotion clips and their inverse bind matrices. The viewer passes speed, growth, movement and actions into the shared [pose clock](../src/kernels/pose.zig) and [bone transforms](../src/kernels/pose_apply.zig). These blend the authored tracks with idle motion, feeding, drinking and the hunting bite. Nearby feet plant on the heightfield. On steep ground the torso tilts and the tail and jaw check for ridges. [People](../src/presentation/people.zig) use the game's weighted body parts in the vertex shader. Their gait follows distance traveled, height and speed. Livestock use the shared single-animal pose on a private copy.

Rendering interpolates at the fractional simulation tick. The camera follows the same position as the dinosaur. When a land animal wades ashore, both use the bed up to chest depth. This is a display correction. The animal's navigation height is unchanged. The viewer keys pose state by slot and generation, drops it on reuse and leaves it out of saves. A fresh load reconstructs the pose from simulation data, so a cosmetic movement such as a glance can change across a restart. [Engine changes](engine-changes.md) records which details deliberately differ from the Godot presentation.

The [footing check](../src/model_contacts.zig) measures the vertical gap under the skinned soles on the actual map. Run `tools/models.sh --footing showcase.park` to get a per-animal CSV without a graphics device. Set `PARK_MODELS` to use an exported pack instead of the source GLBs. To measure sliding over time, the rig tests in `tools/models.sh --check` compare planted movement during controlled strides on level ground and slopes.

## Game definitions

[The data compiler](../data/export.py) reads [source.json](../data/source.json), the versioned source of the game tables, prices, settings and shared simulation values. It preserves ordered definitions and numeric precision in `game.json`. Existing islands keep their embedded catalog. A separate [migration comparison](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/engine-experiment/compare_catalog.py) checks the original values against the shipping game without writing game files. The compiler runs independently of that comparison.

The same command generates [rules.zig](../data/rules.zig) from the simulation section and the 12 GLB rigs. The rules cover crew sizes and wage overrides, lodging and travel charges, visitor demand, lifespans, body dimensions, hunting timers and weather. Model measurements use the body and thigh rest positions. Run `python3 -B data/export.py --check` to catch drift in either generated file.

[Catalog](../src/integration/catalog.zig) owns the parsed tables and their strings. It validates dimensions, prices, biological ranges, modes, services, inventory, garage extents and dependencies before exposing them. For example, a study needs a reachable source of fossils as well as its explicit prerequisites. The CLI can open the embedded data, a file ending in `.json` or the `data/game.json` entry in a pack. A SHA-256 digest identifies the exact source document. Loading definitions does not by itself run research, missions or story scripts.

## Live landscape editing

[Editor](../src/world/edit.zig) restores writable copies of the source layers for a batch, including fence health and gate IDs. A native map by itself holds too little information to reconstruct these. The tools validate the new geometry and the editor rejects changes under visible residents. It publishes a settled replacement with rebuilt scenery, probes and a new graph version. A failed batch leaves the park and its counters untouched. This rebuild works well for committed strokes and scripts. It copies the full map and the viewer uploads a new static mesh on each accepted stroke.

[Route refresh](../src/world/edit_routes.zig) clears old travel plans, spent turn reservations and cached paths. A walking guest asks for a new route on the next tick. If an aquatic animal loses its dry home, it looks for the nearest compatible shore and waits if none exists. Actual navigation still checks fences. The viewer and CLI share these edits, and [the integration check](../tests/edit.sh) compares entire checkpoints from both.

## Tick boundaries, commands and events

[Simulation](../src/game/simulation/simulation.zig) drains commands due now, advances the world one step, reports activity and drains commands due at the new boundary. That makes a command for tick 15 visible after exactly 15 steps from startup. Both clients use the same immediate dispatcher. Wall-clock pacing stays with the host. A scheduled edit invalidates the viewer's static mesh by graph version, even if the host misses a notification.

[The queue](../src/core/simulation/command_queue.zig) assigns IDs to a whole validated submission, owns its payloads and sorts by tick then ID. Rejected actions spend their assigned ID. The [event stream](../src/game/simulation/events.zig) retains the latest 256 observations with an overflow count. An event carries a tick, kind, command ID (zero for simulation activity), optional resident handle, signed value and detail. Clients can drain after each command and tick. Neither event history nor the reader position affects gameplay.

A park that has accepted commands uses `DPSAVE03`. After `DIN1`, `CMD1` stores a u64 next ID, u32 count and pending records in execution order. Each record contains a u64 ID, u64 tick, u32 length and the canonical JSON action. Numbers in the binary headers are little endian. The catalog section follows for a generated island. Earlier save formats retain their original layout until commands are submitted. A replay uses a known starting save and the original requests, including their submission order.

## Construction and animals

[Construction](../src/game/buildings/construction.zig) stages stable IDs, foundations, adjoining paths, gate cells, scene rows and feeder access together. The viewer draws a construction frame until the lot's ready tick. All completions at that boundary share a single map refresh. The first gate opens automatically when the headquarters and exhibit checks pass. The second gate needs the catalog separation. Services lose their connection when the visitor path is cut. Several entrances can serve a single viewing dome. Each has its own lot ID, tunnel route and demolition refund. Removing a dome redirects each entrance to the nearest remaining dome less than 30 tiles away. Entrances with no dome in reach stay closed until one is available. Buildings with an egg must finish incubating before a move or demolition.

[Hatching](../src/game/dinosaurs/hatch.zig) checks an exhibit at incubation and release, including body clearance and nearby animals. The 12 model profiles use the game's unscaled body dimensions and individual growth variables. A research park checks genome and embryology at purchase. Lifespan uses the genome at release, from 40% at the hatch threshold to 100% at full completion. Later studies leave existing animals unchanged. The [feeder adapter](../src/game/buildings/building_feed.zig) maps usable herbivore approaches and livestock release cells into the animal kernel. It remaps meals and preserves release clocks by building ID when lots change.

The optional [BLD1 section](../src/game/buildings/building_records.zig) follows CAT1. It stores the next ID, open state, ordered lots, footprint origins, rotation, catalog indices, pair IDs, ready ticks and pending egg targets. On load the simulator checks the lot masks, heights, public paths, gate positions, feeder access and scene rows against the saved map. An island that has never had buildings needs no extra section. Imported placements remain part of their original captures.

## Research

The standalone [research simulation](../src/game/research/research.zig) uses the embedded catalog, [exported constants](../data/rules.zig) and the tick order in [the shipping implementation](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/research.gd). It resolves returning digs in reverse dispatch order, then eggs, the second and first projects, the study and finally lab work. The lab prioritizes the closest genome milestone. Field Camp adds capacity. A missing workshop pauses the second project until a slot opens or the workshop returns.

Normal parks in both programs start with Edmontosaurus and Ashfall. Paleontology shares the lab and study requirements with the hatchery. Engineering lists development dependencies separately. A player can open the relevant genome from a locked egg. The optional `RSR1` section after `OPS1` stores the dedicated PCG state, active jobs, lab fraction, fossil counts, genomes and completed work. Indices refer to this park's saved catalog. The stream reproduces the shipping research draws independently of the native simulation RNG. Totals with research payments or surplus fossil revenue carry a `SCIENCE1` prefix inside `FIN1`. Neither affects operating profit. A file without `RSR1` retains unrestricted construction and incubation. See the [replay](game-guide.md#research-and-release-a-dinosaur).

### A connected park

[Park objectives](../src/game/progression/progress.zig) follow the shipping conditions and read rewards from the embedded catalog. Each completion is recorded once in PRG1, independently of current animal count or rating. Rewards and theft affect cash outside operating profit. Inspect with `park goals FILE`. Use the [normal park](game-guide.md#open-a-normal-paying-park) to follow a single treasury through paid opening, research, services and a restart.

[The year](../tests/year.sh) continues on the same island. It compares campaign and organic demand, borrows, closes and reopens, breaks and reconnects a road, then resumes after a strike. It compares event streams, saved bytes and the ledger. The [management handoff](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-management.md) includes the observed results and a separate playthrough starting at the title.

## Park finances

The [economy](../src/game/economy/economy.zig) starts with catalog cash and ticket shares. The command dispatcher checks the price and account limits before committing the world change, then records each charge once. The [landscape calculator](../src/game/economy/economy_land.zig) compares the completed draft and source layers. [Player prices](../src/game/economy/prices.zig) apply to building types or individual items across current and future venues. A change records its game day. [Player controls and example](game-guide.md#run-the-parks-finances)

At day close, completed facilities and living animals incur upkeep, each animal at its species' `upkeep`. [Payroll](../src/game/economy/economy_payroll.zig) includes the permanent posts, per-person wages and fixed salaries. Lodges earn rent, spare hotel rooms can house two staff each and other staff commute. The optional credit line and 0.1% daily interest are additions to the standalone simulator. [Accounting](../src/game/economy/finance.zig) excludes financing, capital purchases, egg costs, refunds and sale proceeds from operating profit.

Sandbox grants use the three amounts in [Menu.grant](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/ui/menu.gd). The staffed example uses grants to cover its extra facilities. Historic borrowing and player balances remain intact. An optional GRANTS01 prefix on each affected group of totals separates grants from revenue and debt. Its high byte cannot occur in a valid ticket total.

The public star history averages the rated part of each day. The AVG1 record preserves the running sum and number of rated ticks through a restart. The optional FIN1 section follows the catalog and any building records. It holds cash, principal, day counters, peak guests, current and lifetime category totals, the last 60 daily statements and modified prices. The loader recomputes cash and principal, reconciles history backwards and checks dates against the world clock. A generated island saved before FIN1 starts its books on the day it loads, with the catalog grant. No past transactions are inferred from its layout. Captured parks have no standalone accounts.

## Guest decisions

[Visits](../src/game/visitors/visitors.zig) run inside the simulation tick. Every game second, [park demand](../src/game/visitors/visitor_arrivals.zig) adds admission credit based on exhibited animals, species variety, gate count, prices and guest ratings. The next family keeps its place while it waits for enough credit and space. A single ledger posting covers all its tickets. Guests who book a room free space for additional day visitors.

One [graph search](../src/game/visitors/visitor_path.zig) gives a leader the distance to each open door. [Destination scoring](../src/game/visitors/visitor_decisions.zig) accounts for line length, party needs, tastes and new sightings. Urgent food, drink and restroom needs can interrupt a walk. An interrupted plan remembers its original service and building ID. The leader looks up the current door on resuming, even after a move. Walking past a stand can trigger an earlier stop. Every member keeps a separate rating, age, taste and purchase history.

A [venue](../src/game/visitors/visitor_service.zig) serves parties in order of arrival and then by party ID. It checks capacity, [quotes](../src/game/visitors/visitor_sales.zig) prices against the shared purse and records payment before starting a service. Each member can browse different merchandise. Service completion applies relief to the people who were served. A family books one room and pays for all nights at once. Spare rooms are available to staff. The [viewing calculation](../src/game/visitors/visitor_viewing.zig) checks range, terrain, tree cover, exhibit boundaries, water and height. A glance rewards one animal, with diminishing returns for repeated sightings.

The VIS1 section follows FIN1. It stores admission credit, arrival order, IDs with generations, membership, goals, interrupts, queue and service times, room bookings, purses, opinions, species memory, venue totals and litter. The loader checks ownership and spending against live records and accounts. Path searches and occupancy counts are derived again. [The integration check](../tests/visitors.sh) compares complete event streams and checkpoints across a one-to-eight-thread restart, reconciles income against individual venues, then closes the gates and verifies every guest leaves.

## Staff and vehicles

[Operations](../src/game/staff/operations.zig) runs before the guest movement kernel. In a generated park, [posts](../src/game/staff/staff_posts.zig) belong to completed buildings. Each rotating position has a wage and one bed shared by two shifts. A [replacement](../src/game/staff/staff_shifts.zig) walks or takes a bus from a lodge, a spare resort room or the entrance. The active worker continues the same job during the change. After two game minutes of delay a late handover keeps the post staffed. [Walking staff](../src/game/staff/staff_duties.zig) patrol, clear litter, tend grounds, help with incidents or survey guests.

[Dispatch](../src/game/staff/dispatch.zig) matches open requests with available crews. The park checks for sick animals and security incidents on the simulation clock. The wildlife controller rolls for illness using season and storm conditions. A medical cart takes the family together. A guard can help a patient while the cart travels. A service truck [plans around its full body](../src/game/vehicles/vehicle_route.zig), checking each heading, gate and final approach. Paths have a limit of 4,096 search expansions per attempt. The [driver](../src/game/vehicles/vehicle_motion.zig) steers and brakes, yielding to traffic. A blocked trip can be retried until the deadline. The dispatch commands and pay rates are in the [operator guide](game-guide.md#run-staff-and-vehicles).

Every ten seconds the [shipping breakdown rule](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/events.gd) uses each eligible building’s customer count since repair. The optional WEAR records persist closures even without a workshop or active order. Maintenance follows [Staff](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/staff.gd) and [Vehicle](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/entities/vehicle.gd). A truck handles a breach before a venue breakdown or a weakened fence. MAP1 retains the original fence type and marks a destroyed edge with health −1. Removing a fence intentionally sets health to zero. The native map treats both as open. [Pending repairs](../src/game/staff/operation_fence.zig) rebuild from the fence planes on load. Staff invoices reconcile against the original rates on historic work and catalog rates for new work.

The [bus network](../src/game/vehicles/bus_map.zig) links stops and staffed depots on connected roads. Passengers keep their final destination and can transfer lines. The bus accepts a whole party in arrival order, up to 22 people. The [safari driver](../src/game/vehicles/vehicle_travel.zig) takes up to six guests around a track or out and back on an open line. A broken route returns the party to the station and credits the original fare as compensation. The park keeps gross sales unchanged, including across a day boundary.

OPS1 follows the visit data. [Work records](../src/game/staff/operation_records.zig) keep each worker's identity, relief commute, paths, steering state, dispatch deadlines, passenger groups, paid fares and job totals. [Validation](../src/game/staff/operation_validation.zig) reconciles the roster with buildings and housing, checks seats against every rider and compares spending with the ledger. Routes and stop assignments are derived again after loading. Earlier generated parks acquire staff on their next tick. [The regression](../tests/operations.sh) saves during six stages of live work, switches from one to eight threads, compares every event and save byte, and disrupts a bus and a tour.

[Operations](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-services.md) also covers shift relief, off-duty trips, guard patrols, theft, air rescue and repair jobs. The [owner](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-owner.md) can take and hand back vehicles with their current riders and work. The helicopter has a separate gun control. Its hits feed the same combat and [story state](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-story.md) as other commands.

## On the ground

A room uses local coordinates for walking, the camera and interaction. The [room table](../data/rooms.zig) selects 21 floor plans for 24 building types. Three restaurant designs share a layout. Food and drinks stands serve over the counter from the path. Occupied rooms show the actual customers, and conversation and visit state stay with their park. Employee attention and indoor walking are viewer animation.

[Survival](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-survival.md) uses the same island, inventory, collision, equipment and encounter rules as the applicable [missions](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-scenarios.md). Record checks use the official rules and exclude edited practice victories. [Audio](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-sound.md) follows the listener through room and vehicle changes.

## Playing the standalone build

See the [controls](game-guide.md#view-the-simulation). The viewer builds the HUD and its mouse regions together in logical pixels, checks the topmost region first and only picks terrain outside the controls. Editing and reports go through the existing simulation commands. The pause menu stops advancing the world without changing its clock. Preferences use a separate atomic JSON file in the profile. The cache of minimap terrain refreshes with the landscape. The camera and residents move independently.

[Clay](../src/ui/clay.zig) resolves interface layout in logical pixels on the UI thread. The HUD, office desktop, management panels, and menus use the same measured rows, columns, wrapping and anchors as their click targets. [Canvas](../src/ui/hud/hud.zig) draws the results with the game’s fonts, portraits and symbols. The map, reticle, charts and in-world projections use custom geometry within these bounds. Direct viewer and UI test compilations link [layout.c](../src/ui/clay/layout.c). The simulator has no UI runtime dependency.

The shipping interface is the baseline. Compare the same park task in both builds before replacing a workflow. [Park controls](../src/ui/hud/park_hud.zig) follow the layout in [Hud](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/ui/hud.gd). The icon bake reads the SVG paths in [IconButton](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/ui/icon_button.gd) with rsvg-convert. [Minimap](../src/ui/hud/minimap.zig) uses the shipping map palette and shading, uploading up to four texels per cell along each axis below the baked rows when the landscape changes. Zooming crops that texture and maps clicks back to the same part of the island.

[Weather](../src/world/weather.zig) derives a 24-day calendar and weather spells from the seed, year, tick and sub-tick. It calls the existing park.rng.at with an independent stream. Pausing freezes the rain and reloading reproduces the forecast without save fields. The simulation reads that forecast at tick boundaries. Guest arrivals, hurried movement, shelter visits, exposure and rating penalties follow the rain intensity. VIS1 records individual exposure. Seasonal growth advances the grazing clock. Each storm has its own deterministic bolt sequence. A strike edits fence health and only a breach requires rebuilding routes.

The [finance sheets](../src/ui/management/accounts.zig) read the simulation ledger and projected bills. The [park report](../src/ui/management/report.zig) uses the existing adviser survey. See the [management handoff](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-management.md) for the measured park and UI checks.

The icons, portraits and both fonts live in one baked texture. Rebuild the atlas using the command at the top of [bake_atlas.py](../tools/engine-experiment/bake_atlas.py) when source art changes. The binary needs no font library. Run `tools/view.sh --ui-test staffed.save --models models.dp --output /tmp/visit` with a fresh prefix to capture each panel without writing to the player's profile. See [interface handoff](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-interface.md).

### Player saves

The [slot store](../src/saves/slots.zig) stores each park checkpoint under a random 128-bit slot ID in the profile. A 264-byte `DPSLOT02` header records two independent identities (park and file), the associated manual save, label, kind, time, tick, seed, summary, length and digests. The payload is a regular standalone checkpoint. A list reads headers and lengths, ordered by timestamp. Opening also checks the payload and reconstructs the simulation. The [viewer session](../src/presentation/platform/session.zig) holds the original native map and animal rows aside during validation between frames. If the load fails, the original simulation continues with its own rows and pointers. If it succeeds, the viewer resets the camera, events and cached poses while retaining the device settings and GPU assets.

The slot reader also accepts `DPSLOT01`. New writes use version 02 so earlier builds skip checkpoints that can contain ECO4 remembered beds and patrol posts. The retained generation keeps its original header. Portable checkpoint versions are unchanged. The new reader accepts earlier ECO1–3 records. See [rollback and write failures](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/save-reliability.md).

The store serializes writers in a profile. One-click saves compare the active manual and destination digests under that lock and start a separate park if either checkpoint changed. Only loading a visit or successfully writing a save advances those digests. Refreshing a list cannot accept a replacement implicitly. Every save syncs a temporary file before publishing it. Continue skips unreadable files. Import validates the whole park before creating a new slot. Export makes a separate checkpoint. See [player controls](game-guide.md#save-and-return) and [restart evidence](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-slots.md).
