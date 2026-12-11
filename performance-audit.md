# Performance audit

10 December 2026. A pass over the current `dev` tree for changes that are small, local, and likely to help the laptop this game is aimed at (i7-10510U, Intel UHD, 12 GB, Compatibility renderer, Medium preset). Nothing here was implemented. GPU time on that machine has still not been measured. The numbers below are the ones already in the code and in `CLAUDE.md`, plus what the hot paths actually do.

Medium is shadows low, no MSAA, full resolution, view distance 380 m, clutter out to 45 m, detailed water, effects on, glow off, surface detail on.

## Already in good shape

The 10 December pass (`55b56a6`) is the baseline, measured headless on the showcase park with `--crowd=1000` (script time only): about 18 ms a frame at speed 1 and 22 ms at speed 4, down from 25 and 39. An empty park went from 5.7 ms to 4.3 ms. That pass did the things that should stay:

- Guests past `Visitor.FAR_REACH` (150 m) step every fourth frame, with the time they are owed (`Visitor._process`).
- `Visitor._think` runs at most four times a real second, and everything in it goes by `tdt`.
- `ParkSim.report()` is cached for a game-second.
- The minimap paints a few rows a frame, and only after the map has changed.
- Fence chunks cast shadows only within `ParkVisuals.FENCE_SHADOW_REACH` (50 m on Low and on Medium). On the showcase park the fences were 1.9 million triangles in 20 chunks, and over half of the shadow pass.
- Distant trees are already one camera-facing card per tree past `_lod_distance` (about 170 m on Medium).
- Dinosaur skeletons are posed every frame only within 160 m and in view. A reserve of 236 animals went from 22 ms a frame to about 10.
- Livestock have no `_process` of their own. A thousand on one spot, most in view, was about 3 ms, and Matt asked for no more trimming there. A thousand is not the usual park.
- Whole-map work is plain arrays, timed by `--bench`. Interiors are built only while the owner is inside.

Do not reopen those. The items below are what that pass left, plus the crowd and the heavier person shader that landed after it.

## 1. The water plane is drawn over the whole view

`main._add_water` builds one `PlaneMesh` the size of the map plus 600 m of sea past every edge, with a transparent shader (`shaders/water.gdshader`, `blend_mix`). The terrain is drawn first. The water is then drawn over every pixel that can see the ground, including dry land. Land pixels sample the height texture and `discard` once the ground is more than 0.6 m above the water. Sea pixels run the rest of the shader (two ripple samples, and with detailed water a cloud sample and two more noise samples for foam).

On Medium the island fills most of the strategy view, so this is a full-screen transparent pass every frame, on top of the terrain the player actually sees. Discard still runs the shader up to that point, and a transparent pass reads the color buffer back.

A cheap version that keeps the same water: when the height field is built or edited, make the water out of coarse quads (a chunk of several cells) and leave out chunks that are entirely dry. Keep a few large quads for the open sea outside the map, which is why the plane is oversized today. Coast chunks will still cover some land. The shader can stay as it is. Rebuild only when heights change, the same moment `_update_height_texture` already runs.

## 2. Fences are still the heavy mesh in the color pass

Shadow reach was cut. The mesh was not. A basic section is an imported post (budget 110 triangles) and a panel (180). A high section is about twice that (`ParkVisuals._high_fence`). Every chunk of that mesh is drawn out to the full view distance (`visibility_range_end` in `set_tree_distance`). Trees already swap to cards at roughly 170 m on Medium. Fences do not, and the comment on `FENCE_SHADOW_REACH` says a simpler distant mesh was left undone.

The same chunk rebuild (`_build_fence_chunk`) can emit a second mesh of one quad, or a thin box, per section. Point the detailed mesh's `visibility_range_end` and the simple mesh's `visibility_range_begin` at something around 80 to 100 m. Shadows stay as they are (already 50 m on Medium). The swap will pop. At that distance a 2 m fence is a few pixels wide, which is the same trade the tree cards make. No change to fence data, gates, or damage colors beyond a flat tint on the far mesh.

This is the largest triangle cut still available. It is a bit more work than the other items, and it is still local to `park_visuals.gd`.

## 3. The person shader does a full gait for every vertex of every guest

`shaders/person.gdshader` grew the standing poses, the head turns, and each guest's own walk after the December pass. The vertex shader runs dozens of sines and cosines, and a chain of limb rotations, on every vertex. Guest meshes are budgeted at 1,100 vertices and 1,600 triangles (`Person.MAX_VERTS`, `Person.MAX_TRIS`). A crowd watching an animal is mostly standing (`stride` near 0, a pose, a head turn), but the walk terms are still computed and then mixed out.

Two cheap cuts, neither of which changes the look up close:

