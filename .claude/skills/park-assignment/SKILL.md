---
name: park-assignment
description: Claim, track, review and close a Dinosaur Park assignment with tools/agents/work.py. Use before editing anything that will take more than one commit, when Matt hands over an outcome, when picking up or resuming an item, when recording progress or an independent review, when writing or folding in a handoff, and before stopping work (finish or pause). Also use when a push is rejected over claims or another agent owns a file you need.
---

# Dinosaur Park assignment

Several agents push to `dev` at once. The claim is what stops two of them from rewriting the same file, and the handoff is what the next agent starts from. Both only work when they are pushed before the edits they describe.

The full procedure and every rule is in [assignments.md](../../../docs/handoffs/assignments.md). This is the order to do it in. Run everything from the repository root.

## 1. Before touching a file

```sh
git fetch origin dev && git rebase origin/dev
tools/agents/status.sh --once
tools/agents/work.py active --rev origin/dev
```

- **Your name** is `Kind@host`, kept for the whole assignment: `Claude@dellpc`, `Codex@dellpc-2`, `Claude@cloud-3f9a`. Subagents work under their parent's name.
- **Your clone.** On Matt's computers work in your own clone, never in `~/Projects/dinosaur-park` (his uncommitted edits live there), unless he started you there and `git status` is clean.
- **Is a claim needed?** A fix that lands as one commit in a file nobody claims needs none: commit, push, done. Anything longer needs a claim first.
- **Does someone own the path?** If `active` shows your files under another owner, follow rule 13 in assignments.md: a small independent edit may land with a note in their handoff, a substantial one is recorded as a dependency while you do other work. Never duplicate a system to get around a claim.

## 2. Claim and push

New outcome (Matt's direct assignment or one you found):

```sh
agent=Claude@dellpc
tools/agents/work.py new --title "Short title" --rank 20 \
  --goal "What the player gets" --accept "How to tell it is done" \
  --owner "$agent" --path src/game/research/ --path tests/research.sh
```

Existing open item: `tools/agents/work.py claim item-123 --owner "$agent" --path ...`. Widen later with `scope item-123 --owner "$agent" --path ...`, and release finished paths with `scope --drop PATH`.

- One `--path` per file or directory, as narrow as covers the result. A claim over 60 files (outside `assets/`) is refused. Include files a subagent will write.
- Add `--risk simulation|saves|architecture|graphics` when the work is consequential in that way. It makes an independent review mandatory before `finish`.
- The handoff defaults to `docs/handoffs/<id>.md`. Pass `--handoff` at creation for a topic name.

The command only stages one JSON record. Then:

```sh
tools/agents/status.sh --check-claims
git commit -m "Claim: item-123 <goal>" -m "Agent: $agent"
git fetch origin dev && git rebase origin/dev && tools/agents/status.sh --check-claims
git push origin dev
tools/agents/work.py show item-123 --rev origin/dev    # confirm you are the published owner
```

Rerun `--check-claims` after every rebase, because a rebase can merge two records that claim overlapping paths. If the push is rejected, fetch again. Whoever published first keeps the item. If two new items took the same number, recreate only yours at the next free ID.

## 3. While working

- Commit and push working stages regularly. Every commit message ends with `Agent: <name>`, plus any attribution lines your harness requires.
- Keep `docs/handoffs/<topic>.md` current in the same pushes. `Status: open` under the title, then **Done** (each commit and what it did), **Measured**, **Choices made** (not yet confirmed by Matt), **Workarounds**, **Tests** (commands to rerun), **Left** (in order). See [handoffs](../../../docs/handoffs/README.md).
- After a verified milestone:

```sh
tools/agents/work.py progress item-123 --owner "$agent" --revision HEAD \
  --checks "What ran and what it showed" --next "What comes next"
```

## 4. Independent review (risk-flagged work)

Commit the implementation, then `tools/agents/work.py brief item-123 --revision HEAD` and give that brief to a reviewer who did not write the change (a fresh subagent is fine). Ask it to challenge the specific failure mode at that commit, reading the diff and the evidence, not your summary. Fix what it finds, recheck, then record who reviewed and what they concluded:

```sh
tools/agents/work.py review item-123 --owner "$agent" --by "independent-reviewer" \
  --revision HEAD --summary "What was compared and the outcome"
```

Self-review is rejected. Review and `finish` must name the same verified commit.

## 5. Before stopping

Never leave a claim open on work you have stopped. A claim [lapses](../../../docs/handoffs/assignments.md#lapsed-claims) after six hours without a commit, and the next `work.py` change by anyone releases it. Commit the released records with yours.

- **Done:** set the handoff to `Status: done`, commit everything in the claimed paths (untracked files block completion), then
  `tools/agents/work.py finish item-123 --owner "$agent" --revision HEAD --checks "..."`, commit the record and push. A finished handoff is later folded into the area's `docs/` note and deleted (see "Folding one in" in the handoffs README).
- **Not done:** `tools/agents/work.py pause item-123 --owner "$agent" --state open|waiting|blocked --next "the next action"`, keep the handoff open and push. Use `waiting --after item-N` for a prerequisite and `blocked` when someone must step in.
- **Resuming:** `git fetch origin dev && tools/agents/work.py recover item-123` before touching local edits. It only reports. Confirm the previous session has stopped before taking over.

## What waits for Matt

Publishing, uploads, deleting project files, messages or posts. fal spending past the limits. Any run on `mjapc`. Dropping a feature, switching to Geonomos, removing a shared implementation. Flag changes to `src/kernels/rng.zig`, the Zig version or how builds expose `park` before making them. Ordinary commits and pushes to `dev` are authorized. The exact list is rule 5 in assignments.md.
