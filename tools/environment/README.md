# Park environment models

The fleet, landmarks, feeders, furniture, fence kit and six trees use individual Nano Banana 2.1 references. Hunyuan 3D 3.1 Pro generated the meshes for 33 assets. The high-containment post uses a measured radial profile, steel braces and the generated reference as its texture. Godot loads the finished meshes and textures in `assets/environment`. A fresh checkout needs the usual `godot --headless --import`.

The original coordinate system is converted to +Z forward. Dimensions in `prepare.py` are in metres. Modular pieces use a unit bounding box so the caller can fit them to a building or a sloping fence edge. The mesh reducer includes UV coordinates in its error metric to preserve texture seams. Furniture and fence pieces share one texture atlas.

The vehicle cabins and observation decks combine trimmed exteriors with shared runtime geometry in `RideModels`. The fitting step clips both mesh resolutions at the same sills and rooflines. The dome has a separate transparent glazing surface. The balloon envelope is aligned to the burner collar. Run `godot --headless tools/environment/check_interiors.tscn` after importing to check the actual sightlines and the moving passenger camera.

Trees use intersecting cutout layers sampled from the original textured mesh. Each layer bends to the sampled depth to preserve trunks and branch forks up close. Curved strips textured from the reference restore the fine cycad fronds. The park batches the two silhouettes for each tree kind by chunk. At a distance, each textured layer reduces to a coarser grid before the park switches to a single camera-facing quad per distant tree. All six installed meshes supply the distant tree atlas. Each has eight azimuths and three elevations with colour, coverage and object-space normals.

To rebuild, use Python with NumPy, SciPy, Pillow and the meshoptimizer shared library (tested at commit `a225a57`), then run Godot from the project root. Set `MESHOPT_LIBRARY` to the shared library path if it is outside the system search path. The original environment source archive contains the dense GLBs with 1K source maps, plus the 34 original reference images in `models/refs`. A standalone post mesh is included in `derived/high_post.glb`. The rebuild uses its reference photograph.

```sh
src=/absolute/path/to/source/models
for ref in "$src"/refs/*.jpg; do
    name=$(basename "$ref" .jpg)
    python tools/environment/prepare.py "$src" "$name" || exit 1
done
python tools/environment/prepare.py "$src" --atlas
godot --headless --import
godot --headless --script tools/environment/pack.gd -- "$src"/*.json
```

## Entrance buildings, resort and landscape

The buildings and landscape source archive contains seven building GLBs and their reference images under `models/`. The game generates grass tufts, wildflowers and stones in `Tex.foliage()` and `Clutter`.

Run the following from the project root after extracting the buildings and landscape sources. The tree bake reads the six near-tree assets already in the repository.

```sh
src=/absolute/path/to/source/models
set --
for name in hatchery fossil_lab ranger_station restroom shelter resort park_hq; do
    python tools/environment/prepare.py "$src" "$name" || exit 1
    set -- "$@" "$src/$name.json"
done
godot --headless --import
godot --headless --script tools/environment/pack.gd -- "$@"
stage=$(mktemp -d)
godot --headless --script tools/landscape/export_trees.gd -- "$stage"
python tools/landscape/forest.py "$stage"
godot --headless --import
```
