# Item-45 · Stale claims and watcher recovery
Status: done

Codex@dellpc, 2026-12-15. Matt asked for unresolved work to be visible.

## Done

- `b919b06` claimed item-45 after `7a1ee1f` recorded the item-33 dependency on tree rendering.
- `e9dfb33` Status pane and fixture tests (pane subagent, reviewed by Codex@dellpc). Check signed commit age, live runs, open handoffs and owner names.
- `48adb7a` Watcher and recovery fixtures by Codex@dellpc. A watched run can resume its actual signed claim once. Reopened items have a three-start limit per agent.

## Measured

The pane reuses its 24-hour commit history and host snapshots. One git grep reads the first eight lines of each handoff per refresh.

## Choices made

Match the live agent even if it switched items. Only warn about absent runs on reachable hosts. A shared handoff stays open while any linked item is unfinished. Legacy notes without an identifiable item stay quiet.

Count automatic recoveries toward the three starts. Preserve the existing manual retry override and quick-failure pause. Only resume after a recorded run ends, including a run that switched items. A recovery can see unfinished edits, while starting new work still requires a clean clone.

## Tests

`python3 tools/agents/test_claims.py` passed 12 fixture tests. `python3 tools/agents/test_watch.py` passed six with a local remote and fake executable. Both scripts passed `bash -n`. Setup and the quick tier passed (18/18). The locked full suite passed 127/127 in 9 min 31 s with `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`.

## Left

Matt must reinstall on both machines. Run `tools/agents/setup.sh` from updated dev to refresh both the watcher and the status pane. The watcher alone can be updated with `tools/agents/watch.sh --install` on each machine. No live service changes in this run.
