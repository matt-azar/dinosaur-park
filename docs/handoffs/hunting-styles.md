# A hunting style for each carnivore (item-226)

Status: open

Stage 2 of the plan that follows the [Allosaurus trial](stalking-senses.md#left). Matt (2026-12-21): "I want more realistic animal behavior. As an example, I want predators to stalk their prey if applicable to their species." He approved the plan the same day ("Yes, continue the plan").

Overlap: item-142 claims `src/`. This item edits there under rule 13. Item-231 (herbivores keep away from carnivores) owns the prey side. Item-232 (when animals seek food and water) owns the hunger gates.

## Done

- One stalk for every hunter in `src/game/dinosaurs/stalking.zig`. A `Style` holds the figures of each species, and `of(kind)` returns it. It replaces `ecology.Profile.stalks`. No new save state.

| Species | Way of hunting |
| --- | --- |
| Allosaurus | As in the trial: low, slow and patient, among trees |
| Tyrannosaurus | Smells prey and carcasses upwind from up to about 119 m. Comes from downwind behind trees, freezes when watched, then covers the last 22 m at a sprint. Prey it has wounded below 75% health it follows at a walk instead of giving up |
| Deinonychus | One picks prey and its band within 60 m comes along (`muster`). They spread round the prey, hold about 21 m off until all are in place, and go in at the same moment |
| Spinosaurus | Hunts within 12 cells of water unless its hunger is 75% or more. With nothing near it stands still for 12 to 25 s at a drinking place others use (`keepWatch`), and it creeps along the shore |
| Quetzalcoatlus | Walks upright over open ground, avoiding trees. Watched from beyond 14 m it strolls past instead of coming on |
| Deinosuchus | Unchanged, the lunge of item-221 |

- Each species also carries itself as low as its style says (`Style.low`, drawn by `dino_rig.creep`).
- A hunter that finds itself noticed from too far off (`lost_m`) now lets the prey go. Before, only the Allosaurus did.

## Measured

24 reserves of 256 cells, 90,000 ticks (12.5 game days), same seeds, ReleaseSafe in the cloud, with a sprint of 12.5 s from full stamina. Before is dev `e2a43ab5`. After is that plus this item.

| | Before | After |
| --- | --- | --- |
| Kills by stalking hunters | 787 | 841 |
| Starved, died of thirst | 52, 58 | 42, 54 |
| Carnivores, herbivores, livestock left | 823, 2696, 1043 | 845, 2773, 936 |

| Species | Stalks that end in a rush at prey that is not yet fleeing | Kills |
| --- | --- | --- |
| Tyrannosaurus | 21% of 197, now 81% of 192 | 124, now 128 |
| Spinosaurus | 21% of 203, now 77% of 181 | 98, now 113 |
| Quetzalcoatlus | 21% of 216, now 40% of 230 | 111, now 146 |
| Deinonychus | 23% of 290, now 39% of 251 | 151, now 140 |
| Allosaurus | 50% of 318, now 55% of 349 | 289, now 295 |

A Tyrannosaurus and a Spinosaurus now rush from farther off, which accounts for part of the gain. These are first figures: items 231 and 232 will change them.

## Choices made

Not confirmed by Matt: every figure in the table of styles.

## Tests

- `zig build test`: `src/game/dinosaurs/stalking_test.zig`, one test for each style, and a replay from a checkpoint in the middle of a stalk for all five species.

## Left

1. Independent review.
2. A video for Matt.
3. Measure again once items 231 and 232 are on dev. Keep kills within about 25%.
