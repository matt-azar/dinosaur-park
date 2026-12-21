# Hunting and survival comparison

[The results ledger](../../../tests/fixtures/comparison/hunt-survive.psv) covers 55 checks against 0.3.1 at `0ac406c5`. The ledger records 30 matches, 23 corrections and two intentional differences. The paired checks include the eight original hunting and survival leads.

## Route exercised

- Started a reserve on seed 1002, visited all seven kinds of outpost and read the relay card. Took one round at 39 spares, returned for the remainder, recovered four radio parts and reopened notes across a save. Used the station truck and checked a second trip after evacuation.
- Called the helicopter, saved on the pad, missed the first pickup and called again. At 7.01 m boarding failed. At 6.99 m it succeeded. The journal, cabin and herd survived the next run. The truck and personal supplies reset. Compared the original's 437 inbound ticks, 0.55 idle rotor and 284 departure ticks at 15 Hz. Existing longer approach timers still load. The standalone approach uses deterministic waypoints.
- Used the park owner at 23 venues, walked and swam, tried a lookout and a camp gate, and recovered after a mauling. Checked resumed aiming, rifle, dart, spear and axe progress and the death recap. Retained the requested lighter mission HUD and the axe as a weapon.
- At 1280 by 720 on High, checked the relay note, garage, approach and landing. The note showed four wrapped lines and J to put it away. The landing showed the helicopter at 5 m, 4:00 on the pad, 5 of 34 rounds, the crosshair and F to board. The first side camera was obstructed. The alternate yaw of 1.57 showed the airframe on the pad. The compact Clay meter check and native camp captures now show all digits of 100.
- Followed each owner model across a bank, into a swim and back to land. Side captures show the reserve rifle moving to its sling. A separate native pass loaded both skinned models and checked their footing at eight headings. The owner can cross a deck junction above a road and reverse on the stairs to a dome without passing through its rail. The enclosed section uses the owner's eyes and restores the selected view outside.

## Camera clearance

The HQ probe faces inward at four distances from the rear wall. In 0.3.1, 0.45 and 1.35 m used the owner's eyes. At 1.70 m the boom extended 1.45 m and at 6 m it extended 4 m. The first native runs failed when the camera returned to the owner's eyes with the 58° chase lens. The new tests check both the position and the restored field of view, the 1.3 m minimum indoor chase distance, the four-meter cap and the return to a full chase outside. The standalone game retains its wider 70° first-person lens. The original used 50°. Live V, Alt press and release, mouse turn and V sequences restored capture on all four saves. The corner and steep bank used the owner’s eyes at zero boom. The room used 1.38 to 1.50 m and the tree 2 to 2.25 m. The mouse turned 0.341 radians horizontally and 0.059 vertically.

## Continuous equipment and combat checks

The `field_route.zig` reserve run uses one inventory, owner and world. It repositions the owner between activity sites to keep each encounter repeatable. The first hip shot missed. Reloading left 5 rounds and 9 spares. The sighted shot at tick 15 killed a goat at tick 16. After an empty axe swing, we moved a second goat across the blade. It was alive at 419 ms and killed once at 420 ms. Eight ordinary trees took 32 swings and gave 32 wood and 16 fiber. The lake crossing took 154 ticks, 90 swimming. The cabin used 30 wood. At tick 170, reading the relay left one note, two wood, 4 rounds, 9 spares and full health.

For Last Patrol we staged a final wounded Deinonychus after clearing the other hunters. The owner fired, reloaded from 5 and 55 to 5 and 54, and shot the last hunter with iron sights. A separate hunt for Jessica switched to darts. It spent one attempt, leaving three, and retained 5 rounds and 9 spares. Both runs used the live mission counts and end conditions. Other tests cover a moving dinosaur just inside and outside reach, a low goat behind a trunk, spread, sight alignment, bolt timing and health loss.

| Mixer replay | Cues observed |
| --- | --- |
| Last Patrol | Rifle at tick 15, kill and objective at 16 |
| Reserve | Rifle at 15, kill at 16, livestock death at 17 without a park alert |
| Jessica | Dart at 23, bolt opening at 28, closing at 38 |
| Managed park | Death alert at 1201, also a park alert on the helicopter kill at 1294 |
| Restaurant | Peter greeted the owner at 1209, using the conversation voice |

The park and counter recordings use the [driving checkpoints](drive-ride.md). The regular native sound suite also passed the camp and gear checks.

## Detection and the survival trials

A single Allosaurus approached from 50 m at 1.5 m/s. We compared the first tick at which it could see or smell the owner. The same 48 results repeated across four wind directions, clear and occluded rays, three stationary postures and a sprint in daylight, darkness and torchlight. Upwind the first stationary detection came at ticks 118, 290 and 386 for standing, crouching and prone. A sprint at night moved from tick 91 to immediate detection with a torch. Even behind cover the downwind approach found the stationary owner on tick 118 in all three postures. The Zig test feeds the same single-precision coordinates as Godot's `Vector3`, including the strict 18.9 m boundary.

We then ran ten unassisted drops per posture on each of seeds 1002 and 1003 in both engines, with 128 cells and a 480 s limit per drop. Every detected owner in this sample was bitten and died. The median times include surviving drops at the observation limit.

