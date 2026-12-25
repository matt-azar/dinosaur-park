#!/usr/bin/env bash
# Integration tests on fresh captures. The optional viewer uses software Vulkan.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
here=$(cd "$(dirname "$0")" && pwd)
viewer=
if [[ ${1:-} == --viewer ]]; then
    viewer=${PARK_VIEW_EXE:-$here/../tools/view.sh}
    shift
fi
if [[ $# == 0 ]]; then
    echo "Usage: tests/check.sh [--viewer] demo.park [showcase.park …]" >&2
    exit 2
fi
if [[ -n ${PARK_EXE:-} ]]; then
    exe=$PARK_EXE
else
    "$here/../tools/run.sh" test
    "$here/../tools/run.sh" --help >/dev/null
    exe=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}/bin/park
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

must_fail() {
    local error=$1
    shift
    if "$exe" "$@" >"$tmp/log" 2>&1; then
        echo "Unexpected success running $*" >&2
        exit 1
    fi
    grep -Fqx "park: $error" "$tmp/log" || { cat "$tmp/log" >&2; exit 1; }
}

for input in "$@"; do
    work=$(mktemp -d "$tmp/park.XXXXXX")
    echo "Checking $input"
    "$exe" verify "$input" --threads 1 >"$work/serial"
    "$exe" verify "$input" --threads 8 >"$work/parallel"
    cmp "$work/serial" "$work/parallel"
    cat "$work/serial"

    # Compare automatically assigned guest and animal paths, not just replay.
    "$exe" run "$input" 12500 --threads 1 --save "$work/all" --stats
    "$exe" run "$input" 2937 --threads 8 --save "$work/mid" --stats >"$work/first"
    grep -Eq 'worker_chunks=[1-9][0-9]*' "$work/first"
    "$exe" verify "$work/mid"
    "$exe" run "$work/mid" 9563 --threads 4 --save "$work/split" --stats
    cmp "$work/all" "$work/split"
    "$exe" verify "$work/split"
    "$exe" run "$work/all" 0 --save "$work/copy" >/dev/null
    cmp "$work/all" "$work/copy"

    # Printing a simulation digest omits the current speed and pause flag.
    "$exe" run "$input" 300 --save "$work/exact-save" >"$work/exact"
    for hz in 30 60 144; do
        for speed in 1 2 4; do
            "$exe" pace "$input" "$hz" "$((20/speed))" "$speed" >"$work/timed"
            cmp "$work/exact" "$work/timed"
        done
    done
    "$exe" run "$input" 0 >"$work/start"
    "$exe" pace "$input" 60 10 0 --save "$work/frozen" >"$work/paused"
    cmp "$work/start" "$work/paused"
    "$exe" inspect "$work/frozen" | grep 'paused=true'
    "$exe" pace "$work/frozen" 60 20 1 >"$work/resumed"
    cmp "$work/exact" "$work/resumed"

    if [[ -n $viewer ]]; then
        # Unpause in the viewer. Check both the simulation and the exact
        # fractional clock carried between the two processes.
        "$viewer" --check "$work/frozen" --threads 4 --save "$work/drawn"
        "$exe" run "$input" 15 --save "$work/stepped" >/dev/null
        cmp "$work/drawn" "$work/stepped"
        "$exe" run "$work/drawn" 285 --save "$work/continued" >/dev/null
        cmp "$work/exact-save" "$work/continued"
        "$viewer" --window-test "$work/drawn" --save "$work/window"
        "$exe" verify "$work/window"
    fi

    # Corruption, invalid arguments, stale lifetimes and existing output files.
    head -c 128 "$work/all" >"$work/short"
    must_fail CorruptPark verify "$work/short"
    must_fail InvalidThreadCount run "$input" 1 --threads 0
    must_fail InvalidSpeed pace "$input" 60 1 3
    must_fail PathAlreadyExists run "$input" 0 --save "$work/all"
    cmp "$work/all" "$work/copy"
    "$exe" inspect "$input" guest 0 | grep 'generation=1 '
    must_fail StaleHandle remove "$input" guest 0 2 --save "$work/bad"
    [[ ! -e $work/bad ]]
    "$exe" remove "$input" guest 0 1 --save "$work/hole" >/dev/null
    must_fail NoSuchEntity inspect "$work/hole" guest 0
    "$exe" run "$work/hole" 30 --save "$work/later" >/dev/null
    "$exe" verify "$work/later"
    echo "PASS $input"
done
