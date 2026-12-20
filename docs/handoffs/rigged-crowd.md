# Rigged people near the camera

Status: open

Claude@cloud-crowdrig (item-195), December 20, 2026. Matt asked what a skeleton like the owner's would cost for every NPC (estimate: https://claude.ai/artifact/K73DxD4k5k8GiDE71opbxr), then said "Yes" to a two-model trial: rig only the people nearest the camera, keep the shader crowd beyond.

## Done (all types, 2026-12-20 afternoon)

Matt (16:08 UTC): "Go ahead and rig the other NPC types."

- **15 more fal people** (`tools/environment/prompts.json` `crowd_hiker` ... `crowd_guard`, the `CROWDS` set and `CROWD` template in `generate.py`: a gender-neutral T-pose prompt that lets caps, packs and cameras stay flat on the body). Types 1-12 and 14-16 (`assets/standalone/people/rigged_<T>.*`), so every type anyone wears is rigged. Type 17 (the old reserve owner's outfit) is worn by nobody in the Zig game and was skipped. Sources and references in project files `fal-stage/crowd/`. fal spend about $6.90 (15 x $0.08 + 15 x $0.38).
- **Masks per type** (`crowd.py` `BALD`, `NO_HAIR`, `HATS`, `DRESSES`, `SHORT`, `CHILDREN`): the shirt color is read from the front of the chest off the middle (long hair, packs and cameras), shorts and skirts from just below the waist, dresses have no pants, a child's face sits lower, bald heads and the boy (cap down to the collar) get no hair tint, and under a hat the hair is the back of the head below it and never a pixel nearer the hat's or shirt's color. Check with `view_masks.py` in project files `agent-shots/2026-12-20-rigged-crowd-all/` (front/back of albedo, shirt, pants, hair).
- **Loaded with the park** (`Library.rebuild`): every rigged model is fetched with the park's placements on the Godot host, not when the first person walks up.
- **Nearest first** (`Library.riggedCut`): each frame records the squared eye distance of every person who could be rigged; the next frame's cut is the `rigged_cap`-th nearest, so the skeletons go to the nearest people instead of the first in entity order. The 10% hysteresis applies to the cut too, and the cap is still a hard limit. People out of view or under the camera are not counted (review fix): they go to the crowd's own culling. The cut is one frame old, so a camera jump can rig the wrong few for one frame.

## Done (trial)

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

- All types (2026-12-20 afternoon): `zig build`, `zig build godot`, `zig build test` (exit 0; the log shows one "failed command" line for a park test binary as in the trial, the build still passed), `tests/run_all.sh -q` (ENGINE PASS), Godot Showcase shots of the main street at 1280 x 720 (`--views` with cameras `[215.0,4.6,110.0,7.0,0.0,0.18]` fov 28 and `[215.0,4.6,100.0,7.0,3.14,0.18]` fov 30).
- Trial: `zig build`, `zig build godot`, `zig build test` (1,298 of 1,298; one earlier run had a park test binary fail under load with seed 0x2d38cb69 and its output was lost, a full rerun of that binary passed), the `tests/engine.sh` scenarios (ENGINE PASS), `data/` unit tests, `tools/agents/status.sh --check-claims`. `tests/godot_host.sh` not run.
- Pictures: `tools/models.sh PACK`, then `tools/godot.sh --xvfb --mute --showcase --models PACK --size 640x360 --fixed-size --shots DIR --views VIEWS.json` with cameras such as `[225.3,4.6,109.0,4.5,-1.57,0.15]` (a ranger's path in the Showcase).

## Review

All types (subagent, 46c26493): no blocker. Fixed: people off screen used up the cut. Open, low: one-frame stale cut after a camera jump; a person drawn twice in a frame is counted twice (as before).

Trial: 
Independent review (subagent, 76dbe20f): no crash or correctness blocker. Fixed: a standing person's head turned up to 1.1 rad too far (heading now set to the person's yaw). Open, low: visible swaps between rigged and shader models near the cap (cap in entity order, not by distance), when a person stops for a gesture, and at the 10% hysteresis; the rigged model loads on first approach in a frame (the owner preloads, these do not); a rebuilt `scenery.dpz` would bake `rigged_*` LODs (skin kept, unchecked).

## Left

Next thread (coordinator, 17:29 UTC: fix all three, within Matt's ask):

1. **One shared clip set.** Each `rigged_<T>.glb` copies owner_park.glb's 65-joint skeleton, bind matrices and 27 clips (`crowd.py` `build`, "byte for byte"). Make `models.zig` `load` (the `owner_rig` branch near `rigged_person`) take the rig and clips from `assets/people/owner_park` for keys starting `people/rigged_`, then drop `animations` from `crowd.py`'s output (keep the skin and inverse bind matrices, which match the owner's) and rebuild the 17 GLBs from the sources in project files `fal-stage/crowd/` (polo = type 0, ranger = 13). Expect about 0.3 MB each instead of 1.9.
2. **Sundress (5) and cardigan (11) hair.** Their hair barely took the mask (1-2% of vertices). Sundress: under the wide brim the reference from the back of the head picks up the hat; try a reference from the hair below the brim at the back (y .70-.80, z behind the neck). Cardigan: bob hair reaches y about .82 but the no-hat window starts at .90; a per-type window (long hair) fixes it. Check with project files `agent-shots/2026-12-20-rigged-crowd-all/view_masks.py OUT.png rigged_5.glb rigged_11.glb` (needs the matching .png beside each glb).
3. **Mechanic (14) stripe.** The ochre stripe across the chest and sleeves baked as blotches on the shoulders (nearest-source-vertex color bake in `remesh` across the reduced surface). Either bake by projecting each texel along the normal onto the source surface instead of nearest vertex, or regenerate the reference without the stripe (`prompts.json` `crowd_mechanic`, then `generate.py STAGE ref/mesh crowd_mechanic`, about $0.46).

Commands: `source ~/.config/dinopark/env; uv run -q --with numpy --with scipy --with pillow --with xatlas python tools/people/crowd.py /mnt/project-files/fal-stage/crowd/crowd_<name>.glb <type> assets/standalone/people`. In-game check: `tools/models.sh /tmp/pack.dp` then `tools/godot.sh --xvfb --mute --showcase --models /tmp/pack.dp --size 1280x720 --fixed-size --shots DIR --views VIEWS.json` with camera `[215.0,4.6,110.0,7.0,0.0,0.18]` fov 28 (the Showcase main street, crowded). Godot in a cloud thread: unzip `/mnt/project-files/tool-cache/Godot_v4.7-stable_linux.x86_64.zip` and link it as `~/.local/bin/godot`. Tests: `tests/run_all.sh -q` (about 10 min) and `zig build test` (about 15 min).

Earlier notes:

- Matt's look at the pictures (project files `agent-shots/2026-12-20-rigged-crowd-all/`).
- Each rigged GLB carries its own copy of the owner's 27 clips (1.9 MB each, 32 MB for the 17). Sharing one clip set needs the loader to take the rig from the owner's file.
- The sundress and cardigan hair stays as baked (the masks found little hair); the mechanic's ochre stripe baked as blotches on the shoulders.

- Gestures, sitting and passengers on the skeleton (needs clips: the owner has sit and wave but the crowd has seven gestures).
- Foot IK on slopes and stairs (the owner has it, the crowd does not use it).
- A shared body-only skeleton or a baked bone-pose texture if the cap is raised.
- Timing on dellpc (High/Ultra) and mjapc (Low).
