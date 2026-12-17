# Editable park art

These are the standalone game's glTF 2.0 models and textures. Open a GLB with its neighboring textures in place. Coordinates use meters, Y up and +Z forward. Keep the local origin, mesh orientation, triangle order where a rig depends on it, UV sets and vertex color channels. Store textures as external PNGs. The build follows relative references into `shared/` and places each required image under the name the viewer expects.

## Embedded art

- `rooms/` contains the meshes of the interiors and their individual pieces of furniture. The build list in `embedded.json` includes the two alternate dining rooms. The viewer combines each room and its furniture with [the matching layout](../../engine/data/rooms.zig), which supplies placements, lights, work posts, seating and interaction geometry.
- `camp/` contains the held kit, snare and gate. The reserve outpost uses the same supply crate as the interiors with its outdoor material finish.
- `wildlife/` contains the airborne Quetzalcoatlus and the vulture. Keep the wing weights in the second UV set. The collision build reads the Quetzalcoatlus directly alongside [the original rigged dinosaur GLBs](../models/).

After editing, run these from the project root.

```sh
python3 engine/data/models.py rebuild
python3 engine/data/models.py rebuild --check
```

For a single changed dinosaur or wing mesh, `python3 engine/data/targets.py` also rebuilds just the collision data. Compile the game after regenerating the embedded files.

## Provenance

These conversions use Dinosaur Park's own existing art and preserve the project's credits. The interiors came from the authored room meshes and fixture assemblies. The camp props, furniture and wildlife came from the installed environment art. The signs came from the project's painted atlases. The GLBs retain the original geometry, masks and materials. The PNGs retain the color data the shipping project supplied to the renderer, including its filtering and resizing.

Keep [dinosaur model credits and license links](../models/CREDITS.md), [people credits](../people/CREDITS.md) and [the game notices](../licenses/credits.txt) with distributions. The seven attributed dinosaur illustrations and their adaptations retain the individual licenses listed in the model credits.
