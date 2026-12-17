# DP-Zig development cleanup · item 113
Status: done

December 17, 2026 · Codex@dellpc · [DP-Godot v2026.12.17+g0ac406c5 and DP-Zig](../versions.md)

## Done

- `af78a923` retired the editor project, extension, bindings, imported resources, obsolete scripts and CI on dev. `./play` launches the standalone game.
- `4b3f52c5` moved all 21 retained local Zig files to [engine/src/kernels](../../src/kernels). Updated the module mapping, host builders, clean export and disposable comparisons together.
- `f76c0c51` switched Dave's vocabulary input to the game catalog and staff JSON. Removed the old editor-dependent art stages and their tests.
- `d033989d` updated operating rules, setup, [navigation](../orientation.md), [kernel ownership](../kernels.md) and [checks](../testing-flags.md).
- `be1100ee` recorded the [candidate result](geonomos.md), versions, build procedures and historical comparison inputs.
- `e1299c49` updated the art guides and documented the [proposed repository layout](../zig-engine.md#repository-layout).
- `f9d5bc4e` updated kernel comments and archived test links. The final committed source export contains 4,735 files.

## Measured

- A clean Linux ReleaseSafe build of DP-Zig v2026.12.17+g4b3f52c5 passed 535 tests across core (18), kernels (7) and game (510). The normal opening and showcase passed offscreen checks. A converted park with 31 dinosaurs and 36 livestock loaded, verified and rendered with zero failed models.
- The web build from that same source export verified 73 site files and a 175,435,146-byte ZIP. The desktop and web builders used the same local module.
- The seed 12345 sandbox checkpoint at tick 900 was identical after a restart at 450 with four workers and an uninterrupted single-worker run. The isolated Geonomos simulator comparison also matched across restarts and a full year.

## Choices made

The shared module remains `@import("park")`. It now resolves to `engine/src/kernels/standalone.zig`. Zig stays at 0.17.1. The RNG matches the shipping source byte for byte. Production keeps the local implementations. Preserve the shipping snapshot and the optional offline save importer. Historical documentation can still refer to old paths.

## Workarounds

The optional guest walk comparison requires two external reference captures. Without those files I checked compilation with temporary placeholder inputs and did not run that replay. The normal headless suite and candidate comparison have their own inputs.

## Tests

- Run `tools/setup.sh`, `tools/test/run_all.sh -q` and the [fixed seed check](../testing-flags.md#deterministic-run).
- Run `python3 -B -m unittest discover -s tools/agents` and `python3 -B -m unittest discover -s tools/environment`. All 29 agent and 16 offline art tests passed.
- Run `engine/standalone.sh viewer NEW_DIRECTORY --jobs 2 --tests --software` and `engine/standalone.sh verify NEW_DIRECTORY`. From its `source/` directory use `engine/web.sh build --output NEW_WEB_DIRECTORY` and `engine/web.sh check NEW_WEB_DIRECTORY/DinosaurPark-web.zip`.
- For the exact game and candidate revisions, see the [integration ledger](geonomos.md). A fresh export at DP-Zig v2026.12.17+gf9d5bc4e also resolved the version and unchanged RNG without a native directory.

## Left

The [root package](../zig-engine.md#repository-layout) followed in item 114. The [roadmap](../standalone-roadmap.md) tracks hardware and release qualification. This cleanup made no release, changed no player channel and did not certify native Windows or macOS play.
