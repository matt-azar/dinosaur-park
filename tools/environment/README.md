# Park environment models

The fleet, landmarks, feeders, furniture and fence kit use individual Nano Banana 2.1 references. Hunyuan 3D 3.1 Pro generated the meshes for 33 assets. The high-containment post uses a measured radial profile, steel braces and the generated reference as its texture. Godot loads the finished meshes and textures in `assets/environment`. A fresh checkout needs the usual `godot --headless --import`.

The original coordinate system is converted to +Z forward. Dimensions in `prepare.py` are in meters. Modular pieces use a unit bounding box so the caller can fit them to a building or a sloping fence edge. The mesh reducer includes UV coordinates in its error metric to preserve texture seams. Furniture and fence pieces share one texture atlas.

The vehicle cabins and observation decks combine trimmed exteriors with shared runtime geometry in `RideModels`. The fitting step clips both mesh resolutions at the same sills and rooflines. The dome has a separate transparent glazing surface. The balloon envelope is aligned to the burner collar. Run `godot --headless tools/environment/check_interiors.tscn` after importing to check the actual sightlines and the moving passenger camera.

All eleven trees use intersecting cutout layers bent to the sampled depth of the original textured mesh. The park merges ordinary trees by chunk and draws giants in MultiMeshes. Both drop to a simpler mesh before switching to one camera-facing quad per tree. All eleven installed tree meshes (eight ordinary trees and three giants) supply the distant tree atlas. Each has eight azimuths and three elevations with color, coverage and object-space normals.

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

## Reserve truck

Codex, 2026-12-15. After packing the original old truck, run the fitting
scene below. It reads the wheel centers from `WheelSet.FIT` and adds concentric
steel rims and four framed panes to the close mesh. Keep the 1,024 px albedo
with the shell. The fittings sample a pale spot in it at (1019, 114).

To rebuild from the last untrimmed shell in git, run from the project root
after import. To use a fresh pack of the same model instead, copy its
`old_truck.res` to `.godot/truck34.res` in place of the first command.

```sh
git show 8b4c0d4:assets/environment/old_truck.res > .godot/truck34.res
godot --headless --path . tools/environment/old_truck.tscn -- res://.godot/truck34.res
./play --reserve --stock --ruins=garage,drive
```

## Path furnishings

Codex, 2026-12-15. The lamp, bin and bollard use profiles and painted strips in
`bollard.py`. The lamp and bin still occupy their furniture atlas slots. To
rebuild just these three, use libjpeg-turbo's `jpegtran -drop` (called by
the script) to replace whole blocks without recompressing the other props.

```sh
stage=$(mktemp -d)
uv run --with pillow python tools/environment/bollard.py "$stage"
godot --headless --import
godot --headless --script tools/environment/pack.gd -- "$stage"/{lamp,bin,bollard}.json
./play --demo --bakeicons --only=bollard
```

The full rebuild above also uses these profiles for lamp and bin. The
bollard has its own texture and only needs the separate command.

## Entrance buildings, resort and landscape

The buildings and landscape source archive contains seven building GLBs and their reference images under `models/`. The game generates grass tufts, wildflowers and stones in `Tex.foliage()` and `Clutter`.

Run the following from the project root after extracting the buildings and landscape sources. The tree bake reads the eleven tree assets already in the repository (`tools/landscape/export_trees.gd`).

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

## One command (2026-12-12)

`tools/environment/model.py` runs the whole route below for one or more names: the reference, the mesh, the fitter for the model's kind (`prepare.py` for buildings, decorations and trees, `livestock.py`, `vulture.py`, `rifle.py`, `camp_props.py`, `office_props.py`, `tools/rigging/fit.py` for dinosaurs), `clean.py` for buildings that should have it, the import, `pack.gd`, the distant tree atlas for trees, and the sources copied to the project files (`art-sources/`, `art-refs/`, office furniture under `office/`; an existing different file is kept unless `--replace`). The kind comes from `generate.py`'s sets. Each step is skipped when its output is there, so running the same command again carries on; by default it stops after the reference so it can be looked at before the mesh is paid for (`--yes` goes straight through). Before the first run, put the subject in `prompts.json` and the size in the fitter's table (`SPECS` in `prepare.py`); it says what is missing. `--only`, `--redo`, `--turns`, `--flip`, `--no-clean`, `--dry-run`: see its header. It needs `tools/setup.sh --meshopt` once. The stage is `/mnt/project-files/fal-stage/` in a cloud thread. People and the dinosaurs' rigging have more steps; it stops after the fit and prints them.

