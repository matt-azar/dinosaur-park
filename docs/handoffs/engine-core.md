# Standalone Zig terrain replay

Status: open

## Done

Codex@cloud-35d9 added and claimed item-52 in `8327950c` on 2026-12-16 UTC.

- `97adcd4d` adds the capture subagent's headless tool. I added an optional terrain brush for the second fixture.
- `af11302f` reads and checks the fixture and calls the game's unchanged `HeightField.heightAt`.
- `cee6ef16` adds the test subagent's hand-calculated fixtures and rejection cases.
- `342e2b04` adds direct queries, a padded grid and the independent triangle check.
- `c79ec0e1` records the [results](../engine-experiment.md#1-run-one-park-calculation-outside-godot) and [commands](../../tools/engine-experiment/README.md).

## Measured

Linux x86-64, Zig 0.17.1, Godot 4.7.2, game at `8327950c`. Each 8,263,740-byte fixture captured twice to the same SHA-256. Each replay ran twice in an empty environment with only the executable and that fixture. Both matched 333,313 of 333,313 reference heights on each pass. `readelf -d` found no dynamic section and `strace -e trace=%file` showed only the fixture opened.

| Seed 7, 256 cells | SHA-256 | Changed samples with padding | Worst vertex error before → after |
| --- | --- | ---: | ---: |
| Generated | `d03408724cd5ba6404bbdae4a541ab7b93268fffdf417f3e923843d285081ce2` | 0 | 0 → 0 mm |
| Brush on both high edges and the corner | `9e091c4d774e9aedd22c4575a582972342f642c22c08c136049aa8826ddf3d5c` | 41 | 1.586 → 0 mm |

The repeated row and column cost 2,060 extra bytes per grid. Nine edited vertices improved, none got worse. All 41 changes agree with independently rounded triangle heights. No change inside the old clamp. No frame timing or gameplay claim. The run directory in this cloud session is `~/.cache/dinopark-agents/engine-core-52/`. It holds the logs and `terrain-replay-linux-x86_64.tar.xz` with both fixtures, tests, source and executable.

## Choices made

Keep a strict control for the port. Measure an alternative by its geometric error, scope of changes and storage. The high-edge margin is a Dinosaur Park convention shared by the reference and Zig. The tiny difference was visible only after editing the boundary. Keep padding in the tool. Normal setup, game, extension and exports are unchanged, so no tick or row contract changed.

## Tests

- `tools/setup.sh`, `godot --headless --path . --import` and `zig fmt --check tools/engine-experiment/*.zig` passed. Invalid capture arguments and an unwritable path exited nonzero. Run capture after the native build finishes because it replaces the library.
- The README commands and all 12 Python checks passed. The three Zig files alone built and passed in Debug, ReleaseSafe and ReleaseFast. The extracted archive passed and rebuilt. A one-bit change to sample 199,999 correctly identified its index, coordinates and both bit patterns. A 32 MiB process limit still allowed clean rejection of a short file claiming the largest allowed grid.
- `tools/test/run_all.sh -j 2 -q` passed 18/18. `tools/test/run_all.sh -j 2 -k 'terraintest|nativeshow'` passed 2/2.
- Full regression suite pending.

## Left

Run the full suite and close item-52. The first captures, replay and independent experiments took about 0.4 hours through the focused checks.
