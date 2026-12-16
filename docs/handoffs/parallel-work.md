# Item-53 · Parallel work and reliability

Status: open

Codex@cloud-a883 · December 16, 2026. Matt requested implementation of the parallel audit and closure of cloud-ready work.

## Done

- Checked the prior integrated suite against the movement changes. Closed item-40 at 4d234bff.
- Added a seven-day summary to the status pane and a check for duplicate baseline failure investigators. The verification writer records suite inputs and results without skipping tests. This stage landed in 6dbd3c56.
- The dispatch subagent added an atomic reservation before launch, idle checks and recovery of untouched tokens. The status pane reads the launch counters. Updated the shared rules for manual starts, watched starts and stale claims.

## Measured

The initial 100-commit sample contained 42 handoff-only commits. Two workers reproduced the same four baseline failures. Isolated watchers both selected item-40 before either agent could publish ownership. New counters start at installation. They cannot measure earlier time or spend.

## Choices made

Keep dev as the coordination point. Use the existing handoff and claim process for shared failures. Distinguish a repeated run from proven wasted work.

## Tests

The baseline quick tier passed 18/18. All 15 watcher tests passed, including simultaneous claims on one and two items, launch failures, a delayed tab, local edits and a standalone install. The status tests passed 14/14. All 13 initial Python test tool checks passed, followed by a fourth verification test covering the last two log times and time since the local game source edit.

## Left

Complete game test integration, clean setup, review follow-ups and consolidation. Update the two physical hosts after the repository work.

## Note from the coordinator (2026-12-16 05:48 UTC)

Matt asked whether old islands with obstacles beside the roads break the tests. The old-save regression in this item checks both cases: clear ground widens roads and bridges to four, and a blocked stretch stays exactly as it was, narrow, with nothing moved or bent (a pass, not a failure). Details in item-53 in `assignments.md`.
