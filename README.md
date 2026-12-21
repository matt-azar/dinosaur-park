# Dinosaur Park

Build a park, manage staff and visitors, research dinosaurs and explore on foot. **Dinosaur Park 0.5.0-dev** is the main game on `dev`. One Zig simulation runs it everywhere. Godot 4.7 draws it in the 0.3.1 look as the primary desktop frontend. The standalone Zig SDL3 viewer, the Zig browser build and the command-line tools share the same simulation.

The [version guide](docs/versions.md) distinguishes Godot 0.3.0 (Devlog 3), the frozen Godot 0.3.1 GDScript reference, the tagged 0.4.0-beta.1 standalone Zig snapshot and the planned 0.5.0 release.

## Play on Linux

From the repository root, with Bash, Python 3 and Git, run

```sh
tools/setup.sh
export PATH="$HOME/.local/bin:$PATH"
```

`tools/setup.sh` installs Zig 0.17.1. It does not install Godot.

### Godot frontend (0.5.0)

Put Godot 4.7 on PATH as `godot`, then run

```sh
./play                      # title screen (dinopark on PATH, same as tools/godot.sh)
./play --showcase           # straight into the Showcase park
./play --help               # presets, light, saves, benchmark and checks
```

The script builds the GDExtension into `godot/bin/` with `zig build godot`, prepares the simulator, the Showcase save, the model pack and Godot's import cache under `~/.cache/dinopark/trial` (`DINOPARK_TRIAL_DIR`), then opens `godot/` with the GL Compatibility renderer. The first run builds everything and can take a while. [Desktop packaging](docs/standalone-desktop.md#godot-desktop-packages) covers the Linux, Windows and macOS exports.

### Standalone SDL3 viewer

```sh
./view                      # dinopark-view on PATH
```

This needs a Vulkan-capable desktop. The first launch prepares the viewer SDK, compiles the game and builds the local art pack and two starter parks. See the [play guide](docs/game-guide.md#start-at-the-title) for controls, graphics, saving and missions.

Parks saved by 0.3 are offered under **Load park** on the title screen (see [importing 0.3 saves](docs/import-saves.md)).

## Run a park without a window

```sh
out=$(mktemp -d)
tools/run.sh new 12345 128 --mode sandbox --save "$out/island.save"
tools/run.sh run "$out/island.save" 900 --save "$out/later.save"
tools/run.sh inspect "$out/later.save"
```

## Development

Run `zig build` from the repository root for the simulator at `zig-out/bin/park`. Run `zig build test` for Zig checks, `tests/run_all.sh -q` for headless regression scenarios and `tests/godot_host.sh` for the Godot frontend's gates. The [package layout](docs/zig-engine.md#repository-layout) maps source, data, assets, tools and tests.

- [Agent rules](AGENTS.md) · [Assignment commands](docs/handoffs/assignments.md) · [Code map and documentation index](docs/orientation.md) · [Simulation kernels](docs/kernels.md) · [Tests](docs/testing-flags.md) · [Graphics and performance](docs/perf/standalone.md)
- [Clean builds](docs/standalone-build.md) · [Desktop](docs/standalone-desktop.md) · [Browser](docs/standalone-web.md) · [0.5.0 roadmap](docs/standalone-roadmap.md)
- [Versions and shipping reference](docs/versions.md) · [Game design](docs/principles.md) · [Art direction](docs/art-direction.md) · [Development log](DEVLOG.md) · [Earlier docs](docs/history.md)

Use `tools/standalone.sh version` to name a build. The [Godot 0.3.1 reference](https://github.com/matt-azar/dinosaur-park/tree/shipping/godot) is preserved separately. All sources for the current game, including the local kernels, are here on `dev`.
