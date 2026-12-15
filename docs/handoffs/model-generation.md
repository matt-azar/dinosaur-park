# Model generation failures · codex-40
Status: done

## Done

- `df120d0` claimed generation and wrapper failure handling.
- `37798e5` fixed batch exit status, staged and checked downloads, protected the reference pair during replacement and checked resumed inputs. Added offline tests and recovery instructions.

## Measured

- The empty-stage willow example in [item 1](../tooling-review.md) went from exit 0 with Done to exit 1 naming the missing JPEG. Failed mesh redo stopped before fitting and packing.
- Baked the 484-triangle bollard in `.godot/bake40.tSycX5` with `bollard.build(stage, 'bollard')`, redirecting OUT to an isolated assets folder. Passed the JPEG through `generate.fetch` with a file URI and ran a copy of pack.gd in a minimal project with the installed shader and texture import. Both matched the installed bytes with cmp. SHA-256 prefixes were `fdfcf135ee32` (JPEG) and `5bd6be9c503c` (RES).
- No paid requests, asset edits or game changes.

## Choices made

Codex kept the existing wrapper’s fail-fast behavior. The generator finishes independent workers and submits each name once per batch. Checks cover JPEG start and end markers and GLB v2 header and length. They do not decode geometry or pixels. The URL is withdrawn during replacement, with a temporary hard link to the old image for rollback. A hard kill can leave an incomplete pair, which generation refuses. Use one writer per asset. Offline fitting still works without a URL.

## Tests

- `uv run --offline python tools/environment/test_generate.py -v` passed all four tests with local files and injected failures.
- `tools/test/run_all.sh -q -j 3` passed 17/17 before and after (103 s and 102 s).
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 20 s on `37798e5` (run.eVXziE).

## Left

- Queued the single-species fit and bind work as codex-41.
- Hash-based invalidation and archive comparisons remain separate in review item 4. No live service tests.
