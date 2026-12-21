# Geonomos ↔ Dinosaur Park boundary audit (read-only)

2026-12-21 · Geonomos master `34a040d` (+ origin/dev `cdb2a7d` adds `src/physics.zig`) · Dinosaur Park dev `2e71558` (shallow clone; history since Dec 17 taken from `gh api .../commits?path=`).
Nothing was edited, committed or pushed in either repo.

Relation key: SAME-ORIGIN = Geonomos copy extracted from / compared against game code (Geonomos `tools/compare-*.sh` pull the named game file as a reference). PARALLEL = independent implementation of the same concern. GEONOMOS-ONLY. GAME-RULE-IN-ENGINE = Geonomos encodes DP rules (none found).
"Guess" marks inferences not verified by reading code bodies.

## Module table

| # | Geonomos module — purpose | Closest game file(s) | Relation (divergence) | Recommendation |
|---|---|---|---|---|
| 1 | `rng` — per-entity SplitMix64 streams `at(seed,id,tick,purpose)` | `kernels/rng.zig` | SAME-ORIGIN. Identical API (`at/next/float/range/below`), vectors pass; game file unchanged (SHA `55ccf67d…`). Flagged file per AGENTS.md. | **Geonomos owns** the generator. Game owns stream keys/purpose numbers and draw order. |
| 2 | `clock` — fixed-step time, `accumulateLimited` | `integration/clock.zig` | SAME-ORIGIN; game file untouched since Dec 17. Geonomos is a superset (debt vs. drop policy). | **Geonomos owns**. Game keeps `HZ=15`, `MAX_TICKS=8` and save fields. |
| 3 | `commands` — tick-boundary command queue owning payloads | `core/simulation/command_queue.zig` | SAME-ORIGIN, diverged: game pinned CMD1 wire prefixes (`2c2d9365`, Dec 18), 404 vs 292 lines; Geonomos added `Limits`, `cancel`, `due`. | **Split**: queue/order/restore in Geonomos; command types, JSON schema, CMD1 bytes and refusals stay in game (`game/simulation/command.zig`). |
| 4 | `png` — streaming non-interlaced PNG decode | `core/assets/png.zig` | SAME-ORIGIN, 36 PNGs/108 resizes matched; game copy unchanged since Dec 17; Geonomos added `Limits`. | **Geonomos owns**. |
| 5 | `glb`, `gltf`, `model` — glTF 2.0 import, typed metadata, immutable models + pose sampling | `core/assets/glb.zig`, `model_data.zig`; `presentation/animation/*`, `kernels/pose*.zig` | SAME-ORIGIN but generalized: Geonomos `decode(Options)` + full model runtime (446 lines) vs game `parse/parseForUpload` tied to `rig.py`/`export_models.gd` profile and 87-line model arena. Not drop-in. | **Split**: general importer/sampler in Geonomos; exporter-profile checks, rigs, dino pose/gait logic in game. |
| 6 | `resources` — named resource packs, allocation-free lookup | `integration/resources.zig`, `integration/pack.zig` | SAME-ORIGIN, diverged Dec 18 (`706e9a52` shared field widths, `5e21596b` `openWithProgress`). Magic differs (`DPASSET1` vs `GEOASST1`). | **Geonomos owns** format code, parameterized magic; game keeps its identifier and file list. |
| 7 | `jobs` — fixed partitions on caller's `Io` runtime | `kernels/jobs.zig` | SAME-ORIGIN, strongly diverged: game added `eachActive`, `inOrder`, `merge`, `halt`, `Lists`; comptime-body API, own thread pool vs Geonomos `each(io,…)`/`lanes`. | **Split**: partitioning in Geonomos once it covers `eachActive`/`inOrder`; work order and event merges in game. |
| 8 | `storage` — allocator-owned `Grid`/`Rows` | `kernels/owned.zig`, `rows.zig`, `storage.zig` | SAME-ORIGIN (rows compared); game `owned.zig` mimics Godot packed arrays (`PackedFloat32Array`, …). | **Split**: generic grid/rows in Geonomos; Godot-shaped wrappers stay game. |
| 9 | `entity` — generational handles over dense rows | `kernels/rows.zig`, `game/simulation/entities.zig` | PARALLEL. Game "keys entity pools by kind" (`e7a51be8`, Dec 18). | **Geonomos owns** handle pool; game owns kinds and row layouts. |
| 10 | `world` — minimal replay-safe sim state | `kernels/world.zig` (global `get()` singleton) | PARALLEL. | **Game owns** its world; Geonomos type stays example-level. |
| 11 | `events` — deferred effects queue + `ObservedStream` | `game/simulation/events.zig` | SAME-ORIGIN (`engine/events.zig`), diverged: game `Stream` gained `refusals` ring, `Event.history_only`, game `Kind` enum (`28b34112`, `cd09f361`, `e60847d1`). | **Split**: queue/stream mechanics in Geonomos; event kinds, refusals, notification semantics in game. Ledger: keep game notification recording distinct. |
| 12 | `notices` — saved player messages | `game/simulation/park_log.zig` | PARALLEL (inspired). Game log changed 5× since Dec 17 (flags, rain vs storm). | **Split**: ring/read-state primitive in Geonomos; `Style`, text, severity policy game. |
| 13 | `snapshot` — portable length-bounded saves (`GEO1`) | `saves/format.zig`, `save.zig` (MAP1/DIN1 sections) | PARALLEL. | **Split**: encoder/decoder in Geonomos; all schemas, magics, migrations game (never move). |
| 14 | `slots` — profile-local save directory envelope | `saves/slots.zig`, `integration/desktop_lock.zig` | SAME-ORIGIN (compare-slots), heavily diverged: DPSLOT 264-byte header, autosave-only (`36eb5361`, Dec 20), imported titles, generations. | **Game owns** for now; Geonomos keeps a generic envelope. |
| 15 | `replay` — tick-ordered input with embedded checkpoint | `presentation/input_bot.zig` (input replays); seeded-run checks | GEONOMOS-ONLY in practice. | **Geonomos owns**; game would supply command payloads. |
| 16 | `achievements` — persistent player records | `game/progression/achievements.zig` | PARALLEL. | **Split**: unlock "book" in Geonomos; ids, medals, mission times game. |
| 17 | `scenario` — objective evaluation over host metrics | `game/missions/scenario.zig` | PARALLEL. | **Split**: evaluator Geonomos; missions/briefings game. |
| 18 | `finance` — fixed-storage single-currency ledger | `game/economy/finance.zig` | SAME-ORIGIN (compare-finance), diverged: whole dollars, categories, history days, credit/interest. | **Split**: ledger mechanics Geonomos; accounts, prices, credit, closing game. |
| 19 | `analytics` — per-venue statistics | `ui/management/report_*.zig`, `visitors/visitor_receipts.zig` (guess) | GEONOMOS-ONLY. | Geonomos owns; no game need now. |
| 20 | `inventory` — atomic stock moves/reservations | none (`ui/management/camp_inventory.zig` is UI) | GEONOMOS-ONLY. | Geonomos owns. |
| 21 | `service` — grouped timed service queues | `visitors/visitor_service.zig`, `services.zig` | PARALLEL. | **Split**: queue Geonomos; wallet, prices, effects game. |
| 22 | `construction` — preview whole build transaction | `game/buildings/construction.zig`, `ui/management/estimate.zig` | PARALLEL. | **Split**: transaction preview Geonomos; pricing/eligibility game. |
| 23 | `layout` — footprints, strokes, reversible grid edits | `world/edit*.zig` (`edit_line` = `BuildTool.line_plan`) | PARALLEL. | **Split**; game edits stay until a measured comparison. |
| 24 | `dispatch` — max-cardinality min-cost assignment | `game/staff/dispatch*.zig` (incident ownership, not a solver) | PARALLEL / different concern. | Geonomos owns solver; staff priorities game. |
| 25 | `route` — 8-way A* on editable grid, `Policy` | `kernels/route.zig`, `world/routes.zig` | SAME-ORIGIN (768 pairs + traffic fixture), strongly diverged: `find(..., kind, off_road, wet: map.Wet, ...)`, `dinosaurSteps/vehicleSteps/busSteps/wetSteps`, cost-grouped open queue + front slot (`3992965c`, `9ac3788a`, Dec 20), wading (`ab6b706b`). | **Split**: search core in Geonomos; step rules per Kind, wade/swim costs, roads/gates/fences game. |
| 26 | `network` — editable 2D nav data, symmetric edge restrictions | `kernels/map.zig` (cells, fences, edges) | PARALLEL. | **Split**; `map.zig` (fences, regions, MAP1 patching `dad9f65b`) stays game. |
| 27 | `field_cache` — cached Dijkstra fields by destination | `kernels/route_cache.zig` (BFS trees by origin, new `a9f7edcd` Dec 18) | PARALLEL (inverse key). `route_cache.zig` is std-only. | Geonomos owns field cache; `route_cache` is a **candidate to upstream**. |
| 28 | `flow`, `batch`, `neighbors` — multi-source Dijkstra, parallel A* batches, neighbor lists | none (`vehicles/bus_map.zig` uses its own Dijkstra; guest kernel batches itself — guess) | GEONOMOS-ONLY. | Geonomos owns. |
| 29 | `spatial` — read-only bucket index | `kernels/spatial.zig` | SAME-ORIGIN (256 queries), game bound to animal flags (`CARNIVORE`, `DINO`, `ASLEEP`, …). | **Split**: index Geonomos; flag bits game. |
| 30 | `gates` — timed sliding-gate passage | `world/park_gates.zig` | SAME-ORIGIN (substituted in `--standalone`); game unchanged since Dec 17. | **Split**: motor/timing Geonomos; who may open, manual openings game. |
| 31 | `vehicle`, `docking`, `motion` — grid vehicle legs, bay maneuvers, integer progress | `game/vehicles/vehicle_motion.zig`, `vehicle_dock.zig`, `kernels/body_route.zig` | SAME-ORIGIN for docking/vehicle (compare-vehicle); game diverged (motor, aprons, clearance); `motion` PARALLEL. | **Split**: geometry/curves Geonomos; garage, bus and road policy game. |
| 32 | `terrain` — borrowed corner heights, brushes, scatter | `kernels/height_field.zig` (29 lines), `presentation/tree_brush.zig` | SAME-ORIGIN (10,201 samples; tree placement compared). | **Geonomos owns** `heightAt`; island generation and brush art game. |
| 33 | `hydrology` — erosion preview, regions, shoreline | `kernels/erosion.zig`, `world/generation/terrain.zig` | SAME-ORIGIN (compare-hydrology); game re-enabled rain erosion Dec 20 (`dcccafa2`). | **Split**: algorithms Geonomos; island recipe game. |
| 34 | `surface` — indexed terrain chunks with shared seams | `kernels/ground.zig` (`SURFACE_ROAD/PATH/…`), `rendering/terrain_chunks.zig` | PARALLEL. | **Split**: chunk mesher Geonomos; surface codes/paint game. |
| 35 | `geometry`, `scene` — Y-up math, flat meshes/instances | `presentation/rendering/mesh.zig`, `types.zig` | PARALLEL. | Geonomos owns; game keeps its renderer for 0.5.0. |
| 36 | `detail` — index-only LOD reduction | `presentation/distant_scenery.zig` (offline `scenery_lods.py`), `models.zig` | PARALLEL. | Geonomos owns algorithm; asset pipeline game. |
| 37 | `perspective`, `overlay` — camera/frustum/picking, minimap projection | `presentation/rendering/camera.zig`, `bounds.zig`, `ui/hud/minimap.zig` | SAME-ORIGIN (compare-perspective), game diverged (orbit tracking, `nextAnimal`, park view). | **Split**: math Geonomos; camera behavior/controls game. |
| 38 | `animation` — procedural animation, presentation-only | `presentation/animation/*`, `kernels/pose.zig` | PARALLEL. | **Split**; dinosaur rigs/gaits game. |
| 39 | `audio`, `sound`, `wav` — stereo mixer, positional voices, WAV import | `presentation/audio/mixer.zig`, `sound.zig`, `library.zig` (+vorbis) | SAME-ORIGIN for gains (compare-management uses game mixer); game diverged (`Speech`, `LoopSet`, `leavePark`, buses). | **Split**: mixer/voice core Geonomos; buses, cues, speech, content game. |
| 40 | `bindings` — device-neutral action map | `ui/bindings.zig` | SAME-ORIGIN (default keys compared), game much richer (contexts, labels, `migrate`, `Legacy`). | **Split**: rebind store Geonomos; action catalog/prompts game. |
| 41 | `profile` — rolling timing samples | `presentation/benchmark.zig`; `kernels/trace.zig` (Tracy, new Dec 20) | SAME-ORIGIN (benchmark) / PARALLEL. | Geonomos owns stats; `trace.zig` is an upstream candidate (it imports `root`, so needs an interface). |
| 42 | `physics` (dev only) — integer soil, load, water, passage | none (closest: `survival/fall_damage.zig`, `player/owner_suspension.zig`) | GEONOMOS-ONLY. | Geonomos owns. |
| — | `root.zig` | `kernels/standalone.zig`, `core/root.zig` | — | — |

