# Independent builds and playable showcase · item 107
Status: done

## Done

Codex@dellpc · December 17, 2026. Commit 97bec7d produces the standalone game credits and package notices. [The catalog compiler](../../engine/data/export.py) now takes [a single editable source](../../engine/data/source.json) and the twelve rig files. The old table reader lives with the [shipping comparison tools](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/tools/engine-experiment/compare_catalog.py) and only reads data.

- `d943c5c9` compiles the neutral catalog. `f9448756` gives the source viewer the same model pack and `3cc0e737` supplies both [playable starts](engine-showcase.md).
- `54a92651` exports committed, declared inputs and starts a clean local build. `f6206a5f` isolates CPU tests from the SDL installation and the CLI from the font atlas. `60f06bec` keeps the Vulkan software runtime private.
- `248f76c1` covers the expanded tool palette and waits for a ranger to clear the garage apron. `f8ab8535` verifies completed build directories. `18681d6d` adds a manual simulator job and a separate viewer job. No workflow was dispatched.

## Measured

The source matches every original table, staff and simulation constant, species body and lifespan, in order. The 54,147-byte generated catalog keeps SHA-256 `5f4bfc71441e1bc8c2fe3ef8c2d77b26d8d416fdbc7da7a2b95af4983a76bd56`. The generated Zig constants differ from the previous file only in their source comment. The twelve credit chapters and notices are 99,404 bytes before platform additions.

A clean headless export of `88418e72` had 4,707 source inputs, eight generated files and seven measured outputs. The later source-only build at `f8ab8535` used 4,709 files and no project scripts, art caches or installed editor. All 508 tests passed, including seven shared kernel tests. The 299-entry model pack had 170,649,742 bytes and SHA-256 `a86ff20eb03d60b9f780ea2b4d64de29efb240305fd59d132fc9413370ad3631`. The starter opened with 11 guests and $42,230, the showcase with 215 guests and $960,940.

The detached compact build at `e97dbb60` verified all 4,717 inputs, 12 generated files and 17 outputs with the independent builder. See [optional desktop audio](engine-compact-audio.md#independent-build). A second detached export at `20d6307b` passed all 516 simulator, shared kernel and viewer CPU tests, opened a paying park, regenerated the starter and Day 13 showcase and ran both through the software viewer.

### Default candidate · 20d6307b

The detached build completed on December 17. It used `engine/standalone.sh all OUT --software --tests` followed by `engine/standalone.sh verify OUT`. The second command confirmed 4,717 inputs, 12 generated files and 17 outputs. The separate source archive was streamed back against every digest in `SOURCE.json`. Its entry script retained execute permissions. The model pack contains 170,649,742 bytes, SHA-256 `2becc46b23fbce35fa124f44088fdfc5b3096ab86c129e314ec32c8f646ac273`.

This build contains [three PCM desktop packages](engine-desktop.md#desktop-packages-from-the-same-source) and a [browser site](engine-browser.md). All use the same two islands, 299-entry model library, Zig 0.17.1 and local native module. The optional Vorbis archives were a separate trial. The downloadable channels and Geonomos dependency selection are unchanged. Local copies of the source, receipts, packages and hardware fixtures are under `Zig Preview/Release checks/Candidate - 20d6307b` on dellpc.

The final local folder passed its 3,905-file checksum check. The Linux and web installations matched the archive entry lists and bytes. All four archives included the same two parks and model pack. Launching the delivered Orbit Rex shortcut through the desktop entry opened HQ, played the table and wrote a score and Last visit to the isolated preview profile.

## Choices made

Separate per-park data from program constants. An ordinary new game starts with the definitions in the build. An existing park has its own embedded definitions. The game source is independent of the shipping comparison. The two editions share attribution text for assets and the runtime. The standalone title and the package include the original license texts and the Apache 2.0 and CC BY 4.0 texts from the system SPDX collection. Desktop packaging adds dependency notices.

## Tests

- Run `python3 -B engine/data/test_export.py` and `python3 -B engine/data/export.py --check`.
- On a full checkout the one-time cross-check is `python3 -B tools/engine-experiment/compare_catalog.py`. The separate parser tests in `test_catalog.py` still cover expressions, duplicates and missing inputs.
- A copy of the source with a $321 starting fee produced a separate catalog. A new island started at $321 and retained that price after advancing 30 ticks and reloading. The original save on the same seed still charged $300.
- Run `python3 -B tools/standalone/notices.py OUT` and repeat with `--check`.

Run the [clean build](../standalone-build.md) with `--software --tests` for local qualification, then run `engine/standalone.sh verify OUT`. The archived source command can repeat this with no repository access.

## Left

Items 77, 97 and 84 cover the remaining visual, performance and platform checks. Confirm the exact deployment revisions before switching channels. The local December 15 reference includes the four verified exports, source `536b4f67` excluding personal parks, the `afa2d2f6` test record and isolated captures. Its Linux and Windows packs both hash to `e96cbc5f457a411c36db4a03cf71d84210d8066ba7dd69fa83d80f3ae9c5e07d`. The reference is outside the checkout. No upload was made.
