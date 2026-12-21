# Poly Haven rocks in the Rocks brush

Status: open

Matt (2026-12-21, after the [rock trial](polyhaven-trial.md)): "Add the rest of the poly haven rocks. Remove the old rocks from the menu." Item `item-208`, owner `Claude@cloud-phrocks`.

## Done

- Ten more CC0 Poly Haven scans cut by `tools/polyhaven/convert.py` into `assets/standalone/environment/` and `assets/standalone/models.json`. They are rock shapes 7-16, after the trial's rock_07 (5) and fallen log (6):

| Shape | Model | Source | Triangles |
|---|---|---|---|
| 7 | `rock_boulder` | [boulder_01](https://polyhaven.com/a/boulder_01) | 66,122 -> 600 (`--permissive`, UV seams would not let it go below 54,000) |
| 8 | `rock_dark` | [rock_09](https://polyhaven.com/a/rock_09) | 12,416 -> 400 |
| 9 | `rock_granite_a` | [namaqualand_boulder_04](https://polyhaven.com/a/namaqualand_boulder_04) | 59,066 -> 500 |
| 10 | `rock_granite_b` | [namaqualand_boulder_06](https://polyhaven.com/a/namaqualand_boulder_06) | 109,114 -> 500 |
| 11 | `rock_red` | [stone_01](https://polyhaven.com/a/stone_01) | 53,520 -> 400 |
| 12-14 | `rock_moss_a`-`c` | [rock_moss_set_01](https://polyhaven.com/a/rock_moss_set_01) meshes 0, 3, 4 | ~11,000 -> 400 each |
| 15-16 | `rock_moss_d`-`e` | [rock_moss_set_02](https://polyhaven.com/a/rock_moss_set_02) meshes 2, 5 | 8,000 -> 400 each |

- `convert.py` gained `--mesh N` (one rock of a set) and `--texture NAME` (the rocks of one set share one color and normal map, `rock_moss_set_01.png` and `rock_moss_set_02.png`). Sets that ship a plain roughness map instead of an ARM map get no occlusion bake and take roughness from its red channel.
- The Rocks brush (G) offers only the scanned rocks. R steps through `Rock.menu` (shapes 5 and 7-16) and then Mixed, the default. Mixed picks among the same list (`Rock.shapeAt`). The separate Scanned Rock brush is gone because rock_07 is now one of the Rocks shapes. Fallen Log keeps its own brush.
- The five code-built rocks (shapes 0-4) are no longer placed by the menu or new islands. They keep their models, names and sizes, so saves and imported 0.3 parks still draw them.
- `economy_land.sameRocks` matched only shapes 0-4, so an already-placed trial rock or log could be charged again. It now accepts every shape.

## Choices made (unconfirmed by Matt)

- rock_face_01 and rock_face_02 are left out. Both are open shells (a cliff skin with no back or base, 66-71 open edges after the cut), so a free-standing one shows a hole from behind. They only work pressed into a slope.
- Moon rocks, the coast sets (1-3 million triangles, whole shorelines) and the namaqualand cliffs and pebble sets are left out.
- Photo textures are kept as in the trial. 1024 color, 512 normal. The new files add about 15 MB to `assets/`.
- 0.5.0 already scattered rock_07 and fallen logs on new islands, because the trial lengthened the shape table that generation drew from. Matt picked "Scanned rocks only" (2026-12-21 16:33 UTC): new islands now scatter the eleven scans in `forest.generated_shapes`, which a comptime check keeps equal to `Rock.menu`. No fallen logs, no code-built rocks. Terrain and trees per seed are unchanged. Rock shapes and sizes differ from 0.5.0.

## Workarounds

- `src/presentation/`, `src/world/` and `src/ui/` edits are small and independent (rule 13, inside item-142's broad claim). `tools/polyhaven/` is item-205's path, `assets/standalone/models.json` item-195's: the edits only add lines.

## Measured

Godot frontend, llvmpipe in a cloud container: the Showcase with the eleven scans and one old boulder (shape 0) placed by `park edit` at cells 160-170, 120-124 (world about 331, 12.6, 245). All draw textured, lit and shadowed on High and Low. They look darker than Poly Haven's previews, the mossy ones nearly black, because the per-rock tint (`forest.rockRow`, 0xa39a88-0xd3c4a2) multiplies the photo color. Pictures: project files `agent-shots/2026-12-21-polyhaven-rocks/`. Not seen on a real GPU.

## Tests

    MESHOPT_LIBRARY=... uv run --with numpy --with pillow python tools/polyhaven/convert.py boulder_01_2k.gltf assets/standalone/environment/rock_boulder.glb --triangles 600 --extent 1.0 --sink 0.08 --permissive
    ... rock_09 -> rock_dark --triangles 400 --sink 0.08
    ... namaqualand_boulder_04 -> rock_granite_a --triangles 500 --sink 0.08
    ... namaqualand_boulder_06 -> rock_granite_b --triangles 500 --sink 0.08
    ... stone_01 -> rock_red --triangles 400 --sink 0.08
    ... rock_moss_set_01 --mesh 0/3/4 -> rock_moss_a/b/c --texture rock_moss_set_01 --triangles 400 --sink 0.12
    ... rock_moss_set_02 --mesh 2/5 -> rock_moss_d/e --texture rock_moss_set_02 --triangles 400 --sink 0.12
    zig build test
    tests/run_all.sh -q

## Left

Matt's look in game. If they read too dark, skip the tint for shapes 5 and up or lighten the color maps.
