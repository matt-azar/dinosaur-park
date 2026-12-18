# Staff and emergency response

This is the [46-case record](../../../tests/fixtures/comparison/staff-emergency.psv) for item-142. Run the checks with an isolated user profile. The original game is the imported, compiled 0.3.1 project at 0ac406c5. The reference probe patches a temporary copy of the main scene for one headless run. It does not write to that installation.

## Reference observations

The original staff, job, lodge, shift, cleaner, medical and security scenarios all passed. The commute test also passed in the drive-ride run. Its worker rode to and from a detached lodge, never stepped onto a road away from a crossing and spent four walking cells away from a path.

The extra [staff probe](../../../tools/comparison/staff.gd) exercised the seven staffing rows present in the original demo from zero through their caps. It restored the same $1,640 payroll after each row. Two cleaners gave capacity for 190 guests. The permanent lab post could not be removed. The original map crossed the dirty path threshold on the eighth dirty tile of 59. Two checks produced one warning on that day. Two surveyors gave a 60-second reporting interval.

[The off-duty probe](../../../tools/comparison/staff_outings.gd) sets up a path on row 28 with the lodge at x = 50, the food stand at 61 and work at 72 on both engines. In Godot a worker setting out from bed stayed 20.69 seconds at the stand and got home in 687 ticks. The employee setting out from the handover stayed 23.28 seconds and got home in 726 ticks. The till gained $94 from two visits. Godot allowed departure with exactly 90 seconds to go before work. Zig had blocked that last available tick. Each retested trip now reached the same stand, paid its $47 price once and returned before relief.

## Changes and decisions

- Check over 12% dirty paths every ten game seconds. Require a persistent backlog beyond cleaning capacity before interrupting the player. Give the pertinent action for a missing hut, open positions or insufficient capacity. A cleanup or adequate replacement crew withdraws the warning.
- Retain the day limit on duplicate litter notices even when the 200-entry history has rolled over. The ordinary save derives the last warning from the log. Only after eviction does the log need a twelve-byte LIT1 trailer. Old logs without it load. Tests reject unknown markers, impossible ticks and a truncated trailer.
- Preserve the original delayed collapse after a direct unguarded sighting. Only the party leader rolls. The 5% chance and three-to-ten-second window are sampled from the original incident. Followers and second-hand panic do not start additional collapse timers. During that window the guest does not also roll for ordinary illness.
- New non-emergency ranger procedures require an employed ranger. An unstaffed station prompts the player to hire one. A ranger already in the field can accept later work. Existing orders, emergency recoveries and carried animals remain valid. Only a reachable unresolved care problem needs an interruption.
- The original rebuilds orders from live needs. The standalone engine remembers assignment and pauses the response deadline after a crew reaches a rescue or guarded repair. The tests kept one patient alive through the daily cutoff by giving it ample food and water. Hiring a mechanic closed the gap and allowed delivery with the same rescue assignment. A separate unmodified patient died at tick 7,520 with no mechanic employed. The 0.3.1 native needs step also drains hunger and reduced thirst under sedation. A death cancels the assignment and cannot count as an expired rescue.
- The original resets off-duty travel on load. Keep the current saved bus leg and handoff. An aboard relief worker produced the same state after replay and no duplicate salary or handoff.

A herd emergency now takes precedence over a livestock pickup. The ordered, outbound and loaded cases each used one jeep. A successful response preserved the goat’s identity, released a passenger before changing assignments and completed both jobs after reloading. The previous code ignored a new escape while the jeep was collecting. The helicopter can still divert to a cardiac call until it has a sling load. A separate timed scene measured a 30-tick aim and a 60-tick hook with only one charge. A resting animal cannot be darted again by the owner.

The pig trial used two adjoining predator pens. Four goats in the nearer pen and none in the farther pen led both automatic and player orders to select the farther one. A temporary fence around the vehicle launch cell blocked collection for six seconds. Removing the inner gate then left only the delivery leg unreachable for eight seconds. Opening that gate let the same order deliver the pig alive exactly once. The game reported no expired work.

### Patients and dispatch

The [medical probe](../../../tools/comparison/staff_health.gd) tested all eight original patient messages, a walking party, witnesses, competing transport, a lost walk and a disappearing clinic. A witness exactly 20 m away missed the incident. A patient 35.99 m away walked, while one 36 m away needed a medic. A clinic covered 180 m exactly. At that horizontal distance, even a 1 m height difference put a guest outside the radius. Map estimates use the horizontal distance in both games.

