# Frame rate of the Godot 0.5.0 game

This guide covers the Godot frontend and the simulation it shares with the other frontends: the rules that keep frames smooth, the current figures, how to measure again, and what is left. The [performance audit](../performance-audit.md) explains why Medium costs far more than Low. [Profiling](../profiling.md) covers Tracy and the fixed two-commit benchmark. The [benchmark procedure](standalone.md) and [worker rules](threads.md) also apply. Work in progress: [frame cost on mjapc](../handoffs/mjapc-godot-frame.md), [sun shadow in one pass](../handoffs/sun-shadow.md), [terrain tools](../handoffs/terrain-edits.md), [loading bar](../handoffs/loading-progress.md) and [Medium presets](../handoffs/item-163.md).

**Cloud figures come from software rendering.** Their simulation, draw and triangle figures are real. Their frame times are not a guide to a GPU. Most changes here have never been timed on `dellpc` or `mjapc`. Compare figures only within one table.

## Distance and detail

All reaches and pixel limits live in [policy.zig](../../src/godot/policy.zig), and `record()` in [gpu.zig](../../src/godot/gpu.zig) applies them (item-160).

- **Measure draw ranges from the camera, not from the point it looks at.** `rangeEye` does this. Past 0.3.1's farthest zoom (260 m) the range point stays where the 260 m view puts it, so zooming out further adds nothing. Mesh detail and shadows use the real distance. On Low the overview straight down therefore leaves out buildings, fences and people. A variant that kept them made the triangle count rise again and was dropped.
- People are drawn to 0.6 x the render distance + 20 m. Vehicles and their tires share one range, measured from the center, so they disappear together.
- **A model has up to five mesh levels** (`model_gpu.level_count`): full, near, `far/`, `far2/` and `far3/` in `data/scenery.dpz`. Only the Godot host loads the last two. Dinosaurs have all of them, the four fence pieces have `far2/`, and vehicles stop at `far/`. `levelByError` picks the coarsest level whose stored error stays under the preset's pixel limit (3, 2, 1 and 0.75 px from Low to Ultra).
- The stored error of a `far2/` or `far3/` dinosaur is twice what the simplifier reached. With the bare figure the pterosaur visibly changed at 12 m.
- Fences use at least their distant level past `FENCE_FULL_R` (12, 24, 34 and 50 m). `far2/` then reduces a post to its shaft and a panel to flat sheets. At 720 lines and a 50° view that starts near 50 m on Low, 75 m on Medium, 150 m on High and 200 m on Ultra.
- **Rebake after changing a model.** [scenery_lods.py](../../tools/standalone/art/scenery_lods.py) stores a digest of each source model. A stale one draws at full detail with no warning, as the bus stop once did: `MESHOPT_LIBRARY=<libmeshoptimizer.so> uv run --with numpy python3 tools/standalone/art/scenery_lods.py`.

**Merging fences or buildings per chunk does not help.** Matt approved it on December 19, 2026, but the host already draws all fences in about 19 instanced draws and all buildings in about 60, and a merged mesh holds the same triangles. Cheaper distant pieces gave the gain instead. A coarser building level saves only 12% at an error that would not show.

Godot primitives with the shadow pass, Showcase, 1280 x 720, cloud, December 19, 2026. Medium has since dropped to a 320 m range and a 2 px limit, so its row is now an upper bound.

| Preset | 60 m | 120 m | 180 m | 260 m | 768 m |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low | 227k | 296k | 262k | 117k | 116k |
| Medium | 674k | 403k | 430k | 371k | 371k |
| High | 1,135k | 812k | 680k | 464k | 435k |

To repeat it, give `tools/godot.sh --xvfb --mute --no-build --shots DIR --views VIEWS.json` the camera `[201, 12.46, 121, DIST, -2.983, 0.845]`, fov 50 and light time 0.3. The `SHOT` line has the count. `--rendercount` splits one view by kind.

## Sending only what changed

- **Model slots** (item-212). [model_slots.zig](../../src/godot/model_slots.zig) decides which draws are new, resized, moved or hidden, and `_draw_models` in [host.gd](../../godot/scripts/host.gd) handles only those. The script still owns the Godot objects. A script that hides a slot must go through `hide_slot`, which tells Zig. Call `model_slots_dirty` after dropping materials and `model_slot_drop` when a mesh is released.
- **Ground chunks** (item-214). [terrain_vis.zig](../../src/godot/terrain_vis.zig) returns only the cover chunks whose visibility changed. The host no longer shows every chunk again each frame. A script that hides chunks must set `terrain_vis_mode = -1` and `cover_boxes_dirty = true` when it finishes, as `shader_warm.gd` and `gpu_cost.gd` do.
- `policy.zig` holds the only copy of the view range, the clutter reach and the night curve. `host.camera()` hands them to the scripts.
- **Fixed scenery is culled eight rows at a time** (item-194, `Spheres` in [bounds.zig](../../src/presentation/rendering/bounds.zig)). The vector tests must match the one-row tests bit for bit, and unit tests compare them.
- **Skipping the interface mesh when nothing changed does not pay.** The minimap's view wedge and animal dots move every frame. Splitting the mesh into pieces was slower on Huge.