Game-only kernel files with no Geonomos module: `timers.zig` (exact tick timers, new `3b604874` Dec 20, std-only → upstream candidate), `check.zig`, `upkeep.zig`, `animals.zig`, `guests.zig`, `guest_kernel.zig`, `body_spacing.zig`, `pose*.zig` (game-owned).

## Import direction

- No file in Geonomos `src/` imports anything outside `std`/`builtin`/sibling files. No species, "Dave", "Paula", catalog IDs, DPSLOT/DPASSET magics, carnivore/herbivore or fence terms in `src/`.
- Hits: `src/rng.zig:52` test name "reference streams from Dinosaur Park 46a5601, native/src/rng.zig" (provenance only). `src/vehicle.zig:177` "parked vehicles" (generic English). `src/notices.zig:98` test string "storm" (generic). `src/finance.zig:165` comment "visitor purchases" (generic).
- Outside `src/`: `tools/traffic.zig:7,12,13,38,55` and `tools/systems.zig:90,146,149` use `ref.route.Kind.dinosaur` and `ref.route.dinosaurSteps`, from a game reference supplied at run time. They are optional comparison adapters, not library code, but `build.zig.zon` `.paths` ships `tools`, so they go out with the package. Geonomos docs mention Dinosaur Park about 15 times, all in comparison and provenance notes.
- Stale adapters: `tools/compare-park.sh` etc. reference `engine/command_queue.zig`, `native/src/rows.zig` and `game/viewer/*.zig`. The game now uses `src/core/…`, `src/kernels/…` and `src/presentation/…`. Expect them to fail against current dev (guess, not run).
- Verdict: **no GAME-RULE-IN-ENGINE in `src/`**.

