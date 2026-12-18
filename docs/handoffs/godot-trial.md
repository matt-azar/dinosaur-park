# 0.5.0 trial: Godot draws the Zig game

Status: open (M0 merged `godot-showcase-trial` into `dev`; M1 resumes on `dev`)

Started on branch `godot-showcase-trial` off `dev` at `b792b85`, then fast-forward merged into `dev` at M0 (2026-12-18). Stage M1 of the [0.5.0 plan](godot-return.md), with Matt's decisions recorded there. The trial has no pass bar: it runs, Matt sees the result and decides the next step.

## Done

- `040df60` The Zig game runs as a Godot 4.7 GDExtension and Godot draws it.
  - `src/godot.zig` is the library root. Its `ParkHost` class opens a park, runs input, the simulation and Zig's presentation each frame, and hands over what to draw. It mirrors `src/web.zig`.
  - `src/godot/gpu.zig` implements the browser bridge's calls (`src/web/gpu.zig`) by recording them instead of drawing. Zig still culls and picks levels of detail, instances, bone matrices and the terrain mesh. Zig's own shadow pass is not recorded: Godot's sun casts shadows from the same instances, plus Zig's offscreen casters as shadow-only draws.
  - `src/godot/gdext.zig` and `gde.zig` are 0.3.1's binding, copied from `shipping/godot` `native/src`.
  - `src/presentation/rendering/host.zig` picks the device: SDL, browser or Godot. `model_gpu.zig`, `gpu.zig` and `audio.zig` use it. `src/web/sdl.zig` takes its five page functions from the Godot root when there is one.
  - `zig build godot` builds `godot/bin/libdinopark_host.linux.x86_64.so`.
  - `godot/` is the Godot project, Compatibility renderer. `scripts/host.gd` draws one MultiMesh per model surface and an ArrayMesh for the terrain. It sets up 0.3.1's environment from `scripts/main.gd`: Filmic tone mapping, the grade table (`scripts/grade.gd`, copied), glow, exponential fog, the sun curve, sky colors, ambient tints and the sky dome (`shaders/sky.gdshader`, `common.gdshaderinc`, copied). The sun's direction is Zig's, so shadows fall where the Zig world puts them. Shadow distance, splits and atlas follow 0.3.1's `_apply_shadows` by preset.
  - `shaders/zig_model.gdshaderinc` ports `model.vert` and `model.frag` to 0.3.1's lighting: Godot's sun and shadows for the key light, the sky and ground hemisphere as emission. It keeps 0.4.0's creature fill and rim. Dinosaurs are skinned from Zig's palette, read from a float texture.
  - Input reaches the game in the browser bridge's form, mapped from Godot keys to SDL keycodes, so Zig's bindings and camera work unchanged.
- `b7f9363` Ground and water: 0.4.0's surfaces lit the 0.3.1 way. `shaders/zig_ground.gdshader` covers paths, roads, plazas, sand, rock, verges and blades. `zig_water.gdshader` covers lakes with foam, ripples and sky reflection. Expensive detail is behind `surface_detail`.
- `0559ce0` Removed agent role assignments from `docs/art-direction.md` and `docs/principles.md` at Matt's request. He edited `godot-return.md` himself in `7e051bd`.

## Measured

Cloud only, software rendering (llvmpipe), 1280×720. Frame times here mean nothing.
- Showcase overview at 10:48 AM: Zig 159 draws, 3,986 instances. Godot 222 draws, 1.97M primitives.
- Street views: Godot 343 to 358 draws.
- Pictures: `godot-trial/gates-noon.png` and `overview-noon.png` in the Claude project files.

## Choices made

- **Godot draws from GDScript.** Godot's RenderingServer is called from GDScript, not from Zig. It was simpler to debug, and about 350 draws a frame is fine for a trial. Move it into Zig if the laptop timings show the script costs time.
- **Instance data in a texture.** Gait, look, tint, kind and first joint go in a float texture. The shader finds each instance's row from a per-draw `instance uniform int draw_start` plus `INSTANCE_ID`. MultiMesh custom data arrived coarsely in the Compatibility renderer: indices above a few hundred came out wrong.
- **Materials by content.** One material per surface, keyed by its parameters and textures, not by address.
- **No title screen.** The trial opens the park directly. The HUD, menus, minimap and audio are not drawn yet (stage M2).

## Workarounds

- `SDL_TimeToDateTime` and `SDL_OpenURL` are exported as stubs from `src/godot.zig`. Save dates show in UTC and "open folder" does nothing.
- `--debug` and `--debug_view N` in `host.gd` were for finding the color bug. Remove them or keep them as tools.

## Tests

- `zig build godot` and `zig build test-core` pass. `zig build test` and the browser build were not run after the bridge changes. Run them before anything merges.
- Pictures under xvfb, from the repository:

  ```sh
  W=~/.cache/dinopark/trial; mkdir -p $W
  zig build godot
  zig build install -Doptimize=ReleaseSafe --prefix $W
  $W/bin/park showcase --save $W/showcase.save
  PARK_EXE=$W/bin/park tools/models.sh $W/models.dp
  godot --headless --path godot --import
  xvfb-run -a -s "-screen 0 1280x720x24" godot --path godot --rendering-driver opengl3 --resolution 1280x720 -- \
    --root $PWD --save $W/showcase.save --models $W/models.dp --profile $W/profile --shots $W/shots --views VIEWS.json
  ```

  `VIEWS.json` is a list of `{"name", "camera": [x, y, z, distance, yaw, pitch], "fov", "light_time", "quality", "frames"}`, with angles in radians as in `tests/fixtures/parity.json`.

## How Matt tries it on a laptop

Not done yet. The commands above without `xvfb-run` and `--shots` open a window. `--quality 0..3` picks Low to Ultra, and `--benchmark SECONDS` prints average fps, the 1% low and the longest frame. A `tools/godot.sh` wrapper that does the steps above was the next item.

## Left

In order, when the trial resumes:

1. **Fix the instance uniform overflow.** Every run prints "Too many instances using shader instance variables" (`instance_buffer_pos`), because `draw_start` is an instance uniform on every MultiMesh. Raise `rendering/limits/global_shader_variables/buffer_size` in `godot/project.godot`, or give each draw its own material copy with a plain uniform. Check that no draw lost its start.
2. **Wire the ground and water into `host.gd`:**
   - `seconds` on both materials each frame;
   - the sky colors and `cover` from `_light` on `water_mat`;
   - the `surface_detail` global, 0 on Low and 1 otherwise;
   - optionally `cell_size` and `blade_limit`, and back-face culling for surface 0 only.
3. **Pictures** of the overview, street and first person at 7:17 AM, 10:48 AM and 8:43 PM, beside 0.3.1's own from `render_count.gd` (see [the render comparison](godot-render-comparison.md#tests)).
4. **Check animation.** A walking dinosaur on screen (skinning), and people and livestock, which stand in their rest pose. `people.vert.glsl` and `poseLivestock` are not ported yet.
5. **Write `tools/godot.sh`** and the laptop steps. Have Matt run Low on mjapc and High on dellpc with `--benchmark`, and look at morning, noon and evening.
6. **Report to Matt** what works and what doesn't. He decides between continuing to M2, changing course, or stopping.

Not in M1, from the plan: fixed draw ranges by Render distance (Zig still scales range with zoom), far trees as pictures, dinosaur levels by screen error, the HUD and audio, and other platforms.
