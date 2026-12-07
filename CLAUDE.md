# Dinosaur Park

An original dinosaur park management game (Godot 4, GDScript, full 3D).

## Rules
- The game is **original**: same genre as classic park builders, but no names, characters, art, music, levels or look taken from any existing game or film. Dig sites, species write-ups and UI text are our own.
- It must run well on a laptop with integrated graphics (i7-10510U, Intel UHD, 12 GB). Keep the Compatibility (OpenGL) renderer, low-poly meshes, the few shared materials in `util/looks.gd` (shaders in `shaders/`), merged meshes and MultiMesh. Measured: Medium about 225 draw calls, Ultra about 300.
- The look aimed for is an early-2000s console game: textured, smooth-shaded low-poly models, cut-out foliage cards, bump-mapped hide and water. No art files: every texture is painted in code by `util/tex.gd` at start-up (about 0.5 s) and packed into a few Texture2DArrays so each shader still needs one material.
- Graphics presets (`Settings.PRESETS`): Medium is the default and must stay comfortable on that laptop (the user reported 50-60 fps before the texture work; the textured look has NOT been measured on that hardware yet, only in software rendering, where a frame costs about 45% more). Ultra is meant to be the most it can manage. Anything new and costly goes behind a setting (`detail` = "Surface detail" turns off detail textures and bump maps; `clutter` thins the grass cards).
- Compatibility renderer gotchas: `FOG_MODE_DEPTH` breaks the final sRGB conversion (dark, oversaturated image); keep exponential fog. Sky reflections tint everything blue; `reflected_light_source` is disabled. `source_color` is not applied to `sampler2DArray`, so shaders convert texture colours themselves (`tex_to_lin`) and vertex colours with `srgb_to_lin` (`shaders/common.gdshaderinc`). With `cull_disabled` the engine flips `NORMAL` on back faces; foliage shaders flip it back. Avoid anisotropic filtering and fetches inside branches without `textureGrad`.
- Lighting: the environment's ambient light is off. Shaders add ambient themselves as emission (`hemi()`: sky colour from above, ground bounce from below and from the side away from the sun; globals `amb_sky`, `amb_ground`, `fill_dir` set in `main._update_sky`). The sky is a dome mesh that follows the camera (`shaders/sky.gdshader`), not an engine Sky.
- Commit or push only when asked.

## Layout
- `scenes/main.tscn`: a bare Node3D; `scripts/main.gd` builds the whole world in code.
- Autoloads: `Game` (`scripts/game.gd`: state, balance constants, species/building/dig-site/objective data, money, feedback) and `Settings` (`scripts/settings.gd`: graphics options in `user://settings.cfg`).
- `scripts/world/`: `terrain.gd` (height field, chunks, picking; each vertex carries a tint and ground-texture weights, `map._cell_surface` says what lies on a cell), `park_map.gd` (grid data, fences, paths, tour track, pathfinding graphs, regions), `park_visuals.gd` (fence mesh; conifer, cycad and broadleaf MultiMeshes built by `TreeBuilder`), `visitor_renderer.gd` (guests + blob shadows), `clutter.gd` (grass/flower cards and stones in chunks near the camera), `effects.gd` (dust, splashes, fountain spray, birds; `Game.fx`), `litter_renderer.gd`.
- `scripts/entities/`: `dinosaur.gd` + `dino_model.gd` (one skinned mesh per animal built by `util/skin_builder.gd`: lofted body with UVs and tangents for the scale texture, 3-bone tail, neck, head, thigh+shin per leg), `visitor.gd`, `building.gd`, `vehicle.gd` (ranger and tour jeeps).
- Staff: `staff.gd` crews Ranger Stations (jeeps: tranquilize, treat), Maintenance Workshops (trucks: fences, broken-down buildings), Cleaning Huts (`entities/cleaner.gd`, sweep `map.litter`) and tour stations.
- Guests (`visitor.gd`): names, age group, local/tourist, needs (hunger, thirst, bladder, energy), cash and spending, price judgement (`price_limit`), resort stays (`resort_plan` explains the nights). Prices are per building type (`Game.type_prices`, `Game.set_type_price`, saved with Game); fair price = the data default.
- Systems: `park_sim.gd` (guest arrivals), `staff.gd` (jeeps and ranger jobs), `research.gd` (expeditions, labs, hatching), `events.gd` (weather, illness, objectives), `save_system.gd`.
- UI: `scripts/ui/hud.gd` (status top-left, management dock on the left with badges, speed top-right, build categories bottom with an item flyout only while building, inspector right, camera/help buttons bottom-right; `Settings.ui_scale`), `ui/icon_button.gd`, `scripts/ui/menu.gd` (Esc: tabs Game / Graphics / Interface / Controls), `build_tool.gd` (mouse tools and preview), `camera_rig.gd`.
- Mouse: left click (press and release without moving) always inspects; left-drag pans; Ctrl (or Alt) + left-drag and middle-drag orbit; right-click uses the build tool. `CameraRig.was_dragged` tells the build tool a press was a drag.

