# Rigged people near the camera (two-model trial)

Status: open

Claude@cloud-crowdrig (item-195), December 20, 2026. Matt asked what a skeleton like the owner's would cost for every NPC (estimate: https://claude.ai/artifact/K73DxD4k5k8GiDE71opbxr), then said "Yes" to a two-model trial: rig only the people nearest the camera, keep the shader crowd beyond.

## Done

- **Two fal people** (`tools/environment/prompts.json` `crowd_polo`, `crowd_ranger`, listed in `HUMANS` in `tools/environment/generate.py`): a guest in a red polo and jeans (crowd type 0) and a ranger in olive shirt and khaki trousers (type 13, gardeners and rangers). Sources in project files `fal-stage/crowd/`. fal spend about $0.92.
- **`tools/people/crowd.py`** rigs a fal person to the owner's skeleton with `owner.py`'s fit (`warp`, `weights_for`): welds and simplifies the mesh to 2,500 triangles, unwraps a new 512 px atlas with xatlas and bakes the colors into it, writes the crowd's tint masks (shirt COLOR.r, pants COLOR.g, hair UV2.y < 0, skin coverage and shade in `rigged_<T>_mask.png`), and copies owner_park.glb's skeleton and all 27 clips (shared accessors keep the JSON under `data/models.py`'s 512 KiB). Staff get no shirt or pants mask (uniforms are not tinted, as in the crowd). Command at the top of the file. Outputs `assets/standalone/people/rigged_0.*`, `rigged_13.*`, listed in `assets/standalone/models.json`.
- **Drawing** (`src/presentation/models.zig` `riggedPerson`): a person of a rigged type within `rigged_radius` of the eye (14/20/28/36 m by quality, 10% hysteresis) and under `rigged_cap` (24/48/96/128) is sampled with `player.Rig.sample` at the person's own pace (owner's walk/run blend, height-scaled) and drawn through the shared bone palette as `Kind.rigged_person` (`model_gpu.zig` `poseAs`). Standing gestures, sitting, lying down and passengers stay with the shader poses. Godot host only: the SDL viewer and browser keep the crowd.
- **Shader** (`godot/shaders/zig_model.gdshaderinc`): kind 8 skins like kind 1 and then paints and lights as a person (kind 2) with the instance tint. `src/godot/gpu.zig` gives it the cutout pass like the owner.

## Measured

- Owner rig sampling: 5.86 us a person (cloud Xeon 2.1 GHz, ReleaseFast). The cap bounds the cost at 0.14/0.28/0.56/0.75 ms a frame by quality. In the Showcase street views 4 to 6 people were rigged at once (most guests are other types).
- Same draw calls: rigged people share one instanced draw per model with the owner's palette path. Each is 2,500 triangles instead of 750-1,000.
- Pictures (llvmpipe, Medium-ish quality 2, 640 x 360): project files `agent-shots/2026-12-20-rigged-crowd/`.
- No dellpc or mjapc timing yet.

## Choices made (unconfirmed by Matt)

- Radii, caps, the 2,500-triangle budget and the 512 px texture.
- The full 65-joint owner skeleton (fingers included), not a trimmed 25-joint body: one skeleton and one clip set to maintain. Trimming saves about 60% of the sampling.
- Rigged people are not cut off by the near-camera cull differently from the crowd (same 0.85 m rule).

## Workarounds

- `src/presentation/` and `src/godot/` edits sit inside item-142's claim (rule 13: small, independent, noted here). item-142: `riggedPerson` is one call at the top of `drawPerson` plus the `Person.rigged`/`skeleton` fields.
- tools/setup.sh in the cloud: `DINOPARK_CACHE=~/.cache/dinopark`.

## Tests

- `zig build`, `zig build godot`, `zig build test` (1,298 of 1,298; one earlier run had a park test binary fail under load with seed 0x2d38cb69 and its output was lost, a full rerun of that binary passed), the `tests/engine.sh` scenarios (ENGINE PASS), `data/` unit tests, `tools/agents/status.sh --check-claims`. `tests/godot_host.sh` not run.
- Pictures: `tools/models.sh PACK`, then `tools/godot.sh --xvfb --mute --showcase --models PACK --size 640x360 --fixed-size --shots DIR --views VIEWS.json` with cameras such as `[225.3,4.6,109.0,4.5,-1.57,0.15]` (a ranger's path in the Showcase).

## Review

Independent review (subagent, 76dbe20f): no crash or correctness blocker. Fixed: a standing person's head turned up to 1.1 rad too far (heading now set to the person's yaw). Open, low: visible swaps between rigged and shader models near the cap (cap in entity order, not by distance), when a person stops for a gesture, and at the 10% hysteresis; the rigged model loads on first approach in a frame (the owner preloads, these do not); a rebuilt `scenery.dpz` would bake `rigged_*` LODs (skin kept, unchecked).

## Left

- Preload the rigged models with the owner's, and give the cap to the nearest people (sort or keep slots) to stop swaps.
- Matt's look at the pictures and a yes before rigging the other 16 types (about $0.45 of fal each).
- Gestures, sitting and passengers on the skeleton (needs clips: the owner has sit and wave but the crowd has seven gestures).
- Foot IK on slopes and stairs (the owner has it, the crowd does not use it).
- A shared body-only skeleton or a baked bone-pose texture if the cap is raised.
- Timing on dellpc (High/Ultra) and mjapc (Low).