| Cloud, software rendering, median or steady ms a frame | Before | After |
| --- | ---: | ---: |
| `_draw_models`, Showcase, Medium | 2.3 to 2.5 | 0.7 |
| `_update_terrain`, Huge benchmark park, Low | 0.42 to 0.45 | 0.02 to 0.03 |
| `_update_terrain`, Showcase, Low | 0.09 | 0.04 |
| `Models begin` zone, Huge reserve (38,072 rows), Medium | 1.78 | 0.55 |

## Ground and far trees

- **Medium and up shade the ground twice.** Compatibility draws a sun with shadows in a second pass that runs the whole fragment shader again. Keep per-pixel ground work small.
- `latticeNoise` in [zig_ground.gdshader](../../godot/shaders/zig_ground.gdshader) reads `cloudNoise` from a texture made by [ground_hash.zig](../../src/godot/ground_hash.zig) (item-174). It covers 1,536 points a side from -512, enough for the five noise lookups on a 1,536 m map. A larger map or a lookup with a larger scale falls outside and quietly takes the slow path, so grow the texture with it. Path marks and deck grain already run past it and keep `cloudNoise`.
- **Far trees read one of their four baked views per pixel below High**, picked by a dither, and blend all four on High and Ultra (item-196, `views` in `zig_tree_far.gdshader`). The one-view path takes its texture gradients from the nearest view. Per-view gradients jump between neighboring pixels and blur the crowns.
- The opaque ground shader must not use `discard`, which would turn off early depth rejection.

### GPU cost on mjapc

`mjapc` (Intel UHD), Showcase map view, 1474 x 1030, December 20, 2026. The one-view far trees are the difference.

| Preset | Before (`5196765b`) | After |
| --- | ---: | ---: |
| Low | 36.7 ms (27 fps) | 30.5 ms (33 fps, `7af1cf64`) |
| Medium | 51.5 ms (19 fps) | 42.3 ms (24 fps, `098a4691`) |
| High | 79.2 ms (13 fps) | not rerun, its shader did not change |

At `098a4691` the ground was the largest part (9.4 ms on Low, 12.0 on Medium), then far trees (4.6 and 6.0) and solid models (3.1 and 5.6). Half the 3D resolution saved 9.9 and 18.9 ms, so most of the cost is per pixel.

    tools/godot.sh --showcase --size 1474x1030 --fixed-size --quality low -- --gpucost quit

`--gpucost` holds the view and takes one part of the picture away at a time. Leave the mouse and keys alone. The laptop drifts by up to 6 ms as it heats up, so trust a run only when the `all_again` line is within about 1 ms, and let it rest between runs. Runs on `mjapc` need Matt's say.

## Hitches

The console prints `[hitch]` for a frame over 50 ms and 2.5 times the usual length, and `[stall]` for one of 500 ms or more, also on the title and under the loading screen. Matt reported freezes on December 20, 2026. These causes were fixed and can come back:

- **A shader switch in play compiles every material in view.** The fog's sun glow reached 0 at dusk, 3.5 game seconds before each day's end, which looked like an autosave stall (item-200). It now stops at `SUN_SCATTER_FLOOR` (0.002) outdoors. Before you change fog, glow, shadows or 3D scale at run time, check that the value does not cross a shader switch. `tests/godot_shader_warm.sh` catches a miss on its route.
- **The autosave** (item-175, item-194). The frame only takes the park's bytes (`checkpointOpen`). A worker adds the digest (`seal`), checks the last autosave and writes the files ([filing.zig](../../src/ui/management/filing.zig)). An unsealed save must never reach a file by another path. Everything else that touches saves goes through `getStore`, which waits for the worker, as do leaving the park and quitting. The part left in the frame, cloud, `-mcpu x86_64`: Showcase 5.9 to 0.9 ms, a Huge park (19.8 MB) 70 to 9 ms.
- **Map edits rebuilt the whole island**, including those the game makes itself: a tree eaten or regrown, a fence broken or mended. See the next section.

## Map edits and the Huge island

A map edit costs two things in the frame: the simulation's new map and the redrawn scene. Both follow what changed, not the size of the island (item-175, item-179, item-186).

