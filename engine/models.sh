#!/usr/bin/env bash
# Convert the game's Godot-only meshes once. The viewer opens the resulting
# DPASSET1 file directly, even on a machine without Godot or the source tree.
set -euo pipefail
if [[ $# != 1 || $1 == --help ]]; then
    echo "Usage: $0 NEW_MODEL_PACK | --check" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
exe=${PARK_EXE:-$here/run.sh}
[[ $exe == /* ]] || exe="$PWD/$exe"
dest=$1
[[ $dest == /* ]] || dest="$PWD/$dest"
work=$(mktemp -d)
work=$(cd "$work" && pwd)
trap 'rm -rf -- "$work"' EXIT
cd "$root"
godot=${GODOT:-godot}
if [[ ! -f .godot/global_script_class_cache.cfg ]]; then
    "$godot" --headless --path . --import >&2
fi
export_models() {
    local stage=$1
    mkdir -p "$stage"
    "$godot" --headless --path . --script res://tools/engine-experiment/export_models.gd -- "$stage" >&2
    cp --parents assets/licenses/credits.txt assets/people/CREDITS.md assets/models/{CREDITS.md,*.glb,*.png} "$stage"
    (
        cd "$stage"
        "$exe" pack "$2" "$stage" assets/licenses/* assets/people/* assets/models/* buildings/* environment/* people/*
    )
}
if [[ $1 != --check ]]; then
    export_models "$work/art" "$dest"
    exit
fi

export_models "$work/one" "$work/a.dp"
export_models "$work/two" "$work/b.dp"
cmp "$work/a.dp" "$work/b.dp"
"$exe" assets "$work/a.dp" > "$work/list"
echo "PASS two independent model exports matched ($(wc -l < "$work/list") files)"
zig test -O ReleaseSafe --cache-dir "${PARK_BUILD_DIR:-$work}/cache" --dep park \
    -Mroot=engine/model_test.zig -Mpark=native/src/standalone.zig
