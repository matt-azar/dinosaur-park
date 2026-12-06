# Dinosaur Park

An original dinosaur park management game (Godot 4, GDScript, full 3D).

## Rules
- The game is **original**: same genre as classic park builders, but no names, characters, art, music, levels or look taken from any existing game or film. Dig sites, species write-ups and UI text are our own.
- It must run well on a laptop with integrated graphics (i7-10510U, Intel UHD, 12 GB). Keep the Compatibility (OpenGL) renderer, low-poly flat-shaded vertex-coloured meshes, one shared material (`MeshBuilder.shared_material()`), merged meshes and MultiMesh. Target: under 300 draw calls.
- Commit or push only when asked.

## Layout
- `scenes/main.tscn`: a bare Node3D; `scripts/main.gd` builds the whole world in code.
- Autoloads: `Game` (`scripts/game.gd`: state, balance constants, species/building/dig-site/objective data, money, feedback) and `Settings` (`scripts/settings.gd`: graphics options in `user://settings.cfg`).
- `scripts/world/`: `terrain.gd` (height field, chunks, picking), `park_map.gd` (grid data, fences, paths, tour track, pathfinding graphs, regions), `park_visuals.gd` (fence mesh, tree MultiMeshes), `visitor_renderer.gd`.
- `scripts/entities/`: `dinosaur.gd` + `dino_model.gd`, `visitor.gd`, `building.gd`, `vehicle.gd` (ranger and tour jeeps).
- Systems: `park_sim.gd` (guest arrivals), `staff.gd` (jeeps and ranger jobs), `research.gd` (expeditions, labs, hatching), `events.gd` (weather, illness, objectives), `save_system.gd`.
- UI: `scripts/ui/hud.gd` (bars, inspector, Feedback/Finances/Dinosaurs/Research window), `scripts/ui/menu.gd` (Esc: saves, graphics), `build_tool.gd` (mouse tools and preview), `camera_rig.gd`.

## Concepts
- Grid is 128x128 cells of 2 m. Fences live on cell edges `Vector3i(x, z, dir)`.
- Regions: areas dinosaurs can roam. A region containing a guest path reachable from the entrance is *public*; a dinosaur there is "loose". Tour track may cross fences (a gate) without making a region public.
- All simulation uses `Game.sim_dt(delta)`. Money goes through `Game.spend/charge/earn` with a finance category.
- Save = JSON in `user://saves/`; load sets `Game.pending_load` and reloads the scene. Visitors are not saved.
- New state must be added to the owner's `to_dict()/from_dict()` (or `load_dict`) and, if it matters, to `_checksum()` in `main.gd`.
- GDScript: `:=` cannot infer from Variant (use typed loops and explicit types); do not name a Node member `ready`; do not capture nodes that may be freed in timer lambdas.

## Testing
Headless simulation (prints a `DAY` line per game day):

    godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --simtest=20000 [--feedback] [--dinos]

Other flags: `--breach` (escape and ranger recapture), `--storm`, `--sick`, `--research` (expeditions and hatching), `--savetest=3000` (must print `SAVETEST PASS`), `--juveniles`, `--window=feedback|finances|dinos|research|menu`.

Screenshot (software rendering is about 3 fps, keep frames near 130, and run one at a time):

    env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --demo --frames=130 --screenshot=/path/out.png --cam=64,26,3.14,0.85,75

After changing scripts, run `godot --headless --path . --import` first to catch parse errors.
