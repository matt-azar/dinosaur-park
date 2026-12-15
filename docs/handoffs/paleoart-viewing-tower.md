# Viewing Tower at walking distance (codex-35)
Status: done

## Done

- 4aac482 claimed the shared tower builder and notes.
- 6ca8535 gave the tower mesh stained, square timbers, framed joints and individual stair planks. The deck cutout, roof, stair pitches, tread tops, walkways and guest routes are unchanged.

## Measured

Codex on dellpc, Godot 4.7, GTX 1660 Ti, isolated XDG folders and GPU lock. Budget for one cached mesh was 1,200 added triangles, no new draws and no frame logic. The tower went from 3,232 to 4,156 triangles (+924). The reserve lookout uses this builder too.

- Evidence in `~/.cache/dinopark-agents/shots/codex-35/`. Low `tower0.jpg` and Medium `tower1.jpg` show before on the left and after on the right. The five rows show the approach, a footing, the first flight, the turn and the view out at eye level. Copy the cached `tower35.gd` and `tower35.tscn` into the clone's ignored `.godot/`, set OUT to an existing folder and run `./play --disable-vsync --fixed-fps 60 res://.godot/tower35.tscn -- --demo --decks --nohud --frames=220 --speed=0 --preset=1`. Repeat at preset 0. The driver removes the assembled mesh with RenderCount after settling the approach. Low stayed at 2 draws (3,232 to 4,156 triangles), Medium at 4 including shadows (6,464 to 8,312).
- `showcase.jpg` pairs the five Medium comparison views at time 0.30 and 0.79. The `before1` and `after1` folders have the `--shots` JSON and originals. With `--rendercount --nohud --rckinds=buildings,nothing` at both presets, Low overview's merged buildings stayed at 9 draws, 247,339 to 250,111 triangles. Medium horizon stayed at 15, 276,379 to 279,151. Both gains equal three tower meshes. Several subtractions drifted, including negative counts on Medium walk, so use the isolated measurements above.
- With the suite and GPU locks, `./play --disable-vsync -- --demo --decks --framecost=1000` at each preset (5 dinosaurs and 21 guests). Low mean / median in ms went from 4.66 / 4.12 to 4.69 / 4.05, Medium from 5.30 / 4.71 to 5.25 / 4.64. One pair each, too close to infer a change. Repeated an interrupted Low baseline.
- `godot --headless --path . --fixed-fps 60 -- --demo --decks --ticks=600` matched byte for byte (habits 1095039262, pos 1508.9, needs 13.34). See `before.ticks` and `after.ticks`.

## Choices made

- Reuse the fence's painted joinery layer. Square the legs to the frame, deepen the braces and distinguish the two crossing layers with umber and stained timber. Put teal shoes on slate base plates and use brass on the joint collars and handrail posts. No new assets or fal spend.
- Thicken treads downward by 2 cm and widen the stringers to meet their edges. Share the newels at the turns and reuse landing posts at the outside of each flight. Leave the open gaps between treads and the view over the deck rail.

## Tests

- Baseline quick passed 17/17. Final `godot --headless --path . --import` clean.
- After the mesh change, `tools/test/run_all.sh -q -j 4` passed 17/17 and `tools/test/run_all.sh -j 4 -k "viewtest|walktest|interiortest"` passed 3/3.
- At 6ca8535, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 43 s.

## Left

- Small fittings disappear in distant views. The extra triangles also enter the merged buildings. The imported roof and level deck rails retain their original construction.
- Showcase rendercount reported a resource still in use at exit before and after. Both presets wrote all six views.
