# Viewing Platform at walking distance (codex-36)
Status: done

## Done

- 1146b9d claimed the platform builder and notes.
- c60d333 rebuilt the stair, landing, supports and rails beneath the imported roof in RideModels. Kept the deck, walkway, guest spots and view camera unchanged.
- c52591c recorded the Low and Medium comparisons and updated the exterior audit.

## Measured

- Budget was the original two surfaces and 4,545 triangles per cached close mesh, with no added frame logic. The new mesh has 2,687 triangles across two surfaces. Its horizontal bounds stay inside the 2 m square.
- On dellpc, Godot 4.7, isolated XDG folders, `godot --headless --path . --fixed-fps 60 -- --demo --decks --ticks=600` gave identical TICKS lines (habits 1095039262, pos 1508.9, needs 13.34). See `~/.cache/dinopark-agents/shots/codex-36/`, base.ticks and code.ticks.

- Repeated on the same revision with only `scripts/util/ride_models.gd` from the parent for the before run. The two TICKS lines matched again. GPU and suite locks held for both sets, NVIDIA GTX 1660 Ti via `./play`. In the same cache folder, `platform0.jpg` (Low) and `platform1.jpg` (Medium) pair before on the left with after on the right. Rows show the approach, first step, side, landing, view out and strategy angle. The beam that ran across the last step is gone and the view over the rail stays open.
- To repeat, put the cached platform36.gd and platform36.tscn in the clone's ignored .godot folder. Set OUT to an existing image folder and run `./play --disable-vsync --fixed-fps 60 res://.godot/platform36.tscn -- --demo --decks --nohud --frames=220 --speed=0 --preset=1` and again at preset 0. Removing the platform with RenderCount in the settled approach saved 2 draws on Low before and after (1,298 to 1,200 triangles), 4 on Medium including shadows (2,596 to 2,400). The roof uses its reduced mesh at this distance.
- `./play --disable-vsync -- --demo --decks --framecost=1000` with each preset (5 dinosaurs, 21 guests), mean / median ms. Low 4.74 / 4.25 to 4.70 / 4.08, Medium 5.20 / 4.65 to 5.28 / 4.61. One pair each, no clear change.
- `--rendercount --nohud --rckinds=buildings,nothing` at both presets. Low overview merged buildings kept 9 draws (250,111 to 247,269 triangles), Medium horizon kept 15 (279,151 to 276,113). See count.csv in each before and after folder. `showcase.jpg` compares the five Medium cameras before and after at 0.30 and again at 0.79 (use `--showcase --nohud --shots=` with the cached art.json files).

## Choices made

- Keep the canopy above the gap in the imported mesh. Replace the connected structure below it to avoid cutting holes where the stairs meet the timbers. Use the tower's painted joinery, stained posts, teal fittings and brass collars. Split the front beam at the stair opening. No new assets or fal spend.

## Tests

- Baseline and changed `tools/test/run_all.sh -q -j 4` passed 17/17. Clean `godot --headless --path . --import`. Changed `tools/test/run_all.sh -j 4 -k 'viewtest|walktest|interiortest'` passed 3/3.
- Checked all 32 tread corners in the raw vertex array against Walkway's 8 steps from (y 0.05, z 0.98) to (y 1.86, z 0.01). Reran separately after a probe overlapped the runner's native rebuild. Godot's get_faces rounds vertices, so use surface_get_arrays for coordinates.
- At c60d333, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 8 min 55 s.

## Left

- Some showcase counts drifted during removal, especially walk. Use the isolated approach for the platform. RenderCount reported a resource still in use at exit before and after, after writing all six views.
- The canopy retains its old paint. The small brass fittings disappear at strategy distances.
