# Generated 3D trees

Status: open

Matt (2026-12-20, thread "Find better open-source tree models"): not happy with the ordinary trees, mainly the "main darker" ones. Not their color but "the shape and texture". He likes the shape and texture of the small, lighter trees (magnolia, cycads, willow) but wants variety, and "just trees that look good", no particular style or species. He said "Yes, start generating trees" to my recommendation of a tree generator with our own painted textures, and approved octahedral impostors for far trees (coordinator, same morning).

## Why the old trees look flat

Each ordinary tree is a fal mesh sliced by `tools/environment/foliage.py` into 12 bent sheets (3 directions x 4 layers) on a 4 x 3 atlas of 128 px tiles (160 px before packing). Near trees (`src/presentation/near_trees.zig`, High and Ultra within 20 to 29 m) add a code trunk and sprays sampled from that atlas. Low texel density gives jagged cut-outs, and fal smooths foliage into big lobes and discs, so the crowns read as stacked flat sheets.

## Done

- `tools/trees/` (this commit): ez-tree driven headless through Playwright, painted leaf cards and bark from fal (`textures/`), seed search, GLB writer. `tools/trees/run.sh` rebuilds everything. Nothing in the game uses it yet: no installed asset changed.
- Trial in the Godot frontend, local only: the generated fig over `broadleaf_a` and podocarp over `conifer_a`. A single-material MASK GLB with more than 588 vertices fails `trees.prepare` (`distant_trees.zig:11`), so the full mesh is drawn at every distance up to the billboards (`treeLodDist`, 130 to 400 m). Pictures: project files `agent-shots/2026-12-20-tree-models/` (`in-game-*-before-after.png`).

## Measured (cloud llvmpipe, showcase, 960 x 540, `tests/fixtures/parity.json` cameras)

| View | Zig triangles before | after (fig + podocarp swapped) |
|---|---|---|
| avenue (Medium) | 501k | 1,530k |
| lagoon (Medium) | 324k | 1,170k |
| woodland (High) | 516k | 1,195k |
| canopy, 120 m (Medium) | 434k | 1,130k |

Generated trees: fig 7,830 triangles (bark 3,630, leaves 4,200), podocarp 7,356, small-leaf 9,236. Old trees: about 400 (sheets) plus about 6k for the near bake at High.

## Choices made (mine, not confirmed by Matt)

- Leaf cards: one painted spray per species (broad fig leaves, small rounded leaves, conifer scale needles, tree fern), graded to the Living Paleoart palette and matched in mean color to the installed atlases. Ochre tips kept.
- Leaf normals point out of the crown (`trees.js` `build`), y biased up, so a cluster shades as part of one mass.
- The generated tree is stretched to the old species' bounds by `places.place`, so each spec was seed-searched for a centered crown near the old aspect.
- The tree fern did not work with ez-tree (fronds need a radial crown). Cycads stay.

## Workarounds

- In a cloud thread `tools/setup.sh` stopped at `zig build test-core`: the cache on `/mnt/project-files` cannot execute the build's configure script (AccessDenied). Zig was installed by then. Godot came from `/mnt/project-files/tool-cache/Godot_v4.7-stable_linux.x86_64.zip`, linked as `~/.local/bin/godot`.
- A `COLOR_0` attribute in the tree GLB sends it down another drawing path (flat untextured teal crowns). Leave vertex color out or find out why first.

## Tests

```sh
tools/trees/run.sh
cp /tmp/trees/out/{conifer_a,broadleaf_a}.{glb,png} assets/standalone/environment/   # trial only, restore with git checkout
tools/godot.sh --xvfb --mute --showcase --size 960x540 --fixed-size --shots DIR --views VIEWS.json
```

`VIEWS.json` entries: `name`, `quality` (0 to 3), `camera` (from `tests/fixtures/parity.json` showcase), `fov`, `light_time` 0.3, `freeze` true, `frames` 6.

## Left

1. **Crown shading.** On foot the generated crowns are clearly better. From the strategy camera they look gray and busy: leaves shadow each other and the inside is lit only by the blue sky term. Brighter or upward normals made them lighter but grayer. Needs shader work for `kind == 3` leaves (warm shade instead of sky blue inside the crown, softer self-shadow, perhaps crown-depth occlusion). `godot/shaders/zig_model*.gd*` and `zig_tree_far.gdshader` are claimed by item-182 (one-pass sun shadow): coordinate first.
2. **Detail levels.** Give the generated trees a near mesh (about 5 to 8k triangles, High and Ultra), a mid mesh (fewer, larger cards, about 1k) and octahedral impostors for far (Matt approved, Godot addons are MIT). Touch `models.zig` load and `Fixed.group`, bypass `near_trees.zig` and `distant_trees.zig` for mesh trees, and replace the `forest_views.png` bake (`tools/landscape/forest.py` reads the foliage.py json) and `policy.zig tree_keys` as needed.
3. **Species.** Replace the darker trees Matt dislikes (stone pine, laurel fig, Norfolk Island pine) and keep cycads, cypress, willow and magnolia, or regenerate those too in the same hand, for variety. Then measure on `dellpc` (High, 60 fps) and `mjapc` (Low, 30 fps).
