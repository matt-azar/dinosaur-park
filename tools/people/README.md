# Park character assets

Use the [editable model guide](../../assets/standalone/README.md) for the current character sources. The rigged owner lives under `assets/standalone/owner/`. Preserve skeleton, weights, texture layout and the order of moving parts when editing a character. Keep the guest skin maps and their matching meshes together.

The 16 original crowd meshes started with individual full-body references made with Nano Banana 2.1 and Hunyuan 3D 3.1 Pro. The offline Blender and Python tools here still prepare simplified geometry, skin masks and texture atlases for inspection. These intermediate files require review before exporting the updated model to the GLB sources used by the game.

Build a new model pack with `tools/models.sh NEW_PACK.dp` and launch the Godot frontend with `tools/godot.sh --models "$PWD/NEW_PACK.dp"` (or the SDL viewer with `PARK_MODELS="$PWD/NEW_PACK.dp" ./view`). Check the crowd, close faces, the owner on foot and the owner in vehicles. See [environment art](../environment/README.md) for rebuilding the other assets.

The [historical crowd workflow](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/tools/people/README.md) records the original face masks and bake process.

`crowd.py` gives each crowd mesh the owner's skeleton, fitted to that body, for the people nearest the camera (`people/rigged_<T>.glb`, same mesh and texture as `people/<T>.glb`). Run it again for every type after changing a crowd mesh or the owner's skeleton. See `docs/handoffs/rigged-crowd.md`.
