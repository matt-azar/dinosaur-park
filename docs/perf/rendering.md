# What the picture costs (workstream E of the performance pass)

Draw calls and triangles kind by kind, what was cut and how to measure it again. Started 2026-12-12. Targets (Matt, 2026-12-12): at least 30 fps on Low on the old laptop (`mjapc`), 60 fps the goal on the mid-range machine (`dellpc`, called `omarchy` in notes before 2026-12-14), mainly in first person. Acceptance for this workstream: the showcase overview on Medium under 600 draw calls and under 1 million triangles, with before and after pictures that match.

## How to measure

    env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --rendercount --rcout=/tmp/count.csv --rcshots=/tmp/shots --nohud

`--rendercount` (`scripts/render_count.gd`) loads the showcase, tops the guests up to 350, sets the benchmark's time of day and stops the simulation, then at each of the benchmark's shots (overview, exhibit, sweep, low, horizon, and since step 12 walk, in first person) takes one kind of thing after another out of the picture and reads the renderer's totals: what is missing is that kind's cost, its shadows included. `(shadow pass)` is everything the sun's shadow pass draws. Software rendering gives the same counts as a graphics card, so the cloud container will do (about five minutes for the five shots of 2026-12-12; six since the first-person walk of step 12). `--rcquick` reads only the whole picture and the shadow pass of each shot (half a minute), `--rcshot=NAME` one shot (`--rcat=K` K of the way through it, half by default), `--preset=N` another preset, `--rcshots=DIR` saves a picture of each shot at the same moment every run. Frame rates are `./play --benchmark=all` on a real machine.

What each kind costs in time, on a real graphics card: add `--rctime` (`./play --rendercount --rctime --preset=0 --nohud --rcout=/tmp/low.csv`). Each reading is then also timed over 60 frames (`--rctime=N` for another count) with vsync off and the simulation stopped, and `RTIME <shot> <kind> gpu= draw_cpu= frame= spread=` lines give the milliseconds the kind costs (`all`: the whole frame). On the laptop a single reading wandered by up to 2 ms (the desktop's compositor takes 9% to 18% of the graphics card, and for half a minute after loading the processor is at 90 C and throttled), and kinds that draw nothing read from -2.5 to +2.3 ms. So since 2026-12-13 a kind is read three times, each time beside a reading of its own with the kind back in the picture, and the line gives the median and `spread=` (the largest GPU reading less the smallest). Kind `(nothing)` takes nothing out: what it reads is the noise of that shot. Timing starts 30 s after loading (`--rcwarm=SECONDS`). `--rckinds=trees,terrain` reads only the kinds with one of those words in their name, which is what makes a run short: all kinds of all shots are about 36,000 frames, ten to fifteen minutes on the laptop. `--preset=N` saves the preset as the player's own, so on Matt's machines run it with a user folder of its own (`XDG_DATA_HOME`, `XDG_CONFIG_HOME`, as `tools/test/run_all.sh` does).

Every figure below is Medium, 1600 x 900, the showcase with 350 guests, from `RCOUNT` lines of such a run.

## Before (dev 764f434, 2026-12-12)

| Shot | Draw calls | Triangles | Of which the shadow pass |
|---|---|---|---|
| overview | 568 | 1.29M | 36k |
| exhibit | 338 | 1.29M | 512k |
| sweep | 463 | 1.95M | 667k |
| low | 826 | 2.46M | 723k |
| horizon | 591 | 1.39M | 86k |

What it was made of:

- Buildings and decorations: 164 on the showcase, each its own node drawn at full detail whatever the distance: 179 to 251 draw calls and 0.44M to 1.09M triangles in every shot but the exhibit close-up. The models are heavy (restaurant 12,876 triangles, cleaning hut 11,988, carnivore feeder 13,696, resort 30,050). Every imported model carried a distant level, but a model was merged into a building without it unless it had the `batch_lod` meta, and most did not.
- Fences: a chunk (64 m) within about 55 m of the camera was one merged mesh at full detail (2,900 triangles a section), drawn again for its shadow: 0.41M to 0.88M triangles in the three close shots. Further off, the distant level: 127k to 265k.
- Staff on foot: one draw call each and another for the shadow (a one-instance MultiMesh): 84 draw calls in the overview, 157 in the low shot.
- Vehicles: 18 to 72 draw calls, 52k to 194k triangles.
- Near trees: 68 to 126 draw calls (a MultiMesh a chunk and kind, two surfaces), few triangles.
- Guests: 13 draw calls in all (`VisitorRenderer`), 32k to 152k triangles.
- Dinosaurs: 23 to 32 draw calls, 69k to 126k triangles. Terrain: 26 to 65 draw calls, 53k to 133k.

## Step 1: buildings by distance (`BuildingDraw`)

`scripts/world/building_draw.gd`. A building near the camera is its own node with its full model, as before. Further off it is one instance in a MultiMesh shared by every building of its model, drawn with the model's distant level (`MeshLod.far_copy`, the importer's last level with only the vertices it uses, same material and texture):

| Level | From the camera | Drawn as | Shadows |
|---|---|---|---|
| near | under `NEAR_R` (30, 60, 80, 110 m by the Model detail setting since step 3; 45, 60, 80, 110 m by View distance when this step was made) | its own node, full detail | yes |
| mid | to where the sun's shadows end (110, 170, 260 m by the Shadows setting) | distant model, MultiMesh a model | yes |
| far | to the render distance | distant model, MultiMesh a model | no |
| out | beyond | nothing | |

