# Dinosaur Park

Build a park, manage staff and visitors, research dinosaurs and explore on foot. **Dinosaur Park 0.5.0-dev** is the main game on `dev`, with one Zig simulation shared by the Godot 0.5.0 frontend, the long-term standalone Zig SDL3 viewer, the browser and command-line tools.

The [version guide](docs/versions.md) distinguishes Godot 0.3.0 (Devlog 3), the frozen Godot 0.3.1 GDScript reference, the tagged 0.4.0-beta.1 standalone Zig snapshot and the planned 0.5.0 release.

## Play on Linux

From the repository root, with Bash, Python 3, Git and a Vulkan-capable desktop available, run

```sh
tools/setup.sh
export PATH="$HOME/.local/bin:$PATH"
./play
```

The first launch prepares the viewer SDK, compiles the game with Zig 0.17.1 and builds the local art pack and two starter parks. Allow time for downloads and compilation. See the [play guide](docs/game-guide.md#start-at-the-title) for controls, graphics, saving and missions.

For an older JSON park, use the [offline save converter](docs/import-saves.md) on a copy.

## Run a park without a window

```sh
out=$(mktemp -d)
tools/run.sh new 12345 128 --mode sandbox --save "$out/island.save"
tools/run.sh run "$out/island.save" 900 --save "$out/later.save"
tools/run.sh inspect "$out/later.save"
```

## Development

Run `zig build` from the repository root for the simulator at `zig-out/bin/park`. Run `zig build test` for Zig checks or `tests/run_all.sh -q` for headless regression scenarios. The [package layout](docs/zig-engine.md#repository-layout) maps source, data, assets, tools and tests.

- [Agent rules](AGENTS.md) · [Assignment commands](docs/handoffs/assignments.md) · [Code map and documentation](docs/orientation.md) · [Simulation kernels](docs/kernels.md) · [Tests](docs/testing-flags.md) · [Graphics and performance](docs/perf/standalone.md)
- [Clean builds](docs/standalone-build.md) · [Desktop](docs/standalone-desktop.md) · [Browser](docs/standalone-web.md)
- [Versions and shipping reference](docs/versions.md) · [Game design](docs/principles.md) · [Art direction](docs/art-direction.md) · [Development log](DEVLOG.md) · [Earlier docs](docs/history.md)

Use `tools/standalone.sh version` to name a build. The [shipping game](https://github.com/matt-azar/dinosaur-park/tree/shipping/godot) is preserved separately. All sources for the current game, including the local kernels, are here on `dev`.
