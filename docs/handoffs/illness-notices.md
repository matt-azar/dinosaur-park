# Item-41 · Illness notices
Status: open

Codex@mjapc · 2026-12-15

## Done

- `ab8675af` claimed item-41.
- The illness change routes park illness and the demo flag through `Events.start_illness`. A reachable case with employed rangers gets a minor notice. Dave offers no treatment action or spoken headline. The station, hiring and gate advice and the death alert remain.

## Measured

In `managertest` an unstaffed case raised a warning. With rangers hired, the new illness emitted zero pop-ups, appeared in Notifications and got a ranger after eight frames without a request. In `busfencetest` the blocked case raised a warning and gate advice. Once the gate went in, treatment took 42 game seconds.

## Choices made

- Use employment and drive access even when the crew is busy. `Staff._ranger_jobs` already queues sick animals. Dispatch and its priorities are unchanged.
- Item-40 holds `scripts/entities/dinosaur.gd`. Its `make_sick` always posts a warning, so all callers go through Events, which uses the sick setter and a minor notice for covered cases and delegates warnings to that method.

## Tests

- `godot --headless --path . --import` passed.
- `tools/test/run_all.sh -j 3 -k 'managertest|busfencetest|garagetest'` passed 3/3.
- `tools/test/run_all.sh -q -j 3` passed 18/18 before and after the change.

## Left

Run the full suite.
