# Rendering and lighting: 0.3.1 against 0.4.0-beta.1

Status: open (waiting on Matt's call between the 0.3.1 frontend and fixing the 0.4.0 renderer)

Matt, 2026-12-18 (19:25 to 19:52 UTC): Medium in 0.4.0-beta.1 draws 3 to 5 times the triangles per draw of 0.3.1, and per draw rises when zooming out instead of in. Every preset is very slow on `mjapc`, where 0.3.1 Low and Medium are playable. `dellpc` handles everything in both. The 0.3.1 lighting is warmer and more dynamic, mornings and evenings much better. 0.4.0 zooms out much further on the Showcase. A full return to 0.3.1 would beat 0.4.0, keeping what we can from 0.4.0. The coordinator asked to hold off on renderer fixes and write this up.

## Done

No code commits. This note and the pictures in project files `triangles-medium/` (side by side, 0.3.1 left, 0.4.0 right): `overview`, `street`, `fp_street`, `morning-*`, `evening-*`, `zoom260-medium`, `zoom260-low`, and 0.4.0 alone at 768 m (`zoom768-*-0.4.0`). The probes below were local and are not committed.

## Short answers

- **Triangles per draw** is batching, not a reversed LOD. Both HUDs count every instance and the shadow pass (Godot 4.7 tested: a 10-instance MultiMesh is 1 draw and 10 times the triangles, and shadows add the casters again). 0.4.0 draws all copies of a model in one instanced draw per surface and pass. 0.3.1 draws one per object or merged chunk. The real excess is in the overview: sun shadows (0.90M against 0.23M) and dinosaurs (0.31M against 0.07M).
- **Zoom direction.** 0.3.1 draws to fixed distances from the camera, so zooming out sheds detail and shadows. 0.4.0 scales its draw range and shadow area with zoom, so zooming out only adds.
- **The farther zoom limit itself adds almost nothing on the Showcase** (+1% triangles from 260 m to 768 m), because 0.4.0 already draws the whole island at 260 m. At 260 m it draws 3.5 times (Medium) and 4.3 times (Low) the triangles of 0.3.1.
- **mjapc is limited by pixels, not triangles.** The main causes are listed below. The largest is that 0.4.0 asks for a high-density window, 2.25 times the pixels on mjapc.
- **Lighting.** The sun path and sun color match. 0.4.0 has no tonemapper, a flat sun through the day, heavier lavender haze, gray-blue shadows, a sky that never darkens at golden hour, and tree crowns with no lit or dark side.

## Measured

Showcase (tick 90,226, 30 dinosaurs, 161 buildings), 1280×720. 0.3.1 is Godot at 0ac406c5 under xvfb with `render_count.gd`. 0.4.0-beta.1 is the browser build of dev 7fa0f9d0 (same instance lists as the desktop viewer, WebGL2 instead of Vulkan) in headless Chromium. Light 0.30 (10:48 AM) unless named. Clock = 6:00 + 16 h × day fraction (`scripts/game.gd:1367`). Counts are draws / triangles including the shadow pass. The 0.3.1 runs had 1 guest, the 0.4.0 runs about 215.

### Matched views, Medium

| View | 0.3.1 | 0.4.0 | 0.4.0 shadow pass |
|---|---|---|---|
| Overview, 120 m | 226 / 0.91M (shadow 0.23M) | 278 / 1.78M | 0.90M |
| Street | 380 / 1.67M (shadow 0.78M) | 326 / 1.74M (guests 0.18M) | 0.67M |
| First person, street | 410 / 2.00M (shadow 1.05M) | 307 / 1.42M | 0.45M |

0.4.0 overview by kind: rigid scenery 1.0M in 178 draws (2,489 instances), dinosaurs 0.31M, trees 0.25M, people 0.10M, ground 0.11M. 0.3.1 overview: merged buildings 0.37M, merged trees 0.13M, far fences 0.10M, dinosaurs 0.07M, terrain 0.07M. In the street views 0.4.0 already uses fewer draws than 0.3.1.

### Zoom, same target and pitch (0.85)

| Distance | 0.3.1 Medium | 0.4.0 Medium | 0.3.1 Low | 0.4.0 Low |
|---|---|---|---|---|
| 120 m | 226 / 0.91M | 270 / 1.76M | 153 / 0.58M | 128 / 0.82M |
| 260 m (0.3.1 limit) | 213 / 0.62M | 297 / 2.19M | 98 / 0.27M | 152 / 1.16M |
| 768 m (0.4.0 limit) | n/a | 297 / 2.21M | n/a | 151 / 1.16M |

- Shadow pass at 260 m: 0.3.1 3k (beyond its 110 m shadow range), 0.4.0 1.04M.
- Triangles per draw going out from 120 m to 260 m: 0.3.1 4.0k to 2.9k, 0.4.0 6.5k to 7.4k.
- The 0.4.0 limit is twice the map extent (`src/presentation/rendering/camera.zig:157`), so on Large and Huge islands the same zoom covers far more park. Not measured.
- Frame times were not measured. The cloud renders in software.

### Morning and evening, Medium

| View | 0.3.1 7:17 AM | 0.4.0 7:17 AM | 0.3.1 8:43 PM | 0.4.0 8:43 PM |
|---|---|---|---|---|
| Street | 409 / 1.73M | 333 / 1.84M | 378 / 1.70M | 336 / 1.89M |
| First person | 439 / 2.05M | 310 / 1.46M | 411 / 2.06M | 306 / 1.54M |
| Overview | 239 / 0.96M | 275 / 1.87M | 233 / 0.92M | 275 / 1.83M |

Pictures: `morning-street`, `morning-fp_street`, `morning-overview`, `evening-*`. In the 0.3.1 morning overview long warm shadows model the ground. In 0.4.0 the same view is flat and hazy.

### mjapc figures already on record

Different scenes, so only the scale is comparable. 0.3.1-era Godot benchmark on Low: 42.3 fps (2026-12-12), 72.6 fps after the drawing pass (dev e2be245, `docs/perf/rendering.md` on shipping/godot). 0.4.0-beta.1 on Low (`docs/perf/mjapc-showcase.md`): overview 22 to 23 fps at first, above 30 after the Low renderer follow-up at 941×1030, and 19.5 fps with the same changes at the high-density 1412×1545.

## Why 0.3.1 runs faster on mjapc

In order of likely size. The first two are about pixels, which is what mjapc is short of.

1. **Window pixel density.** 0.4.0 creates its window with `SDL_WINDOW_HIGH_PIXEL_DENSITY` (`src/view.zig:4620`). On mjapc that is 1412×1545 instead of 941×1030, 2.25 times the pixels. Whether 0.3.1 renders at the scaled size there is unverified.
2. **Pixel cost on every preset.** The procedural ground (`paintedGround`, `src/viewer/shaders/ground.glsl:194`) cost 8.6 ms of the mjapc overview. Haze, grading and lamps run per fragment. 0.3.1 keeps an opaque depth prepass, which 0.4.0 lacks. The cheap Low pipelines apply only when surface, water, effects and shadows are all off (`src/presentation/rendering/gpu.zig:567`), so Medium gets none of them.
3. **Trees.** 0.3.1 merges near trees per chunk and draws far trees as a two-triangle picture without a shadow. 0.4.0 draws every tree as overlapping alpha-tested sheets at every distance. Only Low reduces far canopies (`src/presentation/distant_trees.zig`). Trees were about 8.8 ms of 34.4 on mjapc.
4. **Distance tied to zoom.** 0.3.1 draws to fixed ranges from the camera (`scripts/settings.gd:136`, 240 / 380 / 560 / 850 m by Render distance, buildings and people nearer), caps shadows at 110 m on Low and Medium with 2 splits in a 1024 atlas (`scripts/main.gd:3697`), and stops zooming at 260 m (`scripts/camera_rig.gd:111`). 0.4.0 draws to `distance × 1.72 + max(120, extent × 0.4)` (`src/presentation/rendering/camera.zig:230`) and covers `1.15 × distance + 6` m of shadow around the target (`src/presentation/sun.zig:94`) in one 2048 map on Medium. Shadow casters draw at full detail, so rigid scenery costs more in the shadow pass than in the picture (0.54M against 0.43M at 120 m).
5. **Dinosaurs.** 0.4.0 draws about 28k triangles each until a dinosaur is under 10% of screen height on Medium, then one reduced level. 0.3.1 starts at 40k and halves level by level by screen error (`scripts/settings.gd`, `lod_pixels`). In the overview that is 0.31M against 0.07M, twice over with shadows.

## Why 0.3.1 looks warmer

Same sun path and sun color in both. The differences, largest first:

1. **Tonemapping and sun strength.** 0.3.1 uses Filmic at exposure 1.0, contrast and saturation 1.06, a color lookup and glow (`scripts/main.gd:3619-3635`), and the sun follows `0.62 + 0.38 × sin` through the day (`main.gd:3733`), so mornings and evenings are lower and warmer. 0.4.0 has no tonemapper (albedo × sqrt(light), `src/viewer/shaders/sky.glsl:26-29`) and a flat sun of 1.45 from 9:31 AM to 6:29 PM, dropping to 1.02 at golden hour (`sky.glsl:50`).
2. **Tree crowns.** 0.4.0 flips leaf normals toward the eye (`src/viewer/shaders/model.frag:180`) and lights leaves by `mix(abs(n·sun), sun height, 0.55)` (`model.frag:210`), so crowns have no lit or dark side. 0.3.1 lights baked crown normals directly. Trees fill most of the frame, so this flattens the whole picture.
3. **Haze.** 0.4.0 haze is 2 to 3 times heavier and lavender, and its scattering is a fixed cream instead of the sun's color.
4. **Shadow color.** 0.4.0 pulls shade 39% toward gray-blue (`sky.glsl:70`). Mid-gray in shade is about 0.31 against 0.41 in 0.3.1. Creatures get a warm fill and a rim light on top (`model.frag:216-237`).
5. **Golden-hour sky.** 0.4.0 never darkens the zenith and lifts the upper dome (`sky.glsl:89-97`, `src/presentation/sun.zig:35-39`), while the horizon goes fully orange and pink. 0.3.1 deepens the zenith (`main.gd:3799`).
6. **Clouds.** 0.4.0 cuts warmth by `1 - 0.85 × cloud` (`sun.zig:59`) and grays the sky fully. 0.3.1 grays it by 0.6 × cloud.

## Worth keeping from 0.4.0 (my view, unconfirmed)

- Instanced drawing by model: fewer draws in street and first-person views (326 against 380, 307 against 410).
- The crowd: 0.4.0 draws about 215 guests in the street view for 0.18M triangles.
- Creature fill and rim light, which keep dinosaurs readable against foliage.
- The far zoom, if wanted, only with fixed ranges and far stand-ins so it costs what 0.3.1's 260 m view costs.

## Choices made

- Medium at 1280×720 as the reference, the browser build standing in for the desktop viewer (the desktop viewer cannot run in the cloud). Counts match the desktop's instance lists. Timing does not.
- No renderer changes, per the hold.

## Workarounds

- 0.4.0: local exports added to `src/web.zig` (`probeShot` sets `scene.capture`, `probeSetQuality`, `probeExtent`) and a wrapped `renderer.mjs` that tallies `drawModel` and the landscape by pass and instance kind (kind at offset 112 of the 128-byte instance). Reverted after use.
- 0.3.1: a local patch to `scripts/render_count.gd` reads views from a JSON file named by `RC_VIEWS` (target, yaw, pitch, distance, or eye and look, plus time and fov). With views set it skips `seed_guests`, hence 1 guest.

## Tests

- 0.3.1: worktree of `origin/shipping/godot`, `DINOPARK_CACHE=$HOME/.cache/dinopark tools/setup.sh`, then `RC_VIEWS=views.json xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1280x720 -- --rendercount --rcquick --preset=N --nohud --rcshots=DIR` with its own `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME`.
- 0.4.0: `tools/run.sh showcase --save F`, `tools/web.sh build --output DIR --showcase F --jobs 2`, rebuild `park.wasm` with the probe exports, then drive headless Chromium (`--no-sandbox`) over CDP. Title screen, Showcase, `probeShot(x, y, z, distance, yaw, pitch, fov, light)`, wait 3 frames, read the tally.
- Nothing in the repository changed, so no suite ran.

## Left

1. Matt's call: return to the 0.3.1 frontend, or keep the 0.4.0 renderer and fix it.
2. If 0.4.0 stays, in order:
   - render at logical size by default, or lower the default render scale on high-density screens
   - fixed draw ranges and a fixed shadow distance from the camera, independent of zoom
   - far trees as pictures on Medium
   - cheaper ground and grading per preset
   - lighting: tonemapper, sun energy curve, darker golden-hour zenith, lit and dark sides on tree crowns, lighter sun-colored haze, less blue shade
3. If the 0.3.1 frontend returns: decide which items under "Worth keeping" to port.
4. Real-GPU frame times by zoom on `dellpc`. `mjapc` only with Matt's go. Check the framebuffer size 0.3.1 gets on mjapc.
