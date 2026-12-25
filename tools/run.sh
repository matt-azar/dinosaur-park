#!/usr/bin/env bash
# Build outside the checkout, then run in the caller's working directory.
set -eu
turn="$(dirname "$(readlink -f "$0")")/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
here=$(cd "$(dirname "$0")" && pwd)
out=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
mkdir -p "$out"
out=$(cd "$out" && pwd)
run_build() {
    (cd "$here/.." && zig build -Doptimize=ReleaseSafe --cache-dir "$out/cache" --prefix "$out" "$@")
}
if [[ ${1:-} == test ]]; then
    run_build test --summary all
else
    run_build
    export PARK_STAFF="${PARK_STAFF:-$here/../assets/staff}"
    export PARK_ADVICE="${PARK_ADVICE:-$here/../assets/dave}"
    exec "$out/bin/park" "$@"
fi
