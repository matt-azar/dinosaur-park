# Geonomos integration ledger · item 100
Status: open

**Live dependency count: zero.** Matt authorized isolated comparisons on December 16, 2026. The target is a standalone Zig game. Keep production on the local native code. No dependency switch, shared-code removal or publication of game code is authorized by passing a check.

## Choices made

Keep this ledger on [Dinosaur Park dev](https://github.com/matt-azar/dinosaur-park/blob/dev/docs/handoffs/geonomos.md). Link evidence here from both projects. See the [Geonomos separation plan](https://github.com/matt-azar/Geonomos/blob/dev/docs/separation.md).

- Geonomos maintains reusable primitives, their public interfaces, isolated comparisons and benchmarks. It can advance independently without importing game code.
- Dinosaur Park maintains both host adapters, the shipping rules, data, interfaces and save format. The game integrator records candidate and consumer revisions, checks behavior against the shipping game and owns any eventual rollout and rollback.
- Flag changes to `native/src/rng.zig`, Zig 0.17.1, native module imports or either host's entry point before integration. Mark affected evidence stale and rerun against the new pair. Normal gameplay work continues independently.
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

2026-12-16 · Codex@dellpc · Linux x86_64 · Zig 0.17.1

| Input | Revision | SHA-256 of RNG source |
|---|---|---|
| [Dinosaur Park](https://github.com/matt-azar/dinosaur-park/commit/4a5a1f6657537ec5f9fe55b7edf0fbff24e2f92c) | `4a5a1f6657537ec5f9fe55b7edf0fbff24e2f92c` | `55ccf67df99cf56ed001f582d2bc6df1c24da82a265112ff56ada0e89aae1f99` |
| [Geonomos](https://github.com/matt-azar/Geonomos/commit/1c87253b5e6f19dd50f5a97d9d0039b5016aa30a) | `1c87253b5e6f19dd50f5a97d9d0039b5016aa30a` | `0bc8f32b1e16ccc2daafcf6b0f73233738d9ddf4eee46c219bb3324c8b1be63f` |

Geonomos `tools/compare.zig` passed 65,536 stream keys and 262,144 draws across next, below, float and range. The six additional Geonomos systems checks passed against the same game revision. They cover fixtures only.

The headless ReleaseSafe trial used seed 12345, 128 cells, four workers and the operations example through tick 3320. Both runs produced byte-identical initial islands, opening logs, staffed saves, 56,909 subsequent events and final saves at tick 172800 (24 days). The final checkpoint round-tripped with game digest `cbdfb23c869431898b7a99dd31398732137d87c7cba07260dab555903e518169`. SHA-256 of the event log was `9a5ce915263ee6aadd8c6979e4ca46a4d6217d558988426ac037ee7e4bc9adda` and of the save file was `29daaa9e0b183584dd750a4c593ed3853f490ca41aa36e7693af2a3ef0ee30be`.

### Candidate-only runs · 2026-12-16 · Codex@dellpc

Linux x86_64, Zig 0.17.1, Geonomos `1c87253b5e6f19dd50f5a97d9d0039b5016aa30a`. RNG source hashes unchanged from the table. The disposable candidate archives omit `native/src/rng.zig`. Only their build scripts supply the Geonomos module to native code. Imports in those copies use `@import("geonomos").rng`. Production imports, entry points, package files and Zig version are unchanged.

**Standalone Zig** · Dinosaur Park `dc2fb25d4dbd44313261c96402d04ba7b883ace3`. Built the simulator and SDL3 viewer in ReleaseSafe with each provider. The standalone candidate used only the engine, native source and Geonomos source archives. The [research scenario](engine-research.md) with four workers gave identical events and saves through the first Deinonychus release at tick 21951. Both viewers opened the control save, rendered the park offscreen, advanced 15 ticks and wrote exactly the same bytes as a one-worker control simulator. Event SHA-256 was `976cd524aee9ad264d0e8d9e6b976ebf30a5d10cba6a795bd1e024728a040936`. Save SHA-256 at tick 21966 was `a74ab8cd2f8ddc48da6d9586624ea467d38bb2c2f39c36fa173797a751c44f86`. The dedicated research stream stays game-owned. This check exercises the native RNG through the park simulation.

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

Before any switch, coordinate with Matt and Geonomos, confirm the exact revision pair and repeat the comparison on current game code. Use standalone replay and viewer checks for further engine work. Check the shipping extension separately if a future change affects its shared code. Keep the existing provider and build wiring in place. The wider item 100 module boundary and license inventory remain open.
