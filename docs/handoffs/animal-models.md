# Remake the outdated animal models

Status: open

Matt, 2026-12-21: "Re-generate all the animal models whose models are lagging behind in quality compared to the newer ones. The T-rex is currently very ugly." And on the Spinosaurus: "Let's go with a model that puts the center of mass closer to the hips, like in this image." Item `item-223`, owner `Claude@cloud-animals`.

## Done

- `d3415a72`: new Tyrannosaurus, Triceratops, Edmontosaurus, Stegosaurus, Brachiosaurus and Spinosaurus (fal reference, Hunyuan 3D 3.1 Pro mesh, `tools/rigging/fit.py`, `rig.py`), with eyes, mouths, distance levels, menu pictures and credits. The goat and pig are refitted from their own sources at 6,000 triangles instead of 900, with three distance levels.
- `d7f9de5c` and `229bfa3c`: fixes from the review and from looking at the park. See Choices and Workarounds.
- Brachiosaurus again (Matt, 2026-12-22: "Brachiosauruses look cartoonish and their walking animations are awkward"). Matt chose "3, olive gray with faint bars" from three. All seven four-legged models got level hips and the real footfall order.
- Head height, hip height and body length per species now come from the models through `data/export.py` (`rules.profiles`), so wading depth, viewing and drawing follow a new model without hand-kept tables.
- Small edits in files other items own: `tools/environment/generate.py` and `prompts.json` (item-195), `src/game/` tests and `hatch.zig` (item-142).

## Measured

- fal: about $6.09 for this item. The running total for the art identity is about $32.65 ([log](living-paleoart.md)).
- Goat levels 6,000, 2,400, 900 and 320 triangles. Pig levels 5,990, 2,392, 900 and 314. No frame rate was measured on a real GPU.

## Choices made

- Matt's picture set the Spinosaurus's balance only. It was not given to the generator.
- Saves: a species whose body numbers changed keeps the old ones as `former` in `data/source.json`. `hatch.refit` moves saved animals to the new ones once. The drawn model is picked by the nose length in `rules.profiles`, so a changed body cannot pick another species' model.
- The Spinosaurus floats 4 m deep (`float`), so only its head, the top of its back, the sail and the tail tip show in a lake (Matt, 2026-12-22: "Spinosaurus's body is too high out of the water while swimming."). In ponds it folds its legs until the belly nears the bed (`lurker.sag`). Water 1 m deep still shows its flanks. The Deinosuchus already lay low and is unchanged. Seen in the Showcase pond at rest and swimming, and played in a deepened one.
- The Edmontosaurus and Spinosaurus wade deeper and the Tyrannosaurus less deep, following their head heights. The story giant is longer (31.9 m against 26.9) with its head at the same height.
- Triceratops and Stegosaurus hides are darkened in `rig.py` (`TONE`), because noon sun washed them out.
- Colors, eye colors, the level Tyrannosaurus stance and the choice of animals are mine, not confirmed by Matt. Allosaurus and Deinonychus came from item-218. Ankylosaurus, Deinosuchus, Thescelosaurus, Quetzalcoatlus and the vulture stay.

- The Brachiosaurus's trunk is 14% wider in the game's measurements and it stands 11.9 m tall against 11.6 m, so none got smaller. Its wading depth, reach and girth follow. Animals in older saves get them through `hatch.refit`.
- The Deinosuchus does not lower its body further on descents, because its elbows folded too far on a 35% slope.

## Workarounds

- The loader refuses a model with one zero-length normal and draws a code-built stand-in with only a log warning. `livestock.py` now keeps such points' own direction. After any model change search the game's log for `using stand-in`.

## Tests

- `tests/run_all.sh -q`, `tools/models.sh --check`, `tools/rigging/test_selection.py`, `data/models.py rebuild --check`.
- The swimming check in `dino_rig_test.zig` measures the tail's sweep against the tail's reach instead of the leg height. Old and new Spinosaurus sweep 0.242 and 0.245 of it.
- An independent review of the Brachiosaurus and walk commit found no broken clips. Its smaller points are fixed, except the one under Left. The belly weights were changed after it and checked by the rig tests and by eye.
- Seen in the Godot frontend in software rendering: the six in nine poses, and the Showcase park with Tyrannosaurus (asleep), goats and pigs at High, goats at Low. Pictures are in the project files under `agent-shots/2026-12-21-animal-models/`.
- 2026-12-22, on the final Brachiosaurus and walk: `tests/run_all.sh -q` passed, `tools/models.sh --check` passed 44 of 44 before the last rebase and the 15 rig tests again after it. Seen standing and walking in the Showcase in software rendering. The final lying pose was seen only in an offline drawing. Pictures are under `agent-shots/2026-12-22-brachiosaurus/`.

## Left

1. Matt's verdict on the looks.
2. A look on a real GPU, and frame rate on `dellpc`.
3. The Brachiosaurus's hand-kept `body` numbers do not quite match its mesh: tail end 7.85 against 8.19 m and nose 11.3 against 9.42 m. The difference is older than this model. Changing them needs a `former` entry.