## Concepts
- Models are built in code with `util/mesh_builder.gd`: set `mb.mat = Tex.S_WOOD` (or brick, shingle, metal, stone, stripe, glass) before adding parts to choose their surface texture; `ground_shade = true` bakes soft shade towards a model's base. `Building._window` / `_door` add framed glass and doors.
- Grid is 128x128 cells of 2 m. Fences live on cell edges `Vector3i(x, z, dir)`.
- Regions: areas dinosaurs can roam. A region containing a guest path reachable from the entrance is *public*; a dinosaur there is "loose". Tour track may cross fences (a gate) without making a region public.
- All simulation uses `Game.sim_dt(delta)`. Money goes through `Game.spend/charge/earn` with a finance category.
- New parks start with no entrance and the Park Entrance tool active; `BuildTool.place_entrance()` moves it and sets `map.entrance_cell` (the cell in front of its gate, `Building.front_cell`). `--demo` places it at `main.LANDING`.
- Dinosaurs drink only from water reachable inside their region (`map.region_shore`); the Dig Pond terrain tool makes water.
- Save = JSON in `user://saves/`; load sets `Game.pending_load` and reloads the scene. Visitors are not saved.
- New state must be added to the owner's `to_dict()/from_dict()` (or `load_dict`) and, if it matters, to `_checksum()` in `main.gd`.
- GDScript: `:=` cannot infer from Variant (use typed loops and explicit types); do not name a Node member `ready`; do not capture nodes that may be freed in timer lambdas.

## Testing
Headless simulation (prints a `DAY` line per game day):

    godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --simtest=20000 [--feedback] [--dinos]

Economy: tune against `--scratch` (a starter park bought at full price, dinosaurs hatched from paid eggs), never against `--demo` (a free, pre-built showcase park for visual and system tests). Target: a starter park is clearly profitable by day 3 and pays back its cost within about a week.

Other flags: `--scratch`, `--breach` (escape and ranger recapture), `--storm`, `--sick`, `--research` (expeditions and hatching), `--savetest=3000` (must print `SAVETEST PASS`), `--juveniles`, `--drypen` (no pond in the predator pen: thirst warning, then dehydration), `--move-entrance`, `--crowd=N` (frame-time test), `--select=guest|TYPE`, `--window=park|feedback|finances|dinos|research|goals|menu` (`--menutab=N`), `--tool=building:TYPE`, `--zoo` (one of each species, model check), `--preset=N` (applies and saves a graphics preset; screenshots print `RENDER draws=...`).

Screenshot (software rendering is about 3 fps, keep frames near 130, and run one at a time):

    env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --demo --frames=130 --screenshot=/path/out.png --cam=64,26,3.14,0.85,75

After changing scripts, run `godot --headless --path . --import` first to catch parse errors.
