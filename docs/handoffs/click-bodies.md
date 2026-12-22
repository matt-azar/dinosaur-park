# Clicking bodies in the park view

Status: open

Matt, 2026-12-22: "I'm forced to click on their feet sometimes or off their body just to click on them. Shouldn't the clickable area be their entire body?"

## Done

- `src/presentation/world_pick.zig` follows the pointer's ray to the bodies as drawn. Dinosaurs use the posed skin that rifle shots hit (`wild_pose.shown`, `wild_skin.Mesh.cast`), at the frame's interpolated position and with the viewer's own pose state. Goats, pigs, guests, staff and vehicles use the bounds of their drawn models. A remade model brings its own shape.
- The nearest body under the pointer wins. Without one, the body closest to the pointer within 1.1% of its distance does (about 13 pixels at 1080p), the margin a flying helicopter already had.
- Ground in front hides a body. So does a building up to three quarters of its height, except open lots, decks and the glass dome. Water and fences do not.
- A body against the sky can be clicked. Before, a click with no ground behind it did nothing.
- A docked helicopter is picked by its cabin and tail (`staff.airframe`), since its rotor covers the whole pad.
- A building is picked by its footprint and drawn height, so its walls and roof count, not only the ground cell behind the pointer (`world_pick.buildings`). Near the top only the middle of the footprint counts, because roofs narrow upward. The right button and the bulldozer still use the ground.
- Order: body under the pointer, building in front (an animal within the margin beats it), nest, animal within the margin, lot on the ground behind, person or vehicle within the margin, a roof's edge or open garden in front, fence.

Before, the click became a point on the ground, and the animal whose middle was nearest to that point won. The ground behind a raised neck can be many meters past the animal.

## Measured

Share of sampled points on the drawn body where a click selected the animal under the old rule, camera 45 m away. The new rule selects it at every one.

| Species | Tilt 17° | Tilt 43° | Tilt 74° |
|---|---|---|---|
| Tyrannosaurus | 17 of 77 | 55 of 77 | 65 of 77 |
| Brachiosaurus | 11 of 76 | 34 of 76 | 66 of 76 |
| Triceratops | 42 of 78 | 51 of 78 | 78 of 78 |
| Deinonychus | 16 of 76 | 59 of 76 | 60 of 76 |

Cost of one click in ReleaseFast on a busy cloud container: 11 to 31 ms with 120 large dinosaurs packed into 100 m, and about 25 ms once per species for its first click.

Share of a building's drawn outline inside the shape a click tests, from the models of 43 building types seen from two sides: 88 to 100% at tilts of 17°, 43° and 74°. Most of the rest falls through to the roof's edge rule.

## Choices made

Not confirmed by Matt:

- The margin of 1.1% and the three-quarter roof rule.
- People and vehicles got the same treatment, since a click on a guest's head had the same fault.
- Buildings use a box shape, not their exact mesh, so a click just beside a narrow roof can still select the building.
- A balloon in the air is not part of its field. A click on it goes to what is behind.

## Tests

`tests/run_all.sh -q` passes (`src/presentation/world_pick_test.zig` holds the new cases). In the Showcase under Godot, paused, a grid of 21 clicks selected the right Triceratops on all five that landed on a body, and nothing on the 16 beside one. A second run clicked the roofs and walls of 11 spots on shops, huts, a shelter and a gazebo, and every one opened its own card. In the same view a Spinosaurus behind a fence and a landscaper on a path were selected, and bare grass selected nothing. Goats, vehicles, a docked helicopter and an animal in front of a building were not clicked in the running game. Tests cover a goat before and behind the headquarters.

An independent subagent read the first version. Its findings were fixed: a docked helicopter covered its pad, open gardens hid animals behind them, and a park without a catalog could crash. The building part came later and was not reviewed.

`--camera` in the Godot host is a photo view that clicks ignore. Test clicks from the normal camera (`key Y` in a playbot script).

## Left

- Matt's try in the game.
