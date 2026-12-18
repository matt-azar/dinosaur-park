# Hunting and survival comparison

[The results ledger](../../../tests/fixtures/comparison/hunt-survive.psv) covers 55 checks against 0.3.1 at `0ac406c5`. The first pass recorded 16 corrections, 24 matches, one intentional change and 14 partial comparisons. A partial comparison names the missing variation even where the measured problem was corrected.

## Route exercised

- Started a reserve on seed 1002, visited all seven kinds of outpost and read the relay card. Took one round at 39 spares, returned for the remainder, recovered four radio parts and reopened notes across a save. Used the station truck and checked a second trip after evacuation.
- Called the helicopter, saved on the pad, missed the first pickup and called again. At 7.01 m boarding failed. At 6.99 m it succeeded. The journal, cabin and herd survived the next run. The truck and personal supplies reset. Compared the original's 437 inbound ticks, 0.55 idle rotor and 284 departure ticks at 15 Hz. Existing longer approach timers still load. The standalone approach uses deterministic waypoints.
- Used the park owner at 23 venues, walked and swam, tried a lookout and a camp gate, and recovered after a mauling. Checked resumed aiming, rifle, dart, spear and axe progress and the death recap. Retained the requested lighter mission HUD and the axe as a weapon.
- At 1280 by 720 on High, checked the relay note, garage, approach and landing. The note showed four wrapped lines and J to put it away. The landing showed the helicopter at 5 m, 4:00 on the pad, 5 of 34 rounds, the crosshair and F to board. The first side camera was obstructed. The alternate yaw of 1.57 showed the airframe on the pad. The compact Clay meter check and native camp captures now show all digits of 100.
- The combined native subset passed 128 checks. A separate pack with both current owner models passed five checks. The native sound suite passed 38, including camp and gear events. These checks do not establish a side-by-side audio mix or every animation angle.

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

Hands and shot progress track real control time. Walking, hunger, field work and the world still use fixed simulation ticks. Pausing or displaying a blocking panel stops active input. The optional `TIME`, `BULS`, `SWAY` and `HUNT` records preserve timing, aim and per-species trophies. Older saves without them can still be read. Snare placement now uses the wooded catch rate and seeded delay, so new hunts can follow different random outcomes. Fences preserve paving. A camp gate uses one panel and can stand at the water's edge. A park gate retains its own clearance rules.

## Repeating the measurements

Use an isolated profile and the [testing setup](../../testing-flags.md). Set `ref` to an imported 0.3.1 project and `out` to an empty scratch directory. The Godot probe edits only a temporary copy. The five stock reference runs are `camptest`, `foraytest`, `hittest`, `outposttest` and `rifletest`. The walk and hunt checks also use `walktest`, `preytest` and `swimpreytest`.

```sh
python3 tools/comparison/reference.py "$ref" --probe tools/comparison/field.gd --marker "FIELD PROBE PASS" -- --brushtest --reserve --cells=128 --speed=0
python3 tools/comparison/reference.py "$ref" --probe tools/comparison/field.gd --marker "FIELD PROBE PASS" -- --brushtest --cells=128 --speed=0
zig build test -j3 --summary all
python3 tools/comparison/probe.py tools/comparison/field.zig "$out/field" -O Debug
"$out/field" "$out"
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
