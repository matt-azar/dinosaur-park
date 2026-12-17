# Agent coordination · item 118
Status: open

Codex@dellpc-2 · Dinosaur Park 0.4.0-beta.1 · December 17, 2026

## Done

- `b8950330` adds the shared record validator, commands, recovery inspection and lifecycle tests.
- Migrated nine assignments, including both manual claims and the dependency chain. The status pane and optional watcher read the same [records](items/). See [procedures](assignments.md).

## Measured

The [original review](documentation.md#coordination-review) found missed conflicts, misleading activity warnings and a recovery mismatch. The dellpc service was inactive and disabled before this work.

## Choices made

Generate views from Git on demand to avoid adding shared files to every commit. Parent agents own the outcome and can request focused independent review. The watcher remains disabled.

## Tests

Ran `python3 -B -m unittest discover -s tools/agents` in temporary repositories. Checked ranking, races, ownership, review revisions, scope collisions, status and token recovery. The launches use fake agents.

## Left

Check the shared board after the migration, verify the old service remains inactive and exercise final cleanup.
