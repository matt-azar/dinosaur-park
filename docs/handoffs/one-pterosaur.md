# One Quetzalcoatlus model that walks and flies (item-176)

Status: done

Matt (2026-12-20): "It needs to use just one model that can both walk and fly." Before this, a Quetzalcoatlus on the ground was drawn with `assets/models/pterosaur.glb` and in the air with a separate gliding mesh (`wildlife/pterosaur_flight`).

Overlap: item-142 claims `src/presentation/`. This item edits there under rule 13 (Matt's direct ask), keeping to the flyer's model, pose and camera.

item-178 claims `tools/environment/vulture.py`. This item only removed its old pterosaur row there.

## Done

- New fal model (0.5.0-dev): a Nano Banana 2 edit of our own Quetzalcoatlus reference with its wings spread, then a Hunyuan 3D 3.1 Pro PBR mesh of it. Sources are in the project files under `art-sources/quetzalcoatlus-one/`. Spend about $0.56.
- `tools/rigging/wings.py` binds the spread mesh to the game's dinosaur bones plus `wing1_R/L` (child of `shin_front`) and `wing2_R/L` (the finger), folds it by skinning into the quadruped rest pose the ground code expects, and returns a `fly` clip with two keys (half spread, full spread). `tools/rigging/rig.py` calls it for `pterosaur` and refuses `--rerig` for it (rebind from the spread source). `tools/rigging/fit.py` fits it to 7.12 m nose to tail (10 m span, head 4.45 m).
- `src/presentation/animation/dino_rig.zig`: `Rig.glide` reads the `fly` clip. `Rig.fly(stroke, open)` unfolds the wings (arms first, fingers after, through the half key so the tips never sweep the ground) and beats them. `flightWorld` places the model so the flight point sits 2.8 m ahead of the hips (`Flight.lead`).
- `src/presentation/wild_wings.zig`: `Flight.open` (0 folded, 1 spread) eases over 1.1 s on takeoff and over the last 3 m of a landing. The bill, feet and wing tips are kept off the ground on takeoff, landing and banks.
- `src/presentation/models.zig`, `wild_pose.zig`, `wild_skin.zig`: AI and played flyers are drawn with the one rigged model, with their hide tint. The flight mesh is removed from `data/targets.py`, `data/targets.dpt`, `data/wildlife.dpz` and `assets/standalone/embedded.json`. The vulture is unchanged.
- Review fixes (second commit): the `fly` clip's halfway key is now a true half turn for every bone (it held the full pose for all but the fingers). The hind legs trail early (`trail = smooth(0, 0.5, open)` in `Rig.fly`) so they never hang below the half-risen hips. A played animal's climb pitch and bank fade with `open`, and a landing ends level. The clearance tests now include the legs from half open.
- Follow-up (from the screen recording): a played flyer over water or other ground it cannot land on keeps its wings spread however low it flies (`played_flight.step`: span at least 1.5 s there). Before, it folded them in the air.
- Hang fix: at its lowest height over trees or water, `owner_motor.glide` counted it as grounded, so speed fell to 0 and it could not turn. A craft that cannot hover (`Wings.idle` > 0) now always flies there; it lands only through `played_flight.step`. Helicopter unchanged (idle 0). Test: "low over water it cannot land on".
- `src/presentation/mission.zig`: the third-person camera frames a flying animal by twice its body length, since the spread wings are about twice as long as the body.
- `data/rules.zig` rebuilt (`python3 -B data/export.py`): pterosaur hip 1.814 to 1.922 m.

## Measured

- Independent review (subagent) of b486bd71: no crash or determinism issues; its three findings are fixed or listed under Left.
- Footing: hands and hind feet meet the ground within about 1 cm (`dino_rig_test`). Sleeping bill 2.5 to 11 cm above a 0.45 grade.
- Takeoff: wing tips clear the ground by at least 0.44 cm. Interrupted flights: 0 of 1,476 frames clip, minimum 6 cm (`wild_wings` tests, with the real model).
- Pictures (Godot frontend, llvmpipe, High, 1280x720, Showcase): project files `agent-shots/2026-12-20-one-pterosaur/`.

## Choices made (not confirmed by Matt)

- Span 10 m, head 4.45 m (old model 4.44 m, so `visitor_viewing.zig` heads table left as is), hip 2.08 m in the GLB.
- Flight pivot 2.8 m ahead of the hips. Wings open over 1.1 s from the start of takeoff and close over the last 3 m of a landing.
- Old hide bake: the crest is in the new fal texture, so `hides.py` no longer bakes the pterosaur (docs/models.md).

## Tests

- `tools/models.sh` filters (model_test, wild_skin, wild_wings, dino_rig_test, ...): 36 passed, 2 skipped.
- `zig build test`: 1,337 of 1,338. The one failure, the UI diff of the finances, notices and manager windows, fails the same on clean origin/dev (ed63d685).
- `tests/run_all.sh -q`: as above (only the UI diff).
- Pictures: `park showcase`, then `park commands` with a take and `animal.input` lift script, then `tools/godot.sh --xvfb --shots DIR --views VIEWS.json`.

## Left

- Recordings: project files `agent-shots/2026-12-20-one-pterosaur/quetzalcoatlus_walk_fly.mp4` and `quetzalcoatlus_take2.mp4` (Godot movie mode `--write-movie` with real key presses through libXtst on the xvfb display).
- `tools/environment/model.py`, `generate.py` and `prompts.json` still name the old `quetzalcoatlus_flight` generation. That folder is claimed by item-178, so they were left. Remove them once it is free.
- Not flown by hand on a GPU.
- `assets/models/pterosaur.hits` is an old Godot file and was not rebuilt.
