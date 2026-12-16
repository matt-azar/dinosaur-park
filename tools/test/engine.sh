#!/usr/bin/env bash
# Run the standalone tests once, then compare both live exports with Zig.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
unset PARK_EXE
engine/run.sh test
engine/run.sh --help >/dev/null
export PARK_EXE="$PARK_BUILD_DIR/bin/park"
for park in demo showcase; do
    mkdir -p "$work/$park"/{data,config,cache,tmp}
    XDG_DATA_HOME="$work/$park/data" XDG_CONFIG_HOME="$work/$park/config" \
    XDG_CACHE_HOME="$work/$park/cache" TMPDIR="$work/$park/tmp" \
        "$GODOT" --headless --path "$PROJECT" --fixed-fps 60 \
        -s tools/engine-experiment/capture_park.gd -- \
        "--$park" --deterministic --crowd=350 --speed=4 "--park-out=$work/$park.park"
done
engine/check.sh "$work/demo.park" "$work/showcase.park"
engine/models.sh --check
echo 'ENGINE PASS'
