# Giant tree trunks

Status: open

Matt (2026-12-23): "Add more detail to the trunks of giant trees". Item `item-257`.

## Done

- Up close the trunk was a smooth tube in one flat color with six plain root tubes, and flat painted sheets stood out of it. On Low and Medium it was only the sheets.
- [near_trees.zig](../../src/presentation/near_trees.zig) now models each giant's trunk and buttress roots as one skin (`sculpt`), with ribs, moss in the damp clefts, darker clefts and a few dead snags. Boughs wear the same bark. `Bake.body` is the ordinary mesh, `Bake.close` the one within 20 m on High (29 m on Ultra).
- `crownOnly` drops the painted sheets' cells that hold only stem or root. The most distant levels keep the painted stem.
- Bark is a second surface with its own color and relief maps, made by [bark.py](../../tools/trees/bark.py) from three paintings. `data/models.py` packs them, since no GLB names them.

## Measured

Showcase, 960 x 540, cloud software renderer, seven views 6 and 13 m from a giant, before and after: 1 to 2% more triangles, 7 to 14 more draw calls of 332 to 506. The six maps take about 20 MB of video memory. Frame time on a real GPU was not measured.

## Choices made (not confirmed by Matt)

- Bark paintings, root sizes (`giantTrunk`), moss and snags. fal: four pictures, about $0.32.
- The roots of the araucaria are shorter than before. The sequoia keeps the widest foot.

## Tests

`tests/unit.py giant limb "close geometry"`, `tests/changed.py`, `tools/models.sh --check`, `tests/run_all.sh -q`. Pictures: project files `agent-shots/2026-12-23-giant-trunks/`.

## Left

- Matt's look in the game.
- Frame time on `dellpc` once its graphics card is free.
