# Working on DP-Zig

All current code lives on `dev`. Run `engine/standalone.sh version` before comparing builds. The [version guide](versions.md) identifies the frozen shipping game on `shipping/godot`. Use that branch to check a previous screen or rule. Older design notes and handoffs may name paths and commands from that snapshot.

## First run

Run `tools/setup.sh` on Linux, put `~/.local/bin` on PATH and run `./play`. The launcher selects the GPU and delegates to [view.sh](../engine/view.sh). The [game guide](../engine/README.md) covers the title, running a park, commands and controls. For agent runs start with the [isolated profile](testing-flags.md). Cache and profile paths are independent of source control.

## Follow a change

1. Start with the relevant baseline and [game mechanics](engine-mechanics.md). Use the [parity inventory](engine-parity.md) to identify the current implementation. Record intentional differences in [engine changes](engine-changes.md).
2. Locate the owner in the [source map](zig-engine.md#standalone-source-layout). The package root is [engine](../engine/). [main.zig](../engine/main.zig), [view.zig](../engine/view.zig) and [web.zig](../engine/web.zig) are the CLI, desktop and browser entry points. All use [build-time module definitions](../engine/build.zig) or their equivalent in the package builders.
3. For a simulation rule start in [game](../engine/src/game/). Follow the command from its input through the simulation tick, event, report and saved state. Modes share the same systems. [World](../engine/src/world/) owns editing, generation and routes. [Kernels](kernels.md) explains the local `park` module, buffers, RNG and worker jobs. Keep these separate from the [portable core](../engine/src/core/).
4. For content edit [source.json](../engine/data/source.json), run `python3 engine/data/export.py`, then check generated outputs with `--check`. For art use [Living Paleoart](art-direction.md), the [GLB and texture guide](../assets/standalone/README.md) and the [pack builder](../engine/data/models.py). For drawing and controls start with [presentation](../engine/src/presentation/) and [UI](../engine/src/ui/).
5. [Saves](../engine/src/saves/) owns the live format, slots and recovery. The [legacy importer](handoffs/engine-import.md) reads old files offline. Use copies for development. [Testing](testing-flags.md) includes a restart and worker-count comparison.

## Builds and coordination

- [Clean source build](standalone-build.md), [desktop packaging](standalone-desktop.md) and [web packaging](standalone-web.md)
- [Development roadmap](standalone-roadmap.md) and [Geonomos ledger](handoffs/geonomos.md)
- [Shared rules](../CLAUDE.md), [design principles](principles.md), [assignments and watcher](handoffs/assignments.md), [claims](handoffs/ACTIVE.md) and [handoffs](handoffs/README.md)
- Check agent status with `tools/agents/status.sh`. Use `tools/agents/handoffs.sh` to find current work. Every commit and play report should identify its author or build as described in the shared rules.
