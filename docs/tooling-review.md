# Model tooling review

> **Shipping reference.** This note records work on earlier revisions. Use the [DP-Zig source map](orientation.md) and [current checks](testing-flags.md) for dev. Older paths and commands refer to the [archived game](versions.md).

Codex, 2026-12-15, for Matt’s tooling request. Reviewed `dev` at `973a691`. The order below weighs silent failures and lost work first, then how often a problem slows an artist down. These are recommendations. The measurements come from offline checks in this clone or the named earlier work.

**Original priority at review time.** A failed mesh can look like a successful build to both the caller and the next person resuming it. This affects every generated model. The first fix needs no new service, paid job or change to the game.

## 1. Make failures stop the build and preserve the last good files

**Fixed in codex-40, 2026-12-15.** The reproduction below now exits 1 and
stops before the success message. See [recovery and offline tests](../tools/environment/README.md#recovering-from-failed-generation).

Codex verified the offline path on 2026-12-15 with `uv run --offline python tools/environment/test_generate.py -v`. The four tests use local files and injected failures. The generator checks JPEG boundary markers and GLB v2 headers and lengths. It does not decode pixels or geometry. Keep one writer per asset. A hard stop during replacement can leave a JPEG without its URL, which generation rejects.

For the successful case, Codex baked the 484-triangle bollard with `bollard.build` in an isolated stage, passed its JPEG through `generate.fetch` using a file URI and ran `pack.gd` in a separate project with the installed shader and texture import. Both files matched the installed bytes with `cmp` (SHA-256 prefixes `fdfcf135ee32` for the JPEG and `5bd6be9c503c` for the resource). No live service was involved.

The following describes the original failure.

In [generate.py](../tools/environment/generate.py), the thread loop prints each exception and returns success. [model.py](../tools/environment/model.py) checks the exit code in `Run.sh`. Its later missing-GLB check catches an absent file on a full build, but skips a mesh-only run and accepts an old GLB on a failed redo.

Reproduced from the project root with a fresh empty directory. The absent reference URL stops the worker before it can submit a job. Use only a new empty stage for this check.

```sh
stage=$(mktemp -d "$PWD/.godot/review.XXXXXX") || exit 1
uv run --offline python tools/environment/model.py --stage "$stage" --only mesh broadleaf_c
echo "$?"
```

Observed `broadleaf_c FAILED FileNotFoundError`, then `Done` and exit 0. The ordinary-tree recipe in [the environment README](../tools/environment/README.md) uses this exact step. In codex-26 the first willow lost its hanging leaves and the artist kept the rejected pair and tried again. That was a visual rejection. It illustrates why the identity of each attempt matters.

- Collect failures across the batch, name every failed asset and exit nonzero. Keep successful siblings. Stop the wrapper before any later step for a failed name.
- `fetch` downloads straight to the final path. A short transfer can leave a partial file that passes the wrapper’s existence check. Download beside the destination, validate the result, then replace it. Treat the reference JPEG and its URL as a pair. On failure preserve the old pair or leave the stage explicitly incomplete.
- Test offline with missing inputs, mixed results, interrupted downloads and failed redos over good files. Check exit status, diagnostics, unchanged prior bytes and absence of downstream calls. A successful fixture should deliver the original bytes unchanged.

## 2. Make a single dinosaur fit lead to a single usable rig

**Fixed in codex-41, 2026-12-15.** The [single-species workflow](models.md#fit-and-bind-one-dinosaur)
now checks the fitted GLB and prints a filtered command. The offline test
requires exact indices, UVs, joint hierarchy, sample times and PNGs. Absolute
component tolerances are 1e-6 for geometry, rest translations, inverse binds
and sampled clip tracks, and 1e-5 for weights by joint. The original binder
already differed from the installed weights by up to 7.34e-6. Rerunning
both versions on identical copies produced identical files (Ankylosaurus
GLB SHA-256 prefix `654b809e3c70`). The installed mesh stood in for the
dense source, so this checks binding and skips reduction. Compared with
the installed rig, positions, rest translations and inverse binds differed
by at most 1.20e-7 per component and walk and run keys by at most 1.50e-7.

Original finding follows. The [fitter](../tools/rigging/fit.py) writes `rig-sources/Ankylosaurus.glb`. The wrapper looks for `ankylosaurus.json` to decide whether to skip fitting. It then prints a command that binds **every** model. In a stage with only that animal, [rig.py](../tools/rigging/rig.py) starts by opening `Edmontosaurus.glb`. Passing `ankylosaurus` as a filter would silently select zero entries. The key in `FILES` is `ankylosaur`.

Checked the printed plan with the same stage as above.

```sh
uv run --offline python tools/environment/model.py --stage "$stage" --dry-run --only fit ankylosaurus
```

Resolve the source stem to the existing runtime key once, check the actual fitted path, print the filtered bind command and reject unknown keys before writing. Test all four generated species against `fit.SPECS` and `rig.FILES`. Keep the eight original sources optional for a single-species bind.

For a repeatable local comparison without dense sources, run on copies. The output directory doubles as the input for `--rerig`.

```bash
out=$(mktemp -d "$PWD/.godot/rig.XXXXXX") || exit 1
cp assets/models/ankylosaur{.glb,_albedo.png,_normal.png,_orm.png} "$out/"
uv run --offline --with numpy --with scipy --with pillow python tools/rigging/rig.py --rerig "$out" ankylosaur
```

I compared that output to the installed model with `rig.read_mesh`. All three PNGs matched byte for byte. All 120,000 indices and 26,060 UV pairs matched exactly. Maximum absolute component differences were 1.19e-7 m for positions and 1.43e-8 for normals. The GLB bytes differed. A regression check should also compare the joint hierarchy, inverse binds, weights by joint and sampled clips with explicit tolerances. The geometry comparison alone says nothing about those.

## 3. Show what moves on the skin during a pose

**Pose sheets completed in codex-42, 2026-12-15.** The [rig scene](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/rigging/check.tscn)
can now record the six hunting poses during the same sequence it tests.
See [the capture command and measurement method](models.md#hunting-pose-sheets).
Two runs on the GTX 1660 Ti produced identical PNGs and logs across six 2880 × 1080 sheets (36 samples, 108 views).

Codex measured the first snap at 60 Hz. Each pair lists opening then
closure. Lip is the mean displacement of two marked vertices from rest
in skull coordinates. Its magnitude depends on the chosen vertices and
their skin weights. It cannot establish that the jaws separated.

| Hunter | Frames | Jaw (degrees) | Lip (mm) | Visible result |
|---|---|---|---|---|
| Deinonychus | 113 / 126 | 8.0 / 0.0 | 9.2 / 15.5 | The narrow slit changes little. The lip moves even at zero hinge angle. |
| Deinosuchus | 119 / 142 | 6.8 / 0.0 | 37.1 / 0.2 | The tooth line stays shut. |
| Allosaurus | 117 / 135 | 8.9 / 0.0 | 173.9 / 0.2 | The snout deforms substantially with no visible gap. |
| Quetzalcoatlus | 115 / 129 | 4.9 / 0.0 | 1.3 / 0.1 | The beak stays shut. |
| Spinosaurus | 115 / 132 | 15.4 / −10.2 | 61.0 / 40.3 | The opening narrows but the teeth remain apart. |
| Tyrannosaurus | 118 / 138 | 22.8 / −10.3 | 125.2 / 56.4 | The opening narrows but the teeth remain apart. |

Only the last two show a clear change in gape. Review the other four
meshes and bindings before increasing any hinge angle. The sheets show
free motion, so an artist still needs to judge contact with prey in play.

**Binding review completed in codex-43, 2026-12-15.** The
[offline inspector](models.md#reviewing-the-rest-binding) draws the
rest segments and the binder's four influences per vertex. The fitter
used to split each side into front and hind groups even on bipeds and
could reduce an empty group. Both tools now report the same low samples
in foot order and warn when a group is empty.

Codex checked the installed meshes offline. Coordinates below are
fractions of width and length from minimum X and Z.

| Model | Low vertex counts in binder order | Median X,Z |
|---|---|---|
| Thescelosaurus | 1063, 1069 | (0.177, 0.621), (0.838, 0.620) |
| Ankylosaurus | 425, 378, 403, 494 | (0.218, 0.525), (0.782, 0.521), (0.230, 0.786), (0.770, 0.786) |

The biped's ankles sit toward the inside edges of the feet (authored X
0.30 and 0.70). Its forearm segments also fall behind the visible arms in
profile. The quadruped's medians agree within 0.003 of the authored X
values. The right front foot heat map stays concentrated on that foot.
Check the biped in motion before deciding to change any joints. Toe
vertices pull the low medians forward.

Fresh rerigs from identical copies before and after the tool change
matched byte for byte. Relative to the installed biped, both rerigs swap
the fourth joint at vertex 10597 from forearm_L to body (weight 0.013346).
The largest weight difference was 2.44e-5. The test checks this swap and allows 2.5e-5 for corresponding weights
on this biped. The other tolerances in item 2 still apply. Both models
also require exact agreement between freshly bound weights rounded to
float32 and the exported skin by joint.

## 4. Make resume decisions follow the inputs

**Queue recovery, Codex@mjapc, 2026-12-15.** Keep one writer per name and
keep the stage private. The generator saves a marker in
`STAGE/.queue/NAME.STEP.json` before the single submission attempt.
It records the queue URLs when the provider replies. Rerun the same
command after an interruption, download failure or 30-minute polling
timeout. Reads can retry five times in total. Changed inputs stop recovery.
For a marker without URLs or a terminal job failure, reconcile with fal job
history before moving it aside. Removing a marker permits another charge.
A successful download publishes hashes under `STAGE/.model/` before
clearing the queue marker. Test with
`uv run --offline python tools/environment/test_generate.py`.

**Resume checks, Codex@mjapc, 2026-12-15.** `model.py` checks request,
JPEG, URL and GLB hashes before reusing paid outputs. Stale or untracked
paid work stops for inspection even with `--yes`. After inspection,
`--only ref --redo ref` or `--only mesh --redo mesh` explicitly authorizes
the corresponding new charge. Keep a reference and its URL together.

For an archived GLB use `--only fit` (painted trees also need their
reference). The first run without a fit record refits. Later runs compare
the source, tree reference, turns, flip, fitted JSON or rig GLB, and
texture. Keep passing the same fit options. Use `--redo fit` after
changing fitter code. The flight mesh for `quetzalcoatlus_flight` packs
as `pterosaur_flight`.

For a new building fit the wrapper cleans the original once even if
`cleaned.json` already names it. Use `--only fit,clean --redo clean` to
repeat from a fresh texture. A missing or changed fit stops a clean-only
or pack-only invocation. Check offline with
`uv run --offline python tools/environment/test_resume.py`.

In the item-12 offline test, two attempts after a submission interruption made one POST. Nine malformed pack inputs left the old resource intact. The next tree fit still needs a clearance sheet checked against the path in play. Dense sources were unavailable for the offline run.

Original finding follows. A new reference can leave an old mesh in place, and a new mesh can leave old fit JSON. `--redo fit` can replace a JPEG while [clean.py](../tools/environment/clean.py) still remembers its name in `cleaned.json`. Even `--redo clean` omits the cleaner’s `--force`.

Record input and output hashes and fit options in the stage. Invalidate dependent results when their inputs change. Stop for explicit selection before a paid regeneration. Clean only a fresh uncleaned image, once. Keep a queue receipt for interrupted jobs and bound the polling time. Today `generate.call` retries submissions as well as reads, and `run` polls indefinitely. An ambiguous submission needs reconciliation before paying again.

The archive step in `model.save` now compares equal-size files byte for byte (Codex cloud, 2026-12-15). It reports a conflict for a changed mesh, reference image or URL. With `--replace` it keeps the old file as `NAME_prev` with the same extension. Repeating the save with identical inputs preserves that backup. Run `uv run --offline python tools/environment/test_model.py` to check this in temporary folders.

## 5. Check the fitted asset before packing and batch shared work

**Pack and atlas checks, Codex@mjapc, 2026-12-15.** Each fitted JSON
now gets a `PACK` report before save. It gives X/Y/Z extents, near and
effective far triangles, and imported texture size. Furniture atlas
models use normalized units. Invalid arrays, indices, LOD error, fit
metadata or missing resources stop the pack before replacement.
`BUDGET` warns separately when the optional caps from prepare, office
props or foliage are exceeded. Keep inspecting the silhouette and
small markings after reduction.

Painted trees report the fraction of green pixels in the reference.
Zero stops fitting and less than 1% warns. Inspect
`STAGE/NAME.clearance.png` for low branches crossing the neighboring
path at eye height. It overlays the two vertical stacks at nominal size
and marks the half-meter trunk offset margin. Scale, yaw and terrain
still need a check in play.

A batch now exports and bakes the shared atlas once after all selected
packs succeed. The two-tree dry run below went from two bakes to one.
Re-exporting all eleven installed meshes and baking their 264 views in
a temporary directory reproduced both files byte for byte (SHA-256
prefixes `da781ee34b9a` for views and `b15c5f7b5677` for normals).
The isolated 484-triangle bollard bake also reproduced the installed
JPEG and mesh. Run
`uv run --offline --with numpy --with scipy --with pillow python tools/environment/test_pack.py`.

Original finding follows. [prepare.py](../tools/environment/prepare.py) and [office_props.py](../tools/environment/office_props.py) both use [rebake.py](../tools/environment/rebake.py) for detailed meshes. The latter prints triangles, chart count and texture density in source units. The fitters then scale the geometry. [pack.gd](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/environment/pack.gd) checks the texture and save result but has no per-model budget check. Report final dimensions in meters, triangles at each distance, texture size and invalid indices before saving. Flag budget misses separately from invalid geometry. The helipad markings lost in reduction and rebuilt in code ([building art](concepts/building-art.md)) are a good reason to keep a visual comparison too.

[foliage.py](../tools/environment/foliage.py) also needs the reference JPEG for painted crown strokes. Check leaf coverage before taking the crop bounds and show the crown against the path clearance. Codex-26 narrowed the willow and lifted its lowest sprays. Keep the existing tree baker and rebuild the shared atlas once after all selected trees pack. This dry run printed two `forest.py` calls for two trees. The README already works around that by selecting one name for the atlas.

```sh
uv run --offline python tools/environment/model.py --stage "$stage" --dry-run --only atlas conifer_c broadleaf_c
```

Compare all eleven installed trees in atlas order and run `tools/test/run_all.sh -j 4 -k treetest`. Count atlas passes separately from elapsed time. No timing estimate was made here.

## 6. Make face painting repeatable and separate Blender experiments

**Completed offline, Codex@mjapc, 2026-12-15.** Follow the
[proof recipe](../tools/people/README.md#guest-face-bake) to rebuild in
a new directory. All twelve original masks and meshes must match
`faces.sha256` before any output. Cyan markers show the authored eye
positions on front projections. Two proofs produced identical masks and
portraits, and both the proofs and an isolated installation reproduced
all twelve shipped masks byte for byte. Run `tools/people/test_faces.sh`
after import. The projections show the brow and lip stretching. Inspect
the filtered result on seated and walking guests on a graphics machine
before changing any artwork. The Blender header now identifies the
experimental path and points to the production binder.

Original finding follows. The [people recipe](../tools/people/README.md) goes from Blender reduction through [pack.py](../tools/people/pack.py) to Godot. The reducer and packer already enforce crowd budgets. [faces.gd](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/people/faces.gd) expects original masks and writes painted masks into the project. Repainting from those outputs compounds the strokes. The recipe recovers inputs from `d6b17dd`. Codex-33 reported stretching at the hiker’s brow and the girl’s lip.

Check all twelve source masks and mesh identities before writing any output, reject the destination as a source and show marked eye positions on a front portrait. Rebuild twice from clean inputs, compare PNGs and run `tools/test/run_all.sh -j 4 -k peopletest`. Check seated and walking faces at conversation distance.

[tools/blender/build.py](../tools/blender/build.py) describes production paths in its header but writes to `export/procedural-models`. Its [species definitions](../tools/blender/dinos.py) and [sculpting helpers](../tools/blender/lib.py) serve experiments. Correct the header and direct production work to [the model notes](models.md). Keep one production rig builder.

## 7. Trust the result of a test run

Codex on dellpc (codex-44, 2026-12-15) made RenderCount free its off-tree Benchmark on exit. Check all six views with `./play --verbose -- --rendercount --rcquick --preset=1 --nohud` under the GPU lock. The suite rejects ObjectDB leaks and resources still in use even after PASS. Codex@mjapc (item-12) also made the first test view share the clone's `.godot` cache. A private import had stranded 295 MiB and left the clone without its class cache.

`dinotest` measures both ReleaseFast livestock loops on the calling thread, then restores the thread count. It checks mean thread CPU time below 20 ms crowded and 8 ms in normal play, using elapsed time if the counter is unavailable or stalls. With `FAST=1 taskset -c 0 tools/test/run_all.sh -j 3 -k '^(dinotest|nativetest|nativeshow) '`, 1,000 animals took 11.663 and 0.724 ms CPU per step against 35.524 and 1.924 ms elapsed. Alone the CPU means were 10.527 and 0.654 ms. Check individual hitches separately. At that revision releasing all animals at one spot still produced a 1.19 s step even alone.

On December 16 the [loaded checks](perf/test-reliability.md) reproduced the stall in herd formation. `82525a10` filters out ineligible rows before calculating distances. In the traced pair that update took 1,095 ms before and 41 ms after. The [herd assignment comparison](perf/animals.md#forming-herds-after-a-crowded-release) matched on all 1,442 calls.
