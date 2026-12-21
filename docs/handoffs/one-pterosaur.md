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
- Hang fix (56ca6995): at its lowest height over trees or water it counted as grounded and hung in place. Now superseded by the glider model below, which keeps flying there (it flaps when down on water or treetops). Test: "low over water it cannot land on".
- Glider physics (Matt, 2026-12-20: "more like a glider rather than a helicopter. Use real glider physics."): `owner_motor.Wings.glider` (`owner_motor.Glider`) selects a point-mass fixed-wing model in the shared `glide` (the helicopter passes no glider and is unchanged, drive parity 21/21). Lift and drag from airspeed (C_D0 0.028, span efficiency 0.8, aspect 10), lift tilted by the bank turns it, gravity trades height and speed. Figures for 250 kg, 10 m², 10 m span: best glide about 15:1 near 21 m/s sinking about 1 m/s, stall about 16 m/s, W dives to about 34 m/s and zooms back up, S slows to about 16 m/s, 46° bank turns 180° in about 6 s. Space leaps (6.5 m/s forward, 4.5 up) and flaps: power 8 kW in cruise, a 24 kW burst near stall that also bears up part of its weight (thrust up to 5,000 N, tilted up as much as 1.2 rad when slow), and for 3 s after a takeoff the full burst at any speed, easing to cruise over the next 3 s (`Glider.launch`, set from the flight's clock in `played_flight.step`). Matt (2026-12-20, "doesn't generate enough lift to take off"): with 16 kW and 3,000 N it fell back after the leap and needed about 90 m of clear run, and W with Space never left the ground. Now, holding Space, it never touches down again, is 10 m up within about 40 m and 25 m up after 6 s, then climbs about 2 m/s in cruise. Flapping holds the wings high: W flattens them only halfway, and not near stall, so W with Space still climbs. Power is spent over at least 4 m/s, so it cannot hang in the air on cruise power. C (Descend) folds the wings (Matt, 2026-12-20: "rapidly descend, as opposed to just point the glider-nose down"; it used to keep 70% of its lift and sink 4 to 7 m/s): lift x0.2, extra drag 1.2, so it drops about 16 m/s, steeply, losing its forward speed. Near the floor it sinks no faster than 2 m/s plus 1.2 m/s a meter of height left, braking at up to 2 g, so it lands softly. Let go of C high up and it must dive to regain flying speed. Test: "Descend drops it fast and it lands softly". It lands when it touches walkable ground without flapping. Pitch damping and pull-up in banks stand in for the animal's own corrections. At the map edge it turns along the edge. Obstacles (Matt, 2026-12-20: "its forward momentum is instantly stopped" near trees and buildings): the helicopter still treats any built cell as 9 m tall and a tree as a 10 m wall, but a wing (`owner_motor.groundFor` with `wing`) flies through tree crowns, meets a building only up to its drawn roof (`owner_chase.roofHeight`, from `roof_heights`), ignores built cells with no building, and against a wall glances off and slides along it at the same speed instead of stopping (square into a corner it turns back). Test: "low over a wood it flies on through the trees".
- Thermals (Matt said yes, 2026-12-20): `src/world/thermals.zig` is a deterministic field with no saved state. One possible thermal per 320 m square, each living 150 s, present in 55% of squares. Core 2 to 5 m/s, radius 80 to 150 m, bell-shaped (Allen's profile). They fade out below 25 m above ground and in the top 30 m under the ceiling (sea level + 140 m). Heating is zero before about 7:30 AM and after about 7 PM, less under cloud, none in rain, more in dry weather. `owner_motor.soar` flies in moving air (airspeed is taken against the updraft), so the glider climbs by circling in one. `owner_motor.sky(s)` gives the time and weather. The animal HUD shows "Rising air 2.4 m/s" in sage or "Sinking air" in warm when the air moves 0.3 m/s or more (`played_flight.risingAir`). Measured: circling 65 m out in a 2.7 m/s core at a 0.6 bank, it climbs while sinking about 1.6 to 1.9 m/s through the air. The AI flyers' routes don't use thermals.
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

- Thermals: "played flight: circling slowly in a midday thermal it climbs without flapping" and "thermals: none at night or in rain..." (both reached through `played_flight.zig`'s test block). `zig build test` has no filter option: to run one area, add a temporary filtered `addTest` of the `root` module in build.zig and don't commit it.

- `tools/models.sh` filters (model_test, wild_skin, wild_wings, dino_rig_test, ...): 36 passed, 2 skipped.
- `zig build test`: 1,337 of 1,338. The one failure, the UI diff of the finances, notices and manager windows, fails the same on clean origin/dev (ed63d685).
- `tests/run_all.sh -q`: as above (only the UI diff).
- Pictures: `park showcase`, then `park commands` with a take and `animal.input` lift script, then `tools/godot.sh --xvfb --shots DIR --views VIEWS.json`.

## Left

- Not added: ridge lift, thermals for AI flyers, a flare that slows it before touchdown (it lands at flying speed), flapping stamina.
- `tools/models.sh --check` failed on 2026-12-20 ~12:00 UTC in "all embedded meshes and images decode" (InvalidVertex) after other threads' new embedded assets (trees item-183, nest and egg); not from this item.
- Recordings: project files `agent-shots/2026-12-20-one-pterosaur/quetzalcoatlus_walk_fly.mp4` and `quetzalcoatlus_take2.mp4` (Godot movie mode `--write-movie` with real key presses through libXtst on the xvfb display).
- `tools/environment/model.py`, `generate.py` and `prompts.json` still name the old `quetzalcoatlus_flight` generation. That folder is claimed by item-178, so they were left. Remove them once it is free.
- Not flown by hand on a GPU.
- `assets/models/pterosaur.hits` is an old Godot file and was not rebuilt.
