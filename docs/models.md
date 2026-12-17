# Dinosaur models

> **Shipping reference.** This note records work on earlier revisions. Use the [DP-Zig source map](orientation.md) and [current checks](testing-flags.md) for dev. Older paths and commands refer to the [archived game](versions.md).

Part of the project notes: `CLAUDE.md` is the core and its index says which file covers what. Moved here from CLAUDE.md's "Dinosaur models" section on 2026-12-12, unchanged.

- Deinosuchus and Ankylosaurus were generated with fal (`tools/environment/generate.py`, the `DINO` wording and `DINOS`: standing square, tail straight out, asked for with `enable_pbr` so the mesh brings normal and roughness pictures, about $0.46 each plus $0.08 for the reference). `tools/rigging/fit.py STAGE SOURCE_DIR` reduces each to 40,000 triangles on its own UV layout (meshoptimizer), scales it to its length and prints the feet for `rig.FEET`. Then `rig.py` as for the rest, with landmarks read off the silhouette. References and dense GLBs are in the project files (`art-refs/`, `art-sources/`).
- Use the approved textured source GLBs for the first eight species. Run `python tools/rigging/rig.py SOURCE_DIR assets/models` with NumPy, SciPy and Pillow to bind them, bake the walk and run clips and generate the texture maps. Source filenames and species-specific joint landmarks are in the rig builder. Attribution and adaptation licenses are in `assets/models/CREDITS.md` and in the GLBs.
- The source meshes are not in the repository. `rig.py --rerig assets/models [names...]` binds the models already there again (same mesh and textures; new skeleton, weights and clips): `uv run --with numpy --with scipy --with pillow python tools/rigging/rig.py --rerig assets/models`, a few seconds, then import. A second run changes nothing but float noise.
- The meshes stand mid-stride, each leg posed differently, and their vertex density is uneven. So: trunk joints sit halfway across the back (`spine()`; a median of vertices put the Tyrannosaurus's body bone in one hip), hips and shoulders are the same distance either side of it, and the clips do not swing legs about the rest pose: `stride()` gives both legs of a pair one path for the ankle (planted: back along the ground at walking speed, allowing for `DinoModel`'s body bob, `BOB`; lifted: forward with the knee bent) and turns, bends and stretches each leg to it from wherever it was modeled. The stretch is a position track on the shin and foot bones (`DinoModel._leg_slides`). `DinoModel` follows the clips exactly while moving (`_stride` eases to and from the modeled stance) and takes the body's pitch back out of the thighs.
- `godot --headless --path . tools/rigging/check.tscn` must print `RIGTEST PASS`: per species, gait and pair of legs it prints a `GAIT` line comparing the left ankle, hip and sole with the right ones half a cycle later (limit 1.5% of hip height), each foot's reach and lowest point, and how far the body bone is off the line between the hips. Run it after any change to the rig or to `DinoModel.animate`.
- `DRIFT` measures the worst horizontal ankle displacement from first contact in a complete stance at 120 Hz. The model actually travels through world space. Each rig runs at 0.1 times walk speed through its top speed in 0.1 increments, including the exact top speed. `UPHILL` and `DOWNHILL` use 10% grades with both forward and cross slope at half walk, walk and run. Limits are 2% of hip height horizontally and 2.5% vertically. `STOP` checks braking on a curve over uneven ground at 60 Hz. Below 0.1 m/s the ankle may move up to 6% of hip height per frame (12% until 2026-12-14, when the last stride before a stop was made to settle at half the rate: worst 8.2% to 4.2%, Stegosaurus). `SWITCH` walks up a 10% grade and takes the ground away halfway, as the 70 m range does: the hips may move at most 2.5% of hip height a frame and the feet no faster than while walking (an instant switch moved the hips about 9%). The test also checks the clip clock with and without planting, so an incorrect cadence cannot hide behind IK. For a new model add a `DinoModel.GAITS` row and check that its legs can reach at both ends of stance.
- `rig.HIDE` lists hides to calm (the generated Tyrannosaurus was flaky: scabs in the mesh, hard-edged pale and gray patches with dark borders in the color, sharp normal-map strokes, a wet shine). `calm_hide` smooths the mesh (Taubin), spreads the color over the surface across UV seams and puts back a little of the texture's own light and dark, weakens the normal map, raises roughness and refills unused texels from the nearest used one; heads, hands and feet (`KEEP`) are untouched. It runs once per model: the GLB's `asset.extras.hide` records it.
- The meshes face +Z with their feet at ground level. Asset names match the existing species model keys so saved parks load the same species. The raptor is authored at the game's base size and scaled on spawn.
- `DinoModel` samples the imported walk and run limb tracks (rotations, and the legs' stretch as positions) on the simulation clock and layers body, neck, jaw and tail motion for feeding, looking, calling, sleep and death. Leg tags distinguish bipedal and quadrupedal gaits. The creature shader uses albedo, tangent-space normals and packed occlusion/roughness/metallic maps.
- `--models[=idle|walk|run|graze|roar|sleep]` lines the species up on open ground, 11 m apart, and prints `MODELS at cell (x, z)` to aim `--cam` at (`--only=SPECIES[,SPECIES]` for some, `--turn=RADIANS` to face them another way; `--turn=1.1` with a camera yaw of 0 gives a three-quarter side view); `--cam=x,z,yaw,pitch,dist[,height]` aims above the ground.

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

From the project root with meshoptimizer configured and a dense
`ankylosaurus.glb` in the stage, run the first command. Check the landmarks
against the silhouette before running the printed bind command. The second
command below writes only the selected model and its three maps.

```sh
uv run python tools/environment/model.py --stage "$stage" --only fit ankylosaurus
uv run --with numpy --with scipy --with pillow python tools/rigging/rig.py "$stage/rig-sources" assets/models ankylosaur
godot --headless --path . --import
tools/test/run_all.sh -j 3 -k rigtest
```

Omitting the keys binds all twelve. A bad name anywhere in the list stops
the fitter or binder before any writes. Run the offline regression with
`uv run --offline --with numpy --with scipy --with pillow python tools/rigging/test_selection.py`.
It binds a single fitted fixture and rerigs copies of the installed
Ankylosaurus and Thescelosaurus. The comparison covers every walk and run
keyframe and every vertex weight by joint. See the review for
[Ankylosaurus tolerances](tooling-review.md#2-make-a-single-dinosaur-fit-lead-to-a-single-usable-rig)
and the [biped comparison](tooling-review.md#3-show-what-moves-on-the-skin-during-a-pose).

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
out=$(mktemp -d "$PWD/.godot/binding.XXXXXX") || exit 1
for key in thescelosaur ankylosaur; do
    uv run --offline --with numpy --with scipy --with pillow python tools/rigging/inspect_bind.py "$key" "assets/models/$key.glb" "$out/$key.png"
done
uv run --offline --with numpy --with scipy --with pillow python tools/rigging/inspect_bind.py thescelosaur assets/models/thescelosaur.glb "$out/foot.png" --joint foot_R
```

The picture shows a fresh bind of the supplied rest mesh. For Tyrannosaurus
use the installed mesh after hide smoothing. The inspector draws every
segment through the skin, even on the far side. Gold dots show low sample
medians projected onto the ground. Each vertex blends four bone colors
by weight. A single joint uses a blue to gold scale from zero to one.
Triangles show the mean of their three vertex colors and are sorted by
average depth, so small details can overlap. Each view fits independently.
Use the rig scene for animation and foot contact.

## Hunting pose sheets

Codex, 2026-12-15. Run the rig scene with a display after import. On
`dellpc` use the agent's own folders and the GPU lock.

```bash
source tools/desktop/pick_gpu.sh
U="$HOME/.cache/dinopark/agent-user/codex"
out="$HOME/.cache/dinopark-agents/shots/codex-42"
XDG_DATA_HOME="$U/data" XDG_CONFIG_HOME="$U/config" XDG_CACHE_HOME="$U/cache" \
  timeout 20m flock ~/.cache/dinopark-agents/gpu.lock godot --path . tools/rigging/check.tscn -- --poses="$out"
```

Expect `POSES PASS` and one PNG per hunter. Run the ordinary headless
`rigtest` separately for gait and foot checks. Each column shows a full
side view and side and front details at the same frame. The details follow
the head at fixed magnification. Views follow the model axes, so the
sideways head of Deinonychus appears in profile in the bottom row.

`check_hunt` seeds each picture run with 42 and advances the real animation
at 60 Hz. The sheet replays bone transforms from the end of stalk and
rush, the widest opening and tightest grip of the first snap, the strongest
sideways pull and the deepest feeding dip. Frame numbers start at one.
Jaw shows rotation from the local rest pose in degrees, negative for a
grip past rest. Lip shows the mean distance from rest in millimeters for
the two yellow points. The tool uses the existing skinning helper, maps
each point back through the current skull to the rest skull, then applies
adult scale. Other bone weights can move the lip even at zero jaw angle.
Inspect the gap between the jaws separately.

After a mesh change check the marks against the lower lip or beak. Both
projections show both points even when one is hidden. Update `LIPS` in
`tools/rigging/pose_sheet.gd` if needed. Each rest landmark must find a
distinct vertex within 0.1 model units. See [the measurements](tooling-review.md#3-show-what-moves-on-the-skin-during-a-pose).

## People (crowd meshes)

- Saved type IDs select 12 guest meshes and five staff uniforms (the guards' is the ranger's mesh with another picture, a `"tex"` entry in `Person.TYPES`). Each type shares one textured crowd mesh and one draw call. The budget is 1,600 triangles and 1,100 vertices per type. Run `--peopletest` to check the roster and the seated mesh path.
- The rigs and albedo atlases live in `assets/people`. `person.gdshader` reads joint influences from each mesh and gait phase and saved look from the MultiMesh instance. The shader blends hips, knees, shoulders, elbows and neck, while the texture supplies faces and clothing details. Leave instance colors enabled and white.
- `Person.bake` poses these meshes for vehicle occupants and building guests, using the same albedo, skin mask and palette. The crowd renderer and the player use full textures.

## Painted flanks and crest

Codex@dellpc, 2026-12-15, item-16. Edmontosaurus has an ochre and cream
band over the hip, Allosaurus has swept bars with russet centers, and
Brachiosaurus has staggered umber patches that narrow up the neck.
These are color changes only. The creature shader, rig, mesh, normal
and ORM maps and hit shapes stay the same.

Rebuild from the unpainted installed textures and their matching meshes
at the item-16 claim commit. Start from those sources each time so the pigment
never accumulates. From the repository root in Bash, run

```bash
work=$(mktemp -d "$PWD/.godot/hides.XXXXXX") || exit 1
git archive 96e0d7a assets/models/{hadrosaur,theropod,sauropod,raptor,thescelosaur,spinosaur,tyrannosaur,pterosaur}{.glb,_albedo.png} | tar -x -C "$work"
uv run --with numpy --with scipy --with pillow python tools/rigging/hides.py "$work/assets/models" "$work/result"
for file in "$work"/result/*.png; do cmp "$file" "assets/models/${file##*/}" || exit 1; done
```

For a new design, copy the changed result PNGs into `assets/models/` in
place of the comparison and reimport. The bake uses `rig.raster` to find
each texel's position on the rest mesh. The patterns use Z toward the
nose and Y above the ground in meters, so the same stroke continues on
both sides of a UV cut. Check the landmarks again if the mesh changes.
Compare `--demo --models=walk --turn=1.42` at eye height and from above
on Low and Medium. Look for breaks over a moving thigh and at the base
of the neck. Run `tools/test/run_all.sh -k 'rigtest|icontest'`.

Codex@dellpc, 2026-12-15, item-17. The same archive supplies all seven
unpainted textures. For Deinonychus (`raptor`) group the feathers above
the banded arms in swept fans. Measure on the original mesh before the
game scales it. For Thescelosaurus (`thescelosaur`) carry a scalloped olive
mantle above the striped thigh and tail. For Spinosaurus (`spinosaur`)
follow the tail into a broken band under the sail. For Tyrannosaurus
(`tyrannosaur`) use the already smoothed hide and group the slate mottles
over the hip, leaving the shoulder visible. See [model credits](../assets/models/CREDITS.md)
for the original sources and licenses.

Codex@dellpc, 2026-12-15, item-19. The same archive includes the folded
Quetzalcoatlus (`pterosaur`). Use the madder crest on the installed
`assets/environment/pterosaur_flight.res` and its JPG as the color reference.
The crest follows the ridge above the eye toward the bill. Its pigment
can go deeper red than a flank marking. Only the folded albedo changes.
Check the two poses together with the creature and flight shaders on Low
and Medium, where surface detail differs.

## Livestock contours

Codex@dellpc, 2026-12-15, item-19. Start from the game-size meshes
originally fitted by `tools/environment/livestock.py`. The coat JPGs stay
in the project. After importing, run from the repository root in Bash

```bash
work=$(mktemp -d "$PWD/.godot/stock.XXXXXX") || exit 1
git archive 03f85fe assets/environment/{goat,pig}.res | tar -x -C "$work"
godot --headless --path . --script tools/environment/stock_details.gd -- "$work/assets/environment" "$work/result" || exit 1
for kind in goat pig; do cmp "$work/result/$kind.res" "assets/environment/$kind.res" || exit 1; done
```

Copy the results into `assets/environment/` in place of the comparison
when installing a change. The tool checks both source hashes because
the pig's tail uses specific faces. A new fit needs new landmarks.
The added shin rings interpolate the coat UVs and stride weights across
each cut. The pig's tuft used to move with both hind legs, pulling away
from a stalk that tapered to a line. A tapered three-sided stalk now
reaches the tuft and both move with the rump. Check the tail at full
stride, from behind and above, and with the legs tucked under.

## Native dinosaur poses

Codex@mjapc, item-14, 2026-12-15. Matt asked for dinosaur posing in
Zig on 2026-12-15. Each DinoModel owns a PoseKernel version 2. All
instances of a model share one immutable table of clip lengths, bone
indices, tracks and rest transforms. The script supplies the current
glance, hunt stage and animation inputs. The kernel takes two calls
per live skeleton so the park can constrain its neck and tail between
them.

1. `advance` in `native/src/pose_kernel.zig` exchanges two reusable
   rows. `pose.zig` advances the clocks and computes gait, bob, sway,
   breathing, calls, gaze, hunting, lag and joint angles. Script
   floats stay double precision. Vector operations round to single
   precision at the same points as the reference.
2. `DinoModel.animate` asks `bend_of` about the unconstrained neck
   and tail angles and eases both bends. `apply` in `pose_rig.zig`
   samples the imported walk and run tracks, blends the limbs and
   writes the skeleton through Godot on the main thread. The kernel
   retains no pointers to scene objects between calls.
3. Near the camera, `DinoFeet` still plants the feet on the terrain
   after the base pose. The falling pose, fishing prop and the
   drawing-only glance generator stay in GDScript.

Keep `PoseInput` and `Result` in `dino_model.gd` in the same order
as `Input`, `State` and the four additional result fields in Zig.
Change the kernel version on both sides when that contract changes.
The old GDScript solver lives in `scripts/pose_ref.gd` for
`--demo --posetest` only. The test drives two real skeletons through
2,400 poses per species at normal and accelerated speed. It counts
exact differences and fails on non-finite transforms or an origin or
basis column difference longer than 0.00001. Add `--posecost` to
time 1,500 walking poses per species without terrain or fence calls.
Run `rigtest` and `containtest` as well after a change.

See the [gait, ankle and wheel measurements](perf/animation.md) for comparison data and the remaining walk-mode checks.

### Backing away from a fence

Codex@mjapc, 2026-12-15, item-51. For each pose, `Dinosaur._pose_speed`
compares the last tick's horizontal displacement with the heading at
the start of that tick. A step within 60 degrees of straight back gets
the negative of the row speed. A sidestep can have the same speed, and
the walker can clear the remaining distance during the final backstep.

PoseKernel 2 runs the walk phase backward at that signed speed. The
animal shifts its weight toward the supporting leg and raises its head
as it leans back. Neck and tail lag follow the change of direction.
The phase stays continuous through a turn or stop. Near the camera
`DinoFeet` fades the ankle correction past either end of stance, even
when the foot lifts through phase zero.

Run `tools/test/run_all.sh -k 'rigtest|posetest|animaltest|containtest'`.
Look for six `back` lines per rig. The body planner backs up at half
its pace. Test half walk speed and the earlier clip speed (35% of walk
speed or 0.6 m/s, whichever is faster) over flat ground and both 10% grades. It also checks the direction of swing and stance without
foot placement. The pose test reverses and resumes forward travel on
each skeleton and checks the sign of the speed from the animal row.

[Four frames per rig](backing.webp), item-51 (`d4a96322`, `9b72536e` and `6b526d26`). Read left to right. Tyrannosaurus, Stegosaurus and Deinonychus face left and move right. A fixed camera at 1.65 m recorded every fifth of a cycle on a striped floor. Codex@mjapc used software OpenGL. The original frames and measurements are in `~/.cache/dinopark-agents/shots/item-51/` on mjapc.

All 36 reverse checks failed with the old pose and passed with the new one. Maximum horizontal ankle drift was 4.4 mm on Brachiosaurus. Maximum vertical error was 3.7 mm on Stegosaurus. The native and reference poses matched across 2,160 frames per rig on all 12 rigs. `--demo --speed=4 --ticks=4000` matched before and after at 30 and 144 fps. Breathing and attention continue forward while the walk reverses. No geometry changed.

On a shared machine, checked builds at `--demo --speed=4 --framecost=900` in before, after, after, before order gave 0.32, 0.51, 0.40 and 0.36 ms for animal drawing. Each was 69–73% of the animal tick time. The load obscured any small change. The original full run passed 126/127, with both builds exceeding the crowded livestock budget in separate trials. [Integrated checks](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#fence-navigation-regressions) passed the unchanged budget. The live gait and hardware review in [animation overhaul](handoffs/animation-overhaul.md) remains open.
