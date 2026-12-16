# Dinosaur Park in standalone Zig

The headless executable reads a captured park and runs the shared simulation kernels. It builds with Zig 0.17.1. It does not link to Godot. See [what runs in Zig](../docs/zig-engine.md).

## Build and run

Run these commands from the project root. The launcher puts the compiler cache and executable in `$PARK_BUILD_DIR` or `${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine`. The executable is `bin/park` under that directory. The launcher preserves the caller's working directory.

```bash
engine/run.sh test
engine/run.sh --help
engine/run.sh verify demo.park
engine/run.sh ground demo.park 111.3 112.7
engine/run.sh route demo.park dinosaur 376 381
engine/run.sh route demo.park bus 376 381 12
engine/run.sh run demo.park 3000
engine/run.sh pace demo.park 60 5 4
```

- `verify` checks map probes, fresh A* queries, guest events and row checkpoints. A failed check exits nonzero.
- `ground` takes meters. `route` takes cell IDs in row order (`z * n + x`). Dinosaurs use weight 1. For vehicles and buses the off-road weight is an integer from 1 through 1,000. An empty path means no route.
- `run` steps an exact number of ticks from the captured tick. `pace` feeds synthetic frames at a given FPS, whole seconds and speed (0 for pause, 1, 2 or 4). At 60 FPS, 5 seconds at 4× advances 300 ticks. Compare the printed tick, phase and state digest between runs.

## Capture fresh inputs

Only this step requires the game. Use a checkout prepared with `tools/setup.sh`, the current native extension and a clean import. These Bash commands use a new directory for each park and refuse an existing output. Keep files outside the checkout.

```bash
set -eu
out=$(mktemp -d)
echo "$out"
for park in demo showcase; do
    mkdir -p "$out/$park"/{data,config,cache,tmp}
    XDG_DATA_HOME="$out/$park/data" XDG_CONFIG_HOME="$out/$park/config" \
    XDG_CACHE_HOME="$out/$park/cache" TMPDIR="$out/$park/tmp" \
    godot --headless --path . --fixed-fps 60 \
      -s tools/engine-experiment/capture_park.gd -- \
      "--$park" --deterministic --crowd=350 --speed=4 "--park-out=$out/$park.park"
    engine/run.sh verify "$out/$park.park"
done
```

Copy the executable and a `.park` file to a compatible machine to run the commands without the game, the source tree or the compiler. Use trusted captures. SHA-256 detects accidental damage and does not authenticate the sender.
