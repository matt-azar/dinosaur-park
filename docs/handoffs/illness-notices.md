# Item-41 · Illness notices
Status: done

Codex@mjapc · 2026-12-15

## Done

- `ab8675af` claimed item-41.
- `a5d1e99c` routes park illness and the demo flag through `Events.start_illness`. A reachable case with employed rangers gets a minor notice. Dave offers no treatment action or spoken headline. The station, hiring and gate advice and the death alert remain.

## Measured

In `managertest` an unstaffed case raised a warning. With rangers hired, the new illness emitted zero pop-ups, appeared in Notifications and got a ranger after eight frames without a request. In `busfencetest` the blocked case raised a warning and gate advice. Once the gate went in, treatment took 42 game seconds.

## Choices made

- Use employment and drive access even when the crew is busy. `Staff._ranger_jobs` already queues sick animals. Dispatch and its priorities are unchanged.

## Workarounds

- Under the claim rules in effect when the code landed, item-40 held `scripts/entities/dinosaur.gd`. Its `make_sick` always posts a warning, so all callers go through Events, which uses the sick setter and a minor notice for covered cases and delegates warnings to that method. This repeats the dead and sick checks. Rule 13 now permits a small edit in a separate function. Item-49 tracks moving both branches into one method.

## Tests

- `godot --headless --path . --import` passed.
- `tools/test/run_all.sh -j 3 -k 'managertest|busfencetest|garagetest'` passed 3/3.
- `tools/test/run_all.sh -q -j 3` passed 18/18 before and after the change.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 3` on `5a256c1c` passed 126/127 in 36 min 46 s. Only the crowded livestock timing in `dinotest` exceeded its budget (26.140 ms against 20 ms). A single-test retry while other Godot processes were active measured 61.564 ms.
- After the road changes on `8327950c`, `tools/setup.sh` and the same three targeted tests with `-j 2` passed. The ranger still took the job after eight frames. Treatment after adding a gate took 54 game seconds.
- `FAST=1 tools/test/run_all.sh -j 1 -k '^dinotest'` passed on that revision at 15.751 ms crowded and 1.038 ms as played. The full suite also uses the release library for this test. No budgets changed.

## Left

Item-49 is open for the consolidation above. No remaining notification or dispatch work.
