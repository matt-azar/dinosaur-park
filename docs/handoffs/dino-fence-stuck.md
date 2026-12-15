# Dinosaurs stuck on fences

Status: open (grok-26, finishing grok-15; body tests pass, the long probe is next)

Matt, 2026-12-15 06:19 UTC: "Dinosaurs are still getting stuck on fences. The root cause needs to be addressed." At 06:41 he asked for the work to go to the other agents. The Claude thread "Stop dinosaurs getting stuck on fences" found the cause and wrote the probe; its first fix was measured worse and is not on `dev`. This file is where grok-15 starts.

## Done

- The probe, `--dinostucktest[=TICKS]` (`scripts/dino_stuck_test.gd`, hooked in `main.gd`, listed in `docs/testing-flags.md`), and `Dinosaur.blocked_n` (ways given up because the body could not walk them, counted in `_moved`). Each tick every dinosaur on its feet, out of the water and not flying, is weighed: it means to move (a route, or `TO_FOOD`, `TO_WATER`, `PATROL`, `TO_REST`, `HUNT`, `FLEE`, `WANDER`), a fence is within 0.6 m of its body (`ParkMap.body_fence` with the shapes grown 0.6 m), and where it last made 2 m of headway. Time with no intent does not count and does not reset (a way given up and tried again from the same spot is one hold). 15 s with no headway, half of it by a fence, is a hold; a hold of 60 s fails the test. `--dstucktrace=NUMBER` prints that animal's place, heading, speed, state, goal, next waypoint, `blocked_n` and bends every 10 ticks. It is not in `run_all.sh`'s `TESTS` yet: it fails on today's `dev`. Add it there with the fix (`--showcase --speed=4 --dinostucktest=20000` takes about 2.3 minutes in the cloud; a shorter run or a scenario test may be better for the suite).
- Not on `dev`: the first fix, `docs/handoffs/dino-fence-stuck-walker.patch` (applies to `dev` at `e849b74`: `git apply` it, `native/build.sh`, import). Measured worse (below). Read it for what was tried, not as the answer.

## The cause

Every dinosaur in every mode walks through one function, `walkStep` in `native/src/animals.zig` (with `slideAlong` and `shuffle`). Its way comes from `ParkMap.dino_path` (`route.zig`), planned for its middle, cell by cell, with no idea of its body. Its body (`DinoModel.BODY`, three rectangles: a rigid trunk, a neck and a tail each bending up to `BODY_BEND` 1 rad, side widths capped at 0.75 m) is swept against the fences on every move since the collision pass (`3051091`). When the body bars a move, the walker has only these:

1. turn toward its next waypoint the short way (`turnBy`, clamped to its agility), as far as the body lets it;
2. walk on at least 0.15 of its pace even when the waypoint is beside or behind it (`want *= max(0.15, cos)`);
3. slide along the fence, but only with turns that still head toward the waypoint (`slideAlong`);
4. drop the waypoint if its head is within reach of it;
5. otherwise report the way blocked (`DE_BLOCKED`). `Dinosaur._moved` clears `_route`, and the errand (drinking, eating, going home, patrolling, hunting) plans the same way to the same goal again, often in the next tick.

It cannot step back and it cannot turn the other way round. So an animal whose nose or tail is against a fence and whose way needs the barred turn stands there, gives up the way and takes it again for minutes, until it dies of thirst or hunger (the Brachiosaurus Matt lost this morning is one case; the thread "Fix Brachiosaurus starving beside food" saw the same wedge in his park).

Traced cases (`--showcase --speed=4 --dinostucktest=19000 --dstucktrace=N`; maps from `--vehiclebodytest=30 --vbodymap=X,Z,R`):

