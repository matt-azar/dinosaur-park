# Following showcase visitors
Status: done

Codex@dellpc · item-11 · 2026-12-15

## Done

- b181d02 claimed the study. a7c7075 added the visitor and audit files. The original assignment item-21 was marked waiting in 8f55d08 because item-26 holds terrain.gd.
- 4662851 added the test-only roster, individual visit traces and pictures. See [guest notes](../concepts/guests.md) for the replay flags.
- b3e959b names the place where a guest rests. The inspector claimed a guest was sitting even at a gazebo with no assigned seats.
- cb7d963 direct trips to specific buildings now take the primary service as the plan. Booking or returning to the hotel replaces a previous plan, which could otherwise suppress a detour for a real need. The audit covers returning to a room with an old restroom plan.
- 01dee29 [ranked report](../guest-realism.md), 18 photos and 62 selected log records. Every photo has a matching guest and tick in the sample.

- e6f1c95 fixed the meal check in `dino_routine_test.gd` separately. The 4,800-step deadline still covers the chase and first bite. Once eating starts the test allows the meal its own time. No change to feeding, movement, the 20 kg minimum or the hunger tolerance.

## Measured

On a7c7075 with the logger, game seed 12345, the first 100 arrivals were 2886 through 2985. The six subjects left between ticks 6680 and 19796. The two GPU traces agreed on all 1952 sample ticks and all common fields except drawn positions. The first camera jumped after crowd culling. I used the second run's pictures, taken with the camera moved before culling. Both printed GUESTTRACE PASS. The second wrapper returned 143 after the last guest exited and the pass line printed, without a script error. The first exited 0.

After rebasing onto the vehicle changes, I ran the same headless command at 4662851, with the rest text only and with the room fix. In that order:

```
godot --headless --path . -- --showcase --rng=12345 --deterministic --ticks=6600 --rowsum --guesttrace=2901,2974,2956,2950,2928,2891
TICKS 6600 rows guests=329 c2f10e7 animals=22274f9bd99c8c4d dinos=30 stock=24 money=1050707
TICKS 6600 rows guests=329 c2f10e7 animals=22274f9bd99c8c4d dinos=30 stock=24 money=1050707
TICKS 6600 rows guests=320 d50249d5 animals=22274f9bd99c8c4d dinos=30 stock=24 money=1046550
```

Only the plan fix changes simulation. It affects need stops, spending and subsequent guest choices. At tick 3065 party 2899 routed to the same room with 87 points remaining and $2124 in both runs. Its plan changed from show to room. At tick 6309 Julie also had room instead of thirst. Animal rows agree.

## Choices made

Python Random(21) sampled by kind without repeating a party. I added a solo thrill-seeker who booked a room. I kept the actual service overrides when resuming trips. I changed no pricing, patience, probabilities or thresholds.

## Tests

- Headless import, quick tier 18/18 and targeted taste, crowd, party, seat and bus line tests 5/5 passed for the logger. On-screen runs used the GTX 1660 Ti, isolated user folders, the GPU lock and a 20-minute limit.
- The new audit failed on the old plan. With the fix, `FAST=1 tools/test/run_all.sh -j 2 -k 'audittest|tastetest|crowdtest|partytest|seattest|buslinetest|relocatetest'` passed 7/7. The import had no script errors. The final FAST=1 quick tier passed 18/18 with three jobs.

- The first locked suite passed 126/127 (run.tjikZr). At fixed 60, 4662851 ran the goat 27.9 m and measured 39 kg. With the new guest behavior the same test ran it 35.8 m and stopped after 9 kg, partway through the meal. With the test fix and the same 35.8 m chase, 41 kg and hunger 0.02 passed (`FAST=1 tools/test/run_all.sh -j 1 -k '^dinotest '`, run.5D5fO6). Headless import clean. Quick tier passed 18/18 again (run.K0haN9).

- Final locked suite at e6f1c95 passed 127/127 in 10 min 20 s (run.EVyCgb, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`). After pulling the later native changes at decf2e8, `tools/setup.sh` succeeded and all eight focused tests passed again (the seven above plus dinotest, run.ggEgDW).

## Left

Matt decides on booking affordability and timing, safari queue interruptions and destination changes.
