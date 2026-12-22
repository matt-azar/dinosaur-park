# Livestock Feeder as a lift cage

Status: open (built, waiting on Matt's look in the game and a graphics review, item-189)

Matt, 2026-12-20: "regenerate the livestock feeder to make it a cage that rises out of the ground like an elevator, then releases the animal, and then retracts back into the ground." On a card he chose a new fal model for the building (a lift pump house).

## Done

- `src/presentation/feeder_lift.zig`: a hatch on each feeder's release cell (`Feeder.cell`). At a release the leaves slide apart (0.8 s), the cage with the animal rises (3 s), the walls fold flat (0.8 s), and once no goat or pig stands in it (at least 8 s after the release, at most 40 s) the walls fold up, the cage sinks and the hatch shuts. A wall stays upright where it would fold onto a building, a fence or a cell an animal cannot stand on. Times are game seconds, worked out from the feeder clock (`period - left_s + stock.acc`), so nothing is saved. Only the moment the walls start closing is kept, in a small table in the module, which a reload simply starts again.
- `residents.zig` draws the lifts and lowers a goat or pig standing in a rising cage by the cage's depth.
- `hunting.zig` (`supply`): the new animal's first decision waits `lift_hold_s` (4.6 s) so it stands still during the ride, it is let out within 0.25 m of the cell's middle (was 0.6) so it is inside the cage, and its previous position and heading are set (it used to be drawn sliding in from the map's origin on its first frame). The random draws are unchanged.
- `src/godot.zig` `feeder_bench` and the `"feeder": true` key of a `--shots` view: test only, every feeder lets its next animal out within a second.
- The feeder building is a new fal model (`tools/environment/prompts.json` `carnivore_feeder`, stage `/mnt/project-files/fal-stage-feeder/`, sources in project files `art-sources/` and `art-refs/`, about $0.46): a cream pump house with a teal door, a hazard-striped control panel, hoses into the ground and a beacon. Installed with `tools/environment/to_glb.py ... --into assets/standalone/buildings --double`, then `park_finish` set to 1 as in the other buildings and the picture cut to 512 px.
- The build card's text says a lift cage brings the animal up.
- Build menu picture (13b39504): photographed with a throwaway Godot scene that copies 0.3.1's `BuildIcons` camera and light, then written only into the feeder's cell of `src/viewer/atlas.rgba`. A full `hud.py` rebuild in a cloud thread changes unrelated pixels and `office.rgba`, because its font and SVG renderer versions differ from the committed ones.

## Choices made (not confirmed by Matt)

- The cage rises on the release cell beside the building, not out of the building's own lot: the lot is not walkable, so an animal let out there could not leave it.
- Walls fold down on all open sides (an animal may walk off in any direction) rather than one door opening.
- Cage and hatch are drawn in code with the dynamic mesh (about 600 triangles while it moves, a few boxes when shut).
- Hunters may take the animal during its ride, as before.

## Tests

- `zig build test`: all pass except `input diff` (Shift and crouch stance in walk modes), which fails on dev without this change too.
- `tests/run_all.sh -q`.
- Pictures: `tools/godot.sh --showcase --rebuild --xvfb -- --shots DIR --views views.json` with a first view carrying `"feeder": true` and the camera on the Showcase feeder at 99, 1.3, 177. The sequence is in project files `agent-shots/2026-12-20-feeder-lift/`.

## Left

- Matt's look on his machine, and whether the pump house should face the hatch (it keeps the lot's rotation).
