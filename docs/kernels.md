# Park simulation kernels

DP-Zig v2026.12.17+g4b3f52c5 moved the 21 surviving Zig files together from the old extension directory to [engine/src/kernels](../engine/src/kernels/). That directory belongs to Dinosaur Park. The [local core](../engine/src/core/) holds game-independent primitives. The [Geonomos comparison](handoffs/geonomos.md) is a separate experiment.

## Entry point and dependency direction

The [build](../engine/build.zig) defines `park` with [standalone.zig](../engine/src/kernels/standalone.zig) as its root. The CLI, viewer, importer and tests share that module. Code outside it uses `@import("park")`. Files inside it use sibling imports. Keep the module independent of UI, SDL and the game entry point.

For manual builds from the repository root the mapping is `-Mpark=engine/src/kernels/standalone.zig`. Check [desktop](../engine/desktop/package.py), [web](../tools/standalone/web/package.py) and [model checks](../engine/models.sh) along with `build.zig` if moving it again. The [source exporter](../tools/standalone/release.py) includes the kernels with the rest of `engine/`. A clean build needs only one source tree.

## Where to work

| Files in `engine/src/kernels/` | Responsibility |
| --- | --- |
| `standalone.zig`, `world.zig`, `rng.zig` | Public exports, shared kernel state and seeded random streams |
| `owned.zig`, `storage.zig`, `rows.zig`, `jobs.zig`, `check.zig` | Owned buffers, row storage, parallel work and checks |
| `map.zig`, `spatial.zig`, `route.zig`, `body_route.zig` | Grid queries, nearby entities, paths and body clearance |
| `height_field.zig`, `erosion.zig`, `ground.zig` | Height calculations, erosion and ground geometry |
| `guest_kernel.zig`, `guests.zig`, `animals.zig`, `upkeep.zig` | Guest and animal updates and upkeep |
| `pose.zig`, `pose_apply.zig` | Animation pose calculations and application |

Keep bulk data in owned buffers. Respect their lifetimes, size hot-path storage before stepping and merge work in stable order. Keep policies such as prices, mission outcomes and progression in [game](../engine/src/game/). World generation and editing use [world](../engine/src/world/).

## Check a change

Run `engine/run.sh test` from the project root. Use a fixed seed and compare save bytes across restarts and worker counts for behavior-preserving changes. See [tests](testing-flags.md). Flag changes to the RNG, compiler version or module imports before editing and update the [ledger](handoffs/geonomos.md). The relocation left the RNG byte-identical to DP-Godot v2026.12.17+g0ac406c5. Zig remains 0.17.1.
