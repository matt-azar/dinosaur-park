# Active work

Run the generated view from the project root.

```sh
git fetch origin dev
tools/agents/work.py active --rev origin/dev
tools/agents/status.sh --once
```

Each [assignment record](items/) holds its owner, scope, progress and handoff. Manual sessions do not require a watcher. The [assignment procedures](assignments.md#how-work-reaches-you) explain how to claim, inspect, review and release work.

This page contains no editable claims. Use `tools/agents/work.py active` for the staged view and `tools/agents/status.sh --check-claims` to validate it before pushing.
