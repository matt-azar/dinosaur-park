# Vehicle detours

Status: done

The collision review's vehicle leftovers (items 1 to 5 in `docs/concepts/movement.md`), plus the one carcass line from the grok-6 review.

## Done

- A detour is dropped wherever a route is replaced or a vehicle is placed (`f1ec8ef`). `Drive._clear_way` clears `_way`, `_way_back`, `_way_steer` and `_rail_blocked`. `halt()` (every teleport: `_shut_in`, the work-from-closest jump, the tour start, `park_at`, and a medic with nowhere to drive), `undock()`, and the new-route branch of `_advance` call it. `vehicle.gd` and `medic.gd` needed no edit: those placements already call `halt()`.
- A way leg stops for traffic (`e24a56f`). `_way_step` uses the ordinary drive's following gap, backing included, and `_scan` looks along a backing way instead of clearing the gap. After the same short wait as the ordinary drive it creeps past a guest or goes by a vehicle. `_dock_step` no longer skips that check while `_way_back > 0`. Dock runs `_pass` and `_creep` down itself, because it does not go through `_advance`.
- The owner at the wheel sweeps `_roll` with the full body (`_full_shape`), so a bus cannot put the flank past 0.75 m into a fence (`11bae4b`). A crew coasting, or backing while it looks for a way into a bay, still uses the lane body. The showcase table does not exercise this: nobody is at the wheel in that run.
- `settle` will not cross a shut gate (`_line_fenced(..., shut)`). Crews use `BODY_OPEN`, so a shut gate holds the whole body and not only the nose. Within `length + 2` m of the shut gate they are making for, they wait and do not plan a way round it. `straight()` (out of a bay) is swept. `straight()` gained a fence sweep only, not a new solid-cell check: the review's line was the fence. (`309fb76`)
- `--vehiclebodytest` fails when `Drive.squeezed` exceeds one per 500 ticks, and at least 8. On the first tick that has a vehicle it checks that `halt()` and a new route drop a detour and that a way leg stops for traffic, then puts that vehicle back so the table is the park. (`d0385a4`)
- `Livestock.to_dict` tests `is_instance_valid(a)` before `a.dead` in the carcass loop (`a1ba4e4`).
- The Left list in `docs/concepts/movement.md` marks items 1 to 5 fixed with those commits and keeps 6 to 8. Item 9 says how a later task would merge the duplicates.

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

After, items 1 to 4 together, the same command. The prove printed `VBODY prove: a teleport and a new route drop the detour, and a way leg stops for traffic`.

```
VBODY ranger        80000 ticks (12701 moving, 4221 m on its way): drawn body over a fence 2026 ticks, deepest 0.85 m (cell (137, 66), tick 17529); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 163 ticks squeezing past
VBODY maintenance   40000 ticks (28634 moving, 8031 m on its way): drawn body over a fence 2711 ticks, deepest 0.83 m (cell (138, 89), tick 13684); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 401 ticks squeezing past
VBODY tour          20000 ticks (15163 moving, 2695 m on its way): drawn body over a fence 5877 ticks, deepest 0.54 m (cell (76, 52), tick 19812); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 28 ticks squeezing past
VBODY bus           40000 ticks (30584 moving, 14331 m on its way): drawn body over a fence 337 ticks, deepest 0.48 m (cell (130, 36), tick 3366); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 0 ticks squeezing past
VBODY medic         60000 ticks (3850 moving, 1413 m on its way): drawn body over a fence 0 ticks, deepest 0.00 m (cell (0, 0), tick 0); flanks to 0.75 m over 0 ticks, deepest 0.00 m, and 0 ticks squeezing past
VBODY 20000 ticks, 1333 game-seconds, 0 vehicles stuck, 14 squeezed past a fence (cap 40)
VBODYTEST PASS
```

What moved. Squeezes 5 to 14, still under the cap of 40. The review's own re-run the same day, before these fixes, also had 14, so the count moves from run to run as well as with the driving. Flanks to 0.75 m outside a squeeze stayed 0 for every kind. The ranger's deepest overlap fell from 1.56 m to 0.85 m. Ticks with the drawn full width over a fence rose for the ranger (704 to 2026) and the maintenance trucks (1027 to 2711), fell for the safari truck (7641 to 5877), and stayed near the bus (289 to 337). Crews now wait at shut gates and yield on a detour, so they spend longer beside a fence. The paramedic drove 218 m to 1413 m: it no longer cuts a shut gate or finishes a stale detour. None stuck, either way. The owner-at-the-wheel shape is not in this table. Nobody drives by hand in the showcase.

