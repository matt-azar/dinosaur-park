# What the picture costs (workstream E of the performance pass)

Draw calls and triangles kind by kind, what was cut and how to measure it again. Started 2026-12-12. Targets (Matt, 2026-12-12): at least 30 fps on Low on the old laptop (`mjapc`), 60 fps the goal on the mid-range machine (`omarchy`), mainly in first person. Acceptance for this workstream: the showcase overview on Medium under 600 draw calls and under 1 million triangles, with before and after pictures that match.

## How to measure

    env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --display-driver x11 --rendering-driver opengl3 --resolution 1600x900 -- --rendercount --rcout=/tmp/count.csv --rcshots=/tmp/shots --nohud

`--rendercount` (`scripts/render_count.gd`) loads the showcase, tops the guests up to 350, sets the benchmark's time of day and stops the simulation, then at each of the benchmark's five shots (overview, exhibit, sweep, low, horizon) takes one kind of thing after another out of the picture and reads the renderer's totals: what is missing is that kind's cost, its shadows included. `(shadow pass)` is everything the sun's shadow pass draws. Software rendering gives the same counts as a graphics card, so the cloud container will do (about five minutes for all five shots). `--rcquick` reads only the whole picture and the shadow pass of each shot (half a minute), `--rcshot=NAME` one shot, `--preset=N` another preset, `--rcshots=DIR` saves a picture of each shot at the same moment every run. Frame rates are `./play --benchmark=all` on a real machine.

What each kind costs in time, on a real graphics card: add `--rctime` (`./play --rendercount --rctime --preset=0 --rcout=/tmp/low.csv`, about four minutes). Each reading is then also timed over 60 frames with vsync off and the simulation stopped, and `RTIME <shot> <kind> gpu= draw_cpu= frame=` lines give the milliseconds that taking the kind out saved (`all`: the whole frame, read twice a shot to show how far a reading wanders). `--preset=N` saves the preset as the player's own, so on Matt's machines run it with a user folder of its own (`XDG_DATA_HOME`, `XDG_CONFIG_HOME`, as `tools/test/run_all.sh` does).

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
| near | under `NEAR_R` (45, 60, 80, 110 m by the View distance setting) | its own node, full detail | yes |
| mid | to where the sun's shadows end (110, 170, 260 m by the Shadows setting) | distant model, MultiMesh a model | yes |
| far | to the render distance | distant model, MultiMesh a model | no |
| out | beyond | nothing | |

A level is left 4 m further out than it is entered. Levels are looked at again only when the camera has moved a meter, a setting changed or a building came, moved or went (`Building._enter_tree`, `move_to`, `_exit_tree`). A rifle scope narrows the field of view and the near range grows to match. The building's own model is taken out by its layers (not `visible`), so the server at its counter is still drawn.

`ParkArt.mesh()` now gives every imported model the `batch_lod` and `lod_error` meta from its surface's last level, so anything built from one (`MeshBuilder.add_art`) carries a distant level, near buildings included (the engine switches to it by size on screen).

## Step 2: fences by distance

`ParkVisuals`. A chunk's fence is now two static meshes made in one pass: the plain parts (concrete feet, piers, wires, gates, bridges) and the imported posts and panels merged at their distant level. Nothing is merged at full detail any more. Within `FENCE_FULL_R` of the camera (16, 24, 34, 50 m by the View distance setting) the posts and panels are drawn piece by piece from eight MultiMeshes shared by the whole park (four parts, whole and distant), in blocks of 8 cells: blocks in range whole, the rest of that chunk distant, and the chunk's merged mesh hidden meanwhile. A camera high over the fences counts as that much further off. The pieces' meshes have the part's size baked in, so an instance is a turn and a place and normals stay true. Damage tint is the instance color.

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

## After steps 3 and 4 (Medium)

| Shot | Draw calls | Triangles | Shadow pass draw calls |
|---|---|---|---|
| overview | 447 to 383 | 1.00M to 0.92M | 37 |
| exhibit | 372 to 379 | 0.83M to 0.81M | 142 |
| sweep | 443 to 444 | 1.12M to 1.06M | 163 |
| low | 756 to 631 | 1.80M to 1.66M | 268 to 204 |
| horizon | 461 to 447 | 1.03M to 1.01M | 79 |

From the start: overview 568 draw calls and 1.29M triangles to 383 and 0.92M, low 826 and 2.46M to 631 and 1.66M. (`--rendercount --rcquick`, 2026-12-12.)

## Left to do

- Vehicles (59 to 71 draw calls, `vehicle.gd` is workstream G's), near trees (68 to 126).
- Far buildings: one merged mesh a chunk with a shared atlas (chunks out of view culled), and a much lower level for the far tier (the distant level still averages 1,700 triangles a building: 276k in the overview).
- A plain far level for fences (boxes), small things culled by distance, dinosaur model levels and slower skeletons far off, then the presets.
