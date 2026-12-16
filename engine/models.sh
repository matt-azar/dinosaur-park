#!/usr/bin/env bash
# Convert the game's Godot-only meshes once. The viewer opens the resulting
# DPASSET1 file directly, even on a machine without Godot or the source tree.
set -euo pipefail
if [[ $# == 0 || $# -gt 2 || $1 == --help || ( $1 == --footing && $# != 2 ) || ( $# == 2 && $1 != --check && $1 != --footing ) ]]; then
    echo "Usage: $0 NEW_MODEL_PACK | --check [DEMO.park] | --footing PARK" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
if [[ $1 == --footing ]]; then
    # Resolve both filenames before switching to the project for source GLBs.
    park=$2
    if [[ $park != /* ]]; then park=$PWD/$park; fi
    if [[ -n ${PARK_MODELS:-} && $PARK_MODELS != /* ]]; then
        export PARK_MODELS="$PWD/$PARK_MODELS"
    fi
    cd "$root"
    exec zig run -O ReleaseSafe --dep park -Mroot=engine/model_contacts.zig \
        -Mpark=native/src/standalone.zig -- "$park"
fi
exe=${PARK_EXE:-$here/run.sh}
[[ $exe == /* ]] || exe="$PWD/$exe"
viewer=${PARK_VIEW_EXE:-$here/view.sh}
[[ $viewer == /* ]] || viewer="$PWD/$viewer"
demo=${2:-}
if [[ -n $demo && $demo != /* ]]; then demo="$PWD/$demo"; fi
dest=$1
[[ $dest == /* ]] || dest="$PWD/$dest"
work=$(mktemp -d)
work=$(cd "$work" && pwd)
trap 'rm -rf -- "$work"' EXIT
cd "$root"
godot=${GODOT:-godot}
run_godot() {
    XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache" \
        "$godot" --headless --path . "$@" >&2
}
if [[ ! -f .godot/global_script_class_cache.cfg ]]; then
    run_godot --import
fi
export_models() {
    local stage=$1
    mkdir -p "$stage"
    run_godot --script res://tools/engine-experiment/export_models.gd -- "$stage"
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
PARK_TEST_MODELS="$work/a.dp" zig test -O ReleaseSafe --cache-dir "${PARK_BUILD_DIR:-$work}/cache" --dep park \
    -Mroot=engine/model_test.zig -Mpark=native/src/standalone.zig

if [[ -n $demo ]]; then
    # Deliberately damage only the second disposable export. Repack with a
    # valid digest to exercise model-level recovery across the six draws.
    (
        cd "$work/two"
        printf 'glTF' > assets/models/hadrosaur.glb
        printf 'damaged' > people/0_mask.png
        files=(assets/licenses/* assets/people/* assets/models/* buildings/* people/*)
        for file in environment/*; do
            if [[ $file != environment/ranger.glb ]]; then files+=("$file"); fi
        done
        "$exe" pack "$work/missing.dp" "$PWD" "${files[@]}"
    )
    check_view() {
        local pack=$1 log=$2
        "$viewer" --check "$demo" --models "$pack" > "$log" 2>&1 || { cat "$log" >&2; exit 1; }
        cat "$log"
        grep -q '^PASS offscreen ' "$log"
    }
    check_view "$work/a.dp" "$work/ok"
    grep -q '^MODELS .* failed=0 ' "$work/ok"
    check_view "$work/missing.dp" "$work/fallback"
    grep -q '^MODELS .* failed=3 ' "$work/fallback"
    for model in assets/models/hadrosaur people/0 environment/ranger; do
        [[ $(grep -Fc "warning: $model.glb (" "$work/fallback") == 1 ]]
    done
    check_view "$work/absent.dp" "$work/absent"
    [[ $(grep -Fc 'warning: model pack ' "$work/absent") == 1 ]]
    echo "PASS one warning per broken model and one for an absent pack"
fi