`--demo --speed=4 --ticks=4000` before, at 60 fps:

```
TICKS 4000 browsed=1 dead=0 died=0 habits=1451028039 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 money=254495 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1407.6 needs=14.94 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

The checksum does not name a vehicle. It moved anyway, because a crew that waits at a shut gate, yields on a detour, or drops an old way arrives later, and guests and dinosaurs shift. After the edits, the same command, and the same line at 30 fps and at 144 fps (`tickrates`, quick tier on `309fb76`):

```
TICKS 4000 browsed=1 dead=0 died=0 habits=3482228517 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 money=254519 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1484.8 needs=14.88 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

Changed: `habits` (the hash), `money` 254495 to 254519, `pos` 1407.6 to 1484.8, `needs` 14.94 to 14.88. Staff counts, dinosaurs, fences and stock did not change.

## Choices made

- Every teleport already calls `halt()`, so the clear lives there rather than in `vehicle.gd` and `medic.gd`.
- Way legs that are blocked by traffic creep or pass on the same timers as the ordinary drive (1.5 s for a vehicle, 4 s for a guest). Without that, a guest standing on a detour would leave the vehicle stuck, and the probe fails a vehicle with no headway for 40 s. The dock's search reverse (wheels straight, `_roll`, not a planned way leg) still does not look for traffic. The review's line was the `_way_back <= 0` skip on the planned way.
- Crews now use `BODY_OPEN`, the same rule as the owner. A shut gate holds the body. An open one does not. `BODY_GATES` (ignore every gate, shut or open) is unused by `Drive` after this. The test still weighs overlaps with `BODY_GATES`, as it did, so a body in an open gateway is not "over a fence".
- Within `length + 2` m of the shut gate on the route, a body stopped by a sweep waits (`waiting_for = GATE`) instead of planning a detour. A fence beside that gate can hold the vehicle until the gate is open, and then the fence is handled as before. Chosen so a jeep waiting on a gate does not turn around.
- `freeBody` against `sweepAmong`'s `1e-6` m is not a bug. The epsilon lets a body already against a fence slide along it instead of freezing on float noise. `freeBody` requires a resting pose the fence does not reach into. They answer different questions. Not changed, and the code is in `native/src`, outside this task's files.
- `settle` may now leave a vehicle overlapping a fence when no clear pose on the same side of every fence, including shut gates, exists within 4 m. That is the old "left as it is if none is" rule, applied to the shut gate as well.
- The squeeze cap is one per 500 ticks, and at least 8 (40 at 20,000 ticks, 18 at the 9,000-tick `vehiclebody` run). It is there so a vehicle that gives up on its body all day fails the probe. It is not tight against the measured 5 or 14, because the counts move when the driving changes. The prove runs on the first tick that has a vehicle and restores that vehicle, including `_reverse` and `_scan_in`, so the table is not the prove.

## Tests

Quick tier (`tools/test/run_all.sh -q -j 4`, on-disk `TMPDIR`) passed before each of `f1ec8ef`, `e24a56f`, `11bae4b`, `309fb76`, `d0385a4` and `a1ba4e4`: 17 of 17. `tickrates` printed the same `TICKS` line at both frame rates (above). The vehicle, gate, bus and collision set, on this code before it was split into commits, was 12 of 12 (`-k 'movetest|drivetest|bustest|busfencetest|buslinetest|staffbustest|garagetest|walktest|medtest|vehiclebody'`, 3 min 4 s), including `vehiclebody` at 9,000 ticks under the cap. The full suite (`tools/test/run_all.sh -j 4`) was 117 of 117 in 10 min 3 s, on the code at `8200c28`.

The first headless import after the museum-plate fonts landed printed `SCRIPT ERROR` for the two `.ttf` preloads in `scripts/ui/hud.gd` (no loader yet, because autoloads parse before the font import). `run_all.sh` then refuses to start tests. A second import, once the `.import` files exist, is clean. Those files are Codex's. Not changed here.

## Left

1. Matt's hands-on check (review item 6). An unattended run does not take the screen.
2. A placement warning for a stop, station or gate too close to a fence (review item 7). Not started.
3. Vehicles still brake for a dinosaur's point, not its rectangles (review item 8).
4. The duplicates (review item 9). How a later task would merge them is in `docs/concepts/movement.md`. Not done here.
5. The dock's search reverse still ignores traffic. See Choices made.
6. `Drive.squeezed` and the detour fields are not in `_checksum()`. A save does not keep a detour either: `halt` on load would be the place, and nothing saves `_way`. Left as the review left it.
