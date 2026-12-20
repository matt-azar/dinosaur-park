# See-through vehicle windows

Status: done

Matt (2026-12-20 19:39 UTC): "Make bus windows, along with any other vehicle's, more transparent. I thought this was supposed to be fixed?" The earlier fix (`c4dc14bb`, [vehicle-lanes.md](vehicle-lanes.md)) was never checked in Godot and had no effect there.

Claims: `src/presentation/` and `godot/scripts/host.gd` are claimed by other items. These are small, independent edits under rule 13, recorded here.

## Done

- `ce839273` Root cause in the Godot frontend: `host.gd` `_material` set `base_color` (a plain `vec4` uniform) from a `Color`. Godot 4.7 drops a `Color` held for a `vec4` when a `ShaderMaterial` is duplicated, and every draw slot duplicates its material, so every model drew with the default white, opaque factor. The bus and tour glass were at alpha 1 instead of 0.04. Now a `Vector4`. Side effects as the models specify: viewing dome glass at 0.1, the 0.35 dark trim on the staff lodge, lab and restroom rooms. Reproduce: a `ShaderMaterial` with a `Color` on `base_color`, `duplicate()`, then `get_shader_parameter` returns null (a `Vector4` survives).
- This commit: `tools/environment/glass_cut.py` cuts the painted windows of `maintenance`, `old_truck` and `helicopter` out of the body into a second primitive with the bus's glass material (BLEND, `[0.4, 0.55, 0.57, 0.04]`). Each window is a convex outline seen along one model axis. Flat panes cut a 2.5 cm slab around a plane fitted to the outer skin. Curved panes (the helicopter) cut every outward face on the outer layer. Cut triangles are clipped with `cutaways.clip_polygon`, so the painted frame round each window stays.
- The utility trucks' driver cab (`cockpit.draw`) is drawn within 40 m of the camera (`Library.furnishedCab`) so the dash and wheel show through the glass. `cutaway` (owner at the wheel) still adds the stand-in pillars and headliner. From outside they are left out, as the shell is whole.

## Measured

- In-game renders (Godot frontend under Xvfb, High, showcase): bus rear window, maintenance truck, helicopter before and after in project files `vehicle-windows/`. Debug output on the bus glass: shader alpha was about 1 before, 0.04 after.
- Triangles: maintenance 12,516 to 12,603 body + 195 glass, old truck 11,046 to 11,289 + 267, helicopter 7,798 to 7,748 + 521.

## Choices made (not confirmed by Matt)

- Same glass as the bus, untextured. 40 m furnishing reach.
- Window outlines read off orthographic renders by eye. The helicopter's canopy keeps a few painted slivers at its top edge.
- The helicopter has no interior from outside beyond the shell's own inner faces and the pilot.

## Tests

- `tests/run_all.sh -q` passes. New Zig test in `cockpit.zig` (exterior cab leaves out the headliner).
- Not checked in game: the old truck (survival and reserve only). Its offline renders look right.

## Left

- Run `glass_cut.py` on the uncut GLBs only (from git history before this commit) when changing an outline: on a cut model it would cut the remaining body again.
