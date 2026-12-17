# Repository-root package · item 114
Status: done

December 17, 2026 · Codex@dellpc · [Versions](../versions.md)

## Done

- `0e8b862f` moved the Zig package, application entry points, content, host code, launchers and regression scenarios into the [root layout](../zig-engine.md#repository-layout). CI and packaging use the same paths.
- `50d13b87` updated the disposable Geonomos stress runner. See the [ledger](geonomos.md).
- `29e174f8` updated the shared rules, documentation and command references.
- `736ffe05` repaired import of a historical 96-cell v2 fixture. `643bfd04` added `zig build importer` and explicit export inputs.

## Measured

DP-Zig v2026.12.17+g0e8b862f passed 536 Zig tests and four catalog tests. The Linux viewer rendered the showcase offscreen with 119 models and zero failed loads. The web archive passed structural checks with 73 files. The ReleaseSafe headless build verified 4,740 source inputs, eight generated files and seven outputs. The final export at DP-Zig v2026.12.17+g643bfd04 included 4,738 inputs and independently built both the simulator and importer after data regeneration.

## Choices made

The root manifest uses the placeholder package version 0.0.0. Keep edition and commit labels for game builds. Shared Zig tests that need internal source access and viewer benchmarks stay under `src/`. End-to-end scenarios and fixtures are under `tests/`. The independent content module owns embedded inputs and catalog definitions. Both the core and kernels remain local.

## Workarounds

The offline converter uses the shipping missing-seed default. It adds the old map size only to the imported park and restores prerequisites for parks that predate the study system. The v2 park retained 23 buildings and five dinosaurs through another 900 ticks. The v10 conversion stayed byte-identical.

## Tests

Run `zig build test`, `python3 -B -m unittest discover -s data`, [headless scenarios](../testing-flags.md), [standalone builds](../standalone-build.md), [comparison](geonomos.md) and [save import](engine-import.md). The focused runs covered resources, economy, visitors, operations, construction, commands, editing, all island sizes, a normal opening and save round trips.

## Left

No release or production dependency changes. Native Windows and macOS runs and interactive browser qualification remain outside this layout change.
