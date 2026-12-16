# Standalone Zig terrain and guest replay

Status: done

## Done

Codex@cloud-35d9 added and claimed item-52 in `8327950c` on 2026-12-16 UTC.

- `97adcd4d` adds the capture subagent's headless tool. I added an optional terrain brush for the second fixture.
- `af11302f` reads and checks the fixture and calls the game's unchanged `HeightField.heightAt`.
- `cee6ef16` adds the test subagent's hand-calculated fixtures and rejection cases.
- `342e2b04` adds direct queries, a padded grid and the independent triangle check.
- `c79ec0e1` records the [results](../engine-experiment.md#1-run-one-park-calculation-outside-godot) and [commands](../../tools/engine-experiment/README.md).
- `47456ded` records the terrain measurements before the full suite.
- `9de23cab` captures guest rows and routes from two parks and runs one walking step in Zig.
- `c3304ee3` reports guest results and the limits of the borrowed map.
- `00e74146` checks the same edge correction with just a change to the coordinate limit in a temporary build.
- `aa48e533` records the walking check in the brief and the two isolated livestock runs.

## Measured

Linux x86-64, Zig 0.17.1, Godot 4.7.2, game at `8327950c`. Each 8,263,740-byte fixture captured twice to the same SHA-256. Each replay ran twice in an empty environment with only the executable and that fixture. Both matched 333,313 of 333,313 reference heights on each pass. `readelf -d` found no dynamic section and `strace -e trace=%file` showed only the fixture opened.

| Seed 7, 256 cells | SHA-256 | Changed samples with padding | Worst vertex error before → after |
| --- | --- | ---: | ---: |
| Generated | `d03408724cd5ba6404bbdae4a541ab7b93268fffdf417f3e923843d285081ce2` | 0 | 0 → 0 mm |
| Brush on both high edges and the corner | `9e091c4d774e9aedd22c4575a582972342f642c22c08c136049aa8826ddf3d5c` | 41 | 1.586 → 0 mm |

The repeated row and column cost 2,060 extra bytes per grid. Nine edited vertices improved, none got worse. All 41 changes agree with independently rounded triangle heights. No change inside the old clamp. Both corner readers already clamp the indices. Setting the coordinate limit to `n` in a temporary copy of the Zig kernel produced the same corrections without extra grid memory. Substituting the original for this variant failed at sample 32,895 as expected. No frame timing or gameplay claim.

At `47456ded` each park supplied 351 rows at frame 240. One 1/15 s step moved 105 guests in the demo and 134 in the showcase. Respectively 10 and 7 advanced past a waypoint. Both return codes and remaining route lengths matched for every guest. All 40,716 fields matched to the bit. Repeat captures were byte-identical. The executable opened no files. The cloud run directory `~/.cache/dinopark-agents/engine-core-52/` holds the logs and `dinosaur-park-engine-core-linux-x86_64.tar.xz` with all four captures, tests, source and executables.

## Choices made

Keep a strict control for the port. Measure an alternative by its geometric error, scope of changes and storage. The high-edge margin is a Dinosaur Park convention shared by the reference and Zig. The tiny difference was visible only after editing the boundary. Keep padding in the tool. Normal setup, game, extension and exports are unchanged, so no tick or row contract changed.

For walking, use the guest test's numeric tolerance and report bit differences separately. Run `guests.move` and `turnHead` with no traffic on owned rows and routes. The temporary `Map` borrows only the slices `groundY` reads. Never call Godot initialization or cleanup on it. Traffic, group decisions, threading and the rest of the tick are outside this check.

## Tests

- `tools/setup.sh`, `godot --headless --path . --import` and `zig fmt --check tools/engine-experiment/*.zig` passed. Invalid capture arguments and an unwritable path exited nonzero. Run capture after the native build finishes because it replaces the library.
- The README commands and all 12 Python checks passed. The three Zig files alone built and passed in Debug, ReleaseSafe and ReleaseFast. The extracted archive passed and rebuilt. A one-bit change to sample 199,999 correctly identified its index, coordinates and both bit patterns. A 32 MiB process limit still allowed clean rejection of a short file claiming the largest allowed grid.
- `tools/test/run_all.sh -j 2 -q` passed 18/18. `tools/test/run_all.sh -j 2 -k 'terraintest|nativeshow'` passed 2/2.
- The guest capture and replay also passed import, 18/18 quick tests (including `guesttest`) and both focused terrain checks with the updates at `afa2d2f6`. The `zig test` in the README rejects a truncated capture, a wrong route cursor and an altered position.
- Ran all README commands again with the game at `4d990706`. The two terrain files and demo matched the archived inputs. Across game revisions, only five drawing fields for showcase guest 30 differed (`DYAW`, `WYAW`, `PHASE`, `WPHASE`, `PUSHX`). Routes and simulated positions matched. A second showcase capture on this revision was identical. Zig matched the reference in both versions. All three archived binaries also rebuilt and passed from the extracted package alone.
- At `47456ded`, `tools/test/run_all.sh -j 2` passed 126/127. Only the crowded livestock budget in `dinotest` failed (37.258 ms, limit 20 ms). Alone, `godot --headless --path . --fixed-fps 60 -- --demo --dinotest` passed before and after the experiment (13.259 and 11.938 ms crowded, 0.717 and 0.817 ms as played). Both used identical game scripts and native library.
- At `aa48e533`, `tools/test/run_all.sh -j 1` passed 127/127, including the livestock budget (12.396 ms crowded, 0.772 ms as played). The outer login shell reported an error after printing the summary. It did the same for `set -e; exit 0` alone. All 127 individual results were passes.
- With the map updates at `eac0a68f`, setup and all README commands passed. The terrain files matched the originals. The new showcase had 4,546 route points, 135 walkers and 6 who advanced. Rebuilding `walk.zig` with each revision's captures and the other's native sources passed in both directions. The edge variant also passed 45,765 more probes on 27 synthetic grids against exact triangle weights.
- The extra serial run at `eac0a68f` stopped at Matt's request after 9 passes, including the new `dinostuck` test. The earlier 127-test suite ran to completion.

## Left

Item-52 is complete. The next experiment in the report would share a read-only ground view and replay a batch with traffic and groups.