A level is left 4 m further out than it is entered. Levels are looked at again only when the camera has moved a meter, a setting changed or a building came, moved or went (`Building._enter_tree`, `move_to`, `_exit_tree`). A rifle scope narrows the field of view and the near range grows to match. The building's own model is taken out by its layers (not `visible`), so the server at its counter is still drawn.

`ParkArt.mesh()` now gives every imported model the `batch_lod` and `lod_error` meta from its surface's last level, so anything built from one (`MeshBuilder.add_art`) carries a distant level, near buildings included (the engine switches to it by size on screen).

## Step 2: fences by distance

`ParkVisuals`. A chunk's fence is now two static meshes made in one pass: the plain parts (concrete feet, piers, wires, gates, bridges) and the imported posts and panels merged at their distant level. Nothing is merged at full detail any more. Within `FENCE_FULL_R` of the camera (12, 24, 34, 50 m by the Model detail setting since step 3; 16, 24, 34, 50 m by the View distance setting when this step was made) the posts and panels are drawn piece by piece from eight MultiMeshes shared by the whole park (four parts, whole and distant), in blocks of 8 cells: blocks in range whole, the rest of that chunk distant, and the chunk's merged mesh hidden meanwhile. A camera high over the fences counts as that much further off. The pieces' meshes have the part's size baked in, so an instance is a turn and a place and normals stay true. Damage tint is the instance color.

So a full section's 2,900 triangles are spent only where they can be told from the distant level, and never for a whole 64 m chunk and its shadow.

## After steps 1 and 2

| Shot | Draw calls | Triangles | Shadow pass triangles |
|---|---|---|---|
| overview | 568 to 447 | 1.29M to 1.00M | 36k to 20k |
| exhibit | 338 to 372 | 1.29M to 0.83M | 512k to 254k |
| sweep | 463 to 443 | 1.95M to 1.12M | 667k to 309k |
| low | 826 to 756 | 2.46M to 1.80M | 723k to 602k |
| horizon | 591 to 461 | 1.39M to 1.03M | 86k to 64k |

Buildings alone: overview 179 draw calls and 567k triangles to 59 and 285k, low 251 and 1.09M to 176 and 794k. Fences alone: sweep 1.02M triangles to 266k, exhibit 774k to 191k. A walk-height view beside a timber fence and a viewing tower (`--showcase --cam=112,25,2.6,0.3,9`): 593 draw calls and 2.82M triangles to 496 and 1.42M. The pictures of the five shots and that close-up match (project files `perf-rendering/`).

The exhibit close-up draws more calls than before (372 against 338): a MultiMesh of far buildings covers the whole park and is never culled as a whole, so every model in the park costs its draw call even when its buildings are behind the camera (42 to 49 calls in every shot). See "Left to do".

## Step 3: the Model detail setting

`Settings.models` (Low, Medium, High, Very high: one more line in the Graphics tab and in every preset) says how near a thing must be to be drawn whole:

| Model detail | Buildings whole within (`BuildingDraw.NEAR_R`) | Fences whole within (`FENCE_FULL_R`) | Pixels a simpler level may be off (`Settings.lod_pixels`) |
|---|---|---|---|
| Low | 30 m | 12 m | 3 |
| Medium | 60 m | 24 m | 1.5 |
| High | 80 m | 34 m | 1 |
| Very high | 110 m | 50 m | 0.75 |

The last column is the viewport's mesh LOD threshold (it was the engine's 1 at every preset), set in `ParkVisuals.set_tree_distance`. It is what the dinosaurs go by: their models are 40,000 triangles whole with five or six levels, each half the one before, so 3 pixels draws a dinosaur with about a quarter of the triangles 1 pixel does at the same distance. From 40 m the animals look the same at Low, Medium and High (the species lineup, `--zoo --cam=122,48,3.14,0.35,40 --preset=N`). Settings saved before the option existed take their preset's value. These figures are ours, not Matt's.

## Step 4: staff on foot drawn together (`PersonBatch`)

`scripts/world/person_batch.gd`, `scripts/entities/person_body.gd`. `Person.single` now returns a `PersonBody` (still a one-instance MultiMesh, used as before by the owner, servers, indoor staff and the balloon's crew). A body whose parent is a `StaffWalker` or a `Cleaner` is on the batch's roll while it is in the tree and visible, and while it is in the camera's view it is drawn as an instance of one MultiMesh a uniform, with a blob shadow under it as the guests have. A few bodies of the roll are looked at each frame (all of them every 8 frames): out of view a body is its own node again, which the engine culls for nothing, so a swing of the camera never finds a walker missing. A body in the batch tells it when it has moved (the transform notification) and `Person.set_pose` goes to the batch, so nothing is gone through every frame. Like the guests, staff are drawn to 0.6 of the render distance and cast real shadows only from the Medium Shadows setting up (so on the Low Shadows setting, which the Medium preset uses, they have a blob where they had a real shadow). `--peopletest` checks that a body joins, follows, leaves and comes back.

Never turn off a body's transform notification (2026-12-15, Matt's "frozen park ranger"): a `VisualInstance3D` moves its own picture only on that notification, so with it off (as `PersonBatch.leave` did until then) a body that left the batch as the camera looked away stayed drawn where it was, frozen mid-step, while its walker walked on, and a click there found nobody. Checked under xvfb with `RenderingServer.instances_cull_aabb`: with the notification off a MultiMeshInstance3D's instance stays at its old place when its parent moves 50 m. `--peopletest` checks the notification stays on after a body leaves.

