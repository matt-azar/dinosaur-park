#!/usr/bin/env bash
# Exercise the same simulator used by the desktop and browser.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PARK_BUILD_DIR=${PARK_BUILD_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/engine}
unset PARK_EXE
engine/run.sh test
engine/run.sh --help >/dev/null
export PARK_EXE="$PARK_BUILD_DIR/bin/park"
engine/resources.sh --check
for scenario in economy visitors operations construction commands edit island; do
    "engine/$scenario.sh"
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
engine/park.sh "$work/opening"
echo 'ENGINE PASS'
