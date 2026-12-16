# Geonomos integration ledger · item 100
Status: open

**Live dependency count: zero.** Matt authorized isolated comparisons on December 16, 2026. Keep both game hosts on the local native code. No dependency switch, shared-code removal or publication of game code is authorized by passing a check.

## Choices made

Keep this ledger on [Dinosaur Park dev](https://github.com/matt-azar/dinosaur-park/blob/dev/docs/handoffs/geonomos.md). Link evidence here from both projects. See the [Geonomos separation plan](https://github.com/matt-azar/Geonomos/blob/dev/docs/separation.md).

- Geonomos maintains reusable primitives, their public interfaces, isolated comparisons and benchmarks. It can advance independently without importing game code.
- Dinosaur Park maintains both host adapters, the shipping rules, data, interfaces and save format. The game integrator records candidate and consumer revisions, checks behavior against the shipping game and owns any eventual rollout and rollback.
- Flag changes to `native/src/rng.zig`, Zig 0.17.1, native module imports or either host's entry point before integration. Mark affected evidence stale and rerun against the new pair. Normal gameplay work continues independently.
- Append dated results with both commit IDs, compiler, host, command, outcome and remaining gaps. A pass applies to that pair and scope only. Record an adopted dependency and its rollback revision separately after coordinated approval. Never track a moving branch as a game dependency.

## Done

| Subsystem | Geonomos responsibility | Dinosaur Park responsibility | Evidence at the pair below | Next check |
|---|---|---|---|---|
| RNG | Seeded streams and draw helpers | Stream keys, draw order and saved state | Vectors and observed park year passed | Candidate-only host checks after coordination |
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

## Tests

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

Before any switch, coordinate with Matt and Geonomos, confirm the exact revision pair and repeat the comparison on current game code. A candidate-only test build still needs both the standalone and Godot hosts, saved park replay and comparable timings. A dual execution run cannot measure replacement performance. Keep the existing provider and build wiring in place. The wider item 100 module boundary and license inventory remain open.