Fence gate leaves (2026-12-13, `gate_slide` and `gate_slide_high`, `GATES` in `generate.py`, which asks for the leaf alone, front on, with no posts, fence or rail): they go through `office_props.py` like furniture (1.9 m wide, about 1,200 and 1,500 triangles) and `Gates` stretches each to a fence section's width and the fence's height. The high one needs the 9:16 reference to come out tall. Sources under `office/` in the project files.

```sh
tools/setup.sh --meshopt
python3 tools/environment/model.py kiosk            # the reference: look at it
python3 tools/environment/model.py kiosk            # mesh, fit, clean, import, pack, save
```

### Fitting a single dinosaur

Codex, 2026-12-15. With `ankylosaurus.glb` in the stage, run
`uv run python tools/environment/model.py --stage "$stage" --only fit ankylosaurus`.
The wrapper resumes from `rig-sources/Ankylosaurus.glb` and prints the bind
command for `ankylosaur` alone. Use `--only fit --redo fit` after replacing
the source or if the fitted file fails validation. Check the landmarks
before binding. See [the four names and keys](../../docs/models.md#fit-and-bind-one-dinosaur).

### Recovering from failed generation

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

## Art direction and the 2026-12-08 buildings

Matt chose [Living Paleoart](../../docs/art-direction.md) on 2026-12-14. Every reference in `generate.py` uses `LOOK` for painted naturalism, with true proportions and the broad brushwork of a natural-history museum mural. Each kind keeps its own view, pose, background and materials. Check the silhouette and the brushwork before ordering the mesh. Look for two to four values per material under even, shadowless light. Reject baked sunlight, shine and shadows. The engine lights the texture through the day.

For the 2026-12-14 batch, Codex used the existing menu PNG as the input to `fal-ai/nano-banana-2/edit` with the building brief and a request to keep the design and remove shadows. The Bus Stop, Cleaning Hut, Fossil Museum, Food Stand, Souvenir Shop, Flower Garden and Billboard use text references instead. Leave the plaza out of the Welcome Center reference (`entrance.png`). The game builds it. New meshes in `prepare.py`’s Living Paleoart `DETAIL` rows use `rebake.py` to meet their triangle budgets despite the many seams in the source. They skip cleaning.

The Tidewater and Orchard variants, balloon kiosk, Fountain Garden and both Grand Garden parts also use text references. Check the variants with `--demo --buildings` because the two menu pictures show Brassclaw. Keep the Tidewater serving window clear for the worker behind the cut in `cutaways.py`. For the 2026-12-14 fountains, `TALLER` matches the tops to the spray in `Effects`. The Fountain Garden bowl reaches 1.02 m. The Grand Garden finial reaches 2.90 m after the game's 0.85 scale. Measure both again after replacing a mesh.

`STYLE` places buildings and vehicles in a working 1990s tropical expedition outpost. Paint cream plaster in patches, stained timber along the grain and sage corrugated metal along the ribs. Use limestone footings, deep teal enamel, sea blue Tidewater trim and small brass fittings. Keep vehicles cream and sage. A building should read by its shape without signposts or floating lettering. Reserve rust and overgrowth for abandoned sites and the old truck, which stayed under cover without plants.

Matt asked for clean buildings in daily use on 2026-12-09. The first seventeen references invited weathering. `clean.py` removed stains from their textures but cannot repair torn geometry or remove modeled vines. Run it once after fitting eligible buildings and before import. Check the exceptions below for plants, rebaked models and paintings.

`generate.py` makes a reference picture and then a mesh with fal (subjects in `prompts.json`). Seventeen models were made this way: the paramedics' buggy, the Welcome Center, First Aid Clinic, Fossil Museum, the Tidewater and Orchard restaurants and food stands, R&D Workshop, Cleaning Hut, Bus Depot, Bus Stop, Maintenance Workshop (`maintenance_shop`: `maintenance` is the truck), Landscaping Shed, Guest Services Office, Dome Entrance and the balloon ticket kiosk. Their references are in the project files under `art-refs/` and the dense GLBs under `art-sources/`. The Security Post (`security_post`, 2026-12-10) was made the same way and is there too. So was the Employee Lodge (`staff_lodge`, 2026-12-10), which goes through `rebake.py` (it is in `prepare.py`'s `DETAIL`: the usual route smeared its plain back wall). The security cart (`security_cart`, 2026-12-10) was made the same way and is fitted like the paramedics' buggy.

