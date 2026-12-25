#!/usr/bin/env bash
# Exercise the same simulator used by the desktop and browser. The unit tests
# and the simulator compile side by side, then the scenarios share the cores.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
cd "$(dirname "$0")/.."
export PARK_BUILD_DIR=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
unset PARK_EXE
jobs=${PARK_TEST_JOBS:-$(nproc)}
work=$(mktemp -d)
stop() {
    # Each group leads its own process group, builds and tests included.
    local group
    for group in ${unit:-} ${scenarios:-}; do kill -- "-$group" 2>/dev/null || true; done
    wait 2>/dev/null || true
    rm -rf -- "$work"
}
trap stop EXIT
trap 'exit 130' INT TERM

# part NAME COMMAND...: run it, keep its output and result under its name.
part() {
    local name=$1 code=0
    shift
    "$@" >"$work/$name.log" 2>&1 || code=$?
    echo "$code" >"$work/$name.code"
}
export -f part
export work

setsid bash -c 'part unit tests/unit.py --optimize ReleaseSafe --jobs "$1"' part "$jobs" &
unit=$!
tools/run.sh --help >/dev/null
# A copy, so a build in another clone cannot swap it halfway.
cp "$PARK_BUILD_DIR/bin/park" "$work/park"
export PARK_EXE="$work/park"
# The longest first. convert.sh checks that the frozen benchmark parks still
# load with their content (docs/profiling.md).
parts=(
    "year tests/year.sh"
    "visitors tests/visitors.sh"
    "operations tests/operations.sh"
    "island tests/island.sh"
    "park tests/park.sh $work/opening"
    "resources tools/resources.sh --check"
    "bench tools/bench/convert.sh --check $PARK_EXE"
    "construction tests/construction.sh"
    "research tests/research.sh"
    "edit tests/edit.sh"
    "economy tests/economy.sh"
    "commands tests/commands.sh"
)
printf '%s\0' "${parts[@]}" >"$work/parts"
setsid xargs -0 -P "$jobs" -I{} bash -c 'read -ra words <<<"$1"; part "${words[@]}"' part {} <"$work/parts" &
scenarios=$!
# Results are read from the files each part leaves, whatever these return.
wait "$scenarios" || true
wait "$unit" || true

failed=()
for name in unit "${parts[@]%% *}"; do
    echo "=== $name"
    cat "$work/$name.log" 2>/dev/null || echo "(did not start)"
    # A part that left no result did not finish.
    [[ $(cat "$work/$name.code" 2>/dev/null) == 0 ]] || failed+=("$name")
done
if (( ${#failed[@]} )); then
    echo "ENGINE FAIL ${failed[*]}" >&2
    exit 1
fi
echo 'ENGINE PASS'
