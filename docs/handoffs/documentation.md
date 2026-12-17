# Documentation review · item 117
Status: done

Codex@dellpc-2 · Dinosaur Park 0.4.0-beta.1 · December 17, 2026

## Done

- `1db62cc2` sets the hardware guidance for dellpc.
- `494ce3dc` updates the milestone 6 checklist, live routes and capture procedure.
- `9a3bdeb0` adds current build, import, rig and worker guidance and a pinned [history index](../history.md).
- `1efafc52` adjusts links and historical scope in the shared art guide and change log, leaving item 116’s graphics work separate.
- `ab3b28f4` folds completed and superseded material into history and updates active reviews and assignments. The pinned index keeps earlier decisions available.
- `57fd6a7d` makes [AGENTS.md](../../AGENTS.md) authoritative and loads it from the Claude entry point. `9a2c9d37` updates the shared art guide.
- `03ea79a3` uses the path syntax the overlap checker recognizes. The graphics claim retains all paths from `492a4825`.
- `cc6870a1` updates the manual assignment and delegation instructions and records findings from the coordination review.

## Measured

The earlier Medium measurements retain their original settings. New graphics measurements belong to item 116.

## Coordination review

Matt now assigns work directly and retired continuous oversight. The following are recommendations for tooling, separate from the current [procedures](assignments.md).

| Finding | Recommendation |
| --- | --- |
| In the 100 commits ending at `e1bff847`, 32 touched ACTIVE and 24 changed only ACTIVE, assignments or both. Two agents editing adjacent rows conflicted during this review. | Use one record per assignment, containing goal, acceptance checks, owner, status, shared paths and the latest verified commit. Generate the backlog and active views from those records. Preserve the Git race check for taking the same assignment. |
| The [claim parser](../../tools/agents/status.sh#L96) ignores unquoted paths. Both original live lines had zero recognized paths. | Have a claim command write the canonical record. Reject empty or malformed path lists and add a regression for a mix of quoted and plain paths. Exempt dispatch placeholders. |
| [Run detection](../../tools/agents/status.sh#L15) relies on watcher PID files. Both manual agents were flagged even during pushes. | Distinguish manual, watched and unknown activity. Report the latest signed work and handoff. Require evidence before releasing a claim. |
| A fake watcher recovered a different item for the same agent name after an unrelated prior run. A fixture with an unknown machine requirement was eligible. | Bind recovery to the original item, clone and run token. Validate machine requirements before launch. Keep manual work outside automatic recovery. |
| The dellpc user service was disabled at review time. Its installed script matched `5dfea99e`, before the [reservation change](https://github.com/matt-azar/dinosaur-park/commit/fdac74ee). | Check deployment drift and old state before any unattended run. Leave the service off unless unattended dispatch is useful. |

For a trial, give one lead a player-visible goal and a reproducible acceptance check. Delegate independent pieces and use a fresh review for high-impact changes. Add a second lead for a separately shippable result. Compare coordination-only commits, conflicts, time to the first playable result and reopened defects over the next few assignments.

## Choices made

Keep dated evidence separate from instructions for current builds. The Godot-specific node proposal in item 21 was superseded by the removal of that host. Carry forward culling and visual checks under the current renderer.

## Tests

Built both executables from the [benchmark guide](../perf/standalone.md). Verified the two checkpoints and a short headless run. Checked raw save and slot conversion using the [offline importer](../import-saves.md). Tried the ground and route examples against the staffed park.

`python3 -B -m unittest discover -s tools/agents` passed 29 tests. Used the isolated test repositories for additional overlap, recovery, ranking and capability probes. After formatting the live records, injected directory, file and brace-group conflicts in a temporary copy. All three were detected. `tools/agents/status.sh --check-claims` passed on the real staged pair. No automation, service, production dependency or graphics default changed.

## Left

The documentation review is complete. The proposed tooling changes above are recommendations. Item 116 owns the live graphics comparison. No High or Ultra performance result is claimed here.
