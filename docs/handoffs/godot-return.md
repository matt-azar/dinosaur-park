# Dinosaur Park 0.5.0: Godot draws, Zig runs the game

Status: open (M0 complete on `dev`, folded into [standalone-roadmap.md](../standalone-roadmap.md); M1 continues on `dev`, see [godot-trial.md](godot-trial.md))

Plan only. No game code has changed. Written by Claude@cloud-bybfyz on December 18, 2026, from a read-only review of Godot 0.3.1 (`shipping/godot`, 0ac406c5) and Dinosaur Park 0.4.0-beta.1 (dev), with the [render comparison](godot-render-comparison.md) folded in.

## What Matt asked (2026-12-18)

- 19:52 UTC: every setting of 0.4.0-beta is very slow on mjapc, where 0.3.1 Low and Medium are playable. dellpc handles every setting in both. 0.3.1's lighting is warmer and more dynamic, mornings and evenings much better. 0.4.0 is better in some ways and zooms out much further. A full return to 0.3.1 would be a substantial improvement, but keep whatever we can from 0.4.0.
- 20:05 UTC: if Godot came back on a limited basis, where would the highest payoffs be?
- 20:07 UTC: can the improved animations, terrain and terrain tools be kept, or would they be redone in Godot?
- 20:11 UTC: "We'll go with 0.5.0 for the combined version. Come up with a full plan."