## Game `src/core/` overlap

`src/core/root.zig` exports exactly `commands`, `png`, `glb` and `model`. All four have Geonomos counterparts (`commands`, `png`, `glb`+`gltf`, `model`). Core imports only std. These are the obvious first candidates. `png` matches most closely. `commands` is close but the game added CMD1 wire bytes. The game's `glb`/`model` cover a narrower exporter profile, so the Geonomos API is a superset with different names, and an adapter is needed.

## Interfaces grown on the game side since Dec 17 (shared areas)

- `route.find(..., off_road, wet: map.Wet, out)`, plus a new cost-grouped open queue and front slot (same routes) and wading/swimming.
- `jobs.eachActive`, `jobs.inOrder`.
- `events.Stream.refusals` and `refusal()`, `Event.history_only`.
- New kernels: `route_cache.zig`, `trace.zig`, `timers.zig`. Docs/kernels.md still says "23" files. There are 25 `.zig` files.
- `core/command_queue.zig`: CMD1 prefixes pinned.
- `integration/resources.zig`: shared field widths, `openWithProgress`.
- `saves/slots.zig`: single autosave, Save As label/accents.
- `park_log.zig`: flags, rain/storm.
- `map.zig`: live MAP1 patching.
- `erosion.zig` re-enabled.
- Untouched since Dec 17: `kernels/rng.zig`, `integration/clock.zig`, `world/park_gates.zig`, `core/assets/png.zig` (and glb/model).

