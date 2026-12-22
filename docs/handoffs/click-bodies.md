# Clicking bodies in the park view

Status: open

Matt, 2026-12-22: "I'm forced to click on their feet sometimes or off their body just to click on them. Shouldn't the clickable area be their entire body?"

## Done

- `src/presentation/world_pick.zig` follows the pointer's ray to the bodies as drawn. Dinosaurs use the posed skin that rifle shots hit (`wild_pose.shown`, `wild_skin.Mesh.cast`), at the frame's interpolated position and with the viewer's own pose state. Goats, pigs, guests, staff and vehicles use the bounds of their drawn models. A remade model brings its own shape.
- The nearest body under the pointer wins. Without one, the body closest to the pointer within 1.1% of its distance does (about 13 pixels at 1080p), the margin a flying helicopter already had.
- Ground in front hides a body. So does a building up to three quarters of its height, except open lots, decks and the glass dome. Water and fences do not.
- A body against the sky can be clicked. Before, a click with no ground behind it did nothing.
- A docked helicopter is picked by its cabin and tail (`staff.airframe`), since its rotor covers the whole pad.
- Order: body under the pointer, nest, animal within the margin, building, person or vehicle within the margin, fence.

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

## Choices made

Not confirmed by Matt:

- The margin of 1.1% and the three-quarter roof rule.
- People and vehicles got the same treatment, since a click on a guest's head had the same fault.
- Buildings are still picked by the ground cell behind the pointer.

## Tests

`tests/run_all.sh -q` passes (`src/presentation/world_pick_test.zig` holds the new cases). In the Showcase under Godot, paused, a grid of 21 clicks selected the Triceratops under the pointer on all six that landed on a body, and nothing on the 15 beside one. Goats, people, vehicles and a docked helicopter were not clicked in the running game.

An independent subagent read the first version. Its findings were fixed: a docked helicopter covered its pad, open gardens hid animals behind them, and a park without a catalog could crash.

`--camera` in the Godot host is a photo view that clicks ignore. Test clicks from the normal camera (`key Y` in a playbot script).

## Left

- Matt's try in the game.
