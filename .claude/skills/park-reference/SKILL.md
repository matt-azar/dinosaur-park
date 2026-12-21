---
name: park-reference
description: Check the frozen Godot 0.3.1 game before changing how Dinosaur Park plays, looks, sounds or is priced, and record deliberate differences. Use before redesigning, rebalancing, replacing or removing any feature, screen, key, price, layout or interaction, when asked how something worked before or whether behavior matches the old game, when a parity, UI diff or input diff check fails, and whenever a change needs a line in docs/engine-changes.md.
---

# Checking against 0.3.1

Godot 0.3.1 (tag `v0.3.1`, `0ac406c5`, branch `shipping/godot`) is the playable specification for features, prices, layout, interactions and quality. Agents may improve on it, but only after looking at what it does, because a redesign made from memory silently drops things players use. Every feature stays unless Matt approves its removal.

Backward compatibility is not the goal: it never dictates architecture, data formats or release criteria. The reference settles what the player gets, not how the code is built.

Reference: [versions](../../../docs/versions.md), [engine changes](../../../docs/engine-changes.md), [feature coverage](../../../docs/engine-parity.md), [comparison inventory](../../../docs/parity-inventory.md), [recovery procedure](../../../docs/parity-recovery.md).

## 1. Read the reference without leaving `dev`

Read it straight from Git. Do not check the branch out in your clone, and never push to `shipping/godot`.

```sh
git fetch origin tag v0.3.1
git ls-tree -r --name-only v0.3.1 -- scripts/ | grep -i ticket
git grep -n -i "ticket price" v0.3.1 -- scripts/
git show v0.3.1:scripts/main.gd | less
```

The reference keeps its GDScript in `scripts/`, with `scenes/`, `shaders/`, `assets/` and `native/` beside it. To run it, export a copy outside the checkout (`git archive v0.3.1 | tar -x -C "$(mktemp -d)"`) and use an isolated profile.

Check both the source and the player-facing starting state. Example scenarios and experiments in the reference can override a default, so a number found in one file is not yet the shipping value.

## 2. Find what already maps to it

- The [comparison inventory](../../../docs/parity-inventory.md) holds 647 source-linked checks across twelve player workflows, with the reference and current source locations for each. Build the searchable report:

  ```sh
  mkdir -p .zig-cache/comparison
  python3 -B tools/standalone/parity_inventory.py --html .zig-cache/comparison/index.html --json .zig-cache/comparison/index.json
  ```

- [engine-parity.md](../../../docs/engine-parity.md) says where each capability lives now, and [engine-mechanics.md](../../../docs/engine-mechanics.md) how the mechanics work.
- Search [engine-changes.md](../../../docs/engine-changes.md) for the area first. A difference you are about to "fix" may be deliberate, or vetoed.

## 3. Compare at the moment a player would notice

A feature list cannot show a key that reaches the wrong handler or a window that lost a button. Use the gates that compare the two games directly:

| What | Command | Guide |
| --- | --- | --- |
| Every key in every player state | `zig build test-inputdiff` | [tools/inputdiff](../../../tools/inputdiff/README.md) |
| Every element of all 48 interface views | `zig build test-uidiff` | [tools/uidiff](../../../tools/uidiff/README.md) |
| Deterministic scenarios | `zig build test-paritydiff` | `tools/paritydiff/` |
| Look and lighting | Matched stills, same save, camera and light | The `park-playtest` skill |

When the UI diff reports `DIFF`, fix the interface or, for an approved deliberate difference, add it to `tests/fixtures/uidiff/accepted.tsv` citing its engine-changes line. `known.tsv` is for real discrepancies still waiting on a fix. Do not move a row into either list just to pass.

## 4. Decide

- **It matches, or you are restoring it:** no line needed. A plain bug fix, or making something work as its doc says, needs none either.
- **You are changing what the player gets, on purpose:** the replacement needs a clear advantage. Add one line to the end of `docs/engine-changes.md`, in the same push as the change:

  `- YYYY-MM-DD · item-N · area · what is different from the Godot game, and why · commit · how to see it (a test, a flag, a picture)`

  Nothing is ever deleted from that list. A vetoed line is marked `VETOED (Matt, date)` with the item that puts it back.
- **You would drop or postpone a feature for good:** stop and ask Matt. That is not a line in the log.

## 5. Label what you compared

Use version labels in handoffs and measurements: `Dinosaur Park v0.5.1-dev+g<commit>` from `tools/standalone.sh version` for the current build, `Godot 0.3.1 (0ac406c5)` for the reference, and say which is the baseline. 0.3.0 (`v0.3.0`, on `master`) is the Devlog 3 release, and `v0.4.0-beta.1` the standalone Zig snapshot. Old saves come over only through [the importer](../../../docs/import-saves.md). The live save format owes the old one nothing.
