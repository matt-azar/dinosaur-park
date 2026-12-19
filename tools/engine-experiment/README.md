# Standalone comparisons

## Geonomos candidate

Run the pinned [candidate comparison](compare-layout.sh) from the game checkout with a local Geonomos checkout and the full Dinosaur Park revision. The script compiles trusted code from both revisions in disposable archives and leaves both working trees alone. It expects Zig 0.17.1, Python 3, Bash, Git and tar.

```bash
tools/engine-experiment/compare-layout.sh /path/to/Geonomos 50d13b87b4bed0b45d2318e3c79fb0cc94d0091f
```

See the [integration ledger](../../docs/handoffs/geonomos.md) for scope and exact results. This is an optional simulator comparison. Ordinary builds and tests require only the local provider. Geonomos is paused until 0.5.0 ships (Matt, 2026-12-18).

`rng-trial.sh GEONOMOS_CHECKOUT [GEONOMOS_REV [GAME_REV]]` and `rng-candidate.sh GEONOMOS_CHECKOUT GEONOMOS_REV GAME_REV NEW_DIRECTORY` compare the game's RNG (`src/kernels/rng.zig`) with the Geonomos candidate in disposable archives. `rng-trial.zig` and `rng-candidate-standalone.sh` are their helpers. `bake_atlas.py` only forwards to `tools/standalone/art/hud.py`.

## Standalone terrain replay

For the full park capture, shared map, routes and guest simulation, see [the standalone executable](../../docs/game-guide.md). The tools below exercise individual calculations.

Build from the project root with Zig 0.17.1. Only [replay.zig](replay.zig), [edges.zig](edges.zig) and the game's [height_field.zig](../../src/kernels/height_field.zig) enter the executable. These commands use Bash on Linux x86-64 and keep outputs outside the project.

```bash
set -eu
out=$(mktemp -d)
echo "$out"
mkdir "$out/run"
ZIG_LOCAL_CACHE_DIR="$out/zig-cache" zig build-exe -O ReleaseSafe -fstrip -target x86_64-linux \
  --dep height_field -Mroot=tools/engine-experiment/replay.zig \
  -Mheight_field=src/kernels/height_field.zig -femit-bin="$out/run/terrain-replay"
```

## Reference fixtures

These optional checks use archived fixtures. The [shipping experiment](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/tools/engine-experiment/README.md) describes the original capture procedure. Put the trusted island fixture at `$out/run/island.bin` and the brush fixture at `$out/brush.bin`.

## Replay and ask a new question

The `run` directory contains only the executable and one fixture. The default replay checks each double's bits, including the sign of zero, and exits nonzero on the first difference. The diagnostic includes the zero-based sample index, world coordinates, both heights and their bits.

```bash
(cd "$out/run" && env -i ./terrain-replay island.bin)
(cd "$out/run" && env -i ./terrain-replay island.bin)
"$out/run/terrain-replay" "$out/brush.bin" --edges
"$out/run/terrain-replay" "$out/brush.bin" --at 512 512
python3 tools/engine-experiment/test_replay.py "$out/run/terrain-replay" \
  --fixture "$out/run/island.bin" --fixture "$out/brush.bin"
```

`--edges` also measures an alternative that repeats the last row and column. Both grids use the same kernel. The reference check applies to the original. The alternative is scored against stored vertices. `--at X Z` queries both grids in meters without reading the expected answers. The Python standard-library tests replay twice in isolation, check malformed inputs and use exact triangle weights to check the affected strip independently. Omit both `--fixture` options for small tests without Godot captures.

## DPTERR01

All numbers are little endian. The 32-byte header holds eight ASCII bytes `DPTERR01`, cell count per side (u32), seed (u32), cell size in meters (f64), query count (u32) and edge brush flag (u32, 0 or 1). Then come `(n + 1)²` corner heights (f32, x varies fastest) and one triple of f64 values per query (world x, world z, expected height in meters). There is no trailing data.

The reader checks the exact byte length, 1–4,096 cells per side, 1–16,777,216 queries and a positive finite cell size and extent before allocating the grid. It streams the queries. The limits bound the tool's inputs independently of game map sizes. See the [measurements and next experiment](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/engine-experiment.md#1-run-one-park-calculation-outside-godot).

## Optional edge correction without padding

Both versions of `vh` already clamp the corner indices. Try allowing positions all the way to the last corner by removing the 0.001-cell margin in a temporary copy of the kernel. Use the same `out` as above.

```bash
sed 's/ - 0\.001;$/;/' src/kernels/height_field.zig > "$out/height_field.zig"
ZIG_LOCAL_CACHE_DIR="$out/zig-cache" zig build-exe -O ReleaseSafe -fstrip -target x86_64-linux \
  --dep height_field -Mroot=tools/engine-experiment/replay.zig \
  -Mheight_field="$out/height_field.zig" -femit-bin="$out/edge-replay"
python3 tools/engine-experiment/test_replay.py "$out/run/terrain-replay" \
  --fixture "$out/run/island.bin" --fixture "$out/brush.bin" --edge-exe "$out/edge-replay"
```

The test checks the original answers first. In a private copy, it substitutes independently calculated targets only where the old margin produced an error. The second executable must match the whole set twice on the original grid. The game files and both captures stay untouched.

## Optional guest walk

Use a temporary directory containing trusted `demo.bin` and `showcase.bin` guest captures from the same reference revision.

```bash
walk=/path/to/temporary-directory
ln -s "$PWD/src/kernels" "$walk/kernels"
cp tools/engine-experiment/walk.zig "$walk/"
(
  cd "$walk"
  zig test -O ReleaseSafe walk.zig
  zig build-exe -O ReleaseSafe -fstrip -target x86_64-linux walk.zig -femit-bin=walk-replay
)
env -i "$walk/walk-replay"
```

Build only from trusted captures made with the same game revision. The link lets Zig import the game's sources inside the temporary build directory. Both snapshots become part of the executable. To change them, rebuild. The test deliberately shortens a snapshot, changes a route cursor and changes a position.

Return codes and remaining route lengths must match exactly. The executable counts fields with different bit patterns and applies the numeric tolerance of 0.3.1's `--guesttest`. The smoke test now initializes and releases an owned map. Old fixtures record only heights, roads, water level and bridge data. Other layers are empty. It never constructs a Godot packed array or starts a worker. It does not simulate traffic, group decisions or the rest of a tick.
