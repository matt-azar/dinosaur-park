# Generated 3D trees

Status: open

Matt (2026-12-20, thread "Find better open-source tree models"): not happy with the ordinary trees, mainly the "main darker" ones. Not their color but "the shape and texture". He likes the shape and texture of the small, lighter trees (magnolia, cycads, willow) but wants variety, and "just trees that look good", no particular style or species. He said "Yes, start generating trees" to my recommendation of a tree generator with our own painted textures, and approved octahedral impostors for far trees (coordinator, same morning). Second thread "Finish the generated trees" (same day): keep cycads, cypress, willow and magnolia, replace the stone pine, laurel fig and Norfolk Island pine.

## How the trees are made now

- `tools/trees/run.sh --install` builds three generated species with ez-tree (MIT, run headless in Playwright) and our own painted leaf cards and bark (`tools/trees/textures/`), and writes them over the old fal trees in `assets/standalone/environment/`: `broadleaf_a` (fig, was the laurel fig), `conifer_a` (podocarp, was the stone pine), `conifer_b` (araucaria, a whorled spire, was the Norfolk Island pine). Then `tools/landscape/forest.py` rebakes the far trees.
- Each species has three levels (`tools/trees/glb.py`): `<key>.glb` full (6.4 to 7.8k triangles), `<key>_mid.glb` (1.3 to 1.6k: a quarter of the leaf cards grown 1.62 times, bark simplified with meshoptimizer) and `<key>_low.glb` (0.36 to 0.53k: one card in eleven grown 2.5 times, bark to a few dozen triangles). The leaf cards are dropped as whole leaves so the levels keep the same silhouette.
- `src/presentation/models.zig`: an `environment/` model without the old foliage bake (`trees.prepare` returns null for these meshes) loads `_mid` and `_low` when the pack has them (`Library.treeLevel`). `Fixed.group` picks low by the old trees' `Foliage.distant` coverage, mid by the new `Foliage.middle` (`rendering/bounds.zig`: a 10 m tree goes mid at about 25, 35, 50 and 70 m on Low to Ultra). `src/godot.zig` `syncGroupMeta` gives both levels the tree's meta, so past `policy.treeLodDist` they become impostors like any tree.
- UV2 of a generated tree is (sky, 1): `sky` is how much open sky a vertex sees through the crown's leaves, baked by ray marching a voxel grid of leaf cover (`glb.py` `sky_light`). `godot/shaders/tree_crown.gdshaderinc` (`crown_light`, one call from `zig_model.gdshaderinc` `shade()`) uses it to light the inside of a crown with warm leaf-filtered light instead of blue sky, shades leaves by their place in the crown (normal mostly up), and raises leaf alpha with the mip level so distant crowns keep their cover (alpha-tested cards otherwise lose their leaves to the cutoff).
- Far trees are octahedral impostors: `forest.py` renders every tree in `policy.tree_keys` order (all eleven, old and new, from their GLBs) from 6 x 6 directions over the upper hemisphere into a 2304 x 1728 atlas (96 px views, 4 trees a row) with object-space normals. `godot/shaders/zig_tree_far.gdshader` casts each fragment's view ray onto the planes of the four nearest views and blends them, so far trees turn and tilt smoothly from the ground to overhead. Same data texture, uniforms and host code as the old 8 x 3 billboards; `host.gd` is unchanged.

## Done

- 865025cb (first thread): ez-tree through Playwright, painted cards and bark from fal (about $0.40), GLB writer, trial only.
- This thread (commit with this handoff): the three species installed, mid and low levels, crown light, octahedral impostors, the araucaria spec.
- Two bugs found on the way, both in the trial's assets: the keyed cards kept magenta-tinged color in and around their gaps, which mipmaps averaged into the leaves (lavender-gray crowns from above, what the first thread called "gray"); `glb.py` `padded` now gives gap texels the local leaf color. ez-tree left zero normals on some twig tips; the loader rejects them (`InvalidVertex`, the tree became a gray stand-in cone), so `glb.py` replaces them.

## Measured (cloud llvmpipe, showcase, 960 x 540, `/tmp/tv` views below)

Zig triangles a shot, before (dev d2b7ff76 trees) / after:

| View | before | trial (full mesh only) | after |
|---|---|---|---|
| avenue (Medium, on foot) | 501k | 1,530k | 642k |
| woodland (High, on foot) | 516k | 1,195k | 696k |
| strategy (Medium, 45 m) | 262k | | 350k |
| canopy (Medium, 120 m) | 435k | 1,130k | 485k |
| lagoon (Medium, 54 m) | 318k | 1,170k | 474k |

