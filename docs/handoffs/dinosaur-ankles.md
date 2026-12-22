# Dinosaur legs bend at the ankle

Status: open

Matt, 2026-12-22: "Improve dinosaur animations". Bites belong to item-241.

## Done

- The hind legs of the Tyrannosaurus, Allosaurus, Deinonychus, Spinosaurus, Thescelosaurus and Edmontosaurus have a hock that bends (`tools/rigging/hock.py`, `dino_hock.zig`). Below the knee they were one stiff piece.
- Every lifted foot hangs its toes and clears the ground, on two and four legs. Before, feet stayed level and barely left the ground at a walk. See [Ankles and toes](../models.md#ankles-and-toes).

## Measured

- Planted feet slide and float as before: at most 17.4 mm along the ground and 23.6 mm up or down over 484 cases.
- No frame rate was measured. Each of the six models has two more bones.

## Review

An independent review found knees that jumped when an animal lay down, got up or left the water, a bigger jump at the moment of death, and shots near a lower leg that can now hit or miss differently, because a shot is tested against the drawn pose. The jumps are fixed and "never jump" in `dino_rig_test.zig` watches for them. A second review, with the bites of item-241 merged, found the metatarsus stretching in sideways bites, shrinking while an animal got up, and twisting for one frame. All three are fixed. The reviewer rechecked a4fc5064 and accepted it. One small stretch is left: in a sideways, near-ground bite while walking, the leg runs out of reach and the metatarsus stretches 1.06 times at 1.08 times normal bite reach, the farthest the bite test goes (1.44 times at 1.2). The full suite passes on the pushed commit. Saved state does not depend on the legs.

## Choices made

Not confirmed by Matt: how far the metatarsus tips and folds and how far toes hang (`Hock.bend`, `Step`). A resting, swimming or dead animal keeps the lower leg in one piece, as before.

## Tests

- `tools/models.sh --check`. `checkBends` in `dino_rig_test.zig` also checks that no hock bends the wrong way, on level ground, on slopes, turning, striking, resting and swimming.
- `tests/changed.py`
- Seen in the Godot frontend in software rendering: Tyrannosaurus, Allosaurus, Deinonychus, Edmontosaurus and Triceratops in a reserve. Not seen on a GPU or in first person.

## Left

1. Matt chose all six species from the Tyrannosaurus clip (2026-12-22). His verdict in the game is open.
2. Starts, stops and idling have not been changed.
