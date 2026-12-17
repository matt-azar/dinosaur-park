# Agent coordination · item 118
Status: open

Codex@dellpc-2 · Dinosaur Park 0.4.0-beta.1 · December 17, 2026

## Done

Implemented a validated record format and a command that stages one record at a time. The initial tooling commit prepares for the migration. Continue using the published assignment instructions until the records land.

## Measured

The [original review](documentation.md#coordination-review) found missed conflicts, misleading activity warnings and a recovery mismatch. The dellpc service was inactive and disabled before this work.

## Choices made

Generate views from Git on demand to avoid adding shared files to every commit. Parent agents own the outcome and can request focused independent review. The watcher remains disabled.

## Tests

Ran `python3 -B -m unittest discover -s tools/agents -p test_work.py` in temporary repositories.

## Left

Migrate the assignments, status and dispatch tools together. Verify concurrent attempts and manual recovery, then update the shared rules.
