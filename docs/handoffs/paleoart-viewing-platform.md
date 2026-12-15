# Viewing Platform at walking distance (codex-36)
Status: open

## Done

- 1146b9d claimed the platform builder and notes.
- Rebuilt the stair, landing, supports and rails beneath the imported roof in RideModels. Kept the deck, walkway, guest spots and view camera unchanged.

## Measured

- Budget was the original two surfaces and 4,545 triangles per cached close mesh, with no added frame logic. The new mesh has 2,687 triangles across two surfaces. Its horizontal bounds stay inside the 2 m square.
- On dellpc, Godot 4.7, isolated XDG folders, `godot --headless --path . --fixed-fps 60 -- --demo --decks --ticks=600` gave identical TICKS lines (habits 1095039262, pos 1508.9, needs 13.34). See `~/.cache/dinopark-agents/shots/codex-36/`, base.ticks and code.ticks.

## Choices made

- Keep the canopy above the gap in the imported mesh. Replace the connected structure below it to avoid cutting holes where the stairs meet the timbers. Use the tower's painted joinery, stained posts, teal fittings and brass collars. Split the front beam at the stair opening. No new assets or fal spend.

## Tests

- Baseline and changed `tools/test/run_all.sh -q -j 4` passed 17/17. Clean `godot --headless --path . --import`. Changed `tools/test/run_all.sh -j 4 -k 'viewtest|walktest|interiortest'` passed 3/3.
- Checked all 32 tread corners in the raw vertex array against Walkway's 8 steps from (y 0.05, z 0.98) to (y 1.86, z 0.01). Reran separately after a probe overlapped the runner's native rebuild. Godot's get_faces rounds vertices, so use surface_get_arrays for coordinates.

## Left

- GPU comparison pending the shared lock. Run the locked full suite before close.
