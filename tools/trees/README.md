# Generated trees

Real 3D trees from [ez-tree](https://github.com/dgreenheck/ez-tree) (MIT, npm `@dgreenheck/ez-tree` 1.1.0, installed by `run.sh` into the work folder, not vendored) with our own painted leaf-cluster and bark textures. See [the handoff](../../docs/handoffs/generated-trees.md) for the state of the work.

- `textures/`: fal `nano-banana-2` paintings (2026-12-20, about $0.40 in all), leaf sprays on a magenta key and a tileable bark. Prompts are in `fal.py`. Our own art, no third-party license.
- `trees.js`: the species settings (`SPECS`: fig, podocarp, araucaria in the game; smallleaf, treefern tried) and `build()`, which swaps ez-tree's leaf material for our card and points leaf normals out of the crown so clusters shade as one mass.
- `key.py` (magenta to alpha, despill), `grade.py` (palette gradient map, ochre tips kept), `match.py` (match the installed atlases' leaf color) make `$TREES_WORK/<card>_card.png`.
- `export.html` + `export.js` dump the geometry, `glb.py` writes one single-material GLB per tree plus its `_mid` and `_low` levels, with a 1024 x 512 atlas (leaf card left, bark right) in the format of `assets/standalone/environment/`. TEXCOORD_1 carries the baked crown light the model shader reads (`godot/shaders/tree_crown.gdshaderinc`). Bark never reads as green, so browsing and leaf fade leave it alone.
- `bark.py` tiles the three painted barks (`textures/bark_*.jpg`, fal `nano-banana-2`, 2026-12-23, four pictures, about $0.32, our own art) into `environment/giant_<x>_bark.png` and `_bark_normal.png` for the giant trees. `src/presentation/near_trees.zig` models the giants' trunks and wraps them. See [the handoff](../../docs/handoffs/giant-trunks.md).
- `view.html` + `shot.js` render a row or a close-up (`?t=fig,podocarp&view=row|above|close&i=0`), `search.html` ranks seeds by crown aspect and centering (`?t=fig&aspect=1.0`).

```sh
tools/trees/run.sh            # writes /tmp/trees/out/<key>{,_mid,_low}.glb, <key>.png, row.png, close.png
tools/trees/run.sh --install  # and copies them over assets/standalone/environment/
uv run --with numpy --with pillow --with scipy python tools/landscape/forest.py   # rebake the far impostors
```
