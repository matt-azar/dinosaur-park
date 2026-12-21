# Dinosaur jaws, two new models and torn skin patches (item-218)

Status: done

Matt (2026-12-21): "some carnivores jaws get very distorted when they roar", and "look for any necessary model improvements" around the new animal behaviors. Animations for those behaviors belong to their own threads.

Overlap: item-142 claims `src/presentation/` and `src/game/`. This item edits `dino_rig.zig`, the heads table in `visitor_viewing.zig` and one test helper there under rule 13 (Matt's direct ask).

## Done

- Commits 3151bb5f, 1bdeedcf, 9ce5640b.
- **Cause of the jaws.** `rig.py` weights vertices by distance to the bones, which blended jaw and head over the whole head on all twelve models. `tools/rigging/mouth.py` now makes both rigid and moves the joint to the hinge. Nine closed mouths are cut along the lip line and lined.
- **`ajar`** in `dino_rig.zig`: meshes sculpted with an open mouth rest closed. Bite gapes were raised to match a jaw that opens for real.
- **New Allosaurus and Deinonychus** (Matt picked "Replace both" on the card). `SPINES` and `FEET` in `rig.py` follow the new meshes. Hip heights in `data/rules.zig` and head heights in `visitor_viewing.zig` too.
- **Pale torn skin patches** (reported by the animal inspection thread on Triceratops and Edmontosaurus): the detail-level bake merged vertices across texture seams, on every setting. `simplify.py` has `keep_seams` and `uv_weight`, `scenery_lods.py` uses them.
- `data/models.py` keeps the roof height of retired buildings (`RETIRED`). A plain rebuild dropped the billboard's after item-211, and then every save with a billboard failed to load.
- Build menu pictures of both new models, rendered from the GLBs at the old angle and written only into their two cells of `src/viewer/atlas.rgba` (a full `hud.py` run in the cloud changes unrelated pixels).
- `bill` in `dino_rig.zig` places the fish and the drinking splash at the mouth now that the jaw joint sits at the hinge. A dead animal's jaw counts from closed too.
- `scenario_test.placeForShot` steps up to the animal before it aims. An animal bends its head toward a person that close, so the dart only hit by luck.

## Measured

- Triangles that cross a texture seam, by area, near / far level: Triceratops 2.8% / 6.7% before, 0 after. Edmontosaurus 1.9% / 5.8% before, 0 after. Deinonychus 8.1% / 18.6% before, 0 after. Third level 25.2%, 18.6%, 43.5% before, about 1.9%, 2.3%, 15.2% after. Counts at the near level are unchanged except the Quetzalcoatlus (10,674 against 8,000).
- All twelve models in eleven poses (idle, roar, stalk, rush, bite, feed, drink, eat, sleep, swim, dead): no other mesh breakage.
- fal: about $0.91.
- Independent review of the main commit (subagent): weights, indices, heights and levels fine. Its findings (old menu pictures, repeated `mouth.py` runs, dead gape, fish position) are fixed. Known and harmless today: `ajar` comes off before `strikePose`, which only matters if an animal with an open-mouthed mesh ever gores.

## Choices made (not confirmed by Matt)

- Gapes in `dino_rig.zig`: Tyrannosaurus 0.62, Allosaurus 0.60, Deinonychus 0.55, Spinosaurus 0.50, Deinosuchus 0.45, Quetzalcoatlus 0.24 radians.
- Mouth colors (`THROAT`, `GUM`, `TOOTH` in `mouth.py`). Only the Deinosuchus gets added teeth.

## Tests

- `python tools/rigging/test_selection.py` with the uv packages of `docs/models.md`
- `tools/models.sh --check`, `tools/standalone/art/scenery_lods.py --check`, `python3 -B data/models.py rebuild --check`
- `tests/run_all.sh -q`

## Making another model the same way

1. Prompt: add the name to `DINOS`, `BIPEDS` (two-legged) and `GAPING` in `tools/environment/generate.py` and a description to `prompts.json`. `GAPE` asks for the mouth open about thirty degrees. Say "head pointing straight forward" and list both tooth rows, tongue and mouth color. The mesh then has a real mouth inside, which beats cutting closed lips. The reference is Nano Banana 2 (about $0.08), the mesh Hunyuan 3D 3.1 Pro (about $0.375). Both came out on the first try. Check the reference picture for a straight neck before paying for the mesh.
2. `fit.py`: a `SPECS` row with the length in meters. Keep the old model's length so the simulation body still fits.
3. `rig.py`: new `SPINES` and `FEET` for the mesh. Old landmarks never fit a new mesh.
4. `mouth.py`: a `MOUTHS` row. `hinge` (z, y) sits at the back corner of the mouth, `line` follows the gap between the jaws. Skip `closed` for an open mesh. `throat` (near, far) fades the pull on the neck. Raise `far` if the throat bulges when the mouth closes.
5. `dino_rig.zig`: `ajar` is the angle that closes the mouth. The bite gape counts from closed. `bill` is the front of the mouth from the hinge.
6. `python3 -B data/models.py rebuild`, `python3 -B data/export.py` (hip height), the heads table in `visitor_viewing.zig`, `scenery_lods.py`, the menu picture and its cell in the atlas, credits.

## Left

- The simulation body of the Deinonychus still allows for the old sideways neck (`head_half` 3.85 in `data/source.json`, capped at 0.75 m in the world, about 0.3 m would fit). `hatch.modelOf` finds a saved animal's species by those exact numbers, so changing them needs a step for older saves.
- When they drink, the big animals' heads stop well above the water. That is animation, for the behavior threads.
- Building, vehicle and people levels still use the permissive simplifier. No tearing was seen on them.
- Not seen on real graphics hardware, only in software rendering at Low and High.
