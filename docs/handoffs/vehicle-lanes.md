# Vehicle lanes, roadside parking, passing, bus windows

Status: done

Matt (2026-12-19 23:17 UTC): "Make vehicles drive in the middle of their lanes. They're currently driving on the curb." "When maintenance vehicles park on the side of the road, make them park off the road instead of blocking the road." "Vehicles need smarter methods for going around parked vehicles in their way." 2026-12-20 01:30 UTC: "make the windows on buses more transparent (check other vehicles as well)".

Claims: `src/game/` is claimed by item-142 and item-163, so `work.py new` refused a claim on `src/game/vehicles/`. These are small, independent edits made under rule 13 and recorded here.

## Done

- `b8fd20c9` Lanes. Root cause: routes are cell sequences, the route cost prefers the curb cell, and `Motor` drove through cell centers, so vehicles ran 1 m from the road edge (a 2.8 m bus overhung the curb). `vehicle_motion.zig` `laneOffset`/`lanePoint`/`laneShift` port 0.3.1's `Drive._lane_for`: the lane's middle is the line between the two cells of each half of a four-cell road, carried through junctions and round road bends (`bendCode` circles). The shift eases in and out near frontage, buildings, the start and the end of a leg (`lane_ease`, `lane_end`, body-length hold). Legs still end at cell centers.
- `1830a0da` Verge parking. `roadside.zig` `verge`/`parked`/`allowsVerge`: service vehicles park on open ground beside the road, along it, with no fence between. `Search.best` picks the stop with the shortest crew walk (`crew_walk.walkLength`), a curb stop costing 15 extra cells, so the curb is used only where no verge is near.
- `d2fe31b7` Passing. `Traffic.scan` records the nearest stopped vehicle in our lane on a two-way road (`twoWay`, 3-5 cells across). `overtake` pulls out to the left round it once nothing is in that strip for the pass time; it waits behind it when something stands just in front of it (a queue) or when our leg ends just past it. On paths and single lanes, where a stopped vehicle may face us, the old keep-right `Passing.consider` applies.
- 2026-12-20 follow-up (thread "Fix the failing interface comparison test"): the showcase's park bus stalled again and again on its first morning, raising "A staff route is blocked." Its route crossed from the left half's inner cell to the right half's inner cell, and turning onto the lane line its nose clipped the corner of a building beside the curb cell. `fixedLine` now also keeps the cell line where a building stands two cells away. Test: "a bus turning onto its lane line keeps clear of a building past the curb cell" (fails without the fix). The lane change shifted the showcase's morning, so `tests/fixtures/uidiff/known.tsv` was rebaselined (Finances rows, notice times, the Manager's sight-line advice: state, not layout).
- `c4dc14bb` Bus and tour windows: glass alpha factor 0.1 to 0.04 in `assets/standalone/environment/{bus,tour}.glb` (JSON chunk only; the GLBs are the source). The 0.5.0 glass shader adds sky emission and stronger specular than 0.3.1, so 0.1 read as a milky veil. `tools/godot.sh` now repacks `models.dp` when anything under `assets/` is newer than the pack (not with `--no-build`). Other vehicles have painted windows (maintenance, old truck, helicopter) or are open (ranger, medic, security, tour apart from its windshield); see-through would need cut shells, panes and modelled cabs.

## Measured

- Lane test: maintenance and bus hold the lane line within 2 cm over the leg.
- Window veil (three.js copy of `zig_glass.gdshader`, mean RGB change over window pixels): 4.72 before, 1.98 after, 0.3.1 shader 3.04. Pictures in project files `bus-windows/`.

## Choices made (not confirmed by Matt)

- Left-half cells stay unshifted (a stop or bay chosen on purpose). Frontage and building cells ease the vehicle back to the cell line.
- Verge preferred unless the walk is 15+ cells longer.
- Overtake only on two-way roads; speed capped at 5 m/s while out of lane.
- Window alpha 0.04 is clearer than 0.3.1 head-on to offset 0.5.0's extra glass emission. `viewing_dome.glb` uses the same factor and was left alone.

## Tests

- `zig test` broad filter set (`vehicle roadside traffic lane bus staff operation pass`): 280/280. New tests: "drivers keep to the middle of their lane...", "service crews park on the verge...", "drivers pass a vehicle parked in their lane once the other lane is clear".
- Changed test timing: `operation_test.zig` garage deadline and `construction_test.zig` workshop relocation deadline 2700 to 3100 ticks, roadside repair waits for idle; reasons in comments.
- Full `zig build test`: 1311 of 1313; the relocation test passes with the timing fix (re-run alone); the one failure was `integration.ui_diff_test` (window.finances). It did not fail before this work: a bisect on 2026-12-20 found `b8fd20c9` first, because lane driving changed the showcase's morning (see the follow-up above).
- Scenarios (`tests/{economy,visitors,operations,construction,commands,edit,island}.sh`, `tests/park.sh`) passed on the verge commit.
- Not run: Godot frontend (no Godot here), so the windows and lanes are unverified in the view Matt plays.

## Left

- Windows: check in Godot, inside a bus too. Real glass on the painted-window vehicles is a remodel.
- Vehicles routed through the curb cell still plan the curb; only drawing and driving use the lane line, so the planner's cell cost is unchanged.
