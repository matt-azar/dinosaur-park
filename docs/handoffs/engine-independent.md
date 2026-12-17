# Independent builds and playable showcase · item 107
Status: open

## Done

Codex@dellpc · December 17, 2026. Commit 97bec7d produces the standalone game credits and package notices. [The catalog compiler](../../engine/data/export.py) now takes [a single editable source](../../engine/data/source.json) and the twelve rig files. The old table reader lives with the [shipping comparison tools](../../tools/engine-experiment/compare_catalog.py) and only reads data.

## Measured

The source matches every original table, staff and simulation constant, species body and lifespan, in order. The 54,147-byte generated catalog keeps SHA-256 `5f4bfc71441e1bc8c2fe3ef8c2d77b26d8d416fdbc7da7a2b95af4983a76bd56`. The generated Zig constants differ from the previous file only in their source comment. The twelve credit chapters and notices are 99,404 bytes before platform additions.

## Choices made

Separate per-park data from program constants. An ordinary new game starts with the definitions in the build. An existing park has its own embedded definitions. The game source is independent of the shipping comparison. The two editions share attribution text for assets and the runtime. The standalone title and the package include the original license texts and the Apache 2.0 and CC BY 4.0 texts from the system SPDX collection. Desktop packaging adds dependency notices.

## Tests

- Run `python3 -B engine/data/test_export.py` and `python3 -B engine/data/export.py --check`.
- On a full checkout the one-time cross-check is `python3 -B tools/engine-experiment/compare_catalog.py`. The separate parser tests in `test_catalog.py` still cover expressions, duplicates and missing inputs.
- A copy of the source with a $321 starting fee produced a separate catalog. A new island started at $321 and retained that price after advancing 30 ticks and reloading. The original save on the same seed still charged $300.
- Run `python3 -B tools/standalone/notices.py OUT` and repeat with `--check`.

## Left

Recreate the edited showcase layout, test fresh builds without old tools, check packaging on the target platforms and record qualification.
