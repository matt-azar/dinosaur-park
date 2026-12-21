#!/usr/bin/env bash
# Exercise the same simulator used by the desktop and browser.
set -euo pipefail
cd "$(dirname "$0")/.."
export PARK_BUILD_DIR=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
unset PARK_EXE
tools/run.sh test
tools/run.sh --help >/dev/null
export PARK_EXE="$PARK_BUILD_DIR/bin/park"
tools/resources.sh --check
for scenario in economy visitors operations construction commands edit island; do
    "tests/$scenario.sh"
done
# The frozen benchmark parks still load with their content (docs/profiling.md).
tools/bench/convert.sh --check "$PARK_EXE"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
tests/park.sh "$work/opening"
echo 'ENGINE PASS'
