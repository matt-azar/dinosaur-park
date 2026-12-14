# Collision pass

Status: done (vehicle stage finished 2026-12-14, 144519d; waiting for review)

2026-12-14 · `dev` · Matt chose a fresh thread to redo the outside agent's lost collision work (its plan and the interrupted results are in [the animation handoff](animation-overhaul.md)). The concept note is the bullet "A dinosaur's whole body stays off the fences" in [Movement](../concepts/movement.md).

## Done

- **`3051091` Dinosaur bodies (steps 2 and 3 for dinosaurs).** A dinosaur is three rectangles in the library (`Shape` in `native/src/map.zig`): the trunk, and the neck with the head and the tail, hinged at their joints. Every move is swept against the fence edges near it (`Map.bodyStep` / `sweepAmong`, samples of at most `BODY_STEP` 0.4 m for any point of the body, turns counted) and stops where a fence would go further into the body than where it set out. Necks and tails bend away up to 1 rad and ease back straight. The bends are in the row and in saves (`"bend"`) and the model draws them. `freeBody` sets down a dinosaur found over a fence. Swimmers and waders head only for banks their body fits on. Map kernel version 11, animal kernel 8. Reused: the map's fence edges and gate rules (`gatherFences`, the `BODY_ALL` / `BODY_GATES` / `BODY_OPEN` modes), the dinosaur rows, the walk's existing stride loop. No change to guests or to who yields to whom.
- **This push.** The drawing trim below (`fence_seen` in the dinosaur row, animal kernel version 9), docs, and `--medtest` reads its guests through `Game.live` (a guest who left was freed, and the typed read stopped the test with an error every frame when a stage ran long). Full suite 115 of 115.

## Measured

**The long-dinosaur regression** (`--demo --containtest`): Brachiosaurus nose past the fence 10.82 m before, tail 4.37 m, both **0.00 m** now, trunk 0.00 m, the drawn skin 0.00 m, walking and running in 0.5 s and 0.05 s frames. 59 of 60 runs arrive. One caught in a corner gets out.

**40-day reserve runs** (`python3 tools/test/reserve_runs.py --days 40 --seeds 1-4`), before on `a47825f` (same simulation as `32ead64`), after on `3051091`. Runs repeat exactly, so the differences are the change's, but one small change sends each run down another path, so single seeds swing a lot both ways. Logs in the project files, `collision-review/`.

| Seed | Kills before / after | Deinosuchus | Spinosaurus | Allosaurus | Deinonychus | Tyrannosaurus | Quetzalcoatlus | Day 40 herbivores / carnivores / livestock |
|---|---|---|---|---|---|---|---|---|
| 1 | 794 / 767 | 673 / 623 | 9 / 2 | 47 / 61 | 27 / 38 | 24 / 28 | 14 / 14 | 934 / 114 / 95 then 379 / 150 / 182 |
| 2 | 757 / 638 | 629 / 489 | 5 / 1 | 69 / 86 | 25 / 12 | 14 / 32 | 15 / 18 | 353 / 59 / 199 then 886 / 122 / 189 |
| 3 | 555 / 538 | 386 / 416 | 20 / 7 | 55 / 35 | 51 / 47 | 27 / 21 | 13 / 10 | 315 / 164 / 207 then 179 / 81 / 240 |
| 4 | 333 / 567 | 183 / 433 | 10 / 5 | 49 / 87 | 44 / 16 | 28 / 10 | 18 / 16 | 142 / 97 / 231 then 225 / 85 / 251 |
| All | 2,439 / 2,510 | 1,871 / 1,961 | 44 / 15 | 220 / 269 | 147 / 113 | 93 / 91 | 60 / 58 | |

- **Totals barely moved** (+3% kills, Deinosuchus +5% and still about three kills in four). Single seeds swing both ways (seed 4 +70%, seed 2 -16%), as expected of runs that part ways.
- **Spinosaurus kills fell in all four seeds** (44 to 15) and its numbers on day 40 from 50 to 27. The only shift with one direction. Looked into in the vehicle stage: **not a bug, and not the bodies.** See "Spinosaurus kills in the reserve runs" below.
- **Died out:** before, Thescelosaurus (seed 3, day 23) and Stegosaurus (seed 4, day 32); after, Quetzalcoatlus (seed 1, day 36). No script errors in any run.

