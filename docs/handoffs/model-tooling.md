# Item-12 · Model tooling
Status: open

Codex@mjapc · 2026-12-15

## Done

- `9a1f98e0`, `8b93e9d8`, `c4c9a09f` claimed review sections 4–6 and their tests. Test hygiene was already complete in codex-44.
- “Share the import cache” fixed the first-run test view so it shares the clone's Godot cache.
- Queue recovery (queue subagent) records the submission before sending and the result hashes after publication.

## Measured

- The first checked run put 295 MiB in its private view. The clone received no class cache. After copying back that import and reimporting, the new view used the clone's cache.
- Interrupted submission test counted one POST across two attempts. No fal calls or charges.

## Choices made

- Keep queue receipts private in the stage. Check ambiguous submissions manually before any further charge. Allow 30 minutes of polling per invocation.
- Fixed the test view as a separate small bug encountered during setup.

## Tests

- `bash -n tools/test/run_all.sh`. Sourced make_view in an empty fixture and verified view/.godot and .godot identify the same directory.
- First import reported unresolved font preloads. A subsequent `godot --headless --path . --import` passed.
- `uv run --offline python tools/environment/test_generate.py` passed 9 tests.

## Left

- Finish fit resumption, pack and face checks and the game suite.