In `prepare.py` these have height 0 in `SPECS`: the source keeps its proportions (at most 15% stretch toward the footprint; fitting all three sizes warped the first museum), the bake is deepened (it comes out pale), and the mesh is marked `batch` so `pack.gd` keeps its distant indices. All seventeen came out facing +Z; `--turns=N` turns one that does not. `cutaways.py` opens the Tidewater stand's serving hatch. The workshop and Ranger Station garages (`maintenance_garage`, `ranger_garage`, 2026-12-13) came out with their front at -Z and are turned in `TURNS`; they are stretched upward in `TALLER` (1.32, 1.4) so the trucks and jeeps clear the doors, and `cutaways.py` cuts their door openings (`DOORS`: boxes in the fitted model's space, every triangle clipped against them) since fal drew the doors on a closed box. The room behind is code-built (`Building._garage_inside`).

The Resort Hotel was made again on 2026-12-09 at the most detail (Matt): a 4K reference (`DETAIL` in `generate.py`, $0.16) and the default mesh. Asking fal for 1,500,000 faces (+$0.15) made it worse: the picture came back as thousands of scraps and without the pool's water. `prepare.py` gives the models in its own `DETAIL` (close-up triangles, picture size: the resort has 30,000 and 2048 px; the distant index buffer still meets the budget in `SPECS`) to `rebake.py`: it welds the source, simplifies its shape alone, lays the result out again in flat charts and paints a new picture from the dense source, because simplifying with the source's own scrappy layout smears the walls. No library is needed. It prints how full the picture is (the resort: faces 24%, about 27 texels a meter). The pool on the hotel's terrace is added in `Building._resort_pool`; do not run `clean.py` on the resort (it would take the plants for growth).

```sh
stage=/absolute/path/to/stage
python tools/environment/generate.py "$stage" ref NAME
python tools/environment/generate.py "$stage" mesh NAME
python tools/environment/prepare.py "$stage" NAME
godot --headless --import
godot --headless --script tools/environment/pack.gd -- "$stage/NAME.json"
```

## Livestock

The goat and the pig (Matt, 2026-12-09) are generated like the buildings but with their own wording (`ANIMAL` in `generate.py`: one animal standing square, legs straight and apart, no ground) and fitted by `livestock.py`, not `prepare.py`: 700 triangles, a new 512 px picture (`rebake.py`, then one smooth normal per place), and UV2 weights for `shaders/livestock.gdshader` (how far down a leg, which diagonal pair, how much head and neck). `SPECS` there holds each animal's length, belly line, shoulder and where the neck starts; `pack.gd` writes the UV2 and the pivots into the mesh. Both came out facing +Z. The pig was made again on 2026-12-10 as a feral island pig (Matt: "more like wild pigs you might find on a tropical island": dark bristly coat, crest, long snout, small tusks, longer legs); that source faces +X, so it is fitted with one quarter turn (`livestock.py STAGE pig 1`), and its dark hide is lifted a little (`GAMMA`). References and dense GLBs are in the project files (`art-refs/`, `art-sources/`; the first, farm pig is kept there as `pig_farm`). Check with `--demo --goats=poses --speed=0`. The vulture (Matt, 2026-12-09) has its own wording too (`BIRD`: gliding, wings out flat) and is fitted by `vulture.py STAGE` (add `flip` if it comes out tail first), then imported and packed the same way; check with `--demo --goats=vultures --speed=0`.

```sh
python tools/environment/generate.py "$stage" ref goat pig
python tools/environment/generate.py "$stage" mesh goat pig
python tools/environment/livestock.py "$stage" goat
python tools/environment/livestock.py "$stage" pig 1
godot --headless --import
godot --headless --script tools/environment/pack.gd -- "$stage/goat.json" "$stage/pig.json"
```

## Ordinary trees (Codex, 2026-12-14)

The ordinary trees use the giants’ textured GLB route. Give the wider trees square references and the Italian cypress a 9:16 reference. The cypress and weeping willow fill the last two of the eight texture layers supported by TreeKernel. Inspect each reference before ordering its mesh. For a rebake, keep each dense `NAME.glb` and its `refs/NAME.jpg` together in the stage and start at the fit step. The baker samples both sides of the crown and restores local brushwork from the reference, with the broad lighting gradients removed. Keep the stage separate from the exported views so the two sets of JSON files stay intact.