## Choices to review (mine, not confirmed by Matt)

- **Bendable neck and tail instead of rigid capsules.** Rigid long bodies got stuck in narrow strips and corners and could not climb out of ponds. Bends go up to 1 rad (`BODY_BEND`). The shapes are rectangles (the library's `Shape` has a `round` for rounded ends, 0 for dinosaurs).
- **Side widths count up to 0.75 m** (`Dinosaur.SIDE_MOST`) so the biggest animals still use a lane of single cells beside a fence. Nose, tail and corners count in full.
- **`freeBody`** looks up to 8 m away in the animal's own region, else tries again 5 s later.
- **Water.** No bank that fits: a swimmer floats 20 to 40 s and looks again, a wader waits 3 s. A Deinosuchus whose bank is too narrow to climb out on strikes from the water's edge when the prey is within 3.4 x size + 4 m.
- **Tests.** `--dinotest`'s Quetzalcoatlus flight check now waits 40,000 ticks (was 20,000): with the new random sequence it had about a 7% chance of no flight in 20,000. Its Deinosuchus ambush check accepts a strike from the water's edge where the bank is too narrow, and adds "no part of it over the fence".

## Vehicle bodies (thread "Add vehicle collision bodies")

### Done

- **`c6e0727` Vehicle bodies.** Every vehicle is a rectangle from bumper to bumper (`Drive.body_shape`, flanks counted up to `SIDE_MOST` 0.75 m as for a dinosaur, so a jeep still uses a lane of single cells beside a fence). Every driven move, rail move, way move and the owner's moves are swept against the fences (`ParkMap.body_sweep`, the dinosaur stage's library call, no new native code). One implementation for all of them, in `Drive`:
  - **Driving:** keeps its whole width off a fence beside its lane where there is room (`_clearance`), takes a gate of one or two sections square on until its tail is through (`_gate_line`), brakes for a fence its arc runs into (`_brake_for_fence`), takes the nearest wheel angle that keeps the body clear (`_steer_clear`) or stops there (`_fenced`).
  - **Held up by a fence:** plans a way round in a few goes (`_plan_round` / `_plan_way`: backing up to 6 m with the wheels turned, then a Dubins way onto its route a little further on, or square through the gate it is making for), else backs off with its nose toward the side with room (`_back_off`). Along the route line (`_on_rails`) it turns where it stands if that keeps it clear.
  - **Near enough:** held up by a fence within half its length plus 2 m of the end of its route, it has arrived (`_near_enough`: a station or stop beside a fence).
  - **No passing a route point from across a fence**, and a vehicle whose next point lies across a fence goes on the line, which plans again from where it is. This fixed the safari truck finishing its tour on the far side of the station's fence and setting out from there.
  - **Set down clear:** a vehicle over a fence at a new route or a halt (put there, a fence built across it) is set down at the nearest clear pose, turned toward where it sets out (`settle`).
  - **Squeezing past:** a layout can be too tight for a body (a bus between a fence and a stop in a 2 m strip in the demo's bus test park). Held up by fences 8 s without a meter of headway, its body counts 0.3 m a second smaller each side (`_give`), its middle never over a fence, until it fits, and grows back 2 s after it is free. `Drive.squeezed` counts them.
  - **Docking:** the garage bay is reached with the same way planner (backing legs included), so the demo workshop's 8 m apron works. A vehicle that cannot dock leaves the bay (`Vehicle._dock`, `dock_stuck`).
  - **Other traffic:** braking for guests, dinosaurs and other vehicles ahead is the existing `_scan`, unchanged. Guests are untouched.
  - **Tests:** `--vehiclebodytest[=TICKS]` (new, `scripts/vehicle_body_test.gd`, in `run_all.sh` as `vehiclebody`); `--busfencetest` counts the body where the simulation has it (`Eased.to`), not the drawn pose between ticks.
- **`1bcb457`** the claim line in `ACTIVE.md`.
- **This push:** the vehicle bullet in `docs/concepts/movement.md`, `--vehiclebodytest` in `docs/testing-flags.md` and `main.gd`'s flag list, the Spinosaurus finding below, the claim line taken out. Full suite 116 of 116.

### Measured

On the showcase, `--showcase --speed=4 --vehiclebodytest=20000` (1,333 game-seconds), flanks counted to 0.75 m, ticks over a fence and deepest:

| Kind | Before (dev 6ffe3a6) | After |
|---|---|---|
| Ranger jeeps | 541 ticks, 1.55 m | 201 ticks, all while squeezing (1 squeeze) |
| Maintenance trucks | 933 ticks, 0.88 m | 220 ticks, all while squeezing |
| Safari truck | 486 ticks, 1.51 m | 2 ticks, 0.02 m |
| Bus | 276 ticks, 0.18 m | 0 |
| Paramedic | 98 ticks (drawn), 1.03 m | 0 |

None stuck either way. Runs part ways after the first difference, so per-kind counts move from run to run (one run had no squeeze at all). The full-width count (a 2.3 m safari truck in a 2 m corridor beside a fence) is reported but not held to.

**Frame cost** (`--showcase --crowd=1000 --framecost=1500`, cloud, headless, three pairs taken in turns, before `dd987a8`, after `c6e0727`): `COST vehicles` 0.14 / 0.19, 0.14 / 0.20, 0.17 / 0.19 ms, so about **+0.04 ms** a frame. The whole frame moved 4.57 / 5.17, 4.61 / 5.35, 5.43 / 5.23 ms, every system by about 10% between runs (the machine, not the change). With the dinosaur stage's 0.05 ms that is about 0.1 ms on the showcase. The reserve has no crews, so vehicles add nothing there.

### Choices made (mine, not confirmed by Matt)

- **Flanks to 0.75 m, bumpers 0.2 m** (`Drive.SIDE_MOST`, `BUMPER`). Counting the full 2.3 m width would shut the wide trucks out of single-cell lanes beside fences that the parks use now.
- **Squeezing** after 8 s held up (`GIVE_AFTER`), 0.3 m a second each side (`GIVE_RATE`), down to its middle. The other ways were a vehicle that waits forever or one moved by hand; a squeeze looks like a brush past a fence post and the stuck count stays 0.
- **Near enough** within half its length plus 2 m of its route's end.
- **Set down** within 4 m, facing as near as it can to where it sets out.
- **Gates:** released once the tail is half its length plus 0.3 m past the gate's line; the gate is approached again only while the vehicle is still before it.
- **The probe's limits:** a body over a fence by more than 0.01 m outside a squeeze fails, and so does 40 s with no headway; `--vbodystrict` fails on any squeeze.

### Left

1. Matt's hands-on check: drive a jeep along fences and through gates (a one-section gate is a tight fit for the long trucks by design), and watch buses at stops beside fences.
2. Squeezes in tight layouts (about one a ranger or maintenance crew in 20,000 showcase ticks): a placement warning for a stop, station or gate too close to a fence would remove the cause. Not started.
3. Vehicle against dinosaur bodies: vehicles still brake for a dinosaur's point (`_scan`), not its rectangles. Not asked yet.

## Spinosaurus kills in the reserve runs

Not a bug. The reserve runs' island has **no fences at all** (counted on the `--reserve --stock` island the runs use), so in them the body code never stops, bends or moves an animal: every sweep finds no fence and returns the whole move, the wedged shuffle and `freeBody` need a fence to act, and `WaterHabitat._lands` finds room on every bank. What 3051091 changed for a reserve animal is the order of the floating-point sums in its moves and turns (the same place to within rounding), and two small bank rules: `_at_bank` (a swimmer close enough to its bank counts as there) and a long neck drinking from a few meters back. Each run repeats exactly, but the first rounding difference sends it down another path, so every figure moves, both ways.

How that was checked:

- **The bank rule** (`_at_bank`, 3 to 5 times in 14 days) put back as it was, 14 days on seeds 1 and 2: Spinosaurus time swimming 27.8% / 27.5% and hunting 1.6% / 1.5%, hunts 24 / 23, kills the same. The drinking rule was not tried alone: it only lets a long neck reach the water when its way ended a few meters short, so it can only add drinks, and it changes nothing about hunting.
- **The kills themselves** (the 40-day logs): its kills of other dinosaurs were 20 before and 7 after, and in seed 4 they rose (2 to 4); the 44 and 15 count goats and pigs too. Nearly all are young Edmontosaurus and Thescelosaurus near the water in the first 20 days, by the two founders and their first young. After day 20 no Spinosaurus kills anything in any run, before or after. Its day-40 numbers follow its breeding (young hatched 18, 19, 27, 19 before and 10, 24, 7, 18 after), and every Spinosaurus that died, died of old age.
- **Four more seeds**, 10 days (where its kills are), before `32ead64` and after `3051091`: Spinosaurus kills 9, 4, 1, 1 before and **10, 5, 2, 7 after** (15 to 24, up in all four). Over the eight seeds' first 10 days: 42 before, 34 after, down in three seeds, level in one, up in four. Logs in the project files, `collision-review/spino-10day/`.

A hunter that kills a few dozen times in 40 days from a line of two founders swings this much on luck. Tuning it, if wanted, belongs to the reserve balance work, not the collision pass.

## How to test

```sh
tools/test/run_all.sh -k 'containtest|dinotest|animaltest|swimprey|behaviortest|herdtest|preytest|straytest|fencetest|foraytest|camptest|reservetest|savetest|nativetest'
tools/test/run_all.sh -k 'movetest|drivetest|bustest|busfencetest|buslinetest|staffbustest|garagetest|walktest|medtest|vehiclebody'
godot --headless --path . --fixed-fps 60 -- --showcase --speed=4 --vehiclebodytest=20000 --vbodylog   # --vbodytrace=KIND,FROM,TO[,EVERY] --vbodymap=X,Z[,R]
python3 tools/test/reserve_runs.py --days 40 --seeds 1-4 -j 4 --out /tmp/reserve-after
python3 tools/test/reserve_runs.py --days 10 --seeds 5-8 -j 4 --out /tmp/spino   # the Spinosaurus check: kill_spin in the KILLS lines
godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --framecost=1500
godot --headless --path . --fixed-fps 60 -- --reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4 --framecost=1500
```

## Frame cost

Cloud container, 4 cores, headless, three runs each way taken in turns, before on `32ead64`, after on this push. Mean frame in milliseconds, and the `COST animals` line (drawing and tick) beside it.

| Case | Before | After | Animals before / after |
|---|---|---|---|
| Showcase, 30 dinosaurs, 1,000 guests | 4.61, 5.26, 5.43 | 4.34, 4.99, 5.34 | 0.80 / 0.84, 0.92 / 0.97, 0.95 / 1.03 |
| Full reserve, 376 dinosaurs, 1,040 goats and pigs | 8.61, 9.84, 9.08 | 9.69, 9.78, 8.69 | 5.97 / 6.76, 6.69 / 6.77, 6.23 / 6.16 |

The added cost is about 0.05 ms a frame on the showcase and about 0.3 ms on average on the full reserve (one pair +0.8, two near nothing), inside the 0.5 ms budget, with the base itself varying by more than 1 ms between runs. Before this push's trim the drawing alone cost 0.5 to 0.9 ms more on the full reserve: the drawn neck and tail asked the library about the fences every frame. Now a dinosaur with no fence within reach at its last step is drawn as it swings (`fence_seen` in the row), and beyond `POSE_FULL` (160 m) it is drawn at the bend the library keeps. Headless timing says nothing of the target machines' frame rates.
