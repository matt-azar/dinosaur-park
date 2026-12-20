#!/usr/bin/env bash
# Build the two timing programs against a source tree and run them on
# generated parks. Usage: run.sh [SRC_DIR] (default: this checkout's src).
# Compare two trees by running it once for each: the `hash` of every ROUTES
# line and `identical=true` must hold, the times are what differ.
set -euo pipefail
lab=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$lab/../../.." && pwd)
src=$(cd "${1:-$repo/src}" && pwd)
cpu=${CPU:-x86_64} # What tools/godot-native.sh ships. CPU=native for this machine's.
work=${WORK:-$(mktemp -d)}
echo "Work directory $work, source $src, cpu $cpu"
mkdir -p "$work/src"
cp -r "$src/." "$work/src/"
cp "$lab/routes.zig" "$lab/checkpoint.zig" "$work/src/"
cd "$repo"
names=routes
# A tree from before the autosave's digest moved has no checkpointOpen.
grep -q "fn checkpointOpen" "$work/src/game/simulation/simulation.zig" && names="routes checkpoint"
for name in $names; do
    zig build-exe -O ReleaseFast -mcpu "$cpu" --cache-dir "$work/cache" --global-cache-dir "$work/cache" \
        --dep park --dep content "-Mroot=$work/src/$name.zig" \
        "-Mpark=$work/src/kernels/standalone.zig" -Mcontent=data/root.zig "-femit-bin=$work/$name"
done
park=${PARK:-}
if [ -z "$park" ]; then
    zig build -Doptimize=ReleaseFast --prefix "$work/out" >/dev/null
    park=$work/out/bin/park
fi
"$park" new 7 768 --save "$work/park768.save" >/dev/null
"$park" new 7 768 --mode reserve --save "$work/reserve768.save" >/dev/null
"$park" showcase --save "$work/showcase.save" >/dev/null
for save in reserve768 park768 showcase; do
    echo "== $save"
    "$work/routes" "$work/$save.save" "${PAIRS:-600}" 2>&1
    if [ -x "$work/checkpoint" ]; then "$work/checkpoint" "$work/$save.save" 2>&1; fi
done
