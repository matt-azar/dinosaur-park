# Rigged people near the camera

Status: open (motion-captured walk on dev; Matt's look and dellpc timing left)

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

## Done (crowd's own meshes, 2026-12-20 evening)

Matt (18:13-18:15 UTC): "The skeletonized NPCs look completely deformed" and "The NPCs transitioning from their non-skeleton models to their skeleton models often change every aspect of their appearance ... their appearance has to be as similar as possible before and after."

- **The rigged people are now the crowd's own meshes** (`tools/people/crowd.py`, rewritten): `rigged_<T>.glb` is `people/<T>.glb` (same vertices, texture, shirt/pants colors, hair flag and skin mask, by reference) plus a skin. The 17 fal people of the trial are retired (their sources stay in project files `fal-stage/crowd/`). Files are about 0.12 MB each, no textures of their own.
- **Skeleton fitted per body**: the owner's 65 joints keep their names and rotations, their lengths follow the crowd's limb data (hip, knee, shoulder, elbow and neck heights, shoulder width, the head to the top), so children get a child's legs. Bound with the limbs along the crowd's (arms down). Weights from the owner's mesh posed the same way, kept to the limb the crowd data names; arms by distance to their three bone segments.
- **A human walk, not the owner's clips** (Matt, 20:17 UTC: "That is not what humans look like when walking"). Measured on the owner's skeleton, the Quaternius clips are a game stance: the idle stands with the feet 39 cm apart and 36 cm wide, knees bent 20 to 27 degrees and arms bowed out; the walk lifts the thigh to 44 degrees with the knee at 88. `src/presentation/animation/crowd_gait.zig` (`Body`, on `Asset.crowd_body`) turns the bind pose's joints by normative gait curves (hip 30 to -9 degrees, knee 5 in stance to 60 in swing, ankle, arms at 0.6 of the hip against it, elbows 10 to 20, pelvis bob 1.4 cm and turn, chest counter-turn), scaled by the crowd's thigh swing (`people.Motion.stride` / 0.42) and timed by its phase, lined up so the crowd's left thigh is forward at the same moment. Standing is the crowd's own pose exactly. No owner rig or clips are used for the crowd any more.
- Earlier the same evening (36af8e6f): rigged files without clips taking owner_park's rig, a closest-point texture bake and sundress/cardigan hair masks for the fal people. The first part carries over; the rest went with the fal people.
- Posed checks: the script in project files `agent-shots/2026-12-20-rigged-crowd-own/` (`gait_view.py OUT.png rigged_<T>.glb...`: six phases of the walk from the side and one from the front, the same math as `crowd_gait.zig`; `pose_check.py` shows the old owner clips).

## Done (motion-captured walk, 2026-12-20 night)

Matt (21:08 UTC): "The new skeletonized npc walk is too stiff." The hand-written gait curves are gone.

- **Source**: 14 takes from the CMU Graphics Lab Motion Capture Database (mocap.cs.cmu.edu, "free for use in research and commercial projects worldwide", B. Hahne's BVH conversion mirrored at github.com/una-dinosauria/cmu-mocap): subjects 7, 8, 16, 35, 2 (walks from slow to brisk, runs 35_17 and 02_03) and 91 (normal and slow walk). Credited in `assets/people/CREDITS.md` (CMU asks for no credit outside papers; a line on the in-game Credits screen would need a `title.credits` row in `tests/fixtures/uidiff/accepted.tsv`, left for Matt).
- **`tools/people/walks.py`** (with `tools/people/bvh.py`): fetches the takes, finds the steady straight strides (right thigh furthest forward to the next), turns each to face +Z, resamples 32 keys, averages the strides and closes the loop. Each crowd bone points where the actor's bone points. The trunk (pelvis, spine, neck, head, clavicles) keeps the body's own posture and takes only the actor's movement about their mean, the pelvis carries the actor's sway and surge. Writes `src/presentation/animation/crowd_walks.bin` ("CWK2", 75 KB, layout in the tool's docstring).
- **Walkers**: ten sets of takes, slow to brisk and a run: five adult (by actor), two senior, two child, one heavy build. `crowd_gait.Body.walker(kind, seed)`: types 8-9 child, 10-11 senior, width over 1.12 x height heavy, the gait seed (`look.x` bits 7-10) picks the actor.
- **`crowd_gait.zig`** samples on the crowd's own phase and stride (`people.Motion`): the takes start where the crowd's right thigh (negative X) is furthest forward, the crowd's phase π/2, so cadence and step timing are the crowd's. The two takes either side of the stride blend; below the slowest the walk is played shorter (all turns scaled toward the standing pose), above the briskest walk it blends into the run from stride 0.48 (the crowd's own run starts at 0.46). Stride 0 is the crowd's standing pose exactly, as before.

## Done (walk rework, 2026-12-20 late night, second pass)

Matt on the first mocap pictures (front view of the senior): "Does this look to you like how a normal person walks? ... Watch the walk in a screen record." It did not: legs splayed with the swing foot flicking out, knees knocked in, arms flared, both hands in front of the body, knees bent like a march. Every cause was in the mapping onto the crowd bodies, not in the takes:

- **The fitted joints of the crowd bodies are not good enough to read a limb's direction from** (clothes and packs: thigh and upper arm lines up to 15° off sideways and 33° front to back, shoulder joints up to 17 cm behind the mesh arm). So `walks.py` treats thighs, calves, upper arms and forearms as hanging straight down in the bind pose (`DOWN`), and `crowd_gait.Body.init` corrects per body only what is reliable: the legs sideways (hip to ankle line) and the forearm by one figure for all (`forearm_lean` 0.26 rad forward).
- **`tools/people/crowd.py`**: `over()` moves the hip and shoulder joints front to back onto the mesh limb. All 17 `rigged_<T>.glb` regenerated.
- **Step width** is set, not inherited: crowd hips are narrower than the actors', so the legs are turned at the hip until the mean ankle separation is at least `STEP_WIDTH` 0.14 leg lengths (feet no longer cross on a line). `ARM_CLEAR` 5° keeps the arms off the body.
- **Feet on the ground at runtime**: the lowest ankle or ball joint is put back on its bind height each frame for each body (the first pass baked it for `rigged_0` only).
- **Longer strides come from the hips alone** (`longest` 1.3): the crowd's normal stride (0.42) is longer than most takes (0.33 to 0.475), and scaling every turn bent the knees to 90° (the takes have 67 to 75°) and overswung the arms.
- **Takes dropped**: 82_12 (happy walk, arm fling), 17_08 (heavyset, caricature arms), 91_21 (aching walk: seniors crept on bent knees at slow strides). Seniors now use 91_27, 08_04 and 07_03.
- Checked by watching: `walk-all-types.mp4` (every type from the side on a treadmill with floor marks at walking speed, front and three-quarter; last row a senior at a slow stride), frame strips of slow strides (0.2, 0.3) and runs (0.55, 0.62), and a game sequence on the Showcase street. Pictures and the recording: project files `agent-shots/2026-12-20-mocap-walk/` (`walk_view.py` and `video.py` there draw the same math as `crowd_gait.zig`).
- Rule kept from this: look at front views and a moving recording of every type before showing a walk, not side stills of one body.

## Left

- Matt's verdict on the reworked walk.
- The swap between shader crowd and skeleton still changes the leg shapes a little (the shader crowd swings straight limbs); the timing matches.
- No foot IK: on slopes and stairs feet follow the pelvis as before. Feet slide slightly when a person's stride is far from a take's (the walk is scaled, not solved).
- Gestures, sitting and passengers on the skeleton; dellpc and mjapc timing (sampling is about 19 joints of two takes a person, far cheaper than the owner rig).

Earlier plan (done above): mocap walk cycles retargeted onto the fitted skeleton, sampled on the crowd's phase.

Commands: `uv run -q --with numpy --with scipy python tools/people/crowd.py 0 1 ... 16` (after any change to a crowd mesh `people/<T>.glb` or to the owner's skeleton), then `uv run -q --with numpy --with scipy python tools/people/walks.py [CACHE_DIR]` (rebakes the walks against `rigged_0`). In-game check: `tools/models.sh /tmp/pack.dp` then `tools/godot.sh --xvfb --mute --showcase --models /tmp/pack.dp --size 1280x720 --fixed-size --shots DIR --views VIEWS.json` with camera `[215.0,4.6,110.0,7.0,0.0,0.18]` fov 28 (the Showcase main street, crowded). Godot in a cloud thread: unzip `/mnt/project-files/tool-cache/Godot_v4.7-stable_linux.x86_64.zip` and link it as `~/.local/bin/godot`. Tests: `tests/run_all.sh -q` (about 10 min) and `zig build test` (about 15 min).

Earlier notes:

- Matt's look at the pictures (project files `agent-shots/2026-12-20-rigged-crowd-all/`).

- Gestures, sitting and passengers on the skeleton (needs clips: the owner has sit and wave but the crowd has seven gestures).
- Foot IK on slopes and stairs (the owner has it, the crowd does not use it).
- A shared body-only skeleton or a baked bone-pose texture if the cap is raised.
- Timing on dellpc (High/Ultra) and mjapc (Low).
