# Dinosaur Park

Build a park, manage staff and visitors, research dinosaurs and explore on foot. The `dev` branch runs **DP-Zig**, with one simulation shared by the desktop game, browser and command-line tools.

## Play on Linux

From the repository root, with Bash, Python 3, Git and a Vulkan-capable desktop available, run

```sh
tools/setup.sh
export PATH="$HOME/.local/bin:$PATH"
./play
```

The first launch prepares the viewer SDK, compiles the game with Zig 0.17.1 and builds the local art pack and two starter parks. Allow time for downloads and compilation. See the [play guide](engine/README.md#start-at-the-title) for controls, graphics, saving and missions.

## Run a park without a window

```sh
out=$(mktemp -d)
engine/run.sh new 12345 128 --mode sandbox --save "$out/island.save"
engine/run.sh run "$out/island.save" 900 --save "$out/later.save"
engine/run.sh inspect "$out/later.save"
```

## Development

- [Code map and documentation](docs/orientation.md) · [Simulation kernels](docs/kernels.md) · [Tests](docs/testing-flags.md)
- [Clean builds](docs/standalone-build.md) · [Desktop](docs/standalone-desktop.md) · [Browser](docs/standalone-web.md)
- [Versions and shipping reference](docs/versions.md) · [Game design](docs/principles.md) · [Art direction](docs/art-direction.md) · [Development log](DEVLOG.md)

Use `engine/standalone.sh version` to name a build. The [shipping game](https://github.com/matt-azar/dinosaur-park/tree/shipping/godot) is preserved separately. All sources for the current game, including the local kernels, are here on `dev`.