- **Spinosaurus #59**, cell (67, 82): a 6 m strip between a fence (along z = 160) and the lake (water from z = 166). It stands at the water's edge facing the water, its tail bent to the 1 rad limit against the fence behind it; its goals are all to the west. The short turn is barred by the tail. It creeps forward into the water cell, `mayStep` refuses, `DE_BLOCKED`, the route is planned again: 2,324 times in 173 s. The geometry: with the tail pointing at the fence the joint is 3.9 m from it and the tail 7.6 m long, so it needs a bend of at least 1.06 rad to come round that way. The long way round passes the same pose.
- **Allosaurus #22**, cells (115-116, 48), heading -0.43 rad, nose 2.8 m from a fence along z = 100 just west of its corner at (234, 100). Its route goes round that corner, (117, 49) then (118, 50). Its neck is bent -1 rad against the fence, so the right turn it needs pushes the head into the fence; the walk ahead is barred; `slideAlong` only tries turns toward the waypoint. Way given up 83 times in 195 s.
- Not traced: Tyrannosaurus #21 at (136, 82) (242 s, hunting and going to drink), Brachiosaurus #28 and #29 at (115, 104) and (116, 139), Spinosaurus #13 at (70, 81), Allosaurus #5 and Edmontosaurus #2 in the demo, Allosaurus #22 in Matt's save at (117, 48).

## Measured

`--dinostucktest=20000` (1,333 game-seconds, about 2.8 park days), `--speed=4`, cloud, headless. Matt's save is his autosave of 2026-12-15 05:10 UTC from `mjapc` (18 dinosaurs, some dead; copy it into a test user folder as `saves/<name>.json` and use `--load=<name>`).

