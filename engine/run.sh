#!/usr/bin/env bash
# Build outside the checkout, then run in the caller's working directory.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
mkdir -p "$out"
out=$(cd "$out" && pwd)
run_build() {
    (cd "$here" && zig build -Doptimize=ReleaseSafe --cache-dir "$out/cache" --prefix "$out" "$@")
}
if [[ ${1:-} == test ]]; then
    run_build test --summary all
else
    run_build
    exec "$out/bin/park" "$@"
fi
