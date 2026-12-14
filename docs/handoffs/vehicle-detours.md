# Vehicle detours

Status: open

The collision review's vehicle leftovers (items 1 to 5 in `docs/concepts/movement.md`), plus the one carcass line from the grok-6 review.

## Done

- A detour is dropped wherever a route is replaced or a vehicle is placed. `Drive._clear_way` clears `_way`, `_way_back`, `_way_steer` and `_rail_blocked`. `halt()` (every teleport: `_shut_in`, the work-from-closest jump, the tour start, `park_at`, and a medic with nowhere to drive), `undock()`, and the new-route branch of `_advance` call it. `vehicle.gd` and `medic.gd` needed no edit: those placements already call `halt()`.
- A way leg stops for traffic. `_way_step` uses the ordinary drive's following gap, backing included, and `_scan` looks along a backing way instead of clearing the gap. After the same short wait as the ordinary drive it creeps past a guest or goes by a vehicle. `_dock_step` no longer skips that check while `_way_back > 0`. Dock runs `_pass` and `_creep` down itself, because it does not go through `_advance`.
- The owner at the wheel sweeps `_roll` with the full body (`_full_shape`), so a bus cannot put the flank past 0.75 m into a fence. A crew coasting, or backing while it looks for a way into a bay, still uses the lane body. The showcase table does not exercise this: nobody is at the wheel in that run.
- `settle` will not cross a shut gate (`_line_fenced(..., shut)`). Crews use `BODY_OPEN`, so a shut gate holds the whole body and not only the nose. Within `length + 2` m of the shut gate they are making for, they wait and do not plan a way round it. `straight()` (out of a bay) is swept. `straight()` gained a fence sweep only, not a new solid-cell check: the review's line was the fence.

## Measured

Showcase, `--showcase --speed=4 --vehiclebodytest=20000`, headless, fixed 60 fps. The per-kind tick counts are every vehicle of that kind (four ranger jeeps, two trucks, one safari truck, two buses, three paramedic buggies). "Flanks to 0.75 m over" is outside a squeeze. `Drive.squeezed` is how many times a vehicle started squeezing.

Before, on the claim `2cd1894` (code as the review left it):

```
VBODY ranger        80000 ticks (6853 moving, 2349 m on its way): drawn body over a fence 704 ticks, deepest 1.56 m (cell (45, 100), tick 11880); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 368 ticks squeezing past
VBODY maintenance   40000 ticks (28148 moving, 7652 m on its way): drawn body over a fence 1027 ticks, deepest 0.82 m (cell (138, 89), tick 10127); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 164 ticks squeezing past
VBODY tour          20000 ticks (14563 moving, 2512 m on its way): drawn body over a fence 7641 ticks, deepest 0.42 m (cell (76, 54), tick 16576); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 7 ticks squeezing past
VBODY bus           40000 ticks (31127 moving, 14754 m on its way): drawn body over a fence 289 ticks, deepest 0.49 m (cell (130, 36), tick 3372); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 0 ticks squeezing past
VBODY medic         60000 ticks (985 moving, 218 m on its way): drawn body over a fence 0 ticks, deepest 0.00 m (cell (0, 0), tick 0); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 0 ticks squeezing past
VBODY 20000 ticks, 1333 game-seconds, 0 vehicles stuck, 5 squeezed past a fence
```

After, with items 1 to 4 together (the same command, filled in when that commit lands): 14 squeezes, cap 40, 0 stuck, `VBODYTEST PASS`. The lines are written with the probe commit. This run squeezed 5 times before the fixes; the review's own re-run the same day squeezed 14. The counts move when the driving changes.

`--demo --speed=4 --ticks=4000` before, at 60 fps:

```
TICKS 4000 browsed=1 dead=0 died=0 habits=1451028039 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 money=254495 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1407.6 needs=14.94 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

The checksum does not name a vehicle. It can still move, because a vehicle that takes a different path changes guests, money and dinosaurs. The line after the edits, and which fields moved, is under Tests.

## Choices made

- Every teleport already calls `halt()`, so the clear lives there rather than in `vehicle.gd` and `medic.gd`.
- Way legs that are blocked by traffic creep or pass on the same timers as the ordinary drive (1.5 s for a vehicle, 4 s for a guest). Without that, a guest standing on a detour would leave the vehicle stuck, and the probe fails a vehicle with no headway for 40 s. The dock's search reverse (wheels straight, `_roll`, not a planned way leg) still does not look for traffic. The review's line was the `_way_back <= 0` skip on the planned way.
- Crews now use `BODY_OPEN`, the same rule as the owner. A shut gate holds the body. An open one does not. `BODY_GATES` (ignore every gate, shut or open) is unused by `Drive` after this. The test still weighs overlaps with `BODY_GATES`, as it did, so a body in an open gateway is not "over a fence".
- Within `length + 2` m of the shut gate on the route, a body stopped by a sweep waits (`waiting_for = GATE`) instead of planning a detour. A fence beside that gate can hold the vehicle until the gate is open, and then the fence is handled as before. Chosen so a jeep waiting on a gate does not turn around.
- `freeBody` against `sweepAmong`'s `1e-6` m is not a bug. The epsilon lets a body already against a fence slide along it instead of freezing on float noise. `freeBody` requires a resting pose the fence does not reach into. They answer different questions. Not changed, and the code is in `native/src`, outside this task's files.
- `settle` may now leave a vehicle overlapping a fence when no clear pose on the same side of every fence, including shut gates, exists within 4 m. That is the old "left as it is if none is" rule, applied to the shut gate as well.

## Tests

Quick tier before each push. The vehicle, gate, bus and collision set, on the finished code, was 12 of 12 (`-k 'movetest|drivetest|bustest|busfencetest|buslinetest|staffbustest|garagetest|walktest|medtest|vehiclebody'`, 3 min 4 s). The full suite runs before the last push.

`TMPDIR` is the watcher's on-disk directory.

## Left

1. The squeeze cap and the after table in this file (review item 5).
2. The carcass line in `scripts/livestock.gd`.
3. Matt's hands-on check (review item 6). An unattended run does not take the screen.
4. A placement warning for a stop, station or gate too close to a fence (review item 7). Not started.
5. Vehicles still brake for a dinosaur's point, not its rectangles (review item 8).
6. The duplicates (review item 9). How a later task would merge them is written when this handoff closes, in `docs/concepts/movement.md`.
7. The dock's search reverse still ignores traffic. See Choices made.
