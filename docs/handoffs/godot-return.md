# Returning to Godot

Status: open (waiting on Matt's choices below)

Plan only. No game code has changed. Read-only review of Godot 0.3.1 (`shipping/godot`, 0ac406c5) and Dinosaur Park 0.4.0-beta.1 (dev b82bc9bb), December 18, 2026, by Claude@cloud-bybfyz.

## What Matt reported (2026-12-18)

- 19:52 UTC: every setting of 0.4.0-beta is very slow on mjapc. Low and Medium are playable on 0.3.1 there. dellpc handles every setting in both. 0.3.1's lighting looks better: warmer and more dynamic, with much better mornings and evenings. 0.4.0 is better in some ways. 0.4.0 lets the camera zoom out much further over the showcase. Reverting completely to 0.3.1 would be a substantial improvement, but he would keep whatever we can from 0.4.0.
- 20:05 UTC: if Godot came back on a limited basis, where would the highest payoffs be?
- 20:07 UTC: could the improved animations, terrain and terrain tools be kept, or would they be redone in Godot?

## The three routes

| Route | Godot does | Zig does | Fixes look and mjapc speed | Keeps 0.4.0's work | Cost to a playable state |
|---|---|---|---|---|---|
| **A. Full return** | Everything, as in 0.3.1 | 0.3.1's native kernels | Yes, at once: it is the game Matt prefers | Only what is ported back (ranked below) | About a day to restore, then ports one by one |
| **B. Godot frontend over the Zig game** | Window, drawing, lighting, audio output, exports | Simulation, saves, rules, UI layout, input bindings, tests | Probably, once Godot draws with 0.3.1's materials, shadows and LOD. Needs a spike to prove it | Nearly all of it | About 3 to 5 agent-weeks, after a 2 to 3 day spike |
| **C. Stay in Zig, fix the renderer** | Nothing | Everything | Partly: port 0.3.1's lighting into the Zig shaders, bound the shadow area, add dinosaur LOD | All of it | About a week, no new platforms |

Recommendation: **A**, unless Matt values the Zig simulation itself (its speed, saved guests, per-park recovery saves, determinism) enough to pay for B. A gives back the game he prefers today. The comparisons also show 0.3.1's simulation is still ahead of 0.4.0's in places (below), so B and C inherit those gaps while A inherits 0.3.1's bugs, which are short, cheap fixes.

## Why 0.4.0 is slow and looks different

- **mjapc is held up by the graphics card, not the simulation.** Showcase opening on Low at 941 x 1030: 43 ms between frames, of which main-thread CPU was 3.1 ms and the simulation advance 0.45 to 0.6 ms (1.77 ms at 4x). The GPU was busy about 35 ms a frame (`docs/perf/mjapc-showcase.md`, `mjapc-pacing.md`, `mjapc-scenery.md`).
- **0.4.0 draws about twice the triangles in the same view.** Matched Medium overview: 0.91M in 0.3.1 against 1.78M in 0.4.0. Sun shadows were 0.23M against 0.90M, dinosaurs 0.07M against 0.31M (about 28k each, with one reduced level below 10% of the screen height). Project memory note `triangles-medium.md`, pictures in project files `triangles-medium/`.
- **Zoom adds to it.** 0.3.1 zooms 8 to 260 m (`scripts/camera_rig.gd:110`). 0.4.0 zooms from 3.5 m to twice the island's width (item-123, about 1 km on 256 cells), and its shadow area grows with the distance (`src/presentation/sun.zig:94`, radius 1.15 x distance + 6 m). Far views draw more chunks and cast more shadows.
- **Lighting.** Nothing in `docs/engine-changes.md` improves on 0.3.1's lighting. 0.3.1's look comes from its own shaders (ambient from `hemi()` in `shaders/common.gdshaderinc`, the sky dome, the day's colors in `main._update_sky`) plus Godot's directional light, split shadows and filmic tone mapping (`main.gd:3619`). Keep it on every route that uses Godot.

## Route B in detail: Godot on a limited basis

**The seam already exists.** The browser build runs the whole Zig game under a host that is not SDL by swapping two modules: `src/web/sdl.zig` (326 lines) and the GPU device `src/web/gpu.zig` (186 lines, about 15 host calls: `createMesh`, `createTexture`, `terrain`, `startFrame`, `prepareModels` with instances, skin poses and the sun, `drawModel`, `landscape`, `endFrame` with the HUD vertices, `minimap` and a few more), drawn by `src/web/renderer.mjs` (337 lines). A Godot host has the same shape: a GDExtension built from the Zig game that implements those calls with Godot's RenderingServer. 0.3.1 already has the binding (`native/src/gde.zig`, `gdext.zig`) and `native/build.sh`, which cross-builds Linux, Windows (loaded under Wine), macOS and a web side module.

Highest payoffs, tested against the code:

1. **Rendering and lighting.** This is where both of Matt's complaints are. It pays only if Godot draws with 0.3.1's materials, sky, Godot's own shadows (max distance, splits) and mesh LODs, rather than replaying the Zig GLSL. The Zig presentation code (27.6k lines) still decides what is drawn, so its shadow pass and LOD choices must hand over to Godot's.
2. **Platform exports.** Godot export templates plus the per-platform library builds give Windows, macOS and the browser. The Zig viewer is verified on Linux only (SDL_GPU, Vulkan), with its own WebGL path for the browser.
3. **Asset import.** Lower than it sounds. Both editions read the same GLB files in `assets/`. Godot's import adds automatic mesh LODs, mipmaps and VRAM compression, which mostly serve item 1.
4. **Audio.** Small. The Zig mixer already plays effects and speech. Godot only needs its samples (an AudioStreamGenerator). S.
5. **Interface: keep it in Zig.** 26.6k lines, matched key by key against 0.3.1 (input diff, 1,380 cases). Godot draws the HUD vertices it is handed, as the browser does. Rebuilding it in Godot controls would be the largest single cost with no gain, unless Matt wants 0.3.1's UI look back.

Stays in Zig: the simulation (84k lines in `src/game`, 6.5k in `src/world`, 11k kernels), saves, input bindings and rules, tests.

| Step | Cost |
|---|---|
| Godot project, GDExtension loading the Zig game, window, input, profile folders | 2 to 3 days |
| Render host: meshes, textures, terrain, water, skinned instances (pose texture), people, HUD as a 2D mesh | 1 to 2 weeks |
| 0.3.1's materials, sky and lighting, Godot shadows and LOD in place of the Zig passes | about a week |
| Audio output | S |
| Exports for Linux, Windows and the browser, package checks | 2 to 3 days |
| Checks: input diff, matched views, runs on mjapc and dellpc | 1 to 2 days |

**Spike first (2 to 3 days):** Godot draws the showcase's terrain, buildings and one walking dinosaur from the Zig game with 0.3.1's materials and sky, then one run on mjapc and dellpc. Carry on only if the overview looks like 0.3.1 and runs near its frame rate. The spike works from the Zig tip in a scratch clone, and nothing lands on dev until its figures are in.

Risks: skinned instancing in the Compatibility renderer (a custom shader reading bone matrices from a texture), two hosts to keep alive during the move (SDL viewer and Godot), and the Zig simulation's open gaps against 0.3.1 (below).

## Animations, terrain and terrain tools (Matt's 20:07 question)

The animation improvements are **code, not assets**. No model or clip in `assets/` changed after 0.3.1. The only asset-side detail is that Godot's import keeps clips at 30 Hz where the Zig reader keeps all 65 limb keys, which is an import setting.

| What | Where it lives | Route B | Route A |
|---|---|---|---|
| Dinosaur and owner animation: slope lean, foot reach per hip, jaw clearance, wading on the bed, knees on steep banks, torso twist, neck and tail follow-through, the timed death collapse, swimming strokes | `src/presentation/animation/` (`dino_rig` 1,035, `dino_motion` 185, `dino_fall` 201, `dino_math` 208, `owner_rig` 372 lines, plus tests), on the same `park.pose` kernels 0.3.1 has | Kept as is. Zig computes the bone matrices, Godot only draws the skinned models | Moves into 0.3.1's `native/src` beside `pose_kernel.zig`, which already writes Godot skeletons (`PoseKernel` in `dino_model.gd:283`). Rewire its inputs (animal rows, ground heights, clips) and retire the overlapping GDScript in `dino_model.gd` and `dino_feet.gd`. Dinosaurs 3 to 5 agent-days, the owner 1 to 2 |
| Terrain tools: smooth brush, rectangle grading, sea-edge guard, quote for exactly the drawn draft, planting that skips occupied ground | `src/world/edit_*.zig`, previews in `src/presentation/edit.zig` | Kept as is. Previews go through the host | GDScript ports into 0.3.1's `terrain.gd` and `build_tool.gd`, S to M each, 1 to 2 days in all. Several tool behaviors were already copied back from 0.3.1 |
| Island generation | `src/world/generation/` | Kept | Keep 0.3.1's. The Zig generator had to be revised back toward it (it made half the fresh water and higher land). Only its speed is better: 0.5 s against 3.8 s |
| Ground look (Living Paleoart): limestone joints, shores painted from the lake bed, grass strokes and tire marks in world space, haze by horizontal distance | `src/viewer/shaders/surfaces.glsl`, `park.vert`, `water.glsl` (about 300 lines), `src/presentation/rendering/land_paint.zig` | Redone in Godot shaders. Zig can still paint the maps and hand them over | Redone in 0.3.1's terrain and water shaders, with `land_paint` ported. About 1 to 2 days, then checked by eye under 0.3.1's lighting |

## Route A in detail: what 0.4.0 has that 0.3.1 lacks, ranked

Cost: S is under about 2 hours of agent work, M half a day to a day, L several days. GD = GDScript, NZ = shared Zig in `native/src`.

Of the 121 entries in `docs/engine-changes.md`, 37 restore or match 0.3.1 and 50 are host internals (renderer, viewer, packages, save plumbing, Geonomos). That leaves 34 entries in about 22 features, listed in tiers 2 and 3.

### Tier 1: bugs in 0.3.1 found by the comparisons

Plain fixes, one commit each. Each changes seeded results, so rerun the tick checksums with each one.

| Bug | Where in 0.3.1 | Fix | Cost |
|---|---|---|---|
| A starving animal never breaks off to drink when hunger and thirst both reach 1.0 | `dinosaur.gd:1904` (`thirst > hunger`) | `thirst >= hunger`. Keep the clause: without it, reserve grazers exploded in Zig. Compare the reserve census before and after | S |
| The giant-tree spacing rule does nothing during generation (28 giant pairs within 2 cells over 12 islands) | `main.gd:4028` writes `map.tree`, `giant_near` reads the native copy | Push each promotion to the native map | S |
| The air ambulance flies a patient to a demolished clinic and says "in good hands" | `helicopter.gd:447-466`, `medical.gd:201-210` | Recheck the destination while carrying, as `medic.gd:334` does | S |
| The terrain brush can raise the map's rim and turn the sea into fresh water | `terrain.gd:339-374` | Edge guard | S |
| The same island seed gives a different forest in each new game | `main.gd:4021` uses the global `randf()` | Per-cell hash (`Terrain._hash01`). Changes new islands only | S |
| A darted pterosaur that falls into open water lies on the lake bed | `flight.gd:318-338` | Keep it at the waterline, then fly to the nearest bank on waking (0.4.0 item-142) | S to M |
| Reserve founders can start on the same spot | `wildlife.gd:317` | Skip taken cells | S |
| Mud baths chosen above a dry bank lip or under trees | `dino_routine.gd:376-395` | Lip, slope and tree check | S |
| The museum's excitement boost is clamped away at the next sighting | `visitor.gd:1355` (lift at `:2278`) | `max(e, min(cap, e + gain))`. Ratings rise a little: Matt's OK first | S |
| The safari route stops at the first dead-end spur and never drives the loop | `park_map.gd:2917-2970` | Port the depth-first circuit. Existing tours change | M |
| A bus stop can join a line whose buses cannot reach it | `bus_lines.gd:144-186` | Group stops by road network | M |

Low value: guests' random numbers restart on load (`park_sim.gd:116`), AStar2D tie order (only fixable by moving the foot graph into native code, never measured).

### Tier 1b: speed-ups that go straight back into `native/src`

Same answers, tested against the full scan in Zig: the 8 x 8 block obstacle bitmap for fence queries (`map.zig`, about 35 lines plus a test), neighboring squares read as one span (`spatial.zig`, reserve lookup 124 to 39 ns), short guest phases run on one thread (`jobs.zig` `eachActive`, Zig park tick 1.56 to 1.16 ms). S each, about a day together. They help the CPU side on mjapc, not the GPU side.

### Tier 2: Matt's own asks that only 0.4.0 has

| Feature | How | Cost |
|---|---|---|
| Matt's three key changes (approved 2026-12-18): Esc closes an open window before opening the menu, keys do nothing behind the Esc menu, F, E and H say why nothing happened | GD in `hud.gd`, `menu.gd`, the walk and vehicle handlers | S |
| Food stands serve from the path only (F orders), no stand interior (Matt chose, item-80) | GD | S |
| The adviser's name colored in the question history (Matt asked) | GD (`_fill_answers`) | S |
| The office computer as an early-2000s desktop with the 13 tools, Solitaire and Orbit Rex pinball, park paused (Matt asked, items 80 and 108). The art (`pinball.svg`, `office_*.svg`) is already in 0.3.1's `engine/viewer` | GD | Desktop M, Solitaire M, pinball M to L |
| Longer zoom (Matt noticed it, did not ask) | GD limit in `camera_rig.gd`, with far detail behind High and Ultra only | S for the limit, M with far detail and mjapc checks |

### Tier 3: improvements logged for Matt's veto, by value per cost

1. Walk-meter percentages (S).
2. A ranger finishes treatment on foot when trees stop the jeep (S to M). Fixes a stuck treatment in wooded exhibits.
3. Release button beside each species in the reserve's Animals tab (S).
4. Island survey on New park: land share, peak, landing (S).
5. Ammo and reload readable in the field HUD (S).
6. The death collapse animation alone, ahead of the rest of the animation work (S to M).
7. Take over a helicopter already in flight, H hands it back (M).
8. Sandbox as a separate copy, so grants and Moby never touch the real park (M).
9. Quick, automatic and last-visit saves per park with backups (M).
10. Filterable guest list and a guest's rating broken down (M).
11. Guests step onto the shoulder for staff vehicles on shared paths (M, NZ: about 150 lines of `guests.zig` plus a binding).
12. The rest of the animation work (L, see above).
13. Foreground trees fade when they hide the followed animal (M).
14. Crews park at the curb and walk the last stretch (M to L).
15. Dinosaurs keep apart by body length (M, NZ: `body_spacing.zig` 112 lines plus about 50 in `animals.zig`). Paths change.

These change balance and wait for Matt's pick: a credit line up to $250,000 at 1% a day (S, never in scored exercises), building time of 1 to 10 s (M), a chase time limit in parks (S, measure long chases first), choosing stalls and exits by walking distance (M), a third reserve start filling the island to 1,500 animals (S, heavy on mjapc), saving guests with the park (L).

### Tier 4: tests and tooling

1. **The input diff as Godot's key guard.** `tools/inputdiff/record.gd` is GDScript written against 0.3.1. Unpin `godot.py`, keep `godot-0.3.1.tsv` as the baseline, port the comparator (about 100 lines of `input_diff_test.zig`) to Python and run it nightly (S to M).
2. **The JSON agent board** (`tools/agents/work.py`, `records.py`, `dispatch.py` and their tests, `docs/handoffs/items/`) is edition-neutral. Keep it and close the Zig items (S).
3. **The 647-row parity inventory** (`docs/parity-inventory.md`, `tests/fixtures/parity/`) as a QA checklist, and the seven matched views in `tests/fixtures/parity.json` (S).
4. **The comparison probes as golden tests:** `tools/comparison/reference.py` and the roughly 10 `.gd` probes that already assert (M).
5. **Small carry-backs:** the music credit line in `assets/licenses/credits.txt`, CI hardening (`permissions: contents: read`, `persist-credentials: false`, pinned runner), the rig-check paragraph in `docs/art-direction.md`, the skin-aware error in `tools/environment/simplify.py` (S together).

### Not coming back on route A

The Zig renderer, the SDL viewer, the Clay interface, the browser package and desktop packaging, the Living Paleoart Zig shaders (a reference for ports only), the DPSAVE02 save format and its slots plumbing, the Geonomos comparisons, and the Zig island generator. Parks saved in 0.4.0 do not open in Godot, and there is no converter back (L to write). 0.4.0 made no new art: no new models, sounds or fal spend after December 15.

### Where 0.3.1 is still ahead of 0.4.0

- Reserve ecology: day-24 census (grazers, carnivores, livestock) on seed 987 was 125, 86, 59 in 0.3.1 and 81, 79, 20 in Zig after the December 18 restore. Zig hunting collapses on seed 987 (none on day 17 with 122,367 kg of carcass meat). The case is still marked regressed.
- Of the 647 parity cases, 180 are partial, 1 regressed, 4 blocked and 46 unexamined (`docs/handoffs/comparison-pass.md`).
- Guest ratings run higher in Zig (Critics Week unattended 3.220 against 1.897).

## Godot work on dev after 0.3.1

None. 0.3.1 (0ac406c5, 2026-12-17 15:18 UTC) is the last commit with the Godot game. The next commit touching it is af78a923 (15:47 UTC the same day), which deleted the editor project and extension. Nothing between them changed `scripts/`, `scenes/`, `shaders/`, `native/` or `assets/`. Since then dev holds only the Zig game. Of the 337 asset files 0.4.0 deleted, all were Godot import files (`.import`, `.res`, `.gdignore`). Three files were modified: `credits.txt`, a sunset pane on `bus_stop.glb` (Godot uses its own `.res`) and a README.

0.3.1 contains all of 0.3.0 (master, 4ab3e652) plus 183 commits of Godot work from December 14 to 17. It also holds the Zig engine as it stood that morning in `engine/` (485 files), `native/src/standalone.zig`, `tools/standalone/`, an `engine` row in `tools/test/run_all.sh` and the CLAUDE.md rule that the engine will replace Godot.

## Which base, and how to restore it

Base: **0ac406c5** (`shipping/godot`).

1. Tag the Zig tip first (for example `zig-0.4.0-beta.1`), so every Zig commit stays reachable by name.
2. **One forward commit on dev** whose tree is 0.3.1's, without `engine/` and the tooling that only serves it, plus this plan, the JSON agent board and corrected rule lines in CLAUDE.md and AGENTS.md. No force push: every clone fast-forwards and the history keeps every Zig commit.
3. `tools/setup.sh`, then the full `tools/test/run_all.sh`.

Not recommended: force-pushing dev back to 0ac406c5 (it rewrites shared history and breaks every agent's clone), or keeping the Zig game beside Godot on dev (two games in one tree, against the one-implementation rule).

For route B, the base is instead the Zig tip on dev, with a Godot host folder added after the spike.

## engine/ and Geonomos

- **Route A:** freeze the Zig game at the tag, and don't restore `engine/`. Close items 77, 84, 97, 100, 119, 142, 148, 149, 150 and 151 as dropped with the return, and keep item-43 (tree variety) pointed at Godot. Agents stop claiming Zig items as soon as Matt chooses. The game's `native/src` stays its own copy: Geonomos's primitives came from it. Geonomos, if Matt still wants it, carries on as a separate open-source project with no dependency from the game, and gets no agent time unless he asks.
- **Route B:** the Zig game stays on dev. The SDL viewer and the browser's WebGL host retire once the Godot host covers them. The Geonomos boundary rules stay as written.
- **Route C:** nothing changes.

## Choices made (mine, not confirmed by Matt)

- Each entry of the change log was sorted as restore, host internal or player-visible. The player-visible ones were checked against 0.3.1 by reading its code, not by playing it.
- The restored game would be called 0.3.2, with the next release number left to Matt. The "0.4.0-beta.1" label stays with the Zig tag.
- Living Paleoart's Zig shaders are treated as a reference, not ported wholesale.
- No converter from 0.4.0 saves back to Godot is planned.

## Decisions for Matt

1. Route A (recommended), B (spike first) or C.
2. On A: freeze the Zig game at a tag and stop the agents' Zig items now (recommended), or keep it going as Geonomos apart from the game.
3. Which 0.4.0 things he means by "better in some ways". Those get ported first. Otherwise tiers 1, 1b and 2 go first.
4. Zoom: keep 0.3.1's 260 m, or allow farther on High and Ultra only.

## Left (in order, for route A)

1. Matt's choices above.
2. Tag the Zig tip and pause Zig claims.
3. The restore commit, setup and the full suite.
4. Tier 1 fixes, one commit each, with the tick checksums rerun.
5. Tier 2, then tier 1b, then the input-diff guard (tier 4.1).
6. Tier 3 by Matt's picks.

Rough total for tiers 1 to 2 and the key guard: about 1 to 2 agent-weeks. All of tier 3: another 2 to 3.

## Tests

Nothing ran. This is a plan. Facts were checked with `git log`, `git diff` and reading code in both checkouts. To check them again:

```sh
git log --oneline 0ac406c5..origin/dev -- scripts scenes shaders native assets project.godot  # only af78a923 deletes Godot
git diff --name-status 0ac406c5 origin/dev -- assets                                      # 337 deletions, 3 changes
git show 0ac406c5:scripts/camera_rig.gd | sed -n 108,111p                                 # zoom 8 to 260 m
```
