# Editable park art

These are the standalone game's glTF 2.0 models and textures. Open a GLB with its neighboring textures in place. Coordinates use meters, Y up and +Z forward. Keep the local origin, mesh orientation, triangle order where a rig depends on it, UV sets and vertex color channels. Store textures as external PNGs. The build follows relative references into `shared/` and places each required image under the name the viewer expects.

## Main model pack

From the project root, run `engine/models.sh NEW_PACK.dp` with a fresh destination. Set `PARK_EXE` to a host `park` executable to skip compiling the writer. Set `PARK_CREDITS` to the release notice file when assembling a distribution. The pack always exposes that file at `assets/licenses/credits.txt`. `engine/models.sh --check` builds twice, checks all embedded collections against their sources, and exercises the viewer's asset readers without a graphics device.

- The [catalog](../../engine/data/game.json) selects original rigged dinosaur GLBs from [assets/models](../models/). Their clips, skin weights, color, normal and material maps remain together.
- Every building ID selects its GLB from `buildings/`. The catalog gives the lot size. `models.json` lists additional themed venues. The build checks roof heights against the mesh vertices. The same height supplies the viewer’s building index and the simulation’s [generated lookup](../../engine/data/roof_heights.zig).
- `models.json` lists the people and environment assets, including terrain props, livestock, fences, gates and vehicles. Keep separate bus doors, rotors and wheels in their authored order. Preserve the people's second UV set, vertex alpha and material extras. Twelve original clothing masks come from [assets/people](../people/). The three ranger variants share a skin mask.
- The map files in `shared/` serve more than one collection. The two furniture atlas sizes are intentional. Keep the 512-pixel building version beside the buildings and the 1024-pixel version with the shared maps.

## Embedded art

- `rooms/` contains the meshes of the interiors and their individual pieces of furniture. The build list in `embedded.json` includes the two alternate dining rooms. The viewer combines each room and its furniture with [the matching layout](../../engine/data/rooms.zig), which supplies placements, lights, work posts, seating and interaction geometry.
- `camp/` contains the held kit, snare and gate. The reserve outpost uses the same supply crate as the interiors with its outdoor material finish.
- `wildlife/` contains the airborne Quetzalcoatlus and the vulture. Keep the wing weights in the second UV set. The collision build reads the Quetzalcoatlus directly alongside [the original rigged dinosaur GLBs](../models/).

After editing buildings or embedded art, run these from the project root before compiling the game. A building edit also needs a new main pack.

```sh
python3 engine/data/models.py rebuild
python3 engine/data/models.py rebuild --check
```

For a single changed dinosaur or wing mesh, `python3 engine/data/targets.py` also rebuilds just the collision data. Compile the game after regenerating the embedded files.

## Provenance

These conversions use Dinosaur Park's own existing art and preserve the project's credits. The building shells, themed venues, fence parts, vehicle assemblies, uniformed staff and visitors use the project's authored scene and crowd geometry. The interiors came from the authored room meshes and fixture assemblies. The camp props, furniture and wildlife came from the installed environment art. The signs came from the project's painted atlases. The GLBs retain the original geometry, masks and materials. The PNGs retain the color data the shipping project supplied to the renderer, including its filtering and resizing.

Keep [dinosaur model credits and license links](../models/CREDITS.md), [people credits](../people/CREDITS.md) and [the game notices](../licenses/credits.txt) with distributions. The seven attributed dinosaur illustrations and their adaptations retain the individual licenses listed in the model credits.
