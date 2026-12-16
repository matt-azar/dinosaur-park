# Item-53 · Parallel work and reliability

Status: done

Codex@cloud-a883 · December 16, 2026. Matt requested implementation of the parallel audit and closure of cloud-ready work.

## Done

- Checked the prior integrated suite against the movement changes. Closed item-40 at 4d234bff.
- Added a seven-day summary to the status pane and a check for duplicate baseline failure investigators. The verification writer records suite inputs and results without skipping tests. This stage landed in 6dbd3c56.
- The dispatch subagent added an atomic reservation before launch (fdac74ee), idle checks and recovery of untouched tokens. The status pane reads the launch counters. Updated the shared rules for manual starts, watched starts and stale claims.
- Reviewed 37 original changes at a6621f9a and traced a further 21 with a second reviewer.
- Deferred HUD font loading until theme creation (b970c25c). Preserved the center of three-wide bridges (60e28f71), pinned the route and expansion digests (532ce6c8), reset water surveys across maps (e264b300) and isolated exhibit previews from the simulation (782cec29).
- At `2baa842b`, folded ten completed handoffs and twelve backlog rows. The remaining art and animation decisions are linked from the directory index.
- `8edcfe33` corrects ticket advice and exercises the current backing speed. The manager, rig and pose tests passed.
- `e655ab67` protects obstacles during widening. `c7795625` keeps the original landings and prevents parallel bridges merging. The final version 9 fixture loads six crossings. It widens one, drives both ways on a blocked crossing and removes a neighboring deck separately.
- `db47676b` records the two loaded runs. `fe3399ef` refreshed all 128 scheduling estimates from the successful one.

## Measured

The initial 100-commit sample contained 42 handoff-only commits. Two workers reproduced the same four baseline failures. Isolated watchers both selected item-40 before either agent could publish ownership. New counters start at installation. They cannot measure earlier time or spend.

## Choices made

Keep dev as the coordination point. Use the existing handoff and claim process for shared failures. Distinguish a repeated run from proven wasted work.

## Tests

The baseline quick tier passed 18/18. All 15 watcher tests passed, including simultaneous claims on one and two items, launch failures, a delayed tab, local edits and a standalone install. The status tests passed 14/14. All 13 initial Python test tool checks passed, followed by a fourth verification test covering the last two log times and time since the local game source edit.

On a clean cache the first import through `tools/setup.sh` and the menu check passed. Before the font change that import produced 44 script errors. The updated tree passed `tools/test/run_all.sh -q` (18/18) and animal, swim, scroll, Ask Dave, exhibit and sight tests (7/7). Native checks matched all 1,500 routes including expansion counts. The quick tier with the six-crossing migration and the corrected fence timer passed 18/18 in 3 min 58 s.

The updated order at `17b0836f` passed 128/128 in 25 min 18 s with stable inputs (key `dcf782680e26f664`). The final log gap was one second. All 128 times in `tools/test/durations.txt` matched the report.

The [integration runs](../perf/parallel-review.md#integration-runs-on-december-16) at `17b0836f` passed 18/18 quick, 14/14 focused, 16/16 release regression checks and 128/128 checked.

## Left

Deployment on the physical machines remains separate. Refresh both installed copies as described in [agent tool checks](../orientation.md#agent-tool-checks-from-december-1516-2026) before relying on the new reservation and recovery rules.
