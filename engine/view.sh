#!/usr/bin/env bash
# The viewer is optional. The headless build never downloads the graphics SDK.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ $# == 0 || $1 == --help ]]; then
    echo 'Usage: engine/view.sh [--check | --edit-test | --build-test | --finance-test | --visitors-test | --staff-test | --window-test] PARK [--threads N] [--save NEW_FILE]'
    echo 'Use --check for offscreen software rendering. See engine/README.md for controls.'
    exit 0
fi
out=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
mkdir -p "$out/bin"
out=$(cd "$out" && pwd)
if [[ $1 == --check || $1 == --edit-test || $1 == --build-test || $1 == --finance-test || $1 == --visitors-test || $1 == --staff-test || $1 == --window-test ]]; then
    sdk=$("$here/viewer/setup.sh" --software)
else
    sdk=$("$here/viewer/setup.sh")
fi
zig build-exe -O ReleaseSafe -lc -L"$sdk/lib" -lSDL3 -rpath "$sdk/lib" \
    --cache-dir "$out/cache" --dep park --dep sdl -Mroot="$here/view.zig" \
    -Mpark="$here/../native/src/standalone.zig" -Msdl="$sdk/sdl.zig" \
    -femit-bin="$out/bin/park-view"
if [[ $1 == --check || $1 == --edit-test || $1 == --build-test || $1 == --finance-test || $1 == --visitors-test || $1 == --staff-test || $1 == --window-test ]]; then
    # shellcheck source=/dev/null
    source "$sdk/software.sh"
else
    export LD_LIBRARY_PATH="$sdk/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
exec "$out/bin/park-view" "$@"
