# Working on Dinosaur Park

All current code lives on `dev`. Run `tools/standalone.sh version` before comparing builds. The [version guide](versions.md) identifies the frozen shipping game on `shipping/godot`. Use that branch to check a previous screen or rule. The [history index](history.md) preserves earlier designs, test results and completed handoffs.

## First run

Run `tools/setup.sh` on Linux, put `~/.local/bin` on PATH and run `./play`. The launcher selects the GPU and delegates to [view.sh](../tools/view.sh). The [game guide](game-guide.md) covers the title, running a park, commands and controls. For agent runs start with the [isolated profile](testing-flags.md). Cache and profile paths are independent of source control.

## Follow a change

1. Start with the relevant baseline and [game mechanics](engine-mechanics.md). Use the [parity inventory](engine-parity.md) to identify the current implementation. Record intentional differences in [engine changes](engine-changes.md).
2. Locate the owner in the [source map](zig-engine.md#standalone-source-layout). The [package root](../build.zig) is the repository root. [main.zig](../src/main.zig), [view.zig](../src/view.zig) and [web.zig](../src/web.zig) are the CLI, desktop and browser entry points. All use [build-time module definitions](../build.zig) or their equivalent in the package builders.
3. For a simulation rule start in [game](../src/game). Follow the command from its input through the simulation tick, event, report and saved state. Modes share the same systems. [World](../src/world) owns editing, generation and routes. [Kernels](kernels.md) explains the local `park` module, buffers, RNG and worker jobs. Keep these separate from the [portable core](../src/core).
4. For content edit [source.json](../data/source.json), run `python3 data/export.py`, then check generated outputs with `--check`. For art use [Living Paleoart](art-direction.md), the [GLB and texture guide](../assets/standalone/README.md), [rigging](models.md) and the [pack builder](../data/models.py). For drawing and controls start with [presentation](../src/presentation) and [UI](../src/ui).
5. [Saves](../src/saves) owns the live format, slots and recovery. The [legacy importer](import-saves.md) reads old files offline. Use copies for development. [Testing](testing-flags.md) includes a restart and worker-count comparison.

## Builds and coordination

- [Clean source build](standalone-build.md), [desktop packaging](standalone-desktop.md) and [web packaging](standalone-web.md)
- [Graphics hardware](concepts/performance.md), [benchmark procedure](perf/standalone.md), [fixed cameras](perf/standalone-visual.md) and [worker rules](perf/threads.md)
- [Development roadmap](standalone-roadmap.md) and [Geonomos ledger](handoffs/geonomos.md)
- [Shared rules](../AGENTS.md), [design principles](principles.md), [assignments and optional watcher](handoffs/assignments.md), [claims](handoffs/ACTIVE.md) and [handoffs](handoffs/README.md)
- Use `tools/agents/status.sh --once` for the shared backlog and watcher runs. Manual sessions can be active even when the watcher reports no run. Check signed commits, [claims](handoffs/ACTIVE.md) and `tools/agents/handoffs.sh` together before investigating an interruption.
- Run `tools/agents/status.sh --check-claims` on the staged index. Use `tools/agents/work.py active` to inspect scope and `tools/agents/work.py list` for ranked work. Both views come from [assignment records](handoffs/items/). For changes to coordination tools run `python3 -B -m unittest discover -s tools/agents` to exercise isolated repositories and fake launches.
