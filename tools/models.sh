#!/usr/bin/env bash
# Assemble editable GLB models and their maps with the standalone pack writer.
# A release has no dependency on previously converted packs.
set -euo pipefail
if [[ $# == 0 || $# -gt 2 || $1 == --help || ( $1 == --footing && $# != 2 ) || ( $# == 2 && $1 != --check && $1 != --footing ) ]]; then
    echo "Usage: $0 NEW_MODEL_PACK | --check [DEMO.park] | --footing PARK" >&2
    echo "Optional PARK_MESHOPT_SRC points to the pinned meshoptimizer src directory. See tools/standalone/art/meshopt.py." >&2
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
    exec zig run -O ReleaseSafe --dep content --dep park -Mroot=src/model_contacts.zig \
        -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -- "$park"
fi
exe=${PARK_EXE:-$here/run.sh}
if [[ $exe != /* && ( $exe == */* || -x $exe ) ]]; then exe="$PWD/$exe"; fi
viewer=${PARK_VIEW_EXE:-$here/view.sh}
if [[ $viewer != /* && ( $viewer == */* || -x $viewer ) ]]; then viewer="$PWD/$viewer"; fi
if [[ -n ${PARK_CREDITS:-} && $PARK_CREDITS != /* ]]; then
    export PARK_CREDITS="$PWD/$PARK_CREDITS"
fi
meshopt=${PARK_MESHOPT_SRC:-}
if [[ -n $meshopt && $meshopt != /* ]]; then meshopt="$PWD/$meshopt"; fi
demo=${2:-}
if [[ -n $demo && $demo != /* ]]; then demo="$PWD/$demo"; fi
dest=$1
[[ $dest == /* ]] || dest="$PWD/$dest"
work=$(mktemp -d)
work=$(cd "$work" && pwd)
trap 'rm -rf -- "$work"' EXIT
cd "$root"
if [[ -z ${PARK_EXE:-} && ( ! -f data/targets.dpt || ! -f data/roof_heights.zig ) ]]; then
    python3 -B data/models.py rebuild
fi
build_models() {
    local stage=$1
    if [[ -n $meshopt ]]; then
        python3 -B "$here/standalone/art/meshopt.py" --source "$meshopt" --stage "$stage" >&2
    else
        python3 -B data/models.py stage "$stage"
    fi
    (
        cd "$stage"
        "$exe" pack "$2" "$stage" assets/licenses/* assets/people/* assets/models/* buildings/* environment/* people/*
    )
}
if [[ $1 != --check ]]; then
    build_models "$work/art" "$dest"
    exit
fi

python3 -B data/models.py rebuild --check
build_models "$work/one" "$work/a.dp"
build_models "$work/two" "$work/b.dp"
cmp "$work/a.dp" "$work/b.dp"
"$exe" assets "$work/a.dp" > "$work/list"
echo "PASS two independent model builds matched ($(wc -l < "$work/list") files)"
# tools/run.sh test owns the full simulation suite. Retain pack validation,
# all imported viewer tests and the matching placement and hit-geometry tests.
PARK_TEST_MODELS="$work/a.dp" zig test -O ReleaseSafe --cache-dir "${PARK_BUILD_DIR:-$work}/cache" --dep content --dep park \
    -Mroot=src/model_test.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig \
    --test-filter 'model_test.' --test-filter 'viewer.' --test-filter 'building_visual.' \
    --test-filter 'wild_skin.' --test-filter 'wild_wings.' --test-filter 'dino_rig_test.' \
    --test-filter 'resource_test.' --test-filter 'pack.'

if [[ -n $demo ]]; then
    # Deliberately damage only the second disposable build. Repack with a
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
