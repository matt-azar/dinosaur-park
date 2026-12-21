# Environment art for Dinosaur Park

The [editable model guide](../../assets/standalone/README.md) lists the GLBs, textures, axes, model IDs and manifests used by the game. Follow [Living Paleoart](../../docs/art-direction.md) and preserve the scale, origin and moving parts of existing models. The main model pack and embedded art are built from reviewed sources.

## Prepare a candidate

The [model driver](model.py) supports `ref`, `mesh`, `fit`, `clean` and `save`. Reference and mesh generation can incur charges. Use the [spending rules](../../docs/handoffs/assignments.md#rules-for-every-task) and inspect the reference before ordering a mesh. `--dry-run` prints the plan offline. With an archived source at `$stage/security_cart.glb`, run

```sh
tools/setup.sh --meshopt
python3 tools/environment/model.py --stage "$stage" --dry-run security_cart
python3 tools/environment/model.py --stage "$stage" --only fit security_cart
```

Keep the source GLB, reference and job receipts until the replacement is approved. The fitter produces intermediates. Inspect and export the selected mesh with its textures to the appropriate GLB source directory. Check the model ID and material order in the manifests. `save` archives the sources. It does not install a runtime mesh.

The original coordinate system is converted to +Z forward. Dimensions in `prepare.py` are in meters. Modular pieces use a unit bounding box so the caller can fit them to a building or a sloping fence edge. The mesh reducer includes UV coordinates in its error metric to preserve texture seams. Furniture and fence pieces share one texture atlas.

## Integrate and verify

A small prop fitted by `office_props.py` becomes an embedded GLB with `python3 tools/environment/to_glb.py STAGE NAME` (into `assets/standalone/camp/`, `--into` for another collection, `--double` for open shapes). List it in `assets/standalone/embedded.json`. For embedded art run `python3 data/models.py rebuild`. For a fresh main pack choose a new destination and launch with that pack explicitly to avoid an old cached model.

```sh
out=$(mktemp -d)
tools/models.sh "$out/review.dp"
tools/godot.sh --models "$out/review.dp"
PARK_MODELS="$out/review.dp" ./view
```

The first command opens the Godot frontend and the second the standalone SDL3 viewer.

Check a normal approach, a close view on foot and a far view. Review interactions and collision when props have moving pieces. Run `tools/models.sh --check` for the model checks.

## Recovering from failed generation

Codex, 2026-12-15. `generate.py` finishes the batch, reports every failed name
on stderr and exits 1 if any failed. Retry only those names. Successful
siblings stay in the stage. `model.py` stops at the failed command, including
a failed `--redo mesh` over an existing GLB.

Downloads are checked for JPEG markers or GLB version and length before
replacement. Keep `refs/NAME.jpg` and `refs/NAME.url` together. Use one writer
per name and a stage that supports hard links. If interrupted during the two
renames, restore a missing URL and its matching image together or explicitly
order another reference with `--only ref --redo ref`. Inspect it before
ordering a mesh. An older mesh still requires an explicit `--redo mesh`.
For offline fitting of archived sources without URLs, use `--only fit`.

Run `uv run --offline python tools/environment/test_generate.py` from the
project root to check failures and byte preservation without contacting fal.

## Provenance

The fleet, landmarks, feeders, furniture and fence kit use individual Nano Banana 2.1 references. Hunyuan 3D 3.1 Pro generated the meshes for 33 assets. The high-containment post uses a measured radial profile, steel braces and the generated reference as its texture.

The [original production notes](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/tools/environment/README.md) document earlier reserve, building, tree, livestock and prop work. Those bake commands belong to that revision.