```sh
stage=/absolute/path/to/stage
set -- conifer_a conifer_c conifer_b cycad_a cycad_b broadleaf_a broadleaf_c broadleaf_b
python3 tools/environment/model.py --stage "$stage" --only ref "$@"
# Inspect "$stage"/refs/*.jpg before continuing.
python3 tools/environment/model.py --stage "$stage" --only mesh "$@"
python3 tools/environment/model.py --stage "$stage" --only fit --redo fit "$@"
godot --headless --path . --import
for name in "$@"; do
    godot --headless --script tools/environment/pack.gd -- "$stage/$name.json" || exit 1
done
python3 tools/environment/model.py --stage "$stage" --only atlas conifer_a
```

The last command exports all eleven installed trees and bakes the shared forest atlases once. Keep the original crown bounds in `foliage.py` so chunk culling and the distant quads agree with earlier parks. Check with `tools/test/run_all.sh -j 4 -k treetest`.

## Giant trees and decorations (2026-12-10)

Three giant trees (`giant_a`, an araucaria, `giant_b`, a redwood, and `giant_c`, a giant sequoia added 2026-12-15) have their own wording in `generate.py` (`TREE`: seen from the side, the whole height, a 9:16 picture). `prepare.py` sends each member of `generate.TREES` to `foliage.py`, which gives a tree over 12 m a 320 px tile a layer and trunk normals that face sideways (an upward normal lit the bare trunk sky blue). After packing, bake the distant atlas again: keep the eleven trees in `ParkVisuals.TREE_KEYS` order in both `export_trees.gd` and `forest.py` (the giants go A, C, B). Bake the shared sequoia picture with `./play --demo --bakeicons --only=tree_giant`.

Seven decorations (`garden`, `flower_garden`, `topiary`, `statue`, `gazebo`, `fossil_display`, `egg_sculpture`) use the buildings' `STYLE`. They are in `prepare.py`'s `DETAIL`, so `rebake.py` lays them out again: petals, leaves and twigs are thousands of small parts and the usual route left the statue at 31,000 triangles. Do not run `clean.py` on them (it takes plants for growth). The first topiary came with two roofed wall pieces the style wording invited, and its subject now says "only plants, mulch and the stone curb, no walls, no roofs".

The play areas (`dig_pit`, `playground`, 2026-12-10) were made the same way with the buildings' `STYLE` and are in `DETAIL` too. Both came out facing +Z.

The Fountain Garden (`garden`) was made again on 2026-12-10 (Matt): the first had an L-shaped roofed pergola along two sides that the style wording invited, and its subject now ends like the topiary's ("no walls, no roofs, no pergola"). The first is kept in the project files as `garden_roofed`. `Effects.FOUNTAIN` is the top of its bowl: measure it again if the model changes.

The Helipad and the Picnic Area (`helipad`, `picnic_area`, Matt, 2026-12-10) were the last code-built open-air buildings and were made the same way, in `DETAIL` too. Both came out facing +Z. The helipad's painted ring and H did not survive either route to game size (a flat top's picture is cut into scraps), so `Building._m_helipad` lays a concrete surface with the markings over the model's own top.

The Grand Garden's parts are `grand_fountain` and `garden_bed` (twelve beds in one building, so the bed is kept to 900 triangles and a 512 px picture). In `foliage.py` the araucaria and redwood use `LEAF_LIFT`. The sequoia uses the painted trees’ moss colors and reference brushwork. Rebuild the distant atlas after changing either treatment.

```sh
python tools/environment/generate.py "$stage" ref giant_a giant_b giant_c
# Inspect the three references before ordering the meshes.
python tools/environment/generate.py "$stage" mesh giant_a giant_b giant_c
for name in giant_a giant_b giant_c; do python tools/environment/prepare.py "$stage" "$name" || exit 1; done
godot --headless --import
godot --headless --script tools/environment/pack.gd -- "$stage/giant_a.json" "$stage/giant_b.json" "$stage/giant_c.json"
godot --headless --script tools/landscape/export_trees.gd -- "$treestage"
python tools/landscape/forest.py "$treestage"
godot --headless --import
```

## The rifle (2026-12-11)

The nature reserve's rifle is a prop: `generate.py` has a `PROP` style (a side view, muzzle to the right, 16:9) and `PROPS`. `python tools/environment/rifle.py SOURCE.glb` reduces it through `rebake.py` to about 1,200 triangles on a 512 px picture, lays the barrel along +Z with the butt at the origin on the bore line and writes `assets/environment/rifle.jpg`; `pack.gd` makes `rifle.res`. Sources are in the project files (`art-sources/rifle.glb`, `art-refs/rifle.jpg`).

The billboard (`billboard`, 2026-12-11, about $0.46) uses the buildings' `STYLE` with a painted lagoon scene on its board. It did not go through `clean.py`, which would take the painting for stains.
