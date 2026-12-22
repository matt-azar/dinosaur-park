# Folding finished handoffs (item-236)

Status: done

Matt, 2026-12-22: "Do all 5", where point 5 was clearing out old notes. The first cleanup was item-162 on December 19.

## Done

- 68 finished handoffs moved into the living docs and deleted. The [history index](../history.md#handoffs-folded-on-december-22-2026) links each one as it stood and names the guide that holds the subject now.
- New guides: [animals](../concepts/animals.md), [park](../concepts/park.md), [islands](../concepts/islands.md), [the Godot frontend](../godot.md) and [its frame rate](../perf/godot.md). Each ends with "Waiting on Matt" and "Left to do".
- Facts were checked against the code of `03856f30`. Where a handoff and the code differed, the guide follows the code.
- Every pointer in code, tools and docs now names the guide. `AGENTS.md`, the version guide, the roadmap and the browser page no longer treat 0.5.0 as unreleased.

## Tests

A script checked every relative link and heading anchor in all Markdown files: none broken. No code changed except comments. No builds or game runs. `tools/standalone/test_parity_inventory.py` failed before this work too, on one reclassified case missing from its guide. Fixed, along with the same count in `tools/comparison/ledger.py`. The commands quoted in the new guides were not rerun.

## Left

1. Fold [keep-away](keep-away.md) and [needs-drive](needs-drive.md) into [animals](../concepts/animals.md) once the work around them settles. Both say done but were finished the same hour.
2. [Feeder lift](feeder-lift.md) and [the Medium showcase](showcase-medium.md) are built and wait for Matt's look, so they are marked open.
3. The older Zig browser build refuses 256-cell islands, but its message names only Large and Huge.