## After steps 3 and 4 (Medium)

| Shot | Draw calls | Triangles | Shadow pass draw calls |
|---|---|---|---|
| overview | 447 to 383 | 1.00M to 0.92M | 37 |
| exhibit | 372 to 379 | 0.83M to 0.81M | 142 |
| sweep | 443 to 444 | 1.12M to 1.06M | 163 |
| low | 756 to 631 | 1.80M to 1.66M | 268 to 204 |
| horizon | 461 to 447 | 1.03M to 1.01M | 79 |

From the start: overview 568 draw calls and 1.29M triangles to 383 and 0.92M, low 826 and 2.46M to 631 and 1.66M. (`--rendercount --rcquick`, 2026-12-12.)

## On the laptop after steps 1 and 2 (2026-12-12, dev d62f38a)

`./play --benchmark=all` on `mjapc` (i7-10510U, Intel UHD, a 941 x 1030 window, 350 guests, mains power), against the same run before the pass (`CLAUDE.md`, "Benchmark"). The whole report and the per-kind lines are in project files `perf-rendering/mjapc-2026-12-12-after-steps-1-2.md`.

| Preset | fps before | fps now | 1% low | Drawing CPU ms | GPU ms | Draw calls | Triangles |
|---|---|---|---|---|---|---|---|
| Low | 35 | 42.3 | 14.5 | 4.09 | 11.33 | 623 | 513k |
| Medium | 28.5 | 30.9 | 11.3 | 6.38 | 20.71 | 689 | 961k |
| High | 22 | 24.1 | 8.7 | 7.66 | 34.92 | 767 | 1,523k |
| Ultra | 15.5 | 15.2 | 5.2 | 9.00 | 59.42 | 1,164 | 3,002k |

What it says about where drawing work pays:

