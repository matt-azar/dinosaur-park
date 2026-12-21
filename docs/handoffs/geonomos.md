# Geonomos integration ledger · item 100
Status: open

**Live Geonomos dependencies — zero.** Production uses the [local kernels](../kernels.md). Matt authorized isolated comparisons only. A successful comparison leaves dependency adoption, removal of local code and publication subject to separate approval.

## Choices made

Keep this ledger on [Dinosaur Park dev](https://github.com/matt-azar/dinosaur-park/blob/dev/docs/handoffs/geonomos.md). Link evidence here from both projects. See the [Geonomos separation plan](https://github.com/matt-azar/Geonomos/blob/dev/docs/separation.md).

- Geonomos maintains reusable primitives, their public interfaces, isolated comparisons and benchmarks. It can advance independently without importing game code.
- Dinosaur Park owns the production hosts, game rules, data, interfaces and save formats. Record consumer and candidate revisions together.
- Flag changes to `src/kernels/rng.zig`, Zig 0.17.1, the `park` module mapping or host entry points before integration. Rerun affected comparisons on the exact revisions. Earlier reports retain the paths that existed then.
- Append dated results with both commit IDs, compiler, host, command, outcome and remaining gaps. A pass applies to that pair and scope only. Record an adopted dependency and its rollback revision separately after coordinated approval. Never track a moving branch as a game dependency.

## Done

| Subsystem | Geonomos responsibility | Dinosaur Park responsibility | Evidence at the pair below | Next check |
|---|---|---|---|---|
| RNG | Seeded streams and draw helpers | Stream keys, draw order and saved state | Vectors, observed park year and candidate-only runs passed | Coordinate any adoption separately |
| Storage | Buffer ownership and snapshots | Godot packed arrays, standalone allocator | Row and snapshot fixtures passed | Host lifetimes across saves |
| Jobs | Partitioning and scheduling | Order of simulation work and event merges | Partition fixtures passed | Real workload, one and four workers |
| Spatial index | Generic queries | IDs, entity flags and precision rules | Filtered radius fixtures passed | Fractional boundary cases in a real park |
| Navigation | Search, weights and edge handling | Roads, gates, body clearance and policy | Grid and traffic fixtures passed | Blocked trips after park edits |
| Terrain | Height sampling and mesh primitives | Island generation, ecology and edits | Height fixtures passed | Mesh and edit comparisons |
| Simulation and saves | Clock, entities, events and serialization primitives | Game tick order, schema and migrations | Untested here | Restore and replay old parks |
| Presentation | Rendering, input, UI framework and audio | Layout, assets, controls and content | Untested here | Separate interface and performance pass |

## Measured

### DP-Zig v2026.12.17+g50d13b87 × Geonomos v2026.12.17+g7fd71a98

December 17, 2026 · Codex@dellpc · Linux x86-64 · Zig 0.17.1 · ReleaseSafe

- The [repository-root layout](../zig-engine.md#repository-layout) maps `park` to `src/kernels/standalone.zig` and `content` to `data/root.zig`. The CLI entry point is `src/main.zig`. The move preserved the bytes of `src/kernels/rng.zig` and the public park import. No production dependency changed.
- Ran `tools/engine-experiment/compare-layout.sh "$geo" 50d13b87b4bed0b45d2318e3c79fb0cc94d0091f` against `7fd71a989d9c5758fee665644a66f7946366cf73`. Only the disposable driver and stress script received path adaptations.
- Passed gate, pack, pacing, restart, opening, 1,025-animal herd and full-year comparisons. The 8,341-event log and checkpoint hashes match the prior layout. The pack listing now uses `data/game.json` and `data/examples/park.json`.

### DP-Zig v2026.12.17+g4b3f52c5 × Geonomos v2026.12.17+g7fd71a98

December 17, 2026 · Codex@dellpc · Linux x86-64 · Zig 0.17.1 · ReleaseSafe

- The game moved `native/src/` to `engine/src/kernels/`. The build and direct compiler commands now resolve `park` to `engine/src/kernels/standalone.zig`. Gameplay imports remain `@import("park")`. The RNG still has SHA-256 `55ccf67df99cf56ed001f582d2bc6df1c24da82a265112ff56ada0e89aae1f99`.
- Compared game `4b3f52c5cd8bc1642a6db5ccf452f7f55149623c` and candidate `7fd71a989d9c5758fee665644a66f7946366cf73` with `tools/engine-experiment/compare-layout.sh "$geo" 4b3f52c5cd8bc1642a6db5ccf452f7f55149623c`. The adapter updated the archived driver's source paths and omitted the retired extension entry point. Both source checkouts stayed intact.
- The simulator passed all three gate checks, pack and pacing comparisons, cross-implementation restarts, the 1,771-event opening, 1,025-animal herd and full year. The 8,341-event year log matched the previous comparison. Its checkpoint SHA-256 was `669a11b9380e17231a4ca558ef94c7ef9fd2901af6f79952ca100fbeaf89c6e1`.
- This result covers the disposable simulator comparison. The desktop and browser production builds keep using the local implementation.

### DP-Zig v2026.12.17+gd853c033 × Geonomos v2026.12.17+g7fd71a98

December 17, 2026 · Codex@dellpc · Linux x86-64 · Zig 0.17.1 · ReleaseSafe

- Preserved shipping reference [DP-Godot v2026.12.17+g0ac406c5](https://github.com/matt-azar/dinosaur-park/tree/shipping/godot) at `0ac406c5bd0d88c787d1358f7cb7009fa8d166b1`. Both editions existed there. See [version labels](../versions.md) and [source ownership](../zig-engine.md#standalone-source-layout).
- Compared game `d853c0332fab15e27267a1f6f6929d6be8c0495b` and Geonomos `7fd71a989d9c5758fee665644a66f7946366cf73`. Run `tools/engine-experiment/compare-layout.sh "$geo" d853c0332fab15e27267a1f6f6929d6be8c0495b` using the driver added in `4fbb7029`. No production provider changed.
- The trial substituted random streams, clock pacing, command queue, observation stream, job chunks, row storage, pack I/O and gate motor updates in disposable copies. The gate pair test exercised save and closing. The first trial failed compilation because the game now persists a notification log. The corrected adapter records each game notification before handing the observation to the generic stream. Keep this distinction in any permanent interface.
- The opening produced the same 1,771 events and checkpoint across uninterrupted and resumed runs. The herd case matched with 1,025 animals and 6,178 events through tick 603. Both used helper threads. Other matching schedules covered attractions, operations, dispatch, rounds and research.
- The full year matched across restarts through tick 172800. The 8,341 events after opening had SHA-256 `d9915264375091e460b26e98f647cbb97343befe98cc31708e8ba9dc978d459e`. Checkpoint SHA-256 was `669a11b9380e17231a4ca558ef94c7ef9fd2901af6f79952ca100fbeaf89c6e1`. Verification, finance, operations, visitors and wildlife reports matched. The headless trial uses no private staff data or viewer. This pair has no comparative viewer or performance results.
- Separately, the local simulator and viewer built, 510 game tests passed and the isolated core passed 18 tests in a directory containing only core sources. The installed assets rendered an imported 31-dinosaur park with zero failed models. All 391 preexisting Zig sources other than build.zig matched the pre-move tree after resolving import and embed paths. Paired pre-move and post-move binaries produced byte-identical openings and 900-tick imported park replays under matching inputs. Staff dialogue tables change the saved story bytes if absent. The CLI launcher now supplies PARK_STAFF consistently outside the repository too.
- `1e91750a` added build labels to developer commands and standalone manifests. Its standalone export verified 4,734 files and reported the same version without Git. `4fbb7029` added the candidate driver and launcher fix.

### Earlier individual systems

2026-12-16 · Codex@dellpc · Linux x86_64 · Zig 0.17.1

| Input | Revision | SHA-256 of RNG source |
|---|---|---|
| [Dinosaur Park](https://github.com/matt-azar/dinosaur-park/commit/4a5a1f6657537ec5f9fe55b7edf0fbff24e2f92c) | `4a5a1f6657537ec5f9fe55b7edf0fbff24e2f92c` | `55ccf67df99cf56ed001f582d2bc6df1c24da82a265112ff56ada0e89aae1f99` |
| [Geonomos](https://github.com/matt-azar/Geonomos/commit/1c87253b5e6f19dd50f5a97d9d0039b5016aa30a) | `1c87253b5e6f19dd50f5a97d9d0039b5016aa30a` | `0bc8f32b1e16ccc2daafcf6b0f73233738d9ddf4eee46c219bb3324c8b1be63f` |

Geonomos `tools/compare.zig` passed 65,536 stream keys and 262,144 draws across next, below, float and range. The six additional Geonomos systems checks passed against the same game revision. They cover fixtures only.

The headless ReleaseSafe trial used seed 12345, 128 cells, four workers and the operations example through tick 3320. Both runs produced byte-identical initial islands, opening logs, staffed saves, 56,909 subsequent events and final saves at tick 172800 (24 days). The final checkpoint round-tripped with game digest `cbdfb23c869431898b7a99dd31398732137d87c7cba07260dab555903e518169`. SHA-256 of the event log was `9a5ce915263ee6aadd8c6979e4ca46a4d6217d558988426ac037ee7e4bc9adda` and of the save file was `29daaa9e0b183584dd750a4c593ed3853f490ca41aa36e7693af2a3ef0ee30be`.

### Candidate-only runs · 2026-12-16 · Codex@dellpc

Linux x86_64, Zig 0.17.1, Geonomos `1c87253b5e6f19dd50f5a97d9d0039b5016aa30a`. RNG source hashes unchanged from the table. The disposable candidate archives omit `native/src/rng.zig`. Only their build scripts supply the Geonomos module to native code. Imports in those copies use `@import("geonomos").rng`. Production imports, entry points, package files and Zig version are unchanged.

**Standalone Zig** · Dinosaur Park `dc2fb25d4dbd44313261c96402d04ba7b883ace3`. Built the simulator and SDL3 viewer in ReleaseSafe with each provider. The standalone candidate used only the engine, native source and Geonomos source archives. The [research scenario](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-research.md) with four workers gave identical events and saves through the first Deinonychus release at tick 21951. Both viewers opened the control save, rendered the park offscreen, advanced 15 ticks and wrote exactly the same bytes as a one-worker control simulator. Event SHA-256 was `976cd524aee9ad264d0e8d9e6b976ebf30a5d10cba6a795bd1e024728a040936`. Save SHA-256 at tick 21966 was `a74ab8cd2f8ddc48da6d9586624ea467d38bb2c2f39c36fa173797a751c44f86`. The dedicated research stream stays game-owned. This check exercises the native RNG through the park simulation.

**Earlier compatibility check** · Dinosaur Park `d26609d2103ddfb6ffc611a09df91c9b7e39aca0`. The standalone ReleaseSafe control and replacement produced identical islands, opening events, staffed and year-end saves, events and verification output. Hashes match the previous 24-day trial. The candidate also loaded the one-worker control save from tick 30600 mid-storm, continued with four workers to 172800 and matched both the uninterrupted log and save byte for byte.

The shipping extension built in ReleaseFast on Godot 4.7 stable. Both native and 600-frame reload checks passed, with matching before and after state summaries across builds. The 1,500-visitor showcase at 2,000 frames produced identical row checksums with one control worker and eight candidate workers. These are compatibility results for the shipping build only. The standalone check below runs without it.

Local wall times include startup. Each comparison used four workers, one warmup and four alternating measured pairs. Median standalone time for 43,200 staffed ticks was 2.069 s for each. The 4,000-frame headless demo medians were 12.895 s control and 12.894 s candidate. A build overlapped the last demo sample. These observations do not establish a speedup.

## Tests

The [candidate test](../../tools/engine-experiment/rng-candidate.sh) defaults to the standalone simulator and SDL3 viewer. It archives only the engine and native sources from the game. Use a new directory and a configured viewer SDK environment. The optional historical check also builds the shipping extension. Results and disposable builds remain in the specified directories.

```bash
geo=/path/to/Geonomos
candidate=1c87253b5e6f19dd50f5a97d9d0039b5016aa30a
trial=tools/engine-experiment/rng-candidate.sh
"$trial" "$geo" "$candidate" dc2fb25d4dbd44313261c96402d04ba7b883ace3 /tmp/park-standalone
"$trial" --legacy-host "$geo" "$candidate" d26609d2103ddfb6ffc611a09df91c9b7e39aca0 /tmp/park-legacy
```

### Earlier observer trial

From the Dinosaur Park root with a trusted local Geonomos checkout containing the specified commit, run the [isolated trial](../../tools/engine-experiment/rng-trial.sh). The script archives both commits to a temporary directory and removes it on exit. It ignores uncommitted changes. No downloads, manifest edits or installed binaries.

```bash
geo=/path/to/Geonomos
candidate=1c87253b5e6f19dd50f5a97d9d0039b5016aa30a
game=4a5a1f6657537ec5f9fe55b7edf0fbff24e2f92c
tools/engine-experiment/rng-trial.sh "$geo" "$candidate" "$game"
```

The control builds unchanged game sources. Only the disposable observer build directs the standalone, world and animal RNG imports through [a comparison wrapper](../../tools/engine-experiment/rng-trial.zig). It checks initial state, every observed result bit and the post-draw state. All gameplay values come from the game RNG. The production build graph never sees the wrapper.

For the additional systems checks use clean checkouts at the two revisions above and run `bash "$geo/tools/compare-systems.sh" "$PWD/native/src"` from the game root.

## Left

Coordinate any dependency change with Matt and Geonomos first. Pin both revisions, repeat the candidate comparison and exercise the target hosts before switching. For the old two-host and observer experiments use the historical revisions named above.
