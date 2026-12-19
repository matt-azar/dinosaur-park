# Editable park art

These are the game's glTF 2.0 models and textures. The same model pack feeds the Godot 0.5.0 frontend (`tools/godot.sh --models PACK`), the standalone SDL3 viewer (`./play --models PACK`) and the browser build. Open a GLB with its neighboring textures in place. Coordinates use meters, Y up and +Z forward. Keep the local origin, mesh orientation, triangle order where a rig depends on it, UV sets and vertex color channels. Store textures as external PNGs. The build follows relative references into `shared/` and places each required image under the name the viewer expects.

## Main model pack

From the project root, run `tools/models.sh NEW_PACK.dp` with a fresh destination. Set `PARK_EXE` to a host `park` executable to skip compiling the writer. Set `PARK_CREDITS` to the release notice file when assembling a distribution. The pack always exposes that file at `assets/licenses/credits.txt`. `tools/models.sh --check` builds twice, checks all embedded collections against their sources, and exercises the viewer's asset readers without a graphics device.

- The [catalog](../../data/game.json) selects original rigged dinosaur GLBs from [assets/models](../models/). Their clips, skin weights, color, normal and material maps remain together.
- Every building ID selects its GLB from `buildings/`. The catalog gives the lot size. `models.json` lists additional themed venues. The build checks roof heights against the mesh vertices. The same height supplies the viewer’s building index and the simulation’s [generated lookup](../../data/roof_heights.zig).
- `models.json` lists the people and environment assets, including terrain props, livestock, fences, gates and vehicles. Keep separate bus doors, rotors and wheels in their authored order. Preserve the people's second UV set, vertex alpha and material extras. Twelve original clothing masks come from [assets/people](../people/). The three ranger variants share a skin mask.
- The right pane in [the bus shelter](buildings/bus_stop.glb) uses colored glass shapes and dark seams in the original frame. The sunset and sauropod are original geometry by Codex, December 18, 2026. Keep the left wall clear for the live route map.
- The map files in `shared/` serve more than one collection. The two furniture atlas sizes are intentional. Keep the 512-pixel building version beside the buildings and the 1024-pixel version with the shared maps.

## Embedded art

- `rooms/` contains the meshes of the interiors and their individual pieces of furniture. The build list in `embedded.json` includes the two alternate dining rooms. The viewer combines each room and its furniture with [the matching layout](../../data/rooms.zig), which supplies placements, lights, work posts, seating and interaction geometry.
- `camp/` contains the held kit, snare and gate. The reserve outpost uses the same supply crate as the interiors with its outdoor material finish.
- `wildlife/` contains the airborne Quetzalcoatlus and the vulture. Keep the wing weights in the second UV set. The collision build reads the Quetzalcoatlus directly alongside [the original rigged dinosaur GLBs](../models/).

After editing buildings or embedded art, run these from the project root before compiling the game. A building edit also needs a new main pack.

```sh
python3 data/models.py rebuild
python3 data/models.py rebuild --check
```

For a single changed dinosaur or wing mesh, `python3 data/targets.py` also rebuilds just the collision data. Compile the game after regenerating the embedded files.

## HUD and office

Run these from the project root after editing the interface, then rebuild the viewer.

```sh
uv run --script tools/standalone/art/hud.py
uv run --script tools/standalone/art/hud.py --check
```

Use Python 3.11 or newer and `rsvg-convert` from librsvg on PATH. On Debian and Ubuntu the command is in `librsvg2-bin`. The script pins Pillow 13.0.0. With that wheel and its RAQM text support already installed you can use `python3 tools/standalone/art/hud.py` instead. For an offline machine, install the wheel in a virtual environment before the build. The shipped viewer needs none of these tools.

- [atlas.json](icons/atlas.json) orders the [build images](../icons/build/), [portraits](../portraits/) and [button SVGs](icons/). Edit a button on its 20-unit grid and keep the white foreground for tinting. When adding a button, include its filename stem in the list. Append new buttons to keep existing positions stable.
- The HUD uses [Source Sans 3 and Fraunces](../fonts/) with the weights and optical settings in [hud.py](../../tools/standalone/art/hud.py). Keep both OFL files with the font sources. The renderer reads the baked glyph metrics, kerning pairs and premultiplied texture.
- Edit [shortcut icons](../../src/viewer/office_icons.svg), [cards](../../src/viewer/office_cards.svg) and [ranks](../../src/viewer/office_ranks.svg) in their original sheets. The office texture leaves an eight-pixel gap between sheets.

Use `--output DIR` to select another destination and `--only atlas` or `--only office` for a single group. With `--check` the script compares fresh bytes in memory against the selected directory and exits with an error for missing or stale files. Keep the rasterizer versions consistent in release builds. Differences in antialiasing and compression can affect exact comparisons. The [art handoff](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-art.md) records the tool versions used here.

## Provenance

These conversions use Dinosaur Park's own existing art and preserve the project's credits. The building shells, themed venues, fence parts, vehicle assemblies, uniformed staff and visitors use the project's authored scene and crowd geometry. The interiors came from the authored room meshes and fixture assemblies. The camp props, furniture and wildlife came from the installed environment art. The signs came from the project's painted atlases. The GLBs retain the original geometry, masks and materials. The PNGs retain the color data the shipping project supplied to the renderer, including its filtering and resizing.

Keep [dinosaur model credits and license links](../models/CREDITS.md), [people credits](../people/CREDITS.md) and [the game notices](../licenses/credits.txt) with distributions. The seven attributed dinosaur illustrations and their adaptations retain the individual licenses listed in the model credits.
