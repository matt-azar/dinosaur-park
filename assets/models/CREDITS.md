# Dinosaur model credits

All twelve production GLBs were generated for this game with fal from our own descriptions: a reference picture with Nano Banana 2, then a mesh with Hunyuan 3D 3.1 Pro. `tools/rigging/fit.py` reduces them and `rig.py` skins and animates them. No outside artwork was used.

| Species | Made | Sources in the project files |
| --- | --- | --- |
| Deinosuchus, Ankylosaurus | 2026-12-10 | `art-sources/` |
| Thescelosaurus | 2026-12-11 | `art-sources/` |
| Quetzalcoatlus | 2026-12-20 | `art-sources/quetzalcoatlus-one/` |
| Deinonychus, Allosaurus | 2026-12-21 | `art-sources/dinosaur-jaws/` |
| Tyrannosaurus, Triceratops, Edmontosaurus, Stegosaurus, Brachiosaurus, Spinosaurus | 2026-12-21 | `art-sources/animal-models/` |

The Quetzalcoatlus walks and flies with one model: a Nano Banana 2 edit of our own reference with its wings spread, rigged by `tools/rigging/wings.py` (wings folded for the ground, a `fly` clip spreads them).

Earlier models of Edmontosaurus, Triceratops, Stegosaurus, Brachiosaurus and Spinosaurus followed Wikimedia Commons illustrations by Connor Ashbridge, Fred Wierum and Levi bernardo. They and their menu pictures left the game on 2026-12-21. Releases up to `v0.4.0-beta.1` still contain them, with their credits.

The `.hits` files are the old Godot hit shapes of the first models. Nothing reads them and release packages leave them out.