| Park | `dev` e849b74: holds, held share, longest | first fix (patch): holds, held share, longest |
|---|---|---|
| `--showcase` (30 dinosaurs) | 10, 3.0%, 242 s (Tyrannosaurus #21); one Spinosaurus gave up its way 2,324 times | 80, 5.2%, 586 s (Spinosaurus #59) |
| Matt's autosave | 2, 1.9%, 248 s (Allosaurus #22) | 21, 1.6%, 164 s (Deinonychus #26) |
| `--demo` | 2, 3.6%, 191 s (Allosaurus #5) | 27, 6.9%, 206 s (Edmontosaurus #2) |

Most holds on `dev` are on the way to drink. The first fix ended the tight give-up loops (ways given up per hold fell from hundreds to one or two) but held animals longer overall.

## Choices made (the first fix only; nothing of it is on `dev`)

- Turn on the spot when the waypoint is more than about 75 degrees off (`FACING` 0.26) instead of creeping on at 0.15 of the pace.
- When the body bars the short turn: step back once for this waypoint (`backMost` = a third of the head's reach, 1.5 to 4 m, at 0.35 of walking pace, at least 0.6 m/s, turning toward the way as it goes), then come round the long way (`spin`), then step back again.
- Nose to a fence short of its waypoint: step back and come at it again.
- Give the way up only after `HOLD_MOST` 15 game-seconds without coming 0.5 m nearer the next waypoint (new row fields `back`, `spin`, `held`, `best`; kernel version 10).
- While stepping back the row's speed is the backing pace, so the model plays a slow forward walk while it moves back (`dino_model.gd` is claimed by the animation work; a backing gait would be its call).

## Why it did not work, and what to do instead (Left, in order)

1. **The script plans the same way again.** With the 15 s give-up every given-up way comes back at once as the same errand to the same goal, so the holds turned into many 15 to 35 s holds. Whatever the walker does, a way given up because the body cannot walk it must not be planned again from the same spot at once. One place for it: `Dinosaur._route_to` (every errand plans through it) could refuse a goal given up from near here in the last minute or so, and the errand pickers (`_go_drink` through `dino_find_water`, `_go_eat`, `_go_browse`, the routine's rest and patrol spots) pass it over. The thread "Fix Brachiosaurus starving beside food" (claim on `dinosaur.gd`'s feeding and drinking errands) is adding "food or water it can't get to is passed over for a while" and its own turning fix ("a long animal facing a fence backs off it, turns to face its way, then walks on") in GDScript. Read its commits first: fold its turning into the walker, so there is one implementation, and make its "passed over" the general rule in `_route_to` rather than a second one.
2. **Ways the body cannot follow at all.** Some places are too tight for the body whatever it does: a 15 to 18 m Spinosaurus cannot face the other way in a 6 m strip between a fence and its lake (its tail needs more than the 1 rad bend). The route planner sends it there anyway. Options, cheapest first: a clearance cost in `dino_path` (`route.zig`), so that a big animal's way keeps a cell or two off the fences where there is room (cells near a fence cost more by the animal's size; it needs a fence-distance field per cell kept current on fence edits, in `map.zig`, which the vehicle thread has claimed for its body checks: ask); goals checked for whether the body fits there facing its way (`ParkMap.body_fits`) before they are picked; and only then anything like a planner that knows the body's heading. A bend over 1 rad for the tail alone is the other lever, but the model draws a bend at one bone, so a bigger bend looks broken (`dino_model.gd`, claimed).
3. **The walker itself.** Keep from the patch what helps: no creeping on while the way is behind (it sent the Spinosaurus into the water 2,324 times), a step back when the nose or tail bars the turn, and the headway rule so a way is given up for a reason. Check each against the traced cases above one at a time with `--dstucktrace`, not only against the totals.
4. **A test that fails on today's `dev`.** The probe on the showcase fails today; it is slow for the suite. A scenario test is better: build the two traced layouts (a 3-cell strip between a fence and water with a long animal facing the water and its goal along the strip; a nose against a fence by its corner with the way round the corner), plus random long animals beside fences, and require each to get where it is going or give the way up cleanly within a time limit, never over a fence. `--containtest` has the pen-building helpers (`_pen`, `_place_clear`, `_body_past`). Put it in `TESTS`, and the probe too if it can be made short.
5. **Reserve balance.** Any change to how animals walk moves hunts. Compare kills over several seeds before and after ("Reserve runs part ways" in `docs/concepts/reserve.md`), and say so in the handoff.

## grok-26 (this run)

The grok-15 stash applied cleanly onto dev `2da2b31` (main.gd and run_all.sh had moved for the play-as-an-animal test; no conflict). One walker, not the first patch: it still creeps at 0.15 while it turns on open ground. It steps back only when the way is behind it and the next half meter is not a step the body can take, then the long way, and a sidestep when backing is barred. A stride into water or through a fence is not taken and does not by itself refuse the goal. The way is given up after 15 s with no 0.5 m of headway, or at once when the next waypoint lies across a fence. `Dinosaur._route_to` then refuses that goal for 60 s while the animal is still within 10 m of where it gave up. A rampage does not step back and does not refuse the cell: the route clears when the body meets the fence so the attack starts. A bank it could not drink at is passed to `dino_find_water` (animal kernel 10, the same bad-bank fields goats already use). Food a mouth cannot reach stays on the 120 s miss list.

## Tests

- Before pushing the probe: import clean, `tools/test/run_all.sh -q` 17 of 17 (cloud, 2026-12-15).
- grok-26, dellpc, checked library, `TMPDIR` on disk, suite lock: `--fencestucktest` and the body set `containtest|dinotest|animaltest|swimprey|behaviortest|herdtest|preytest|straytest|fencetest|foraytest|camptest|reservetest|savetest|nativetest|parktest` (the pattern also ran `busfencetest`, `nativeshow`, `swimpreyres`, `stagedsave`), 20 of 20. Logs: `~/.cache/dinopark-agents/tmp/grok/dinopark-tests/run.GIDzMd`. Quick tier 17 of 17 (`run.9HkOxZ`).
- Reproduce: `godot --headless --path . --fixed-fps 60 -- --showcase --speed=4 --dinostucktest=20000` (and `--demo`, and `--load=<Matt's save>`), each with its own `XDG_DATA_HOME`. Trace one animal: add `--dstucktrace=59`. Map round a spot: `--showcase --speed=4 --vehiclebodytest=30 --vbodymap=67,82,10`.
- After a walker change: the probe on the three parks, `--containtest`, and the body tests listed under "Dinosaur bodies" in `docs/concepts/movement.md` (`tools/test/run_all.sh -k 'containtest|dinotest|animaltest|swimprey|behaviortest|herdtest|preytest|straytest|fencetest|foraytest|camptest|reservetest|savetest|nativetest'`), then the full suite.
