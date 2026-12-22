# Dinosaur models and rigging

Use the [editable art guide](../assets/standalone/README.md) for GLB sources, maps and the model pack. Check [model credits](../assets/models/CREDITS.md) before replacing any mesh. For people and wildlife see [character assets](../tools/people/README.md) and [environment art](../tools/environment/README.md). The [earlier rigging notes](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md) include the original pose sheets, livestock work and texture recipes.

## Fit and bind one dinosaur

Codex, 2026-12-15. The wrapper matches the source stem in `fit.SPECS` to
one runtime key in `rig.FILES` before starting work. Keep both tables as
literal dictionaries so the wrapper can read them without NumPy installed.

| Generation and fit name | Fitted file under `STAGE/rig-sources/` | Bind and rerig key |
|---|---|---|
| deinosuchus | Deinosuchus.glb | crocodilian |
| ankylosaurus | Ankylosaurus.glb | ankylosaur |
| thescelosaurus | Thescelosaurus.glb | thescelosaur |
| quetzalcoatlus | Quetzalcoatlus.glb | pterosaur |
| deinonychus | Deinonychus.glb | raptor |
| allosaurus | Allosaurus.glb | theropod |
| tyrannosaurus | T-rex.glb | tyrannosaur |
| triceratops | Triceratops.glb | ceratopsian |
| edmontosaurus | Edmontosaurus.glb | hadrosaur |
| stegosaurus | Stegosaurus.glb | stegosaur |
| brachiosaurus | Brachiosaurus.glb | sauropod |
| spinosaurus | Spinosaurus.glb | spinosaur |

From the project root with meshoptimizer configured and a dense
`ankylosaurus.glb` in the stage, run the first command. Check the landmarks
against the silhouette before running the printed bind command. The second
command below writes only the selected model and its three maps.

```sh
uv run python tools/environment/model.py --stage "$stage" --only fit ankylosaurus
uv run --with numpy --with scipy --with pillow python tools/rigging/rig.py "$stage/rig-sources" assets/models ankylosaur
tools/models.sh --check
```