## Ranked first candidates to share

1. `png` (core, unchanged, already pixel-compared). Lowest risk.
2. `rng`: identical API and vectors. Needs Matt's advance flag (protected file).
3. `clock`: unchanged game file, Geonomos superset with the matching `accumulateLimited(8)`.
4. `commands`: core module. Geonomos must first accept the CMD1 wire-prefix pinning or let the host supply the encoding.
5. `resources`/pack: needs a parameterized magic and `openWithProgress` upstreamed.
6. `terrain.HeightField.heightAt` (with `spatial` index minus flags as a close 7th).

Reverse direction (game → Geonomos): `timers.zig` and `route_cache.zig` are std-only, generic and newer than anything in Geonomos.

## Must never move into Geonomos

- Species, animal behavior/needs (`animals.zig`, `game/dinosaurs/*`) and spatial flag bits.
- Guest/visitor/staff/adviser logic, Dave/Paula dialogue, speech index.
- Catalog `data/source.json`, prices, research, missions, story, achievements catalog.
- Save schemas and magics (MAP1, DIN1, DPSLOT, DPASSET1, CMD1 payloads) and the 0.3 importer.
- Route Kind step rules (dinosaur/vehicle/bus/wet), fences, gate permissions, road policy, bus map.
- Island generation recipe, surface codes, Living Paleoart assets, rigs/gaits.
- Godot host (`src/godot*`), UI layouts/action catalog, 0.3.1 drawing policy (`godot/policy.zig`).
- Stream keys/purpose numbers and tick order.
