#!/usr/bin/env bash
# A complete new-park lifecycle, with no captures or Godot installation.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
exe=${PARK_EXE:-$here/../tools/run.sh}
viewer=
if [[ ${1:-} == --viewer ]]; then
    viewer=${PARK_VIEW_EXE:-$here/../tools/view.sh}
    shift
fi
if [[ $# != 0 ]]; then
    echo "Usage: tests/island.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

for n in 128 192 256 384; do
    park="$tmp/$n"
    "$exe" new 12345 "$n" --save "$park"
    "$exe" new 12345 "$n" --catalog "$here/../data/game.json" --save "$park.copy" >/dev/null
    cmp "$park" "$park.copy"
    "$exe" verify "$park"
    start=$((7*n + n/2))
    "$exe" route "$park" dinosaur "$start" "$((start + 12*n))" | grep -E '^ROUTE cells=[1-9][0-9]+ '
    "$exe" run "$park" 7200 --threads 1 --save "$park.day"
    "$exe" run "$park" 1337 --threads 8 --save "$park.mid" >/dev/null
    "$exe" run "$park.mid" 5863 --threads 4 --save "$park.split" >/dev/null
    cmp "$park.day" "$park.split"
    if [[ -n $viewer ]]; then
        "$viewer" --check "$park" --threads 4 --save "$park.drawn"
        "$exe" run "$park" 15 --save "$park.stepped" >/dev/null
        cmp "$park.drawn" "$park.stepped"
    fi
done

"$exe" new 12345 --save "$tmp/default" >/dev/null
cmp "$tmp/256" "$tmp/default"
if "$exe" new 12345 255 --save "$tmp/bad" >"$tmp/log" 2>&1; then exit 1; fi
grep -Fxq "park: UnsupportedIslandSize" "$tmp/log"
[[ ! -e $tmp/bad ]]
if "$exe" new 5678 128 --save "$tmp/128" >"$tmp/log" 2>&1; then exit 1; fi
grep -Fxq "park: PathAlreadyExists" "$tmp/log"
cmp "$tmp/128" "$tmp/128.copy"
echo "PASS all four island sizes, landing routes, 7200 ticks and safe publication"