**Reading taken:** 0.5.0 is the Zig game of 0.4.0 (simulation, saves, rules, interface, animation, terrain tools) with Godot as its frontend (window, input, drawing, lighting, shadows, audio output, exports) in 0.3.1's look. If Matt meant 0.3.1's GDScript game with Zig parts brought into it, that is the [fallback](#fallback-full-return-to-031) at the end.

## Why this split works

- **mjapc is held back by drawing, not by the simulation.** On the showcase opening on Low, main-thread CPU was 3.1 ms and the simulation 0.45 to 0.6 ms of a 43 ms frame (1.77 ms at 4x). The GPU was busy about 35 ms (`docs/perf/mjapc-showcase.md`, `mjapc-pacing.md`). The Zig simulation is the cheap part, so it stays.
- **Everything Matt dislikes is in the drawing** ([render comparison](godot-render-comparison.md)):
  - 0.4.0 asks for a high-density window, 2.25 times the pixels on mjapc (`src/view.zig:4620`).
  - Its procedural ground costs 8.6 ms of the mjapc overview, and it has no opaque depth prepass.
  - It draws every tree as alpha-tested sheets at every distance, about 8.8 ms of 34.4 on mjapc.
  - Its draw range and shadow area grow with zoom (`camera.zig:230`, `sun.zig:94`). Shadow casters draw at full detail: 0.90M shadow triangles against 0.23M in 0.3.1's overview.
  - Dinosaurs have one reduced level: 0.31M triangles against 0.07M.
  - The lighting has no tonemapper and a flat sun, heavy lavender haze, gray-blue shade, a sky that never darkens at golden hour, and tree crowns with no lit or dark side. 0.3.1 has Filmic tone mapping, a sun curve through the day and a deepening zenith (`scripts/main.gd:3619-3635`, `:3733`, `:3799`).
- **The seam already exists.** The browser build runs the whole Zig game under a host that is not SDL by swapping two modules:
  - `src/web/sdl.zig` (326 lines)
  - the GPU device `src/web/gpu.zig` (186 lines). It has about 15 host calls: `createMesh`, `createTexture`, `terrain`, `startFrame`, `prepareModels` with instances, skin poses and the sun, `drawModel`, `landscape`, `endFrame` with the HUD vertices, `minimap` and a few more.

  These are drawn by `src/web/renderer.mjs` (337 lines). A Godot host is the same shape: a GDExtension built from the Zig game that implements those calls with Godot's RenderingServer. 0.3.1 already has the binding (`native/src/gde.zig`, `gdext.zig`). It also has `native/build.sh`, which cross-builds Linux, Windows (loaded under Wine), macOS and a web side module.

## Architecture of 0.5.0

| Zig keeps (from 0.4.0) | Godot takes |
|---|---|
| Simulation, world, kernels, saves (per-park slots, backups, saved guests) | Window at logical size, input events, pointer capture |
| Interface: layout, text, windows, office desktop, Solitaire, pinball. Godot draws the HUD vertices it is handed, as the browser does. Open again since Matt found 0.3.1's interface better, see [Interface](#interface) | Drawing with Godot materials ported from 0.3.1's shaders |
| Input bindings and Matt's approved key behavior | Lighting: environment, Filmic tone mapping, glow, sun curve, sky and fog from 0.3.1's `main._update_sky` |
| Camera, culling and level-of-detail choices, with 0.3.1's ranges (below) | Shadows: Godot's directional light with 0.3.1's distance, splits and atlas by preset |
| Animation: bone matrices for dinosaurs, livestock, people and the owner | Skinning on the GPU from a pose texture, as the browser does |
| Procedural meshes: terrain, roads, paths, fences, bridges, water surface | Post-processing (glow, antialiasing), render scale |
| Audio mixing | Audio output (an AudioStreamGenerator) |
| Asset loading (GLB, packs) and Zig's mesh tools | Exports and packages per platform |

**Drawing policy moves to 0.3.1's.** These rules change in the Zig presentation, because it still decides what is drawn:
- Fixed draw ranges from the camera: 240, 380, 560 or 850 m by Render distance (`scripts/settings.gd:136`), with buildings and people nearer.
- No shadow pass of Zig's own. Godot shadows to 110 m on Low and Medium (2 splits, 1024 atlas, `main.gd:3697`) and farther on High and Ultra.
- Far trees as two-triangle pictures.
- Dinosaur levels halved by screen error (`lod_pixels`), with the baked levels in `data/scenery.dpz`.
- A cheaper ground per preset.

**Kept from 0.4.0's drawing:**
- One instanced draw per model, which gives fewer draws in street and first-person views: 326 against 380 and 307 against 410.
- The cheap crowd: about 215 guests for 0.18M triangles.
- The creature fill and rim light, ported into the creature shader.
- All the animation work.
- The Living Paleoart ground surfaces if Matt prefers them side by side under 0.3.1's lighting (decided at gate G3).
- The far zoom, but only with the fixed ranges and far stand-ins, so it costs what 0.3.1's 260 m view costs.

**Assets:** Zig keeps loading the GLB files and its packs, and hands meshes and textures to Godot through `createMesh` and `createTexture`. That keeps one asset pipeline. Godot does not import the models, so `assets/` stays out of the Godot import. Godot's own mesh levels and texture compression are not needed for the targets. Revisit only if the M4 figures say so.

**Layout:** a `godot/` folder with its own `project.godot`, the host scenes and scripts, the ported shaders and the export presets from 0.3.1. `build.zig` gains a `godot` step that builds the GDExtension for each platform. The Zig packs ship beside the executable, as the Zig desktop package does now.

## Milestones

Costs are rough agent-days. Each milestone ends at a gate. Gates marked Matt need his eye or his laptop.

| # | Milestone | What it does | Gate | Cost |
|---|---|---|---|---|
| M0 | Freeze and set up | Tag the Zig tip `v0.4.0-beta.1` so the beta stays reproducible. Set the version to `0.5.0-dev` in `build.zig.zon` and add a 0.5.0 row to `docs/versions.md`. Pause the renderer and packaging items (77, 84, 97, 119, 148, 149). Keep the simulation and key work (142, 150, 151). Rewrite the AGENTS.md lines about SDL and Zig-only drawing, and the roadmap | none | 0.5 |
| M1 | Spike | Godot draws the showcase's terrain, buildings, trees and one walking dinosaur from the Zig game with 0.3.1's materials, sky and lighting. Pictures and one run on each laptop | **G1 (Matt)**: overview, street and first person at morning, noon and evening look like 0.3.1 to him. On the same views the frame time is no worse than 0.3.1's on mjapc Low and dellpc High, and the drawn kinds' triangles are within 10% of 0.3.1's. No-go means the fallback, with about 3 days lost | 2 to 3 |
| M2 | Host foundation | Every host call implemented (unlit stand-ins allowed), input, camera, HUD and windows, minimap, audio, saves through Zig. Title, new park, play, save, quit, Continue | **G2a**: the key comparison run through the Godot host (all 23 states, 1,380 cases) gives exactly the result of `zig build test-inputdiff`. **G2b**: one scripted session through the SDL viewer and through the Godot host gives identical checkpoint hashes, so Godot cannot change the simulation. `tests/run_all.sh -q` passes | 5 to 7 |
| M3 | 0.3.1's look on everything | Split by material family across 2 or 3 agents: ground, water and sky; rigid scenery, buildings, fences, roads and bridges; foliage; skinned creatures and people; effects, rain, litter and lamps; interiors and the office. Drawing policy to 0.3.1's. Ground choice by side-by-side pictures | **G3 (Matt)**: the 7 views in `tests/fixtures/parity.json`, plus morning, evening, a reserve, an interior and night, approved by him. The count by kind shows no kind missing. Triangles per matched view at most 10% above 0.3.1's | 10 to 15 |
| M4 | Presets and speed | Presets mapped to 0.3.1's values (shadow distance, splits and atlas, render distance, level-of-detail pixels, clutter, detail, render scale), far zoom with fixed ranges, shader warm-up under the loading screen | **G4 (Matt, mjapc needs his go)**: 0.3.1's benchmark route on mjapc Low averages at least 30 fps with a 1% low of at least 25. dellpc High gives at least 60 fps in first person. No stall over 100 ms entering walk mode | 3 to 5 |
| M5 | Platforms | Linux, Windows (cross-built, Wine plus a real machine if Matt has one), macOS (built, tested only on a Mac), the browser per Matt's choice. Retire the SDL viewer and its GLSL once Linux and Windows pass | **G5**: install, launch, play, save, load and quit on each platform. Saves move between platforms | 5 to 7 |
| M6 | Simulation parity (in parallel from M0) | item-142 continues: the 647 comparison cases, the reserve ecology, the year's books | **G6**: 0 regressed, blocked or unexamined cases, and every partial case fixed or accepted by Matt in `docs/engine-changes.md`. Day-24 reserve census on seeds 987, 718 and 12345 inside 0.3.1's spread, with hunting never stopping while hunters and prey live. A year's books on the standard opening within 10% of 0.3.1. The Critics Week rating gap fixed or accepted | 5 to 10 |
| MU | Interface in 0.3.1's look (in parallel, can start now) | Build the [interface comparison](#interface-comparison), then fix what it finds, window by window | **GU (Matt)**: no unexplained difference in any recorded view, and he approves the contact sheets of the main windows | 6.5 to 8 for the tool, then about 1 to 2 weeks of fixes (counted after the first run) |
| M7 | Release 0.5.0 | Every suite, Matt's playtest on both laptops, packages, a devlog entry | **G7 (Matt)**: his approval. Uploads only at his word | 3 to 5 |

**Critical path:** M0, M1, M2, M3, M4, M5, M7, about 29 to 42 agent-days. M6 runs beside it. With two or three agents on M3 and one on M6, that is roughly 3 to 5 weeks of agent time. Matt's gates G1, G3, G4 and G7 set the real pace.

## How the comparisons gate the work

- **Key comparison (item-150).** It joins the gates at M2: run through the Godot host, it must match the headless Zig result case for case. From then on it runs nightly. A new difference fails unless `tests/fixtures/inputdiff/accepted.tsv` lists it with Matt's approval. This guards the one place the frontend could change behavior: input reaching the game.
- **Simulation comparisons (item-142 and the journeys).** The frontend cannot change the simulation, and G2b proves it with checkpoint hashes. So these comparisons gate only the release (G6), not the frontend milestones, and run headless as they do now.
- **Picture and count comparisons.** The matched views come from `tests/fixtures/parity.json` and the render comparison's camera list. The counts come from 0.3.1's `--rendercount` and the host's tally by kind. They gate G1 and G3.
- **Interface comparison (MU).** Every element of every recorded window and HUD state against 0.3.1, numerically. See [Interface comparison](#interface-comparison). It gates GU and then runs in `zig build test` so nothing drifts back.
- **Speed.** G1 and G4 use 0.3.1's benchmark route on both laptops. mjapc runs need Matt's go.

## What is kept and what is dropped

**Kept from 0.4.0:**
- All game code in `src/game`, `src/world`, `src/kernels`, `src/saves`, `src/ui` and `src/integration`.
- The animation (`src/presentation/animation/`).
- The rest of `src/presentation` minus its GPU passes.
- `data/` and the asset tools.
- The tests, the key comparison and the comparison tools.
- The agent board.

**Taken from 0.3.1:**
- Shaders, adapted to Zig's vertex and instance data: `terrain`, `water`, `sky`, `creature`, `tree` and `foliage`, `person`, `world` and the shared includes.
- The environment, tone mapping, sun curve, sky and fog code from `main.gd`.
- The preset values in `settings.gd`.
- The export presets and the cross-build pattern of `native/build.sh`.
- The GDExtension binding.
- The benchmark camera route and `render_count.gd`.

**Dropped:**
- After G3 and G5: the SDL viewer, `src/presentation/rendering/gpu.zig` and its passes, the GLSL in `src/viewer/shaders/` (about 2,200 lines, kept in history as a reference) and the Zig post-processing.
- The SDL desktop packaging.
- The browser's WebGL host once the browser runs on Godot, if Matt picks that.
- 0.3.1's GDScript game stays only on `shipping/godot`.

**Your animation, terrain and terrain-tool question (20:07):** all three are kept as they are in 0.5.0.
- **Animation** is Zig code, not assets: no model or clip in `assets/` changed after 0.3.1. It lives in `src/presentation/animation/` (`dino_rig` 1,035, `dino_motion` 185, `dino_fall` 201, `dino_math` 208, `owner_rig` 372 lines) on the same `park.pose` kernels 0.3.1 has. Zig computes the bone matrices and Godot only skins and draws.
- **The terrain tools** (`src/world/edit_*.zig`) and **island generation** stay in Zig.
- **Only the ground's look is drawing.** Its surface functions (`surfaces.glsl`, `ground.glsl`, parts of `park.vert`, `water.glsl`) move into a Godot ground shader. They should be cheaper per preset, since `paintedGround` alone cost 8.6 ms on mjapc.

## engine/ and Geonomos

- **engine/** no longer exists by that name. On December 17 it became the repository's root Zig package (`src/`, `data/`). In 0.5.0 that package is the game. Its SDL viewer retires at M5. `src/web` stays as the browser version until the browser runs on Godot, if Matt wants that at all.
- **Geonomos.** Its separation plan gave it "rendering, input, UI framework and audio" as presentation primitives. In 0.5.0 Godot does drawing, input and audio output, so that row leaves Geonomos. It stays a separate candidate with zero dependencies, as today. Recommended: no agent time on it until 0.5.0 ships, then Matt decides whether it carries on as a library of simulation primitives (RNG, storage, jobs, spatial index, navigation, terrain).
- **Rules to rewrite at M0:**
  - AGENTS.md: "./play for the SDL3 viewer", the Zig-only drawing rules and the Living Paleoart renderer line.
  - `docs/standalone-roadmap.md`: milestones 6 and 7 are replaced by this plan.
  - `docs/versions.md`
  - `docs/engine-parity.md`: header only.

## Risks

- Skinned instancing in Godot's Compatibility renderer. It needs a custom vertex shader that reads bone matrices from a float texture, as the browser host does. Custom vertex channels must be float formats (half floats and bytes arrive broken in Godot 4.7). The spike proves it with one dinosaur.
- Per-instance data has to fit what Compatibility supports: MultiMesh transforms, color and custom data (both enabled, per the CLAUDE.md note).
- Two hosts must stay working from M2 to M5, the SDL viewer and Godot. G2b keeps them honest.
- The Zig simulation still trails 0.3.1 in places: reserve ecology is regressed, with hunting collapsing on seed 987 and 180 partial cases. M6 has to close those before release, whatever the frontend.
- The browser through Godot means a wasm side module of the whole Zig game, plus threads and memory limits. That is why it is kept out of the desktop path.

## Interface

Matt, 2026-12-18 22:54 UTC: "The 0.3.1 UI was better." He did not say yet whether he means the look (text, panels, icons), the layout of the windows, or how it behaves.

**Sizes, counted.**
- 0.3.1's interface is 12,086 lines of GDScript in `scripts/ui/`: `hud.gd` 5,398 with every window, `menu.gd` 1,039, `loading_screen.gd` 1,023, `title.gd` 690, `ui_kit.gd` 655, `minimap.gd` 485 and the widgets. Its build tool (`build_tool.gd`, 2,478) and keys (`keys.gd`, 321) come with it.
- It reads the GDScript game directly: 179 distinct `Game.` members and 145 members of other game classes (`Staff`, `Research`, `Wildlife`, `Keys` and the rest), plus the properties of dinosaur, building and guest objects in the inspector.
- The Zig interface is 26.6k lines: management windows 18,154, HUD 4,598, office desktop and its games 2,356, palette 612, bindings 500 and the rest. Both use the same fonts (`assets/fonts/sourcesans3`, `fraunces`).

| Option | What it means | Cost | Consequence |
|---|---|---|---|
| **1. Restore 0.3.1's interface in Godot** | Bring 0.3.1's GDScript interface into `godot/` and feed it from a new Zig data and command API instead of the GDScript game | 23 to 36 agent-days. Zig data and command API 6 to 10. Port and rewire the windows, HUD, menus and inspector 8 to 12. Split input so Godot owns interface actions and forwards world actions, with the Controls tab over Zig's bindings, 2 to 3. Carry the 0.4.0-only features over (list below) 5 to 8. Hover, scroll and key checks 2 to 3 | The Godot side grows from about 5k to about 20k lines. **Two interfaces:** Matt kept the Zig viewer as a second frontend (decision 9) and the browser stays on Zig until desktop ships (decision 5). Both use the Zig interface, so every interface change is made twice, against the one-implementation rule, or those two fall behind |
| **2. Bring the Zig interface to 0.3.1's look and layout** | Godot draws the Zig interface's layout (Clay's boxes and text runs instead of finished triangles) with Godot's text and 0.3.1's panels, rounded corners, portraits and build pictures. Then each window is matched to 0.3.1 from side-by-side pictures | 4 to 6 days for the drawing, then 1 to 2 weeks for the windows | One interface on Godot, the Zig viewer and the browser. The layout matching also helps the Zig viewer and browser. Their text stays Zig-drawn |
| **3. Fix only what Matt names** | Match 0.3.1 in the windows or details he lists | Days | Smallest, if the difference is a few things |

**0.4.0 interface features 0.3.1's lacks** (option 1 has to rebuild these in GDScript):
- Matt's three approved key behaviors: Esc closes an open window first, keys do nothing behind the Esc menu, F, E and H say why nothing happened.
- Adviser names colored in the question history (Matt asked).
- The office desktop with Solitaire and Orbit Rex pinball (Matt asked). It could stay Zig-drawn on the monitor in either option.
- Saves per park (quick, automatic, last visit) with backups, the sandbox as a separate copy, the third reserve start, the island survey.
- The guest list with a filter and the rating broken down.
- Terrain tool controls (Round or Rectangle, smooth) and the live price strip.
- Walk-meter percentages, ammo and reload in the field HUD, pack supplies.
- The release button beside each species in the reserve.
- Prompts for taking a helicopter in flight, letting everyone off a bus and ordering at a food stand.
- The whole-dollar balance and the credit line in Finances.

**Recommendation:** ask Matt what is better about 0.3.1's interface first. If it is how it looks and how its windows are laid out, option 2 gets there with one interface on all three frontends. Option 1 is the faithful copy, but with the Zig viewer kept it means two interfaces for as long as both live.

**Matt's answer (23:01 UTC):** "The 0.4.0 UI was meant to replicate 0.3.1 but it did a poor job. It looks very similar but many aspects are slightly wrong and agents so far have been ineffective at identifying them, so I've had to individually identify and document everything manually so far. If we could come up with a more effective and systematic way of making the zig UI look more like 0.3.1 then that would be ideal." So option 2, with the comparison below doing the finding instead of Matt.

### Interface comparison

The same pattern as the key comparison (`tools/inputdiff/`, item-150): record 0.3.1, record the Zig game in the same states, diff, and every difference is a bug unless listed. The difference is what is recorded: every visible element's geometry and style, not what a key did.

**Why agents missed things.** Agents compared pictures by eye and read code side by side. A 3 px padding, a font one size off or a slightly different tan does not stand out in a picture, and the code does not line up (0.3.1 is Godot Controls with a theme, the Zig interface is hand-placed boxes). Numbers do line up. One example of the kind of trap the diff catches: Zig font sizes are capital heights (`src/ui/font.zig:1`), 0.3.1's are em sizes (`theme.default_font_size = 15`, `hud.gd:885`). Source Sans 3's capitals are 0.66 em, so 0.3.1's default text is a 9.9 px capital, while item-140 set standard button labels to an 11 px capital (16.7 px em). Whether that is a real 11% difference depends on the logical pixel scale, which the recording settles. Not yet checked.

**1. Record 0.3.1** (`tools/uidiff/record.gd`, run in a scratch copy of 0.3.1). Reuse the key comparison's runner (`tools/inputdiff/godot.py`, given the recorder to load) and its state entry code (move the `STATES` entry functions out of `record.gd` into a shared file both recorders load), not copies. For each view: reset, enter the state, open the window and tab, pause the clock, put the pointer off the interface (or on the named control for hover views), wait 3 frames, then walk the Control tree and write one JSON line per visible Control (`is_visible_in_tree`, on screen, alpha above 0):
- node path, class, global rectangle in logical pixels, clip rectangle (inside a ScrollContainer) and draw order;
- text (Label, Button, RichTextLabel parsed text, LineEdit), font file, font size, font color with parent `modulate` multiplied in, outline, alignment, wrapping, clipping or ellipsis;
- the resolved style box (`get_theme_stylebox`): fill color, border widths and color, corner radii, content margins, shadow size, offset and color; a texture style's file;
- TextureRect and icons: texture name, size, stretch, modulate; container separations; ProgressBar values.

It also saves a picture of the interface alone: the 3D world hidden and a flat gray clear color, so only the interface differs.

**2. Record the Zig game** (`src/ui/record.zig`). A `?*Recorder` on `Ui`, null except in the test. The `Canvas` calls append one record each, before tessellation: `plate` (a window or panel), `box`, `shade`, `rule` (a border), `rect`, every text run through `font.draw` (text, face, capital height converted to em with the face's ratio, color, position, measured width), `picture` (icon id and size) and `area` (a clickable rectangle and its action, the counterpart of a Button). About 10 hooks in `src/ui/hud/hud.zig` and `src/ui/font.zig`, plus the office frame. The views are driven by the key comparison's headless harness (`src/integration/input_diff_test.zig`) with the same state names. Positions are logical pixels, so 0.4.0's high pixel density window does not matter. The interface picture is the HUD mesh rasterized over the same gray (a small numpy script over the triangles and the baked glyph atlas). Once the Godot host draws the interface (M2), it makes these pictures itself and the records stay the same, because they are taken before drawing. So the comparison works today on 0.4.0 and carries over to 0.5.0 unchanged.

**3. Same data, same size.** Both load the same park: the showcase as 0.3.1 saves it, converted for the Zig game with the offline importer (`docs/import-saves.md`), both paused on the first frame. 1600 × 900 at interface scale 100% first, then 1280 × 720 for wrapping (`_fit_flyout`) once the first size is clean. Values that still differ (the clock, frame rate) are masked per view.

**4. Match and diff** (`src/integration/ui_diff_test.zig`).
- Windows first: pair each 0.3.1 window with the Zig plate whose title text matches, and compare the window rectangle. Everything inside is then compared in window coordinates, so a window that sits 6 px off is one line, not a hundred.
- Text: same string (digits masked where the view says) at the nearest position. A string on one side only is MISSING or EXTRA, a near match by edit distance is a wording difference.
- Boxes: fills paired by overlap (at least half), borders to their fills, icons by name and position, 0.3.1 Buttons to Zig `area`s.
- Fields and tolerances: position and size within 1 px; font face exact; em size within 0.25 px; colors within ΔE 2 after blending alpha over the panel beneath; alpha within 0.02; corner radius and border width within 0.5 px; padding (text inset from its box) and gaps between siblings within 1 px; alignment inferred from the text's place in its box; ellipsis shown or not; which of two overlapping elements is on top.
- Output, one line per difference: view, element (0.3.1's node path and text, for example `staff › Table › "Wage"`), field, the 0.3.1 value, the Zig value, status.

**5. Known and accepted lists** (`tests/fixtures/uidiff/`), as in the key comparison: `DIFF` fails, `FIXED` means a `known.tsv` line no longer differs (remove it), `STALE` names a view no longer recorded, `UNSTABLE` lines (different between two 0.3.1 recordings) are skipped. `known.tsv` holds open differences with a note. `accepted.tsv` holds only what Matt approved, each line naming its `docs/engine-changes.md` entry: the 0.4.0-only features listed above appear as EXTRA elements in their views, and the three approved key behaviors' hints.

**6. Matt's notes check the tool first.** Each of his manual notes becomes a `known.tsv` line, citing the note. Before the tool is trusted, every one of them must come out as a DIFF line. A note the tool misses names a field or a view the recorders lack, and it gets added. Then the tool finds the rest, and Matt reviews results instead of hunting for them. **Where his notes live: not found yet.** They are not on dev (docs, handoffs, item files, commit messages since 2026-12-16) or in the project files (the uploads are patches, pictures and a thread export). Matt is asked for them.

**7. Pictures for review** (`tools/uidiff/sheet.py`, outside the test). One page per window in project files `ui-diff/<date>/`: 0.3.1 and Zig side by side, a pixel difference image, both sets of boxes outlined over each other (0.3.1 green, Zig magenta), and a crop pair at 3x for each DIFF line, largest first. In the Zig viewer and browser the text is the baked atlas, so text pixels differ a little by design. The numbers gate, the pictures are for Matt's eye. Through the Godot host the text is Godot's, as in 0.3.1.

**8. Views** (about 120 for the park run): the HUD in the key comparison's 23 park states; the 15 dock windows (`WINDOW_TITLES`, `hud.gd:137`) and each tab, about 45; the Esc menu's 7 tabs and the title's menus, about 15; the inspector for each kind (dinosaur, guest, staff, building, exhibit and fence, vehicle, goat or pig, nest), about 10; the 9 build categories with their flyouts and one hover card each, about 18; adviser cards closed and open, notifications, a tooltip, the title and the loading screen, about 10. Reserve, survival and missions follow as separate runs, as they do for keys.

**9. As a test.** `zig build test-uidiff` alone, and inside `zig build test`, reading the committed 0.3.1 recordings (`tests/fixtures/uidiff/godot-0.3.1/`). Recording 0.3.1 again is a manual step, as for keys.

**Cost:** 6.5 to 8 agent-days for the tool. 0.3.1 recorder with the shared state entry and runner, 1.5 to 2. Zig recorder hooks and the view driver, 1.5 to 2. Matching, the test and its lists, 2. Pictures and sheets, 1. Matt's notes in and the check that each is caught, 0.5 to 1. The fixes are counted after the first run; the earlier guess of 1 to 2 weeks for the windows stands until then. It does not wait for the Godot host, and it does not touch the paused renderer items.

## Choices made (mine, not confirmed by Matt)

- The reading of "combined version" above.
- The seam is the GPU calls, not a rebuild of 0.3.1's GDScript drawing code against Zig state. That rebuild would mean rewriting tens of thousands of lines tied to 0.3.1's game objects.
- Zig keeps loading assets. Godot does not import the models.
- The interface stays Zig's and is brought to 0.3.1's look (Matt, 23:01 UTC). The [interface comparison](#interface-comparison)'s tolerances, views and order are mine.
- The release bar in G6, and the 10% triangle and frame-time margins in G1 and G3.

## Matt's decisions (2026-12-18, 20:24 UTC)

Settled in the Claude project's main channel. The list he answered had six items: the seven below without the simulation release bar.

1. **Reading confirmed.** "Combined" means the Zig game drawn by Godot in 0.3.1's look.
2. **Pause** the Zig renderer and packaging items 77, 84, 97, 119, 148 and 149. Yes.
3. **No pass bar for the trial.** Matt changed this one: the trial (M1) has no pass-or-fail bar and no automatic fallback to a full 0.3.1 return. Run it, report, and Matt decides the next step. The G1 numbers above are kept only as measurements to report.
4. **Zoom:** keep 0.4.0's far zoom with fixed draw distances.
5. **Browser:** keep today's Zig browser build until the desktop version ships.
6. **The simulation release bar (G6):** not decided yet.
7. **Geonomos:** no agent time until 0.5.0 ships.

### Additional decisions (2026-12-18, 22:06 UTC)

8. **One-phase on `dev`:** Merge `godot-showcase-trial` into `dev`, execute M0 on `dev`, and run M1–M7 directly on `dev`.
9. **Keep the standalone Zig viewer on `dev`:** The standalone Zig engine is a long-term project, so do not retire or delete `src/view.zig`, `src/viewer/`, or the SDL GPU backend at M5. Keep it compiling on `dev` as a secondary native frontend while Godot is the primary 0.5.0 desktop frontend.
10. **Keep `shipping/godot` frozen at `0ac406c5`:** Leave it in place as the frozen 0.3.1 GDScript reference (never push 0.5.0 commits there).
11. **Tags created and pushed:** `v0.3.0` (`4ab3e652`), `v0.3.1` (`0ac406c5`) and `v0.4.0-beta.1` (`b792b853`).
12. **Interface (23:01 UTC):** keep the Zig interface and bring it to 0.3.1's look (option 2), found systematically rather than by his manual notes. See [Interface comparison](#interface-comparison).

## Decisions for Matt (as first proposed)

1. **Confirm the reading:** 0.5.0 is the Zig game drawn by Godot in 0.3.1's look, not 0.3.1's GDScript game with Zig parts added.
2. **Pause now** the Zig renderer and packaging items 77, 84, 97, 119, 148 and 149, since Godot replaces that work (recommended).
3. **The spike's bar (G1):** it looks like 0.3.1 to you, and runs no slower than 0.3.1 on both laptops. Fall back to a full return if it fails.
4. **Zoom:** keep 0.4.0's far zoom with fixed draw ranges and far stand-ins (recommended), or go back to 0.3.1's 260 m.
5. **Browser for 0.5.0:** keep the current Zig browser build until the desktop ships (recommended), or move the browser to Godot from the start.
6. **The simulation release bar (G6)** as proposed, or your own.
7. **Geonomos:** no agent time until 0.5.0 ships (recommended).

## Fallback: full return to 0.3.1

Used if G1 fails or Matt prefers it.

- **Base:** 0ac406c5. No Godot work happened on dev after it. The next commit touching the Godot game is af78a923 (2026-12-17 15:47 UTC), which deleted it. Nothing between them changed `scripts/`, `scenes/`, `shaders/`, `native/` or `assets/`. 0.4.0 deleted 337 Godot import files and changed three others (`credits.txt`, a sunset pane on `bus_stop.glb`, a README). It added no new art.
- **Restore:**
  1. Tag the Zig tip.
  2. Make one forward commit on dev whose tree is 0.3.1's, without `engine/` and its tooling, plus the JSON agent board and corrected rule lines. No force push.
  3. Run `tools/setup.sh` and the full `tools/test/run_all.sh`.

  Parks saved in 0.4.0 would not open, and there is no converter back.

Ranked ports into the Godot game. S is under about 2 hours, M half a day to a day, L several days.

1. **Bugs in 0.3.1 found by the comparisons.** One commit each, with the tick checksums rerun. Check each against the Zig game too during M6.

   | Bug | Location | Fix | Cost |
   |---|---|---|---|
   | Thirst never wins a tie with hunger | `dinosaur.gd:1904` | Change to `thirst >= hunger` | S |
   | Giant-tree spacing ignored during generation | `main.gd:4028` | — | S |
   | Air ambulance flies to a demolished clinic | `helicopter.gd:447-466` | — | S |
   | Brush can raise the map rim into a lake | `terrain.gd:339-374` | — | S |
   | Same seed gives a different forest | `main.gd:4021`, global `randf()` | — | S |
   | Darted pterosaur sinks to the lake bed | `flight.gd:318-338` | — | S to M |
   | Reserve founders share a spot | `wildlife.gd:317` | — | S |
   | Mud baths on dry lips | `dino_routine.gd:376-395` | — | S |
   | Museum excitement boost clamped away | `visitor.gd:1355` | Needs Matt's OK | S |
   | Safari route stops at the first dead end | `park_map.gd:2917-2970` | — | M |
   | Bus stops on lines that can't reach them | `bus_lines.gd:144-186` | — | M |

2. **Speed-ups straight into `native/src`.** All are the same answers, faster: the fence-query block bitmap (`map.zig`), the span scan (`spatial.zig`, 124 to 39 ns) and short guest phases on one thread (`jobs.zig`). About a day.
3. **Matt's own asks that only 0.4.0 has:**
   - His three key changes, approved 2026-12-18 (S).
   - Food stands served from the path only (S).
   - Adviser name colors (S).
   - The office desktop with Solitaire and pinball (desktop M, Solitaire M, pinball M to L).
   - Longer zoom behind High and Ultra (S to M).
4. **Improvements logged for his veto:**
   - Walk-meter percentages
   - A ranger finishing treatment on foot
   - Per-species release button
   - Island survey
   - Field ammo display
   - The death collapse
   - Taking a helicopter in flight
   - Sandbox as a separate copy
   - Per-park recovery saves
   - The guest list and rating breakdown
   - Guests stepping aside for staff vehicles
   - The rest of the animation work. It moves into `native/src` beside `pose_kernel.zig`, which already drives 0.3.1's skeletons (`dino_model.gd:283`): dinosaurs 3 to 5 days, the owner 1 to 2.
   - Terrain tool modes: smooth, rectangle and edge guard, 1 to 2 days.
   - Ground shading, 1 to 2 days.
5. **Tooling:**
   - The key comparison turned into Godot's key guard: `tools/inputdiff/record.gd` is GDScript written against 0.3.1 (S to M).
   - The JSON agent board (S).
   - The 647-row parity inventory as a QA checklist (S).
   - `tools/comparison/reference.py` and its asserting probes as golden tests (M).
   - The music credit line and CI hardening (S).

## Tests

Nothing ran. This is a plan. Facts were checked with `git log`, `git diff` and reading code in both checkouts. The figures come from the render comparison, `docs/perf/mjapc-*.md` and `docs/handoffs/comparison-pass.md`. To check the base facts again:

```sh
git log --oneline 0ac406c5..origin/dev -- scripts scenes shaders native assets project.godot  # only af78a923, which deletes the Godot game
git diff --name-status 0ac406c5 origin/dev -- assets                                      # 337 deletions, 3 changes
sed -n 1,30p src/web/gpu.zig                                                              # the host calls a Godot host implements
```

## Left

1. M0 is complete on `dev` and folded into [standalone-roadmap.md](../standalone-roadmap.md) (tags pushed, `godot-showcase-trial` merged, version set to `0.5.0-dev`, items `77, 84, 97, 100, 119, 148, 149` paused, docs updated).
2. Finish M1 on `dev` (see [godot-trial.md](godot-trial.md)) and report screenshots and laptop timings to Matt.
3. Build the [interface comparison](#interface-comparison) (MU) once Matt says where his manual interface notes are, then fix what it finds.
4. Confirm the G6 simulation release bar with Matt, proceed through M2–M7, and delete this handoff when 0.5.0 ships.
