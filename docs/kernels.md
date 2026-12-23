# Park simulation kernels

The 23 local Zig kernel files live in [src/kernels](../src/kernels) (since DP-Zig v2026.12.17+g0e8b862f, the first root-level package). That directory belongs to Dinosaur Park. The [local core](../src/core) holds game-independent primitives. The [Geonomos comparison](handoffs/geonomos.md) is a separate experiment.

## Entry point and dependency direction

The [build](../build.zig) defines `park` with [standalone.zig](../src/kernels/standalone.zig) as its root. The CLI, the Godot host library (`src/godot.zig`), the SDL3 viewer, the browser build, the importer and the tests share that module. Code outside it uses `@import("park")`. Files inside it use sibling imports. Keep the module independent of UI, SDL, Godot and the game entry points.

For manual builds from the repository root the simulator mapping is `--dep park --dep content -Mroot=src/main.zig -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig`. If you move it, update `build.zig` and the direct compiler commands in [desktop](../tools/desktop/package.py), [web](../tools/standalone/web/package.py) and [model checks](../tools/models.sh) together. The [source exporter](../tools/standalone/release.py) includes the kernels alongside the other game sources. A clean build needs only one source tree.

## Where to work

| Files in `src/kernels/` | Responsibility |
| --- | --- |
| `standalone.zig`, `world.zig`, `rng.zig` | Public exports, shared kernel state and seeded random streams |
| `owned.zig`, `storage.zig`, `rows.zig`, `jobs.zig`, `check.zig` | Owned buffers, row storage, parallel work and checks |
| `map.zig`, `spatial.zig`, `route.zig`, `route_cache.zig`, `body_route.zig`, `body_spacing.zig` | Grid queries, nearby entities, paths, cached breadth-first trees for repeated origins, body clearance and steering cues between trunks |
| `height_field.zig`, `erosion.zig`, `ground.zig` | Height calculations, erosion and ground geometry |
| `guest_kernel.zig`, `guests.zig`, `animals.zig`, `breath.zig`, `upkeep.zig` | Guest and animal updates, stamina and upkeep |
| `pose.zig`, `pose_apply.zig` | Animation pose calculations and application |

Keep bulk data in owned buffers. Respect their lifetimes, size hot-path storage before stepping and merge work in stable order. Keep policies such as prices, mission outcomes and progression in [game](../src/game). World generation and editing use [world](../src/world).

## Check a change

Run `tools/run.sh test` (`zig build test` in ReleaseSafe, built outside the checkout) from the project root. Use a fixed seed and compare save bytes across restarts and worker counts for behavior-preserving changes. See [tests](testing-flags.md). Flag changes to the RNG, compiler version or module imports before editing and update the [ledger](handoffs/geonomos.md). The relocation left the RNG byte-identical to DP-Godot v0.3.1+g0ac406c5. Zig remains 0.17.1.