**Simulation** ([world_patch.zig](../../src/world/world_patch.zig), [edit.zig](../../src/world/edit.zig)):

- The new map shares every layer the edit left alone with the old one, so free it with `releaseExcept`. Code that writes to a section in place must not write to the live map's layers.
- `patch` compares the two saved sections to find the change. No editing tool reports what it touched, so none can be missed.
- Patching needs `Map.isBaked`: the revisions still match the section. Code that writes a layer directly must bump its revision. The edit then takes the whole rebuild, which is slow but right.
- Regions are flooded again only when walkability, a fence's state, an entrance or a bus link changes.
- A patched map must equal a whole rebuild. `edit.verify` checks every edit in every Zig test.

**Drawing** ([terrain.zig](../../src/presentation/terrain.zig), [meadow.zig](../../src/presentation/meadow.zig), `buildTerrainChunks` in `gpu.zig`):

- Ground tiles and meadow patches keep their vertices unless a cell they read changed. If a tile or patch starts reading something new, add it to `Inputs` and to its key, or edits leave it stale. That includes what decides it from afar: `Map.sea` sets a lake's level.
- `Cache.touched` is the box around every vertex added or removed. Chunks clear of it are not compared. It is trusted only from the build right after the one the chunks came from, so a build after a failed one compares everything. `Cache.parts` holds the boxes it is made of, and `Blocks` the 8 by 8 cell blocks that changed, so small changes far apart (a lake step) do not count for the ground between them.
- The Godot host takes tiles and patches as segments in place. The SDL viewer and the browser still copy them into one buffer. The `static_triangles` count in a Godot log leaves segments out.
- A step of the lakes alone is drawn by a thread from a copy of the map ([lake_step.zig](../../src/presentation/lake_step.zig)), and the main thread only puts the result in place. While it runs nothing else may touch the terrain cache, the renderer's chunk fields or `frame.terrain_chunks`: `Scene.load` and `leave` wait for it first. If the ground, meadow or minimap starts reading another layer of the map, add it to `layers` there. The browser and the SDL viewer have no such thread and draw the step in the frame.
- The minimap is a texture of its own, drawn by `zig_hud.gdshader` where the atlas coordinates fall on `map_rect`.
- Huge repaints only the changed blocks of the minimap and shore. A lake step also rewrites the shore's heights, which are above the lakes' level. Smaller islands draw more pixels a cell and repaint them whole.

Cloud, ReleaseFast, one tree cleared or replanted, milliseconds in the frame:

| Island | Simulation, before | After | Scene, before | After |
| --- | ---: | ---: | ---: | ---: |
| Huge (768 cells) | 57 to 61 | 9.3 to 10 | 139 to 146 | 15, plus 3 to 5 for Godot's chunk |
| Large (384) | about 15 | 1.8 | 48 to 76 | not measured |
| Showcase | 3 to 5 | not measured | 17 to 19 | 6.1 to 6.8 |

A fence edit takes 15 to 16 ms of simulation on Huge, because the regions are flooded again.

    tools/godot.sh --xvfb --mute --showcase --size 640x360 --fixed-size --quality medium --benchmark 6 --warmup 1 -- --edit_bench tree --verify_chunks

Use `--edit_bench fence` for fences and `--save FILE` for a Huge park made with `park new 7 768 --save FILE`. Every edit must print `CHUNK_VERIFY PASS`, and Huge also `MAP_VERIFY PASS`. Leave out `--verify_chunks` for timing. `--autosave_bench` prints an autosave's cost in the frame and on the worker, and `--sculpt_bench` holds a terrain brush.

The meadow keeps one vertex budget for the whole island (1,000,000), so grass on Huge is about a quarter as dense per patch as on Large.

## Simulation cost

The simulation is not what limits the frame rate. Cloud, four workers, ReleaseFast, December 20, 2026: a 1,000-guest park takes 0.55 to 0.57 ms a tick and a 1,500-animal reserve 0.92 to 0.94 ms.

- **Routes do not hitch on Huge** (item-184, `e4bf805`). In an hour of game time with 1,240 dinosaurs no tick passed 8 ms after the first, routes took 1.7% of the tick, and the longest took 3.2 ms. A route clear across the island is the exception: the longest one found takes 13 ms. The [route queue note](route-queue/README.md) has the method and the script. Vehicles use their own search, [vehicle_route.zig](../../src/game/vehicles/vehicle_route.zig).
- Exact route keys hold for maps up to 1,024 cells a side, checked at compile time. A larger island needs a [new proof](route-keys/Proof.md).
- **x86-64 releases need `x86_64_v2`** (SSE4.2 and POPCNT, Intel since 2009 and AMD since 2011). Matt decided this on December 20, 2026. Ticks run 1.18 times faster in a park and 1.35 times in a reserve, with identical results. [godot-native.sh](../../tools/godot-native.sh) and [package.py](../../tools/desktop/package.py) set it. Arm and browser builds are unaffected.

