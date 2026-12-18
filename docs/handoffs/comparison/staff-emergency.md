# Staff and emergency response

This is the [46-case record](../../../tests/fixtures/comparison/staff-emergency.psv) for item-142. Run the checks with an isolated user profile. The original game is the imported, compiled 0.3.1 project at 0ac406c5. The reference probe patches a temporary copy of the main scene for one headless run. It does not write to that installation.

## Reference observations

The original staff, job, lodge, shift, cleaner, medical and security scenarios all passed. The commute test also passed in the drive-ride run. Its worker rode to and from a detached lodge, never stepped onto a road away from a crossing and spent four walking cells away from a path.

The extra [staff probe](../../../tools/comparison/staff.gd) exercised the seven staffing rows present in the original demo from zero through their caps. It restored the same $1,640 payroll after each row. Two cleaners gave capacity for 190 guests. The permanent lab post could not be removed. The original map crossed the dirty path threshold on the eighth dirty tile of 59. Two checks produced one warning on that day. Two surveyors gave a 60-second reporting interval.

## Changes and decisions

- Check over 12% dirty paths every ten game seconds. Require a persistent backlog beyond cleaning capacity before interrupting the player. Give the pertinent action for a missing hut, open positions or insufficient capacity. A cleanup or adequate replacement crew withdraws the warning.
- Retain the day limit on duplicate litter notices even when the 200-entry history has rolled over. The ordinary save derives the last warning from the log. Only after eviction does the log need a twelve-byte LIT1 trailer. Old logs without it load. Tests reject unknown markers, impossible ticks and a truncated trailer.
- Preserve the original delayed collapse after a direct unguarded sighting. Only the party leader rolls. The 5% chance and three-to-ten-second window are sampled from the original incident. Followers and second-hand panic do not start additional collapse timers. During that window the guest does not also roll for ordinary illness.
- New non-emergency ranger procedures require an employed ranger. An unstaffed station prompts the player to hire one. A ranger already in the field can accept later work. Existing orders, emergency recoveries and carried animals remain valid. Only a reachable unresolved care problem needs an interruption.
- The original rebuilds orders from live needs. The standalone engine remembers assignment and pauses the response deadline after a crew reaches a rescue or guarded repair. The tests kept one patient alive through the daily cutoff by giving it ample food and water. Hiring a mechanic closed the gap and allowed delivery with the same rescue assignment. A separate unmodified patient died at tick 7,520 with no mechanic employed. The 0.3.1 native needs step also drains hunger and reduced thirst under sedation. A death cancels the assignment and cannot count as an expired rescue.
- The original resets off-duty travel on load. Keep the current saved bus leg and handoff. An aboard relief worker produced the same state after replay and no duplicate salary or handoff.

## Reproduce

Use Zig 0.17.1 and an isolated profile as in the [testing guide](../../testing-flags.md). Set `reference` to the prepared Godot tree. The selected test filters pull the shared operations fixture into the unit-test root.

```sh
python3 tools/comparison/reference.py "$reference" --probe tools/comparison/staff.gd --marker 'STAFF PROBE PASS' -- --brushtest --demo --speed=0 --simtest=14
zig test -j3 -lc -lSDL3 src/ui/clay/layout.c --dep content --dep park --dep sdl -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig --test-filter 'staff response' --test-filter 'operations staff reductions' --test-filter 'retracting' --test-filter 'notice ring'
```

The focused pass completed 54 tests. The additional staff checks include a goat through pickup, mid-drive save, delivery and loss of its destination. They also include a lost employee and a replacement, late medical calls on equivalent parties, exact illness risk factors and a patient waiting through a flight or carry. The coverage test sets the water, carry and foray fields directly and uses a real gate edit. The ordinary, heart and mauling failure tests advance the response clock to force a miss independently of local travel times.

## Remaining comparisons

The per-case record separates the full checks from remaining variations. A simulated callback does not establish the appearance of a live menu, patient label, camera target or sound. Tests of the accounting and worker handles are also separate from the original helicopter reticle and firing input.
