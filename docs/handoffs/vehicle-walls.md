# Vehicle clearance and bus turns

Status: done

## Done

- Codex@cloud-a883, item 36, 2026-12-16. `40678a5e` and `eb4de877` extended the shared body sweep to count the outside edges of built cells and leave a driver's own garage open. Service vehicles look for a clear parking pose on creation, load and relocation. The outpost truck keeps its bay.
- Extended `body_route.zig` with a local turn search. Buses and repair trucks line up before a tight approach. A blocked repair truck can try again without abandoning its route. Each move is checked again against the current map with traffic limits applied. A squeeze at a fence cannot shrink the wall check. A bus never squeezes or takes the line or stall rail.
- The two-line trip and showcase now check building clearance through the whole run. The showcase also sweeps across a known wall, checks the open berth and tests the guest search in 12 directions. The independent review found a missed guest cell 5 m directly ahead on a diagonal. Bounding each segment's corridor covers the gaps in the earlier point samples.

- `26c45e8d` and `348ae6f1` added shorter rejoins, checked the next direction between turns and used the first leg to find a clear departure for a new bus trapped at the depot.
- `17b24272` lets a stalled medic use the same swept turns clear of a gate. The original wall changes trapped the buggy 38 m from the patient.

- `1d838812` leaves an unreachable buggy on its side of a road cut. The crew finishes on foot.
- `7d0fd8d1` separates fence and wall sweeps, cancels an obsolete bay on reassignment, starts docking with a fresh plan and resets the safari station before boarding. A job in a narrow lane can require backing out before turning.

- `17b0836f` uses the direction of the next maneuver when a driver asks staff to move and keeps people in view while passing a parked vehicle. The probe checks a stopped truck between gears and a person behind a closer car.

## Measured

- With four-cell roads the landing stop is at road cell (129,16). The shared stop is at (143,40). The second bus has to line up in the 2 m gap at x = 281 between a food stall and the resort. The old cell route with walls enabled left the rider stranded at 900 game seconds. The first successful headless run had the second bus at x = 280.97, z = 85.17, then the guest finished on foot at 227 s after riding both lines. The worst wall contact was 0.0000 m. After the departure changes the trip took 250 s with 0.0000 m overlap. The original 900 s limit and 0.01 m clearance threshold stand.
- The first two 9,000-tick showcases had no wall overlaps. Each caught two maintenance trucks stuck at narrow approaches. A trace showed a truck steering back toward the wrong side of a fence and one entering a shop corner without room to turn. The later trace found one truck at (96,24) trying to get back to (98,21) even though (96,24) was a valid later point on the route. Another remained crosswise for 47 s before rejoining its lane. The driver now rechecks the route from the current cell and gets back on the line even if that check returns the same route.
- Development showcase at fixed 60 fps and speed 4, with `--vehiclebodytest=9000 --vbodylog --vbodytrace=maintenance,1000,9000,30`, printed `VBODYTEST PASS`. The same truck turned back onto the approach between ticks 7,560 and 7,590. Across 600 game seconds, the deepest driving-body overlap with a building was 0.00000 m. No vehicle stuck. Four fence squeezes against the cap of 18, none by a bus. No driving-body fence violation outside a squeeze. The drawn-width pedestrian diagnostic counted 367 ticks, including 154 guest and 142 staff ticks for the maintenance trucks, 70 guest and one staff tick for the tour vehicle, zero for the other vehicles. These are ticks, potentially many for one encounter.

With `7d0fd8d1` the 600-tick showcase again agreed with `fb943010` in every field. The intervening development build had a different livestock checksum. Fixed 60 fps gave the same line on both revisions.

```text
TICKS 600 browsed=14 dead=0 died=0 habits=188743466 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=4032059876 animals=2080442071 advice=2510579916 money=961042 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10814.4 needs=409.98 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
```

The final trace with passing and staff fixes recorded 0.00000 m of driving-body wall penetration, zero stuck vehicles, three fence squeezes and 221 person overlap ticks. The [diagnostic breakdown](../testing-flags.md#vehicle-overlap-checks) preserves the timings and remaining cases. The 600-tick replay with this change also matched the baseline.

## Choices made

The search caps each call at 384 expanded poses and 32 moves. It merges nearby points in 15-degree heading bins, sweeps each move, and keeps the vehicle's minimum turning radius. A driver can start looking for a way into a stop 3.5 body lengths ahead, then try again after half a meter of progress. That lets the bus line up before its nose is already in the opening. The normal driving-body check uses a 0.2 m bumper at each end and up to 0.75 m of flank. A wall edge has 0.02 m half-thickness. The collision test counts the original driving body even during a fence squeeze. A fully drawn vehicle can still brush the edge beyond the driving flanks.

## Tests

- The measured wall regressions at `033c73cb` were 0.7913 m at the viewing platform and three vehicles stuck. The added first-tick check failed on the original combined sweep and passed on the separate sweeps. On the revised release trace the worst wall overlap was 0.00000 m, no vehicle stuck, one squeeze and 530 pedestrian overlap ticks. The repeated short test uses the exact first move into the wall.
- Both missing transitions into the garage failed before the change. The truck and jeep crossed the doors 0.00 m off center in the guarded test. The cut-off medical case failed before the fix and passed in the revised run alongside treatment on foot, by paramedic and by air.

- Staff commute, both bus lines, ordinary bus service, gates and medical response passed in the follow-up checks. The paramedic stage finished in 94 game seconds, against 64 on `2ebad2de`. The first gate test with the new departure code reached two stops in 70 seconds with zero fence overlaps.
- Linux ReleaseFast build and WebAssembly compile check. The latter used `zig build-lib -dynamic -fPIC -O ReleaseFast -fstrip -target wasm32-freestanding native/src/main.zig -fno-emit-bin`.
- Run the two-line test with `godot --headless --path . --fixed-fps 60 -- --demo --speed=4 --buslinetest`. For the showcase use `--showcase --speed=4 --vehiclebodytest=9000 --vbodylog` and `--showcase --ticks=600` on separate runs. For a maintenance trace add `--vbodytrace=maintenance,1000,9000,30` to the body test.
- Repeat the import, the quick tier, `tools/test/run_all.sh -k 'movetest|drivetest|bustest|busfencetest|buslinetest|staffbustest|garagetest|walktest|medtest|vehiclebody|outposttest'` and the integrated full suite.

The [independent review](../perf/parallel-review.md#vehicle-and-herd-review) covers docking, the separate wall check and medical access. The 600-tick showcase replay matched the original at `fb943010`.

The [integration runs](../perf/parallel-review.md#integration-runs-on-december-16) at `17b0836f` passed 18/18 quick, 14/14 focused, 16/16 release regression checks and 128/128 checked.

## Left

The map contract is version 16 in both languages. The [vehicle overlap checks](../testing-flags.md#vehicle-overlap-checks) explain the remaining 221 vehicle-ticks with pedestrians inside the drawn width.