- Game logic takes about 770 ms of every second on the main thread at any preset (guests 343 ms, from the benchmark's "frame by system" lines). The frame rate on Low and Medium is what is left divided by the engine's time a frame: 230 / 5.38 = 42.7 fps on Low, 240 / 7.90 = 30.4 on Medium. So there a millisecond of drawing CPU (draw calls) is worth about 8 fps on Low and 4 on Medium, and the graphics card (busy 48% of the time on Low, 64% on Medium) does not limit anything until the logic is cheaper. High is at 84% and only Ultra is limited by the card.
- With the simulation stopped the whole picture is 12 to 16 ms on Low and 21 to 26 ms on Medium (`RTIME all`, `--nohud`): the ceiling drawing sets, about 70 and 43 fps.
- GPU time by kind (two passes, simulation stopped). Low: near trees 1 to 5 ms (12k to 18k triangles, so it is pixels: cut-out leaves drawn over each other), far buildings 1 to 2.3, terrain 1 to 3, far fences 0.6 to 2, near buildings up to 1.6. Medium: near trees 1.5 to 8 (a third of the frame in the sweep), terrain 2.4 to 4.8, the shadow pass 1 to 5, guests 1 to 3, far buildings 1 to 2.7.
- Draw calls of the 3D world alone: Low 150 to 257 (far buildings 39 to 41 of them in every shot, near trees 12 to 42, terrain 12 to 39, vehicles up to 33), Medium 262 to 524 (near trees 62 to 126, the shadow pass 30 to 181, near buildings up to 67, mid buildings up to 54, vehicles up to 54, far buildings 42 to 49).
- The HUD was more draw calls than the world on Low: about 120 for the HUD and about 400 for three advice cards while they are shown (337 draw calls without the cards, 724 with). See step 5.

## Step 5: adviser faces as pictures

`scripts/ui/portrait.gd`. A face (Dave, Paula) is some fifty shapes, and each polygon and its smoothing outline was a draw call in every frame the face was on screen: about 130 a face. A face is now painted once into a small viewport at the size it has on screen, read back, kept as a texture (`Portrait._pictures`, by kind and pixel size) and drawn as one rectangle. Until the picture is there (three frames) it is drawn shape by shape as before, and headless always. Measured in the cloud (`--demo --managerdemo --frames=200 --screenshot`, the `RENDER` line): 798 draw calls to 435 with three advice cards up, and the Paleontology window with one face 675 to 536. In a window the face is the same to the pixel. On an advice card at rest (82% solid, `Hud.ADVICE_QUIET`) the face is a little dimmer than it was: the shapes used to be faded one by one, so the lower ones showed through the upper, and now the whole face fades as one picture like the rest of the card.

## Far copies while loading

`BuildingDraw._add` makes a model's distant copy when its first building enters the tree, so the 100 to 200 ms it takes for forty models falls in the loading screen's park stage and not in the park's first frame.

## Step 6: grass and stones within a time budget

`scripts/world/clutter.gd`. The laptop's benchmark charged the grass 0.8, 1.8 and 4.5 ms of script time a frame at Medium, High and Ultra. Two things made it: every half second every near chunk's signature was computed again to see whether its ground had changed (11 chunks in 2.2 ms on Medium, 25 in 5.5 ms on Ultra, headless in the cloud), and a chunk was built whole in one frame (2.0 ms on Medium, 4.7 on Ultra, up to three in a frame while the camera moves).

- A chunk is built a few rows a frame until the frame's time is up (`BUDGET` 1 ms, `BUDGET_SHOWN` 4 ms for a chunk whose place already shows grass, so a change under the camera does not linger). These two figures are ours.
- A chunk is looked at again only when something says its ground changed: the map's path, road and tree signals, `Clutter.ground_changed(rect)` (a building placed, moved or removed calls it), and otherwise one chunk in turn every fourth frame as a net for changes nothing announces (mowing, growth).
- The builder itself: arrays sized once from blanks and written by index (a tuft's normals, texture coordinates and layer never change, so only corners and colors are written), the terrain's height and slope read straight from its arrays, the grass length looked up once a 4-cell block.

The meshes are the same: every one of 35 chunks' five arrays compared equal to the old code's at Ultra (`--showcase --preset=3 --simtest=500`, headless). Headless in the cloud a chunk at Ultra now takes 3.1 ms spread over frames, the worst frame while chunks that show are built is about 4.2 ms, and with the camera still the grass costs about 0.1 ms a frame.

## What the counts do not show (read from the engine)

Read from Godot's `drivers/gles3/rasterizer_scene_gles3.cpp` and confirmed against the project settings 4.7 reports:

- **A depth pass before the color pass.** On desktop cards the Compatibility renderer draws every opaque surface once to depth alone and then again in color (`rendering/driver/depth_prepass/enable`, on by default, off by itself for PowerVR, Mali, Adreno and Apple). The first pass is in neither the draw-call nor the triangle counts, so every opaque draw call costs the main thread twice. It saves shading of hidden pixels. Whether that trade pays here is being timed on both machines (variants by an `override.cfg` in the project root, which is read at start, never committed).
- **Draw order.** Opaque things are sorted by material `render_priority`, then by sixteen layers of distance (near first), then by shader. So within a layer the terrain may be drawn before what covers it. With the depth pass on this costs nothing.
- **The sun's shadow** is lit in the base pass: no second pass over everything for it.
- **Anisotropic filtering** is 4x by default (`rendering/textures/default_filters/anisotropic_filtering_level` 2) and the foliage, model and people shaders ask for it, against `CLAUDE.md`'s "avoid". In the same trial.

In software rendering the picture is the same with the depth pass off and with anisotropic filtering off (five shots side by side), and the counts are unchanged.

## Step 7: far buildings merged by block (2026-12-13)

`scripts/world/building_draw.gd`, `scripts/util/layer_stack.gd`, `shaders/building_far.gdshader`, `world_far.gdshader`, `far_hide.gdshaderinc`, `native/src/draw_kernel.zig`. Far buildings were a MultiMesh a model and level: 35 models in 49 surfaces on the showcase, 42 to 49 draw calls in every view (the whole-map MultiMeshes were never culled), up to 54 more at the shadow-casting level, and all of those again in the depth and shadow passes.

- The distant levels of every building in a block of 64 cells (128 m, `BLOCK`) are one mesh of two surfaces: the imported models, their textures scaled to one size as the layers of one array (`LayerStack`: 256 pixels on Low Model detail, 512 otherwise, `LAYER_PX`, our figures), and the plain vertex-colored parts (`world_far`, the world shader's body now lives in `shaders/world_surface.gdshaderinc`).
- A building near the camera is still its own node. It is left out of its block by a bit in the block materials' `hidden` (each vertex carries its building's slot in `CUSTOM0.x`), so crossing the near range costs no mesh work. A block holds 256 buildings (`HOLDS`), a second block opens beyond that.
- A block is made again a frame after a building in it is added, moved or removed (one block a frame). Until then that building is its own node at any distance. The index lists are joined by `DrawKernel.offset` in the library, and `DrawKernel.widen` reads the engine's 16-bit level-of-detail lists for `MeshLod.coarsest`.
- A model with a surface of another material is not merged and is drawn as before, its MultiMesh now boxed around its buildings so it is culled. On the showcase that is 25 of 164 buildings: the viewing platform, tower, dome and dome entrance (their plain parts use a material that is neither `Looks.world()` nor `Looks.architecture()`, not looked into further, and the dome has glass).

Showcase, Medium, 350 guests, `--rendercount --rcquick --nohud` at 1600 x 900 in the cloud, before (dev 96e8820) and after:

| Shot | Draw calls before | after | Far and mid buildings before | after |
|---|---|---|---|---|
| overview | 383 | 354 | 47 | 18 |
| exhibit | 368 | 329 | | 23 |
| sweep | 442 | 404 | | 43 |
| low | 630 | 565 | | 31 |
| horizon | 445 | 405 | | 21 |

The pictures match (side by side and enlarged crops of far buildings, `/tmp` only). Triangles rise in close views (low 1,672k to 1,856k): a block in view is sent whole, the hidden buildings as triangles without area. Costs measured in software rendering only: preparing 35 models and their texture layers 0.4 s in all while the park loads (reading each texture back and scaling it), a block's mesh 0.4 to 15.6 ms (the largest: 37 buildings, 90k vertices). Neither is measured on a real card yet.

## Step 8: near trees merged by chunk (2026-12-13)

`scripts/world/park_visuals.gd` ("Near trees merged by chunk"), `native/src/tree_kernel.zig`, `shaders/foliage_merged.gdshader`, `scripts/util/layer_stack.gd` (now with alpha), `scripts/tree_test.gd`. A near chunk's trees were a MultiMesh a model: up to six draw calls a chunk for the ordinary trees, 62 to 126 on the showcase at Medium, and again in the depth and shadow passes.

- A chunk's six ordinary tree kinds become one mesh at their simple level (the importer's one distant level), and the chunks round the camera one mesh at full detail with the simple level as its level of detail (so the engine still switches it). The two giant kinds stay MultiMeshes (few, and a texture of their own size). Beyond `_lod_distance` the far camera-facing trees are as before. On Low (Model detail 0) that distance is capped at 90 m (`ParkVisuals.LOW_MESH_TREE_M`); the higher presets keep the 130 m floor. The cap is there because, on the UHD 630, the merged simple trees are the largest steady GPU cost in the exhibit and the cards past them measure as nothing.
- Whole within `_merge_r`: where the engine itself would switch the ordinary trees to their simple level (an error of e meters shows e x height / (2 tan(fov / 2) d) pixels, against `Settings.lod_pixels`), times 1.4 for the edges of a wide screen (`TREE_EDGE`, ours). Medium at 900 pixels high: 53 m. A chunk leaves its whole form 4 m past that (`TREE_SLACK`, ours) and is let go 32 m past it; a simple mesh is let go 128 m past `_lod_distance` (ours), so only the chunks round the camera hold meshes.
- The trees' six textures are the layers of one array (`LayerStack`, 512 pixels, `TREE_LAYER_PX`, ours; the originals are 768 x 576 and 768 x 768) read back while the park loads (36 ms on the showcase).
- `TreeKernel.build` writes the surface in the engine's own byte layout on a `WorkerThreadPool` task, and the main thread only hands it over (`RenderingServer.mesh_add_surface`): 0.6 to 1.7 ms a chunk in the cloud. Built from arrays (`add_surface_from_arrays`) the engine's conversion took up to 7.6 ms of the main thread (a whole chunk of 114,000 vertices: 42 to 64 ms headless). One chunk is made at a time, the nearest first; until a chunk's mesh is ready, and after its trees change until it is made again, its MultiMeshes draw it. The task loads nothing and touches no node, so B's rule (nothing loads beside the loading screen's workers) holds.
- The wind sways each tree as it swayed alone: every vertex carries its tree's root, size and turn.
- `--nomergetrees` turns it off (the MultiMeshes as before), for pictures before and after. Headless runs never merge.

**An engine fault found on the way.** Godot 4.7's Compatibility renderer hands a shader only bytes / 4 values of a CUSTOM channel (`drivers/gles3/storage/mesh_storage.cpp`, `attribs[i].size = fmtsize[fmt] / sizeof(float)`): of four half floats it passes the first two (z 0, w 1), of two half floats one, of four bytes one. Only float channels arrive whole (fixed on Godot's master, where the size is divided by the type's own). So the trees' channel is four floats, the layer, size and turn packed in the fourth as one whole number below 2^23 (`TreeKernel`'s `pack`). Any new CUSTOM channel in this renderer: use a float format.

**The triangle counts.** The renderer counts a MultiMesh's triangles once, not once an instance (100 instances read as many as 1). So every earlier "trees: few triangles" was a count of one tree a chunk and kind, and the counts below rise where merged trees replace MultiMeshes without the work rising: the near MultiMeshes drew all their trees at the level chosen for the whole chunk's box, which near the camera is full detail.

Showcase, Medium, 350 guests, `--rendercount --rcquick --nohud` at 1600 x 900 in the cloud, with `--nomergetrees` (before) and without (after), the same dev:

| Shot | Draw calls before | after | Shadow pass before | after | Merged meshes drawn (simple, whole) |
|---|---|---|---|---|---|
| overview | 355 | 300 | 37 | 14 | 51, 0 |
| exhibit | 327 | 231 | 129 | 74 | 30, 5 |
| sweep | 404 | 299 | 153 | 93 | 33, 5 |
| low | 565 | 465 | 176 | 121 | 26, 4 |
| horizon | 405 | 325 | 71 | 31 | 20, 4 |

The pictures match (side by side, enlarged crops and a difference image: mean difference 1.1 to 5.1 of 255, the rest from moving cloud shadows and the balloon). The leaves are a touch softer close up (512-pixel layers, and the merged material does not ask for anisotropic filtering, which the trial found costs nothing either way). Video memory: 400,000 to 720,000 vertices in merged meshes in a shot, 44 bytes each (about 18 to 32 MB) plus the indices, and the texture array about 11 MB. Not yet measured on a real card.

`--treetest` (with `--demo`, in the suite): the kernel's surface against the engine's own conversion of the same trees (format, counts, points, normals and tangents within one step, attribute, index and level lists byte for byte), then whole under the camera, simple around it, the MultiMeshes hidden, and after a tree is planted the chunk back on its MultiMeshes and then merged again with the tree in it.

### Ordinary trees in Living Paleoart (Codex, 2026-12-14, pending review)

The six ordinary textures now match the 512 px square merged layers. A trunk and two painted sprays occupy each texture. Solid wood and bent branches replace full-tree cutout slices, so fewer transparent pixels overlap. The original LOD errors (0.009 times nominal height in meters), chunk merging, one surface per mesh, mipmaps and alpha test stay in place. Both giants keep their own meshes, textures and separate MultiMeshes. Rebuild with the ordinary tree recipe in `tools/environment/README.md`, including the forest atlas for the two-triangle level.

| Model | Full triangles before → after | Simple triangles before → after |
|---|---:|---:|
| Conifer A | 504 → 486 | 90 → 84 |
| Conifer B | 542 → 534 | 96 → 96 |
| Cycad A | 652 → 640 | 148 → 116 |
| Cycad B | 926 → 874 | 204 → 160 |
| Broadleaf A | 482 → 468 | 96 → 96 |
| Broadleaf B | 458 → 468 | 82 → 96 |

On dellpc (GTX 1660 Ti, 932 × 1005), `./play --rendercount --rctime --rckinds=trees,nothing --preset=0 --nohud` measured the ordinary trees in `trees merged` at 0.022, 0.113, 0.077, 0.033, 0.035, 0.045 ms before and 0.010, 0.049, 0.030, 0.012, 0.009, 0.023 ms after (overview, exhibit, sweep, low, horizon, walk). Separate `trees near` MultiMeshes measured within 0.005 ms of zero. Every tree group's draw calls matched on Low and Medium. Keep the original tree bounds when rebaking because `ParkVisuals` uses the near mesh box for both the distant quad and chunk culling. These timings measure the dedicated GPU only. The 1–5 ms range on mjapc remains a separate hardware check.

## Step 9: mipmaps on every model texture (2026-12-13)

75 of the 109 textures in `assets/environment/` were imported without mipmaps (`mipmaps/generate=false` in their `.import`: most buildings, the office furniture, the survival kit, the ruins, goats, pigs, vultures and the two giant trees). Far off, a texture without mipmaps is read a texel here and there across the whole image, which shimmers as the camera moves and misses the graphics card's texture cache. All 109 now have them. The import of the 75 grows from 24.2 MB to 35.4 MB (they stay lossless, as before), and their video memory by a third (about 164 MB to 218 MB if every one is loaded; a park loads only the models it uses). The five shots side by side match (mean difference 0.9 to 4.3 of 255, nearly all of it people who walk differently now that each park has its own random seed); far buildings are a touch smoother. The draw counts are unchanged. Any machine reimports them by itself after the pull (10 s here).

Not done, a choice for Matt: every model texture is uncompressed in video memory (compress mode lossless or lossy, which only shrinks the file). Imported as VRAM compressed (S3TC on the desktop) they would take about a quarter to a sixth of the memory and of the bandwidth on the laptop's shared memory, which is likely worth something on its GPU, at the cost of block artifacts on the fal textures and larger files (about 0.7 to 1.4 MB a 1024-pixel texture with mipmaps, against 0.1 to 0.5 MB now). Measure on the laptop before deciding.

## Step 10: viewing platform, tower and dome entrance in the far blocks (2026-12-13)

Their plain parts are of `Looks.interior()` (the world material with brighter colors and ambient, for eye level), which step 7 left out, so 25 of the showcase's 164 buildings were their own MultiMeshes. `BuildingDraw._part` now takes that material too, and the block's plain vertices say which of three materials they are of (`CUSTOM0.y`: 0 world, 1 architecture, 2 interior; `INTERIOR` in `shaders/world_surface.gdshaderinc`), so a far tower keeps its light wood. Without that flag the far towers were nearly black at dusk. Only the four Viewing Domes stay out (glass). Buildings in blocks 139 to 160. Draw calls 300/233/299/459/325 to 297/230/286/456/321 (the five shots, Medium), the shadow pass about the same. A far tower at dusk side by side before and after: mean difference 0.18 of 255.

## Step 11: litter drawn without walking the map (2026-12-13)

A's `--framecost` spike lines found `LitterRenderer` taking 5.6 to 6.8 ms a rebuild (every 0.5 s while the litter changes) on the showcase with 5,000 guests: it walked all 65,536 cells for litter, which only ever lies on paths, and worked out every piece again. Now it walks the path cells (kept until `ParkMap.graph_version` moves; 1,479 on the showcase), keeps each cell's nine pieces once worked out (again if the ground under the cell moves), fills each kind's MultiMesh buffer at once, and spreads a rebuild over frames, at most 0.5 ms a frame (`BUDGET_USEC`, ours). Same run (`--showcase --crowd=5000 --framecost=1500`): litter's mean 0.19 to 0.06 ms a frame, and it is gone from the five worst frames (it was in three). A rebuild of 700 pieces is about 2 ms of work over four frames. The `--litter` picture matches.

## Step 12: a first-person shot in the benchmark, and walk mode's shadows warmed while loading (2026-12-13)

Matt's frame-rate targets are mainly for first person, and none of the benchmark's five shots was. `./play --benchmark` now ends each preset with a sixth shot, `walk`: the owner in first person, walking at 3 m/s (`Benchmark.WALK_SPEED`, ours) from the gate along the guest paths toward the dinosaur of the exhibit shot, looking at where it stood at the start (a fixed point, so runs see the same view; along the way ahead once within 6 m). It comes last, so the first five shots are the same as before, and the report's `first five` line is the figure to compare with older runs. On the showcase the walk passes the gate's kiosk, roads, a footbridge stair, the exhibit fences, trees close up and the Viewing Tower (`--rendercount --rcquick --rcshot=walk --rcat=K` counts and pictures any point of it: K 0.2, 0.5 and 0.8 gave 179, 142 and 103 draw calls, 1.14M, 1.05M and 0.91M triangles, shadow pass 29 to 38 draw calls).

The shot found a stall: the first step into walk mode drew one frame of 4.5 to 4.9 s in the cloud's software rendering (the next time 0.5 s, as any frame there). Walk mode lights the park with another kind of sun shadow (`main._apply_shadows`: one orthogonal map instead of two or four splits), and the Compatibility renderer compiles each material's shader again for each kind the first time it draws with it. `ShaderWarm` (`scripts/util/shader_warm.gd`, added in `main.gd` right after `Loading.done()`) draws the park's first frame under the loading screen with the other kind and the next as the settings say: the first step into walk mode 4.5 s to 1.9 s (software rendering, the same run). The same frames also draw one goat, one pig, one vulture and one fish in front of the camera (`Livestock.present_for_compile`, `ShaderWarm.present_fish`), because those MultiMeshes stay at zero visible instances until something is close, and the fish cull box only covers the water so a high camera's speck grows it for that frame. The benchmark does it again when it applies a preset, during the warm-up. The overview aim sits at the livestock draw distance and above the fish, so the first one of either used to compile mid-sweep (grok-29, `docs/handoffs/low-tail.md`). The engine keeps every shader it compiles on disk (`user://shader_cache`, on by default in `rendering/shader_compiler/shader_cache/enabled`, read from Godot's `drivers/gles3/shader_gles3.cpp`: 24 MB after one benchmark), so all of this is a first-run cost, again after an update that changes shaders: the same benchmark again on the same user folder steps into first person with a slowest frame of 719 ms, about two ordinary frames in software rendering. What is left of the first run's 1.9 s is likely materials first seen up close in walk view (grass tufts, the person shaders at eye level); a general warm-up that draws each material once in both shadow kinds under the loading screen would take the rest. A benchmark with a user folder of its own starts with no cache, which is why the first time into first person is kept out of its figures. The benchmark keeps the first time out of its figures: after the first warm-up it steps into first person for 2 s (`FIRST_PERSON_WARM`), reports that time's slowest frame on its own line (`The first time into first person`), and warms up again before measuring.

## The depth pass and filtering trial on the laptop (2026-12-13)

`./play --benchmark=0` and `=1` on `mjapc` (dev 60a2a05, mains, 941 x 1030, a user folder a run), four variants by `override.cfg`, twice: A as is, B depth pass off, C anisotropic filtering 0, D both. The laptop was in use, so half the runs were disturbed (a key press set double speed, a pause, the window on the other screen). From the runs that held up:

- Depth pass off, Medium: drawing CPU 5.59 to about 5.0 ms, GPU 20.45 to 22.10 ms, frame time unchanged (29.84 A, 29.50 B, 29.85 D). Keep it on at Medium and above.
- Depth pass off, Low: drawing CPU 3.6 to 2.94 ms in the one clean run, GPU up 0.1 to 0.6 ms. No clean frame time (both B runs disturbed). Perhaps half a millisecond to gain on Low: not shown.
- Filtering 0: GPU down 0.3 to 0.5 ms on Low and 0.7 to 1.5 on Medium, no fps change at these presets. Only the cut-out foliage gets softer (cycad leaf edges, crown speckle, far wire fence mesh), visible on Medium side by side, not on Low.
- Pictures with the depth pass off: nothing missing or drawn through, in any shot. No errors in any log.

Rerun on Low on an idle laptop (2026-12-13 04:07-04:20 local, dev e2be245, A B A B A B, all six clean, the game unfocused on a workspace of its own): median A 72.6 fps / 13.77 ms, B 75.0 fps / 13.34 ms. Drawing CPU 3.75 to 2.91 ms, GPU 10.63 to 10.73, 1% low unchanged (34.1 / 34.5). The gain is all in the views from above (low shot 15.24 to 13.90 ms). The exhibit and first-person walk shots gain nothing: GPU rises 0.7 to 1.0 ms there.

Decision: keep the depth pass on. About 3% on Low in the strategy view, nothing in first person (the view the targets are for), and a GPU cost on Medium. It is a project setting read at startup, so no preset can switch it.

## The pass on real hardware, and the presets (2026-12-13)

`./play --benchmark=all` on `dellpc` (the mid-range reference: i7-9750H, GTX 1660 Ti on NVIDIA 620.85.02, fullscreen 1920 x 1080, mains, "performance" profile), dev 843f8f8, the handoff's recipe: A as on dev, B `--nomergetrees`, A again, one user folder of its own for the three (so only the first had no shader cache). Hyprland ignores `--fullscreen` at start and tiles the window, so each run was made fullscreen by hand under the loading screen; every report says Window (1920, 1080). The CPU package reached 95 to 100 C in every run, as on 2026-12-12. No errors in any log. Copies of the reports: `~/dinopark-bench-2026-12-13/` on `dellpc`, key lines in project files `perf-rendering/omarchy-2026-12-13-after-pass.md`.

| Preset | first five, fps, 2026-12-12 (b19737c) | first five now, A / A again | walk (first person) now | first five, mean ms | GPU ms | draw CPU ms | draw calls | triangles |
|---|---|---|---|---|---|---|---|---|
| Low | 87.6 | 211.0 / 210.8 | 208.6 / 207.3 | 4.74 | 1.98 | 1.57 | 324 | 686k |
| Medium | 81.2 | 169.3 / 166.3 | 176.8 / 170.8 | 5.91 | 3.26 | 2.05 | 428 | 1,433k |
| High | 78.2 | 151.6 / 146.2 | 161.5 / 156.9 | 6.60 | 4.98 | 2.33 | 552 | 2,628k |
| Ultra | 74.8 | 109.6 / 108.6 | 162.4 / 165.6 | 9.12 | 7.65 | 2.78 | 792 | 4,728k |

- The frame is about half what it was, and the game logic most of the gain: at Medium the guests are 0.51 ms a frame (3.14 in phase 0), the animals 0.73 (1.42), staff 0.39 (1.27), vehicles 0.21 (1.00); the engine's own share 2.76 ms (3.66). Ultra now leans on the card (7.7 of 9.2 ms); the other presets leave it idle 2 to 5 ms a frame.
- 1% lows in the first five: Low 92, Medium 80, High 71 to 73, Ultra 54 to 55. Rare frames of 16 to 37 ms are a guests' tick (`park_sim`, 6 to 7 ms), a staff or vehicles tick (5 to 7 ms) or a guests' settle (4 to 6 ms) landing together; none over 33 ms outside the walk stall below.
- The near-tree merge (step 8), A against B: A faster at every preset (first five Low 3.5%, Medium 7.2%, High 7.8%, Ultra 3.8%; A to A differs by up to 3.6%), with fewer draw calls (Medium 428 against 507, High 552 against 729, Ultra 792 against 1,109) and lower draw CPU and GPU, for 8% (Low) to 27% (Ultra) more triangles. It stays.
- The first time into first person (at Low, before the first pass): 216 ms without a shader cache (a first run), 22 ms with it.
- A stall at the start of each preset's walk shot, with the cache too: one engine frame of 84 to 167 ms at Medium and 204 to 555 ms at High, then one of 30 to 75 ms, which takes the walk's 1% low to 42 to 55 fps at Medium and 23 to 38 at High. Low (no shadows) and Ultra show none. The likely cause is the preset change before it rather than walk mode itself: each pass changes the shadow settings (off at Low, then on at Medium, then a higher level at High), and walk mode's shadow kind is warmed under the loading screen only for the settings the game started with. Not looked into further. Players rarely change presets, so it is left as a note under "Left to do".
- At Low, frames of about 40 ms once a shot are the benchmark saving its pictures (`ui.late`, first pass only), kept out of the figures.

`mjapc` (the Low check, i7-10510U, Intel UHD) on Low, dev e2be245, six clean runs on an idle laptop (the depth pass rerun above): 72.6 fps, 1% low 34.1, every shot 65 to 80 fps (the slowest, `low`, 15.24 ms), walk 12.47 ms (80 fps). It was 42.3 on 2026-12-12.

Presets: unchanged. Both targets are met with room to spare: Low on `mjapc` at 30 fps or more in every shot, its 1% low (34) just over the floor, so Low gets nothing heavier; every preset on `dellpc` at 2.4 to 3.5 times the 60 fps goal in first person, Ultra included. Nothing needs cutting. What the headroom on `dellpc` could buy (a heavier Ultra, or a starting preset chosen by the graphics card) is new work and Matt's call, not a retune.

## Left to do

Where this stopped on 2026-12-13 (Matt's limit), in the order to pick it up:

1. The depth pass and filtering trial on `mjapc` ran, including the Low rerun on an idle laptop (see above): the depth pass stays on. Still open: A and B at Medium, High and Ultra on `dellpc`. The original instructions: Run `./play --benchmark=0` and `--benchmark=1` with a user folder of its own, each of A as is, B `rendering/driver/depth_prepass/enable=false`, C `rendering/textures/default_filters/anisotropic_filtering_level=0`, D both, twice in the order A B C D A B C D, the variants by an untracked `override.cfg` in the project root (delete it afterward, and check the laptop for one left behind). Then A and B at Medium, High and Ultra on `dellpc`. If the depth pass loses on both machines, turn it off in `project.godot` (`[rendering]` is workstream B's) and set anisotropic filtering by preset.
2. Step 7 on real hardware: the benchmark before and after on both machines, the time to prepare the layers while loading, and how the 256-pixel layers look at 30 m on Low.
3. The viewing buildings into the blocks: done (step 10), all but the domes (glass).
4. Near trees merged by chunk: done (step 8). On `dellpc` the merge is 3.5 to 7.8% faster (see "The pass on real hardware"). Still to see: a merge's time on the old laptop's processor. If video memory is short on the laptop, the simple meshes could be let go nearer (`_tree_levels`).
5. Model textures: mipmaps on all of them (step 9). Still open: VRAM compression (step 9's last paragraph), to be measured on the laptop.
6. A plain far level for fences, small things culled by distance, slower skeletons far off (with workstream D), vehicles (up to 57 draw calls, `vehicle.gd` is workstream G's).
7. Done 2026-12-13: the benchmark on both machines and the presets (unchanged), see "The pass on real hardware" above.
8. The stall into walk mode after a preset change (Medium 84 to 167 ms, High 204 to 555 ms on `dellpc`, shader cache or not; see "The pass on real hardware"), and the rest of the first step into walk mode on a first run (216 ms at Low on `dellpc` without the cache, 22 with it) (1.9 s in software rendering after step 12, 0.7 s once the shader cache holds it; see what the laptop shows on the benchmark's `The first time into first person` line): a warm-up of every material in both shadow kinds under the loading screen.
9. From grok-11 (2026-12-15, showcase hitches; the fixed one is under Flight in `docs/concepts/dinosaurs.md`): each Low benchmark on `dellpc` before the fix had one engine frame near a second (911 ms in the low shot, 1,145 ms in the horizon shot) at a different moment each run; the one run after the fix had none (max 28 ms), but that is one run. Also tick 1 of a loaded showcase is a 12-17 ms herd tick of waders' `WaterHabitat.survey` (1-2 ms each), before `cost_reset`; the old park does the same.