At 75 m, a medic tied the overhead helicopter for a critical call. The road crew won the tie. The helicopter won at 75.1 m but lost again 30 m higher up. Resolving those choices in three dimensions fixed a mismatch on steep terrain and during diversions. The guest card now identifies the assigned medic. The test verifies all eight patient labels and the clock at 960 × 600 with normal and enlarged maps.

The focused pass completed 71 checks. Minor treatment kept the visit going. Removing a clinic during a walk moved the same case to the helicopter and sent the two guests home. A security officer tending them slowed the response clock by one tick for every two guarded ticks. A second flight carried two passengers to the clinic. Restoring that loaded save and removing the destination twice produced a completed mainland handoff each time with the same crew return tick, one treatment and no expiry. In Godot, removing the clinic before loading selected the mainland. A loaded flight continued to target the missing clinic. The Zig crew rechecks the destination en route.

## Reproduce

Use Zig 0.17.1 and an isolated profile as in the [testing guide](../../testing-flags.md). Set `reference` to the prepared Godot tree. The selected test filters pull the shared operations fixture into the unit-test root.

```sh
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/staff_outings.gd --marker 'OUTINGS PROBE PASS' -- --brushtest --speed=0 --simtest=14
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/staff_health.gd --marker 'MEDICAL PROBE PASS' -- --brushtest --speed=0 --simtest=14
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/staff.gd --marker 'STAFF PROBE PASS' -- --brushtest --demo --speed=0 --simtest=14
zig test -j3 -lc -lSDL3 src/ui/clay/layout.c --dep content --dep park --dep sdl -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig --test-filter 'staff response' --test-filter 'staff medical:' --test-filter 'staff cards:' --test-filter 'operations staff reductions' --test-filter 'retracting' --test-filter 'notice ring'
```

The expanded focused pass completed 63 tests. The additional staff checks include a goat through pickup, mid-drive save, delivery and loss of its destination. They also include a lost employee and a replacement, late medical calls on equivalent parties, exact illness risk factors and a patient waiting through a flight or carry. The coverage test sets the water, carry and foray fields directly and uses a real gate edit. The ordinary, heart and mauling failure tests advance the response clock to force a miss independently of local travel times.

## Continuous emergency replay

[The operations replay](../../../tools/comparison/staff_emergency.zig) uses the normal 128-cell island, seed 12345, and the scheduled commands in `examples/operations.json`. It controls incident timing so the same staff shifts, road cut, breach and heart emergency can be replayed. These timings refer to the Zig fixture at 15 ticks per second. The original scenarios run on different islands and clocks.

```sh
scratch=$(mktemp -d)
mkdir "$scratch/ready" "$scratch/relief"
python3 tools/comparison/probe.py tools/comparison/staff_emergency.zig "$scratch/incident" -O Debug
"$scratch/incident" "$scratch/ready"
"$scratch/incident" "$scratch/relief" handover
```

At tick 1,100 rehiring the second cleaner added $80 to salaries. Eighteen employees filled twelve lodge beds and three double rooms. The first close booked $5,590 in salaries, $240 in rent and no transport expense. Cleaner 9216 handed over to 9217 at tick 3,652 and took the post back at 7,255. The changes ran 16 and 19 ticks late. The post stayed occupied. The employee prompt named Victor Kealoha. Talking twice emitted `worker_fresh` and `worker`, each with 120 seconds of encouragement remaining. Those are playback cues. Audio quality needs a separate listening check.

Both runs removed a road, verified that the link between stops 32 and 33 disappeared, and restored it. Each broke the same fence panel, sedated the animal in the open enclosure, and gave a member of a party a critical heart complaint. One medical entry appeared in the history without an on-screen warning. The checkpoints preserve each assignment. The figures below are ticks after the fence broke.

| Phase | Ranger at post | Ranger changing shift |
| --- | ---: | ---: |
| Medical assignment | 1 | 1 |
| Ranger assignment | 1 | 408 |
| Fence assignment | 48 | 3 |
| Guard reached patient | 220 | Already safe on repair |
| Two people boarded buggy | 557 | 518 |
| Treatment completed | 663 | 620 |
| Fence restored and dinosaur safe | 705 | 431 |
| Expired jobs | 0 | 0 |
| Work charged | $230 | $230 |