| Posture | 0.3.1 deaths | Zig deaths | Median first bite, 0.3.1 | Median first bite, Zig |
| --- | ---: | ---: | ---: | ---: |
| Standing | 16/20 | 18/20 | 96.13 s | 49.00 s |
| Crouching | 18/20 | 16/20 | 50.53 s | 52.40 s |
| Prone | 13/20 | 14/20 | 181.13 s | 118.83 s |

The spawn cell agreed in 54 of 60 trials. The nearest predator species agreed in only three. For example, the first drop on seed 1002 was at cell (60, 92). Both engines had 19 predators. The closest started 34.56 m away in Godot and 5.38 m away in Zig. These limited trials do not isolate posture from the placement, time of day or movement of wild animals. We kept the measured sight and scent rules.

## Changes that affect play and saves

Hands and shot progress track real control time even while world time is paused. Walking, hunger and the world still use fixed simulation ticks. Blocking menus stop live control input. Sleep borrows 4× speed and returns to the selected speed on waking. The optional `TIME`, `BULS`, `SWAY` and `HUNT` records preserve timing, aim and per-species trophies. Older saves without them can still be read. Snare placement now uses the wooded catch rate and seeded delay, so new hunts can follow different random outcomes. Fences preserve paving. A camp gate uses one panel and can stand at the water's edge. A park gate retains its own clearance rules.

- Keep the quieter HUD requested for human missions and reserves. The Clay panels retain warnings, aiming and ammunition state, interaction keys and the current target. The reload popup and persistent key list remain removed.
- The 0.3.1 axe was a weapon. The standalone version checks a broader downward arc within 2.4 m for low targets. One nearest contact counts when the blade lands. A tree trunk, wall, terrain or closed fence stops the blade. The woodcutting mark comes from the start of the swing, so a harvest can still complete if the intended tree remains.
- Dead livestock no longer block cabin placement. A kill under the footprint still yielded two portions and one trophy after a save and reload. We retained the check on live animals so they have time to move clear.
- Clothing picks up dirt while crawling and washes in the water. This effect starts clean on reload and adds no data to the save.

## Repeating the measurements

Use an isolated profile and the [testing setup](../../testing-flags.md). Set `ref` to an imported 0.3.1 project and `out` to an empty scratch directory. The Godot probe edits only a temporary copy. The five stock reference runs are `camptest`, `foraytest`, `hittest`, `outposttest` and `rifletest`. The walk and hunt checks also use `walktest`, `preytest` and `swimpreytest`.

```sh
python3 tools/comparison/reference.py "$ref" --probe tools/comparison/field.gd --marker "FIELD PROBE PASS" -- --brushtest --reserve --cells=128 --speed=0
python3 tools/comparison/reference.py "$ref" --probe tools/comparison/field.gd --marker "FIELD PROBE PASS" -- --brushtest --cells=128 --speed=0
zig build test -j3 --summary all
python3 tools/comparison/probe.py tools/comparison/field.zig "$out/field" -O Debug
"$out/field" "$out"
mkdir -p "$out/route" "$out/bank" "$out/eyes"
"$out/field" "$out/bank" --bank
"$out/field" "$out/eyes" --camera
python3 tools/comparison/probe.py tools/comparison/field_route.zig "$out/route-check" -O Debug
"$out/route-check" "$out/route"
python3 tools/comparison/probe.py tools/comparison/listen.zig "$out/listen" -O Debug --audio
"$out/listen" assets "$out/route/patrol.save" "$out/patrol.f32" 0 72 129 3 15 12 0 0.6 fire
"$out/listen" assets "$out/route/reserve.save" "$out/reserve.f32" 0 72 129 3 19 12 0 0.6 fire
"$out/listen" assets "$out/route/darts.save" "$out/darts.f32" 0 72 193 3 21 12 0 0.6 dart
python3 tools/comparison/probe.py tools/comparison/survival_probe.zig "$out/survival" -O Debug
for seed in 1002 1003
do
    for stance in stand crouch prone
    do
        python3 tools/comparison/reference.py "$ref" --probe tools/comparison/survival_probe.gd --marker "SURVPROBE summary" --timeout 1300 -- --brushtest --reserve --stock --cells=128 --seed="$seed" --speed=8 --survivalprobe=10,"$stance"
        "$out/survival" --cells=128 --seed="$seed" --survivalprobe=10,"$stance"
    done
done
```

The probe produces `relay.save`, `garage.save`, `approach.save` and `landed.save`. For the native shot list, use `--ticks 0 --size 1280x720 --quality high`. A player view can use `[{"name":"player","hud":true,"light_time":0.51}]`. The alternate landing view uses `[{"name":"side","camera":[181,6.2,231,12,1.57,0.37],"light_time":0.51,"advance_ticks":4}]`.

The bank run also emits side-view lists for both outfits. The camera run saves `corner`, `foliage`, `indoor` and `slope`. These checkpoints start with no pending input. The variants ending in `-pair.save` queue two view changes. Capture the initial frame, advance two ticks and then four more. For live captures alternate the view key, hold and release the free-pointer control, then turn before toggling the view again. Confirm that capture returns and the next turn uses the new mouse movement.
