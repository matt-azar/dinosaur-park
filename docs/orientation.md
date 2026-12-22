# Working on Dinosaur Park

All current code lives on `dev`. Run `tools/standalone.sh version` before comparing builds. The [version guide](versions.md) identifies the frozen Godot 0.3.1 reference on `shipping/godot`. Use that branch to check a previous screen or rule. The [history index](history.md) preserves earlier designs, test results and completed handoffs.

## What runs where

Dinosaur Park is one Zig game with three frontends (Matt, 2026-12-18).

| Frontend | Entry point | Run it |
|---|---|---|
| **Godot 4.7, primary desktop** | [src/godot.zig](../src/godot.zig) and [src/godot/](../src/godot) build a GDExtension (`zig build godot`, into `godot/bin/`). The Godot project in [godot/](../godot) draws it with GL Compatibility: [host.gd](../godot/scripts/host.gd), presets and benchmark route in [benchmark.gd](../godot/scripts/benchmark.gd), shader warm-up in [shader_warm.gd](../godot/scripts/shader_warm.gd) and on the title in [shader_stage.gd](../godot/scripts/shader_stage.gd) (rule: no runtime shader variant switches, see [title-shader-warm.md](godot.md#shader-warm-up)), materials in [godot/shaders/](../godot/shaders) | `tools/godot.sh` (`--help` lists presets, light, saves, `--benchmark all\|0..3`, checks). Gates: `tests/godot_host.sh`, `tests/godot_shader_warm.sh` |
| Standalone SDL3 viewer, long-term native backend | [src/view.zig](../src/view.zig), [src/viewer/](../src/viewer) | `./view`, which picks the GPU and calls [view.sh](../tools/view.sh). `zig build viewer` |
| Browser, Godot web export | the same host built as a WebAssembly side module, see [the browser handoff](handoffs/godot-web.md) | `tools/godot-web.sh` |
| Older Zig browser build, kept until Matt decides | [src/web.zig](../src/web.zig), [src/web/](../src/web) | `tools/web.sh build` |

The Godot and browser hosts replace the same two modules (`src/web/sdl.zig` for input and windowing, a GPU device for drawing), so the simulation, interface, input bindings, saves and animation are shared. [main.zig](../src/main.zig) is the command-line simulator (`zig build`, `tools/run.sh`).

## First run

Run `tools/setup.sh` on Linux and put `~/.local/bin` on PATH. For the Godot frontend also put Godot 4.7 on PATH as `godot` and run `tools/godot.sh`. For the SDL3 viewer run `./view`. The [game guide](game-guide.md) covers the title, running a park, commands and controls. For agent runs start with the [isolated profile](testing-flags.md). Cache and profile paths are independent of source control.

## Follow a change

1. Start with the relevant baseline and [game mechanics](engine-mechanics.md). Use the [feature coverage](engine-parity.md), the [comparison inventory](parity-inventory.md) and the [paired recovery procedure](parity-recovery.md) to find the current implementation and how to check it against 0.3.1. Record intentional differences in [engine changes](engine-changes.md).
2. Locate the owner in the [source map](zig-engine.md#standalone-source-layout). The [package root](../build.zig) is the repository root. All entry points use the build-time module definitions in [build.zig](../build.zig) or their equivalent in the package builders.
3. For a simulation rule start in [game](../src/game). Follow the command from its input through the simulation tick, event, report and saved state. Modes share the same systems. Read the subject's guide first: [animals and playing as one](concepts/animals.md), [economy, guests, buildings and vehicles](concepts/park.md), [island generation](concepts/islands.md) or [survival and the player](concepts/survival.md). [World](../src/world) owns editing, generation and routes. [Kernels](kernels.md) explains the local `park` module, buffers, RNG and worker jobs. Keep these separate from the [portable core](../src/core). The [comptime audit](comptime-audit.md) lists compile-time lookups and their measurements.
4. For content edit [source.json](../data/source.json), run `python3 -B data/export.py`, then check generated outputs with `--check`. The built-in parks keep [stored island ground](../data/islands/README.md) and the showcase is built from [its source files](../data/examples/showcase/README.md). For art use [Living Paleoart](art-direction.md), the [GLB and texture guide](../assets/standalone/README.md), [environment art](../tools/environment/README.md), [characters](../tools/people/README.md), [rigging](models.md) and the [pack builder](../data/models.py). For speech use the [speech tools](../tools/speech/README.md).
5. For drawing and controls start with [presentation](../src/presentation) and [UI](../src/ui). For the Godot frontend read [its guide](godot.md) (host rules, look, presets, shader warm-up, interface, keys) and start in [godot/](../godot) and [src/godot/](../src/godot). Compare keys with the [input diff](../tools/inputdiff/README.md) and screens with the [interface diff](../tools/uidiff/README.md).
6. [Saves](../src/saves) owns the live format, slots and recovery. The [0.3 importer](import-saves.md) brings old JSON saves over from the title's Load park window. Use copies for development. [Testing](testing-flags.md) includes a restart and worker-count comparison. [Survival and the player](concepts/survival.md) covers the owner, combat and vehicles.

## Builds, graphics and performance

- [Build speed of `./play`](build-speed.md) (what each step costs after a pull, `--quick`), [clean source build](standalone-build.md), [desktop packaging](standalone-desktop.md) (Godot exports and SDL3 packages) and [web packaging](standalone-web.md)
- [Frame rate of the Godot game](perf/godot.md) (rules, figures, what is left), [performance audit](performance-audit.md), [graphics hardware](concepts/performance.md), [benchmark procedure](perf/standalone.md), [fixed cameras](perf/standalone-visual.md), [performance contracts](perf-overhaul-plan.md), [worker rules](perf/threads.md) and [the Tracy profiler](profiling.md)
- Measurements of 0.4.0-beta.1: [frame cost and guest searches](perf/frame-cost.md), [Showcase on mjapc](perf/mjapc-showcase.md), [distant scenery](perf/mjapc-scenery.md), [frame pacing](perf/mjapc-pacing.md), [maintenance routing](perf/maintenance-routing.md)
- Route search experiments: [integer route keys](perf/route-keys/README.md) with its [proof](perf/route-keys/Proof.md), [move masks](perf/route-keys/masks.md) the [A\* lab](perf/route-keys/pell-lab/README.md) and the [open queue](perf/route-queue/README.md). Standalone terrain and Geonomos comparisons are in [engine experiments](../tools/engine-experiment/README.md)

## Coordination

- **Choices waiting on Matt and unfinished work** are at the end of each guide, under "Waiting on Matt" and "Left to do": [animals](concepts/animals.md#waiting-on-matt), [park](concepts/park.md#waiting-on-matt), [islands](concepts/islands.md), [Godot frontend](godot.md#waiting-on-matt) and [frame rate](perf/godot.md)
- [0.5.0 roadmap](standalone-roadmap.md) and [Geonomos ledger](handoffs/geonomos.md)
- [Shared rules](../AGENTS.md), [design principles](principles.md), [assignments and optional watcher](handoffs/assignments.md), [claims](handoffs/ACTIVE.md) and [handoffs](handoffs/README.md)
- Use `tools/agents/status.sh --once` for the shared backlog and watcher runs. Manual sessions can be active even when the watcher reports no run. Check signed commits, [claims](handoffs/ACTIVE.md) and `tools/agents/handoffs.sh` together before investigating an interruption.
- Run `tools/agents/status.sh --check-claims` on the staged index. Use `tools/agents/work.py active` to inspect scope and `tools/agents/work.py list` for ranked work. Both views come from [assignment records](handoffs/items/). For changes to coordination tools run `python3 -B -m unittest discover -s tools/agents` to exercise isolated repositories and fake launches.
