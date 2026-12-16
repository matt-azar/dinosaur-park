# Item-45 · Stale claims and watcher recovery
Status: open

Codex@dellpc, 2026-12-15. Matt asked for unresolved work to be visible.

## Done

- `b919b06` claimed item-45 after `7a1ee1f` recorded the item-33 dependency on tree rendering.
- Status pane and fixture tests (pane subagent, reviewed by Codex@dellpc). Check signed commit age, live runs, open handoffs and owner names.

## Measured

The pane reuses its 24-hour commit history and host snapshots. One git grep reads the first eight lines of each handoff per refresh.

## Choices made

Match the live agent even if it switched items. Only warn about absent runs on reachable hosts. A shared handoff stays open while any linked item is unfinished. Legacy notes without an identifiable item stay quiet.

## Tests

`python3 tools/agents/test_claims.py` passed 12 fixture tests.

## Left

Watcher recovery, retry limits and final verification. Matt needs to update both installed copies when this lands.
