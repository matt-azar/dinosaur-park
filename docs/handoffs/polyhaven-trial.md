# Poly Haven rock and fallen log trial

Status: open

Matt (2026-12-21, after the [Poly Haven picks page](https://claude.ai/artifact/MnPr2PKA5Pd4nLsP1Y5iyU)): "Add one of the rocks and the fallen log from that page to the terrain submenu so I can try them out." Item `item-205`, owner `Claude@cloud-polyhaven`.

## Done

- `tools/polyhaven/convert.py` cuts a Poly Haven glTF scan (the 2k "gltf" download) to a target triangle count with meshoptimizer (`tools/environment/simplify.py`, UV seams kept), bakes the scan's ambient occlusion into the color, writes a color PNG and the OpenGL normal map beside the GLB, scales and centers the model and sinks its base.
- Two models in `assets/standalone/environment/`, listed in `assets/standalone/models.json` (so `./play` repacks `models.dp` by itself):

| Model | Source (CC0) | Triangles | Textures | Size at nominal width 1 |
|---|---|---|---|---|
| `rock_scan` | [rock_07](https://polyhaven.com/a/rock_07) by Jenelle van Heerden | 14,844 -> 400 | 1024 color, 512 normal | 0.52 x 0.44 x 1.0 m |
| `fallen_log` | [dead_tree_trunk](https://polyhaven.com/a/dead_tree_trunk) by Rob Tuytel | 101,802 -> 800 | 1024 color, 512 normal | 2.2 x 0.21 x 0.2 m |

- They are rock shapes 5 and 6 (`Rock.scan`, `Rock.log` in `src/world/edit_scenery.zig`, `stones` in `forest.zig`, `places.zig` keys and widths, `scenery.zig` validation), so saves, commands, clearing, flooding and the rock price and sizes all work as for rocks. "Mixed" still picks only the five old shapes.
- Two Terrain brushes after Rocks: Scanned Rock and Fallen Log (`edit.Extra.scan_rock` and `.log`, `palette.zig`). Wheel changes size like Rocks. R does not cycle shapes on them. The regular Rocks tool's R cycle now also reaches the two new shapes.

## Choices made (unconfirmed by Matt)

- The photo textures are kept as they are for the trial. They break the art direction's "painted surface" check. If Matt likes the shapes, the next step is repainting the color in the Blender prop kit.
- The log is 2.2 times the rock's nominal width long, so at the default size (3) it is about 3.6 m long and 0.35 m thick. Like every rock it sits in one cell, and the owner's collision is the rock circle at its middle (`owner_terrain.zig`), so the owner can walk through the log's ends.
- Roughness is at least 0.8.

## Workarounds

- `src/presentation/`, `src/world/` and `src/ui/` files are inside item-142's broad claim, so they are not in this item's claim. The edits are small and independent (rule 13).
- No line in `assets/licenses/credits.txt`: CC0 needs none, and the in-game credits page is under the UI diff.

## Measured

Godot frontend, llvmpipe in a cloud container, the Showcase with two of each placed by `park edit` beside an old boulder (cells 140-146, 72-76): both draw textured, lit and shadowed on High and Low, and the Terrain flyout shows Scanned Rock and Fallen Log after Rocks at $80. Pictures: project files `agent-shots/2026-12-21-polyhaven-trial/`. Not seen on a real GPU.

The UI diff's twelve new Terrain flyout differences are in `tests/fixtures/uidiff/accepted.tsv` with an `engine-changes.md` line.

## Tests

    MESHOPT_LIBRARY=... uv run --with numpy --with pillow python tools/polyhaven/convert.py rock_07_2k.gltf assets/standalone/environment/rock_scan.glb --triangles 400 --extent 1.0 --sink 0.12
    MESHOPT_LIBRARY=... uv run --with numpy --with pillow python tools/polyhaven/convert.py dead_tree_trunk_2k.gltf assets/standalone/environment/fallen_log.glb --triangles 800 --extent 2.2 --axis x --sink 0.12
    zig build godot
    tests/run_all.sh -q   # ENGINE PASS before the push

## Left

Matt's verdict. Then either repaint and keep (and the other picks), or remove the two shapes.