The relief run closed the gap 23 ticks after assigning a ranger, before contact. The contained animal needed no pickup or rescue credit. Both runs compared the uninterrupted recovery with the same commands after restoring the assigned orders. Final digests agreed in each pair. For visual review use `shift.save`, `reply.save`, `cut.save`, `emergency.save`, `dispatched.save`, `ranger.save` (first run), `medic.save` and `recovered.save`. The probe prints live positions for camera placement.

The separate Showcase replay in [staff.zig](../../../tools/comparison/staff.zig) tracked the ranger through a gate to treatment and back through the gate to the garage. The return took 915 ticks and covered 419.29 m with no visible step over 0.734 m. An idle vehicle used to disappear into the garage while still outside it. The two-bay rotation checks covered eight ranger and eight maintenance handbacks. Opposing maintenance orders passed both constrained crossings, clearing six people by more than one meter. Severing the remaining route produced the single expected interruption.

### Service interruption and housing

The blocked entrance replay redirected the mechanic from one frontage tile to the other. Closing all exterior access kept the order pending for 90 ticks without billing or working through a wall. A save, reload and reopened door led to one completed repair and a single $100 charge.

A separate two-close housing test gave 45 admitted parties a resort room each. A full lodge and the three double rooms housed 18 employees. Removing the lodge changed daily rent from $240 to zero and the next transport charge from zero to $1,800. Releasing six guest rooms let all twelve commuters move into the hotel at the next close.

## Showcase maintenance route cost

The first slow dispatch searched 2,550 arrival states. It gathered nearby walls 2,549 times and spent roughly 15 ms checking body clearance in an instrumented non-LLVM run. Repeated approaches to the same road cell can reuse nearby walls, access, lane and clearance results within one search. The cache lives only for that solve. Real origin positions remain distinct from the tile center. The uncached geometry oracle covers all four vehicle roles, every heading pair, both fences, gates, shifted origins, corners, both 2 m and 1.75 m cells, and allocation failure.

The comparison used two isolated copies of the same source on dellpc, changing only route code as in 0b54e3e4. Both had the same dispatch.zig before the separate manual helicopter return change. The herd probe loaded one Showcase save with one worker, pinned to CPU 4, and ran 1,452 ticks. Scratch measurements timed each solve and recorded its endpoints, search budget, state count and path hash. Each column is a median in milliseconds for the same four maintenance searches. These are headless CPU measurements.

| Tick | States | ReleaseFast without LLVM, six before | Six after | ReleaseFast LLVM, four before | Four after |
| --- | ---: | ---: | ---: | ---: | ---: |
| 90330 | 2550 | 33.93 | 8.29 | 9.65 | 2.24 |
| 90681 | 1473 | 18.64 | 6.12 | 4.82 | 1.17 |
| 91230 | 3114 | 42.58 | 11.43 | 10.99 | 2.52 |
| 91231 | 1435 | 17.40 | 5.61 | 4.40 | 1.43 |

All twenty runs agreed on each recorded route and final digest `2b9a3dcd1e0817ce…`. The longer 21,600-tick pair without LLVM also agreed on 57 route records and digest `2894a842ea878c84…`. Both observed 568,171 animal land ticks, 10,025 backing ticks, 35,343 turns, zero fence penetrations and zero sustained animal jams. The focused route and staff run passed 85 tests. The paired replay did not measure GPU frames or player-driven vehicles.

## Remaining comparisons

The per-case record separates the full checks from remaining variations. A simulated callback does not establish the appearance of a live menu, patient label, camera target or sound. Tests of the accounting and worker handles are also separate from the original helicopter reticle and firing input.

December 18 headless pairs: a distant lodge capped lead at 96 s on both engines, with Zig walkers leaving 1,440 ticks before due and Godot 1,437. The 3-tick Godot lag matches the 0.5 s shift poll. The Zig vehicle 7-tick lag matches the 8-tick stagger. Pathless garden reach, unsafe pens and wet/dry day gains matched. Premature handback and cart or buggy aid matched on the named leftovers. Cleaners still differ after the last scrap: Godot waited 22 sim ticks, Zig resumed patrol on the same tick.
