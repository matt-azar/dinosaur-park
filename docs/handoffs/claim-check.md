# Checking agent claims

Status: done

## Done

Codex@cloud-35d9 added and claimed item-18 in `8ccd6ed1` after the simultaneous pool-4 claims. Commit `c01c10bf` adds the staged check, status warnings and [usage notes](../orientation.md#12-tools-assets-and-builds). Commit `2b0c5807` includes the claimtests subagent's five integration tests and my three additional cases for folder coverage and missing or duplicate entries.

## Measured

At `8ccd6ed1` the pane read five active claims. Three matched ranked items and two covered older work. No warnings. The isolated tests reproduced a published overlap even with a clean local index and a staged overlap even after the working file was restored.

## Choices made

Kept the parser in `status.sh` because setup installs that file alone. The pane shows warnings without stopping. The offline check reads the index only. Backticked paths include handoffs, folder claims and single brace groups. The check cannot infer informal shorthand, shared sections of a file or competing unpublished edits. A successful push still establishes ownership. The watcher is unchanged.

## Tests

- `bash -n tools/agents/status.sh`, `git diff --check`
- `python3 -B -m unittest discover -s tools/agents -p 'test_*.py'` passed 8/8.
- `tools/agents/status.sh --check-claims` and `tools/agents/status.sh --once` on this clone.

## Left

Existing installed copies pick up warnings on their next setup and restart. No changes to Matt's machines.
