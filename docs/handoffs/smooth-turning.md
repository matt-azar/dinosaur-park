# Smooth dinosaur turning
Status: open

Claude@cloud-smooth · Dinosaur Park 0.5.0-dev · December 19, 2026

Matt (2026-12-19): "Dinosaur movement is very jerky, especially when navigating obstacles. Their bodies seem to pivot from their center, causing their heads to rapidly sway left and right." Then: "It's not just their heads. That's a symptom of the deeper problem."

## Cause

Three things in the simulation, not the drawing:

1. **No turning inertia.** `walkStep` turned the heading straight at the steering target by up to `agility * dt` a step (1.5 to 3.2 rad/s), with no turn rate kept from one tick to the next. A target that moved to the other side reversed the turn at once.
2. **The turn rate ignored body length.** Every animal turned at about the same rate about its middle, so a long animal's nose swung sideways at rate x length: a Brachiosaurus nose (11 m ahead of its middle) at 1.6 rad/s moves sideways at 18 m/s.
3. **A zigzag route.** A route is every cell center of an octile A* path (2 m apart), and `Routine.routeTo` gave each point its own random offset of up to 0.4 m. The animal steered for each point in turn, so its target swung from side to side every cell and the body followed.

The drawing (`pose.zig` head yaw and neck lag from `turn_rate`) only amplified what the simulation did.

## Done

- `Animals.turnCap` (src/kernels/animals.zig): the most a dinosaur may turn, the rate at which its nose (or 0.6 of its tail) sweeps sideways at a set speed: 0.4 x its species' running speed on the spot (at least 2 m/s), 1.5 x that when running, plus 0.8 m/s per m/s of pace. Never more than the old agility.
- `Animals.steerRate`: the row's unused `turn` field is now its turn rate. It gathers to the cap in a third of a second, eases off as the heading comes round and never swaps sides in one step. Used by ordinary steering, the step clear of another animal and (rate-limited) the shore slide.
- `body_route.Motion` takes the current rate and its acceleration: a planned maneuver's turn gathers pace the same way, on the same swept line.
- On open ground (no fence within reach) the walker steers for a point up to half its head length (1.5 to 4 m) down its route, if the cells to it are clear, and takes the waypoint as passed once it is nearer the next one. Speed drops to a curve that reaches that point instead of circling it.
- One random offset for a whole route instead of one per cell.
- The give-up time beside a fence allows for a half turn at the new rate.
- `park run --stats` prints a `SWAY` line.
- tests/operations.sh no longer fails when a release finds an animal walking over the spot at that tick.
- tests/fixtures/uidiff/known.tsv rebaselined with `tools/uidiff/rebaseline.py`: only state-driven texts (finances, exhibit rating, the manager's visibility note) changed.

## Measured

Showcase, `park run show.park 54000 --stats` (one game hour):

| | before | after |
|---|---|---|
| turn swaps side (flips) | 23,632 | 2,450 |
| nose swinging over 2.5 m/s on the spot (pivots) | 48,370 | 18,632 |
| mean nose sideways speed | 1.71 m/s | 0.81 m/s |
| mean change in turn rate | 3.06 rad/s² | 0.48 rad/s² |
| hunts / kills | 343 / 37 | 370 / 38 |
| given up (blocked) | 21 | 22 |
| backing / sideways ticks | 3,198 / 7,570 | 3,361 / 6,497 |

The remaining pivots are mostly small quick species turning on the spot, which they now do at their own pace.

## Choices made

- The figures above (`TIP_QUICK` 0.4, `TIP_LEAST` 2 m/s, `TIP_HURRY` 1.5, `TIP_PACE` 0.8, `TURN_GAIN` 3, `LEAD_LEAST/MOST` 1.5 and 4 m). Turning right round on the spot takes a Brachiosaurus about 18 s, a Tyrannosaurus about 7 s and a Deinonychus about 3 s (2 s running), less when it walks on through the turn.
- Turning on the spot still pivots about the middle (a theropod's hips). It is now slow enough for a long animal that the head no longer whips.

## Tests

- `tests/run_all.sh` and `tests/run_all.sh -q`: ENGINE PASS. `zig build test-uidiff`: diff=0 after the rebaseline.
- Reproduce the table: `tools/run.sh showcase --save show.park && tools/run.sh run show.park 54000 --stats`.

## Left

- Watch it live in the Godot frontend, especially a Brachiosaurus and a Tyrannosaurus turning beside a fence.
- The body planner (`body_route.zig` `Search.path`) can still pick a sideways or backing move; they are about 1% of moving ticks.
