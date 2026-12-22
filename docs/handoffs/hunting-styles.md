# A hunting style for each carnivore (item-226)

Status: done

Stage 2 of the plan that follows the [Allosaurus trial](../concepts/animals.md#senses). Matt (2026-12-21): "I want more realistic animal behavior. As an example, I want predators to stalk their prey if applicable to their species." He approved the plan the same day ("Yes, continue the plan").

Overlap: Item-231 (herbivores keep away from carnivores) owns the prey side. Item-232 (when animals seek food and water) owns the hunger gates.

## Done

- One stalk for every hunter in `src/game/dinosaurs/stalking.zig`. A `Style` holds the figures of each species, and `of(kind)` returns it. It replaces `ecology.Profile.stalks`. No new save state.

| Species | Way of hunting |
| --- | --- |
| Allosaurus | As in the trial: low, slow and patient, among trees |
| Tyrannosaurus | Smells prey and carcasses upwind from up to about 119 m. Comes from downwind behind trees, freezes when watched, then covers the last 22 m at a sprint. Prey below 75% health it follows at a walk after a chase, whoever wounded it, and tries again after 20 s |
| Deinonychus | One picks prey and its band within 60 m comes along (`muster`). Mates that are fed, tired, resting from a chase or needed at a nest stay out. The pack spreads round the prey, holds about 25 m off until all are in place or for 30 s, and goes in at the same moment. If a nearer animal turns up, the whole pack switches to it |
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

A Tyrannosaurus and a Spinosaurus now rush from farther off, which accounts for part of the gain. These were first figures.

The figures above are from `bc76e2c0`. After the review fixes and a pack that waits 30 s, on the same seeds: 823 kills, Deinonychus 137, Tyrannosaurus 140, Spinosaurus 117, Quetzalcoatlus 118, Allosaurus 291, starved 43. Raptor packs of two or more went in together 53 times, against 24 before the last change. A trail of wounded prey started 18 times.

Final figures, with items 228, 229, 231 and 232 on both sides. Before is that dev with this item reverted. Kills 999, now 1059. Starved 24, now 32. Died of thirst 43, now 38. Carnivores 825, now 820. Herbivores 2488, now 2548. Livestock 623, now 582.

| Species | Prey already fleeing at the rush | Kills |
| --- | --- | --- |
| Tyrannosaurus | 78%, now 24% | 163, now 166 |
| Spinosaurus | 74%, now 24% | 163, now 191 |
| Quetzalcoatlus | 69%, now 57% | 109, now 131 |
| Deinonychus | 63%, now 52% | 155, now 142 |
| Allosaurus | 46%, now 43% | 401, now 416 |

Rushing from farther off explains part of the first column.

One seed played for 20,000 ticks gives the same save with 1 thread, with 4 threads, and when saved and loaded halfway.

## Video

`agent-shots/2026-12-22-hunting-styles/hunting-styles.mp4` in the project files: one hunt for each of the four, filmed from `8428893d`. Drawn on a software renderer at Medium, not seen on a GPU.

## Review

An independent review of `89b78996` found no crash, no nondeterminism and no hunter stuck in one state. It found eight defects, all fixed with tests for the main ones: raptors called away from a rest or out of a Deinosuchus's jaws, mates that began to creep when the rush was already on, packs that split between two animals, a Tyrannosaurus trail that never started in real reserves, other hunters refusing to switch from wounded prey, nearly full raptors joining, and a Spinosaurus walking inland to prey it then refused.

A second review of `8428893d` found five smaller defects, all fixed. A raptor whose pack turned to an animal beside it could give up at once. A Tyrannosaurus could rush again with no rest, and that rest is now `hunt_rest` in the save. A lone parent was called off its nest. Raptors in an exhibit all joined a hunt when barely hungry. A pack could switch prey back and forth, so now the hungriest chooses. A recheck of those fixes found three leftovers (a tired Tyrannosaurus still charged prey that looked at it, the raptor that chose could be left creeping, a barely hungry one could block a switch), fixed as well.

## Choices made

Not confirmed by Matt: every figure in the table of styles.

## Tests

- `tests/run_all.sh -q` passed on `6d8bbc16`.
- `zig build test`: `src/game/dinosaurs/stalking_test.zig`, one test for each style, and a replay from a checkpoint in the middle of a stalk for all five species.

## Left

Matt's verdict on the video. A change he asks for starts a new item.