Omitting the keys binds all twelve. A bad name anywhere in the list stops
the fitter or binder before any writes. Run the offline regression with
`uv run --offline --with numpy --with scipy --with pillow python tools/rigging/test_selection.py`.
It binds a single fitted fixture and rerigs copies of the installed
Ankylosaurus and Thescelosaurus. The comparison covers every walk and run
keyframe and every vertex weight by joint. See the review for
[Ankylosaurus tolerances](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/tooling-review.md#2-make-a-single-dinosaur-fit-lead-to-a-single-usable-rig)
and the [biped comparison](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/tooling-review.md#3-show-what-moves-on-the-skin-during-a-pose).

## Mouths

[`mouth.py`](../tools/rigging/mouth.py) gives every model a real jaw (item-218). `rig.py` calls it, so a bind or rerig already includes it. Distance-based weights blend the jaw bone into the snout and throat, so a roar used to bend the whole head. The step makes the skull and lower jaw rigid, puts the jaw joint at the hinge and lets only the mouth corner and throat stretch. A mesh with closed lips is cut along its lip line once and lined with a palate and floor (`asset.extras.mouth` marks it). `MOUTHS` holds each model's hinge and lip line in GLB meters.

```sh
uv run --with numpy --with scipy --with pillow python tools/rigging/mouth.py assets/models [names...]
```

A bite's gape counts from the closed mouth. `bill` in the profile is the front of the mouth from the hinge and places fish and drinking splashes. An `ajar` model must not gore: the angle comes off before `strikePose`.

To change a lip line or the lining's colors, first restore the uncut GLB and maps from Git. A mesh sculpted with its mouth open sets `ajar` in its `dino_rig.zig` profile, the angle that closes it at rest. Rebuild the pack, `data/models.py rebuild`, `data/export.py` and the detail levels afterward.

## Adding or replacing a generated model

Item-218. The steps that gave the Allosaurus and Deinonychus on the first try, for about $0.46 each on fal:

1. Add the name to `DINOS`, to `BIPEDS` for two legs and to `GAPING` in `tools/environment/generate.py`, with a description in `prompts.json`. An open mouth gives a real inside, which beats cutting closed lips. Ask for the head pointing straight forward and name the tooth rows, tongue and mouth color. Check the reference picture for a straight neck before paying for the mesh.
2. Add a `SPECS` row in `fit.py` with the length in meters. Keep the old length so the simulation body still fits.
3. Measure new `SPINES` and `FEET` in `rig.py`. Old landmarks never fit a new mesh.
4. Add a `MOUTHS` row in `mouth.py`. `hinge` is the back corner of the mouth and `line` follows the gap between the jaws. Set `closed` only for closed lips. `throat` fades the pull on the neck. Raise its second number if the throat bulges.
5. Set `ajar`, `bill` and the gape in `dino_rig.zig`.
6. Rebuild with `python3 -B data/models.py rebuild`, `python3 -B data/export.py` and `scenery_lods.py`. Update the menu picture and the credits. Write only the model's own cells of `src/viewer/atlas.rgba`, since a full `hud.py` run in the cloud changes unrelated pixels.

`RETIRED` in `data/models.py` keeps the roof heights of removed buildings. Without them saves that hold one do not load.

As a model loads, `Rig.fitSkin` gives the back and rump skin back from the thighs (item-215). Without it a crouch pinches the tail root, the sail and the plates. The GLB files do not contain this step.

## The Quetzalcoatlus

Item-176. One model walks and flies (Matt, 2026-12-20). The source mesh has its wings spread. [`wings.py`](../tools/rigging/wings.py) binds it to the dinosaur bones plus `wing1` and `wing2` on each side, folds it into the four-legged rest pose and adds a `fly` clip with a half spread and a full spread key. Span is 10 m.

- `rig.py` refuses `--rerig` for it. Bind again from the spread source in the project files, `art-sources/quetzalcoatlus-one/`.
- `Rig.fly` in `dino_rig.zig` opens the arms first and the fingers after, through the half key, so the tips never sweep the ground.
- It turns about a point 2.8 m ahead of the hips in flight (`flightWorld`).
- [`wild_wings.zig`](../src/presentation/wild_wings.zig) keeps bill, feet and wing tips off the ground on takeoff, landing and banks. Its tests use the real model. Run them after any change to the mesh or clip.

## Reviewing the rest binding

Codex, 2026-12-15. The fitter prints one row per foot in binder order.
R and L refer to the animal. A quadruped has hind then front pairs.
Each vertex in the bottom 4% of the height goes to the nearest authored
`FEET` point in normalized X,Z. This also works when both feet lie on
one side of the bounding box. The median and sample count describe
the low mesh, including toes. A raised foot may have no samples, which
prints a warning and leaves the fitted GLB usable. Treat the estimates
as a guide for checking the silhouette. The grouping depends on the
landmarks and cannot independently establish their correctness.

Run the inspector on a fitted or installed GLB. Use the runtime key
and a new PNG path for each picture. To check a single bone, add
`--joint` with a name from the legend.

```sh
out=$(mktemp -d) || exit 1
for key in thescelosaur ankylosaur; do
    uv run --offline --with numpy --with scipy --with pillow python tools/rigging/inspect_bind.py "$key" "assets/models/$key.glb" "$out/$key.png"
done
uv run --offline --with numpy --with scipy --with pillow python tools/rigging/inspect_bind.py thescelosaur assets/models/thescelosaur.glb "$out/foot.png" --joint foot_R
```

The picture shows a fresh bind of the supplied rest mesh. The inspector draws every
segment through the skin, even on the far side. Gold dots show low sample
medians projected onto the ground. Each vertex blends four bone colors
by weight. A single joint uses a blue to gold scale from zero to one.
Triangles show the mean of their three vertex colors and are sorted by
average depth, so small details can overlap. Each view fits independently.
Use a populated save for animation and foot contact.

## In-game checks

Build a fresh pack and use the current [showcase](../data/examples/showcase/README.md). Start with the [isolated profile](testing-flags.md). The footing report samples animated models against the terrain.

```bash
work=$(mktemp -d)
tools/run.sh showcase --save "$work/showcase.save"
tools/models.sh "$work/models.dp"
PARK_MODELS="$work/models.dp" tools/models.sh --footing "$work/showcase.save" > "$work/feet.csv"
timeout 20m flock "$HOME/.cache/dinopark-agents/gpu.lock" tools/godot.sh --save "$work/showcase.save" --models "$work/models.dp" --quality high
```

`tools/godot.sh` opens the Godot 0.5.0 frontend, the game players see. Use `./view` with the same save, `--models` and `--quality` flags to check the standalone SDL viewer as well.

Inspect walk, run, turning, idle and grazing poses. Watch near feet on a slope, crease lines at knees, skin movement at UV seams and silhouettes at the detail transition. Compare [fixed views](perf/standalone-visual.md) before and after. Follow the [animation review](handoffs/animation-overhaul.md) for open checks.

## Eyes, backs and frills

Item-223. A generated head often comes with a blank or smeared eye. [`eyes.py`](../tools/rigging/eyes.py) sets a dome with a painted iris, pupil and glint into the Tyrannosaurus, Triceratops and Brachiosaurus. `EYES` holds each place in GLB meters. `rig.py` calls it before the mouth step.

Binding by distance lets a stepping leg drag the spine, the plates and the frill along. `settle` in `rig.py` takes the back from the legs (`BACK_FREE`) and gives a bony frill to the skull (`SKULL`). Both are set per model, so the other rigs stay as they are.

`BELLY_FREE` does the same for the belly between the legs, so a Brachiosaurus rests on it when it lies down. Its numbers are the lowest belly height, then the distances from the foot where the body starts and finishes taking over, as shares of the model's size.

## The Brachiosaurus

Item-223, 2026-12-22. The painted wording gave a cartoon face, so `generate.py` asks for a photograph (`PHOTO`). A second request to `fal-ai/nano-banana-2/edit` corrected the proportions before the mesh was made:

> Keep this exact animal, its skin, colors, light, camera and plain background. Correct only its proportions to those of a real Brachiosaurus skeleton: make the head one third smaller, narrower and lower with a straight closed mouth line that does not curl up into a smile, and the eye much smaller and darker; make the neck one fifth longer and evenly tapering toward the small head; make all four legs clearly longer and straighter, like tall columns, so the belly is well clear of the ground and the front legs are the longest; the feet small and compact. The whole animal stays in frame from nose to tail tip with margin, all four legs clearly separate with background visible between them. Photorealistic wildlife photograph.

`SHAPES` in `fit.py` slims and raises the fitted mesh. In `rig.py`, `GAIN` tints the hide and `OWN_GAITS` gives this model its own walk and run clips.

## Four-legged steps

Each front foot lands a quarter of a stride after the hind foot on its own side, as in elephants and sauropod trackways. The leg `offset` in `dino_rig.zig` sets that order. `Step` sets how far a leg swings and how long its foot stays down, per model for walk and run, and must match the clips in `rig.py`. `Rig.standing` blends the two. Tools that look for planted feet call `standing` instead of copying the figure. Watch the walk from the side after changing either.

## Ankles and toes

An animal that walks on its toes has a hock halfway down what `rig.py` calls the shin. [`hock.py`](../tools/rigging/hock.py) adds a `hock_` bone there and shares the shin's skin out between the two. `rig.py` runs it on the models in `LEGGY`, and it also works on a finished GLB. The bone hangs from the shin beside the foot, so clips and foot placement do not change. After the foot is placed, `dino_hock.zig` bends the leg: the metatarsus tips ahead over the planted toes, folds in the swing and reaches out to land. `Step.droop` lets the toes of every lifted foot hang and raises the foot by as much, so the tips stay above the ground. The Quetzalcoatlus keeps its feet flat.

After adding a hock, run `python3 -B data/models.py rebuild`, because `data/targets.dpt` holds the skins.

## Body measurements

`data/export.py` reads the hip and head heights of each GLB into `data/rules.zig`. The wading depth, the point guests look at and the scale of the giant tyrannosaur follow them. The nine `body` numbers in `data/source.json` are by hand: where the trunk, nose and tail end from the hip, in GLB meters. A save records them for each animal. When a new mesh changes them, move the old list to `former`, and `hatch.refit` gives animals from older saves the new body.

## Livestock

`tools/environment/livestock.py STAGE goat` (or `pig`) reduces the dense source to 6,000 triangles, paints a 1,024 px picture and writes the GLB and PNG into `assets/standalone/environment/`. It prints the three numbers the shader needs, which go into `livestock` in `src/presentation/models.zig`. The belly between the legs and a hanging tail carry no leg swing. The dense sources are in the project files under `art-sources/`. Then rebuild the detail levels below: goats and pigs have 2,400, 900 and 320 triangle levels.

## Painted hides

`tools/rigging/hides.py` painted patterns on six of the first models. Only the Thescelosaurus still carries its bake. The other models now have their patterns in their own generated texture, so do not run the bake on them. The [earlier recipe](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md) repeats it.

## Dinosaur detail levels

Codex@cloud-36a3, December 18, 2026. The [index bake](../tools/standalone/art/scenery_lods.py) adds two lists per dinosaur to the existing scenery pack. Rebuild after a rig, mesh, material or texture reference change. Use the [pinned meshoptimizer setup](perf/standalone.md), NumPy and Zig 0.17.1.

```sh
python3 -B tools/standalone/art/scenery_lods.py
python3 -B tools/standalone/art/scenery_lods.py --check
```

The intermediate target is 8,000 triangles. Distant targets range from 3,600 to 6,500 based on animated outline checks. The simplifier compares influence per bone, UVs and normals and limits absolute error to 0.13% and 0.25% of the longest rest dimension. These two levels never merge vertices across a UV seam (item-218), since a triangle that spans two texture islands shows as a pale torn patch. The Ankylosaurus, Deinosuchus, Quetzalcoatlus, Deinonychus and Tyrannosaurus keep up to half again as many triangles as their targets for it. The two distance levels below them are too coarse for that and use a UV weight instead. Both lists reuse the full vertex stream, hide materials, pose palette and skinned shader. The model pack must match both SHA-256 digests. A changed or missing pair uses the existing runtime clustering path, including packs built with a different source triangle order.

In the SDL viewer and the browser build, [projected diameter](../src/presentation/rendering/bounds.zig) selects intermediate detail below 18% of screen height (16% on Ultra), with 8% relative hysteresis on approach. The existing distant threshold still follows quality and herd size. A close animal keeps the original surface. Each shadow uses the same level as its color pass. Keep the distant skin on the normal material pipeline even on Low.

Two distance levels follow (item-160, Claude, 2026-12-19): `far2/` at a third and `far3/` at an eighth of the distant target (1,200 to 2,166 and 450 to 812 triangles). Their targets bind before the 5% budget, so each records twice the error the simplifier reached, the same margin the near and far budgets keep. Only the Godot host loads and picks them: `policy.levelByError` takes the coarsest level whose projected error stays under the preset's `lod_pixels`, as 0.3.1's imported mesh levels did. The SDL viewer and the browser keep three levels. Measurements are in [Godot performance](perf/godot.md).

**Measured (item-145, December 18, 2026).** Over the 12 rigs at eight stride phases plus eating, drinking, sleeping and death, from six directions (864 outline comparisons against full geometry), the mean outline error fell from 1.830% with the old runtime coarse list to 1.261% for the distant level and 0.628% for the intermediate one. Distant p95 fell from 2.865% to 1.775%. The pterosaur, ceratopsian, raptor and stegosaur keep extra triangles after those checks. In a headless camera replay of the 150 m overview, mean dinosaur triangles fell from 1,049,606 to 270,552 on the park at High and from 5,175,250 to 2,263,308 on the reserve at High (Ultra: 1,651,108 → 339,718 and 6,179,220 → 2,693,489). The SDL viewer on software Vulkan drew 5,678,289 → 2,798,544 model triangles in the reserve overview on High with the same 2,262 visible instances and two more draws. The pack grew from 929,395 to 1,534,123 bytes. Hardware frame rates were not measured.

Check all forms in motion, especially thin wings, plates, legs, ground contact and transitions. Compare near and far framing, the High and Ultra reserve overview and Low shadows before retuning a budget.

## Adult sizes

An adult's size is the installed GLB's bounds in meters times the species `scale` in `data/source.json` times its own `build` (0.92 to 1.08, `hatch.zig`). A hatchling is 40% of that and grows to it. On 2026-12-20 Matt had every species set to the top of its published weight range, never smaller than before. The figures and the outliers left out are in [engine changes](engine-changes.md) under `dinosaur-sizes`. Change a size through `scale`, not the GLB, and keep `mass` in step with it.

## Waiting on Matt

- How wide each carnivore opens its mouth, the mouth colors, and that only the Deinosuchus got added teeth (item-218).
- The Quetzalcoatlus's 10 m wingspan and how quickly it opens and folds its wings (item-176).

## Left to do

- See the jaws, the lying poses and the flying Quetzalcoatlus on a real GPU (items 176, 215, 218).
- The Deinonychus body still allows for its old sideways neck: `head_half`, the fifth `body` number, is 3.85 where about 0.3 m would fit. Change it through `former` so older saves follow (item-218).
- Big animals' heads stop above the water when they drink (item-218). Check it on the newer models first.
- `tools/environment/model.py`, `generate.py` and `prompts.json` still name the retired `quetzalcoatlus_flight` mesh (item-176).
- Buildings, vehicles and people still use the simplifier that may merge texture seams. No tearing was seen on them (item-218).
