# Dinosaur model credits

The production GLBs are rigged, animated adaptations of the approved generated meshes. The image-guided models use the following artwork. Each adaptation retains the indicated license.

| Species | Reference and artist | License |
| --- | --- | --- |
| Edmontosaurus | [Edmontosaurus annectens](https://commons.wikimedia.org/wiki/File:Edmontosaurus_annectens.png) by Connor Ashbridge | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Triceratops | [Triceratops horridus.png](https://commons.wikimedia.org/wiki/File:Triceratops_horridus.png) by Connor Ashbridge | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Stegosaurus | [Stegosaurus stenops Life Reconstruction.png](https://commons.wikimedia.org/wiki/File:Stegosaurus_stenops_Life_Reconstruction.png) by Fred Wierum | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Brachiosaurus | [Brachiosaurus althi.jpg](https://commons.wikimedia.org/wiki/File:Brachiosaurus_althi.jpg) by Levi bernardo | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| Deinonychus | [Deinonychus Restoration.png](https://commons.wikimedia.org/wiki/File:Deinonychus_Restoration.png) by Fred Wierum | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Allosaurus | [Allosauruseuropaeuspaleoart.png](https://commons.wikimedia.org/wiki/File:Allosauruseuropaeuspaleoart.png) by Paleo lazo yt | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Spinosaurus | [Spinosaurus aegyptiacus life reconstruction.png](https://commons.wikimedia.org/wiki/File:Spinosaurus_aegyptiacus_life_reconstruction.png) by Connor Ashbridge | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |

The Tyrannosaurus uses the separately approved text-generated T-rex mesh; its mesh and textures have also been smoothed (`HIDE` in `tools/rigging/rig.py`). All eight have been oriented, scaled, skinned and animated for the game.

Deinosuchus and Ankylosaurus (2026-12-10) were generated for this game with fal (a reference picture from our own description with Nano Banana 2, then a mesh with Hunyuan 3D 3.1 Pro), reduced by `tools/rigging/fit.py` and rigged like the rest. No outside artwork was used for them.

Thescelosaurus and Quetzalcoatlus (2026-12-11) were made the same way. On 2026-12-20 the Quetzalcoatlus was replaced by one model that both walks and flies: a Nano Banana 2 edit of our own reference with its wings spread, a Hunyuan 3D 3.1 Pro mesh from it, rigged by `tools/rigging/wings.py` (wings folded for the ground, a `fly` clip spreads them). The separate flight model is gone. Sources are in the project files under `art-sources/quetzalcoatlus-one/`.