Godot primitives with shadows: avenue 874k to 1,213k, woodland 1,004k to 1,636k, lagoon 528k to 1,135k. The shadow pass draws the same level as the view; a lighter shadow caster (the mid level) is the next saving if the laptops need it. Draw calls are unchanged (about +3 a view).

Frame time not measured: llvmpipe says nothing about a GPU. Needs `dellpc` (High, 60 fps) and `mjapc` (Low, 30 fps).

## Choices made (mine, not confirmed by Matt)

- Which old trees to replace and the three new species (fig, podocarp, araucaria). The araucaria keeps a conifer in the conifer slot so mountainsides still read as conifer stands.
- Level distances (`Foliage.middle` limits 0.46, 0.33, 0.23, 0.165) and leaf keep shares (1 in 4, 1 in 11).
- Crown light constants in `tree_crown.gdshaderinc` (`CROWN_MIN` 0.42, the warm through-leaf color) and the alpha raise (+30 % a mip level, the same in the impostor shader).
- Impostor grid 6 x 6 of 96 px. The old 8 x 3 atlas was 1024 x 4224 (17 MB), the new one 2304 x 1728 (16 MB).
- Bark of the generated trees warmed and darkened (`glb.py`) so branches read as wood from above.

## Workarounds

- In a cloud thread `tools/setup.sh` stops at `zig build test-core`: the cache on `/mnt/project-files` cannot hold the build's results. Zig is installed by then. Godot came from `/mnt/project-files/tool-cache/Godot_v4.7-stable_linux.x86_64.zip`, linked as `~/.local/bin/godot`; meshoptimizer from `tool-cache/libmeshoptimizer-a225a57.so` copied to `~/.local/lib/libmeshoptimizer.so` with `~/.config/dinopark/env` exporting `MESHOPT_LIBRARY`.
- A `COLOR_0` attribute in the tree GLB sends it down another drawing path (flat untextured crowns). The generated GLBs carry TEXCOORD_1 instead.
- item-182 (sun shadow, d5150b6d) routes the end of `zig_tree_far.gdshader` fragment() through `sun_emission(...)`. Keep that call when editing the impostor shader; it changes nothing unless the game runs with `--own-shadow`. See `docs/handoffs/sun-shadow.md`.
- After the first `tools/godot.sh` run (ReleaseFast build and import, about 10 minutes) a shot run takes 20 to 40 s, so iterate on shaders with it.

## Tests

```sh
tools/trees/run.sh --install
uv run --with numpy --with pillow --with scipy python tools/landscape/forest.py
tools/godot.sh --xvfb --mute --showcase --size 960x540 --fixed-size --shots DIR --views VIEWS.json
zig build test
tests/run_all.sh -q
```

`VIEWS.json` entries: `name`, `quality` (0 to 3), `camera` [x, y, z, distance, yaw, pitch] (from `tests/fixtures/parity.json` showcase), `fov`, `light_time` 0.3, `freeze` true, `frames` 6. The views used: avenue [193, 4.34, 47, 13.95, -3.12, 0.109] fov 64 Medium, woodland [107, 2.68, 123, 10, -0.52, 0.22] High, strategy [107, 2.68, 123, 45, -0.52, 0.85] Medium, canopy [201, 12.46, 121, 119.34, -2.98, 0.845] Medium, lagoon [233, 2.57, 259, 53.79, 1.28, 0.635] Medium, horizon [150, 10, 150, 30, 0.8, 0.12] fov 60 Low and High, high orbit [150, 10, 150, 220, 0.8, 0.7] Medium.

Ran on this commit: `zig build test` exit 0, `tests/run_all.sh -q` ENGINE PASS, `tests/godot_host.sh --m3-only` M3 checks pass (tree_near and tree_far present, 1,590 far trees) but the gate reports FAIL only for the container's missing sound device (`ERR_CANT_OPEN` from ALSA), not for anything drawn.

## Left

1. Matt's verdict on the pictures in project files `agent-shots/2026-12-20-generated-trees/`.
2. Frame time on `dellpc` (High, Ultra) and `mjapc` (Low) with `./play --benchmark` before and after.
3. More species in the same hand if Matt wants more variety (the cycads, cypress, willow and magnolia stay as they are; the giants are untouched). A tree fern needs a radial crown that ez-tree does not make.
4. Independent graphics review (item-183 is flagged `graphics`).