- In the vertex shader, when `stride` is below the walk blend and the pose is none, take the short standing path that is already at the bottom of the shader (a weight shift and a breath) and skip the leg, arm, and run math. Poses and head turns keep the code they have.
- `VisitorRenderer._process` submits every guest within 60% of the view distance, in front of the camera or behind it. The dinosaur pose test already drops animals behind the camera (`Dinosaur._watch_level`). The same test, with a wide margin so a steep strategy view does not pop anyone at the edge of the screen, would keep those vertices out of the shader. Do the test with squared length. The loop today calls `distance_to`, which is a square root per guest per frame.

Also reuse the `PackedFloat32Array` buffers in that function instead of allocating one per person type, plus the blob-shadow buffer, every frame. The upload has to happen every frame while people move. The allocation does not. `Livestock._draw` is the older pattern: `set_instance_transform` and `set_instance_custom_data` once per animal in view. Godot's own note on `MultiMesh` is that one buffer write beats per-instance calls. Worth doing if a herd is on screen. It is not worth chasing at a thousand animals, which was already measured and left.

Guest shadows are off on Medium (`VisitorRenderer` turns them on only when Shadows is medium or high, and the contact blobs are always there). Leave Medium alone. On High, the same heavy vertex shader runs again for the shadow pass. The blobs already read as contact. Dropping real guest shadows on High is a one-line change if a profile says the shadow pass is the spike.

Each staff member on foot is his own one-instance `MultiMesh` (`Person.single` from `StaffWalker._make_body`), so each is an extra draw of this shader. There are not many of them. Folding them into the guest batches is optional and only pays off as a draw-call count.

## 4. Every walking guest still searches the whole dinosaur list

`Visitor._think` does two full scans, and followers do them too, because a follower on foot is not `hidden`:

- The view loop (`visitor.gd`, the `for d in Game.dinosaurs` block) calls `distance_to` on every dinosaur, then `ParkMap.sight` for those inside `VIEW_RANGE` (40 m, more from a tower). Sight answers are cached per pair of cells for two game-seconds, so a crowd on one cell walks each line once. The script loop and the square roots are not cached. A party of four pays it four times.
- `_nearest_loose_carnivore` scans every dinosaur with `distance_to` and returns the first awake loose carnivore inside 28 m. Most of the time there is no such animal, so the scan always runs to the end. `Staff.threat_for` already builds that list once a game-second for the guards, and only when a guard asks.

Cheap shape: one list of awake loose carnivores (and the giant, if he is scaring people), refreshed once a game-second from a single place, and shared by guests and guards. When it is empty, the fright test is a length check. For the view, let the party leader walk the dinosaurs and store the clear fraction per animal. Followers standing with the party reuse that fraction and still call `Dinosaur.watched`, so the exhibit card keeps counting every person. Someone up a tower or on a ride keeps his own eye. Reject with squared distance before paying for a square root.

`_sheltered` is the same kind of scan (every building, with `distance_to`) and it runs for every guest caught in a storm. A short list of shelters, hotels, and restaurants, built when buildings change, replaces it. It only matters while a storm is on.

## 5. Routes throw away the front of the array

Guests, dinosaurs, livestock, vehicles, and staff on foot store the path as an `Array` and call `pop_front` at each waypoint (`Visitor._move`, `Dinosaur._move_step`, `Stock`, `Vehicle`, `StaffWalker`, `Cleaner`). `pop_front` shifts every later point. A walk across a 256-cell park is a few hundred points, and a guest does this at every cell. An index into the same array, cleared when the route is replaced, is the same movement with no copies. Do it in each of those movers together so they stay alike. Far guests already carry leftover step time across waypoints, and that loop can pop several points in one frame, which is where the shift shows up.

## Not worth a change on this evidence

- Dinosaur posing, guest far-steps, the minimap, and fence shadow distance. Measured and done.
- Livestock at the usual herd size. The thousand-animal case was left on purpose.
- Surface detail and the second grass sample in `shaders/terrain.gdshader`. They are the textured look, and Medium already has a switch for them (`detail`). The grass path is two or three `textureGrad` samples, and way-painting only runs on path, road, and track cells.
- Turning guests into plain data with no nodes. That would remove the per-node `_process` call, and it would touch saving, selection, the inspector, and every system that holds a `Visitor`. The December pass already took the work out of the far nodes. This is a rewrite, not a cheap pass.
- HUD text set every frame (money, clock, guest count). Real, and tiny next to the items above. Rebuilding an open window once a second can hitch. It already waits out a mouse click.

## How to check a change

Headless, so it is script time only:

- `--demo --crowd=1000` and read the `frame` figure printed with the day line. Compare speed 1 and speed 4. The December figures are 18 ms and 22 ms on the showcase park, not on the bare demo, so load the showcase (or a copy of it) if the claim is about a full park.
- `--bench` for anything that walks the whole map.
- A reserve change still has to print `RESERVETEST PASS`.

The water plane, the fence cards, and the person shader will not show up in that number. They need a GPU capture, or the F3 counter (draws and triangles) on the laptop, Medium preset, looking across a fenced park with a crowd. The triangle counter should drop when the camera backs away from a fence, and the water change should not move the triangle count by much. It should move frame time.