### Timers count whole ticks

Countdowns, cooldowns and ages step through [timers.zig](../../src/kernels/timers.zig) (item-185, Matt, December 20, 2026). It counts whole units of 1/3600 s, 240 to a tick, and stores the nearest float, so fields and saves keep their seconds and days.

- Use `sub`, `add`, `down`, `addDays` and `downDays` for a new timer. A plain `timer -= dt` drifts and can fire a tick late.
- Use `ease` and `keep` for constant easing rates and `easeSmall` for small changing ones, so no platform's math library decides a result.
- Rates such as health, needs, study and pasture growth stay plain floats.

### Removing unused Zig code

Before deleting a Zig function that looks unused, search `src/view.zig`, `src/viewer/`, the renderer's `gpu*.zig`, `tools/` and the model tests. The SDL viewer cannot be built in the cloud, so a missing name goes unnoticed there. Line tables miss small inlined functions: `guests.wrapPi` looked dead and was not.

## Waiting on Matt

- On Low, Medium and Custom settings with surface detail below High, distant tree crowns look slightly grainier up close. In return Low gained about 6 ms a frame on `mjapc`. It follows the Surface detail setting and has no switch of its own.
- Looking straight down from the farthest zoom on Low, buildings, fences and people are not drawn.
- Grass on a Huge island is thinner than on a Large one. Thicker grass would cost memory and loading time.
- Some timers now fire one tick (1/15 s) earlier, and hunting updates livestock every 1.0 s instead of about every 1.07 s. The totals per second are the same.
- The benchmark parks are an agent's choice: a small park with 1,000 guests, the Showcase of December 21, 2026, and a fully stocked Huge reserve.
- Unused code that could go later: the 0.3.1 comparison probes when the parity work ends, and viewer-only code if the SDL viewer is ever dropped.

## Left to do

**On real hardware**

- Time `dellpc` on High and Ultra and `mjapc` on Low. Nothing from item-160, item-174, item-175, item-179, item-186, item-194, item-212 or item-214 has been timed there. Start with an A/A run: `tools/bench/compare.sh --parks medium origin/dev origin/dev` (item-213).
- Look at far fences at eye level on a GPU, where flat panels are seen edge-on.
- If a freeze at the day's end remains after the first night of a session, look for another shader switch. A separate 1.3 to 1.5 s stall came 36 ticks after the "rating 4.5" goal on the Showcase and was not traced (item-200).

**Drawing**

- High and Ultra draw each shadow-casting batch whole in every shadow split it touches. Split batches by split or by chunk (item-160).
- `paintedGround` is the largest GPU cost on `mjapc`. Time one feature at a time with `--gpucost` (item-196).
- Make `draw_start` an instance uniform. About 31 material writes a frame on the Showcase would go away (item-212).
- Give the minimap's moving marks their own mesh, for about 0.2 ms a frame (item-194, item-214).
- Skip the ground under opaque water. Water is opaque from 4 m deep, and 14 to 25% of cells draw ground nobody can see (item-194).
- Keep the place of a scenery row whose level and fade did not change. Placement is now most of `Models begin` on Huge (item-194).
- Sample dinosaur rigs on the workers, about 3 times faster with the same bones. Blending stored poses for animals past about 70 m would be faster still but changes motion slightly (item-194).

**Map edits**

- On Huge, `models.rebuild` places all 37,000 scenery rows again (about 10 ms), the scenery passes in `edit_scenery.zig` visit every cell (4.5 ms), copying and comparing the section takes 4 ms, and a fence edit floods the regions (4.7 ms). A box of changed cells from the tools would make the first three local (item-179, item-186).

**Simulation and saves**

- Loading hashes the save twice, once in `slots.zig` and once in `session.zig`. Once is enough (item-194).
- Guests search for paths one party at a time. A distance field from each destination gives the same paths and could be shared. The [route cache](../../src/kernels/route_cache.zig) turns itself off above 16,384 path nodes (item-194).
- Smaller exact savings: `speciesIndex` compares names for each guest and dinosaur (3.8% of the park tick), exhibit watching works out each dinosaur's facts again for each party, and `Map.wetOpen` divides for every neighbor of a wading animal (item-194).
- More integer arithmetic was ranked but Matt has not approved it: binary angles for headings, seasons, money shares, probabilities and need meters (item-185).
