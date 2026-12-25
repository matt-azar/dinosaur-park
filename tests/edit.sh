#!/usr/bin/env bash
# Exercise the live editor from both clients. All files are disposable.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
here=$(cd "$(dirname "$0")" && pwd)
exe=${PARK_EXE:-$here/../tools/run.sh}
viewer=
if [[ ${1:-} == --viewer ]]; then
    viewer=${PARK_VIEW_EXE:-$here/../tools/view.sh}
    shift
fi
if [[ $# != 0 ]]; then
    echo "Usage: tests/edit.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"$exe" new 12345 128 --mode sandbox --save "$tmp/island"
echo '[{"tool":"path","x":64,"z":7}]' >"$tmp/path.json"
"$exe" edit "$tmp/island" "$tmp/path.json" --save "$tmp/path"
if [[ -n $viewer ]]; then
    "$viewer" --edit-test "$tmp/island" --save "$tmp/interactive"
    cmp "$tmp/interactive" "$tmp/path"
fi

cat >"$tmp/site.json" <<'JSON'
[
  {"tool":"path", "x":64, "z":8, "depth":10},
  {"tool":"bollard", "x":64, "z":16},
  {"tool":"road", "x":60, "z":8, "width":4, "depth":8},
  {"tool":"track", "x":66, "z":8, "width":2, "depth":8},
  {"tool":"high_fence", "x":60, "z":10, "length":4},
  {"tool":"open_gate", "x":60, "z":10, "length":4},
  {"tool":"fence", "x":61, "z":17, "length":2},
  {"tool":"gate", "x":61, "z":17, "length":2},
  {"tool":"raise", "x":63, "z":18, "amount":0.25},
  {"tool":"tree", "x":65, "z":14},
  {"tool":"rock", "x":65, "z":15, "shape":4, "size":2}
]
JSON
"$exe" edit "$tmp/path" "$tmp/site.json" --save "$tmp/site"
"$exe" verify "$tmp/site"
"$exe" cell "$tmp/site" 61 10 | grep 'road=1 .*fence_x=2 .*graph=3'
"$exe" cell "$tmp/site" 64 16 | grep 'path=1 .*bollard=1'
"$exe" cell "$tmp/site" 67 12 | grep 'track=1'
"$exe" cell "$tmp/site" 65 14 | grep 'tree=1'
"$exe" run "$tmp/site" 600 --threads 8 --save "$tmp/advanced"
"$exe" verify "$tmp/advanced"
if [[ -n $viewer ]]; then
    "$viewer" --check "$tmp/site" --save "$tmp/drawn"
    "$exe" run "$tmp/site" 15 --save "$tmp/ticks"
    cmp "$tmp/drawn" "$tmp/ticks"
fi

echo '[{"tool":"tree","x":62,"z":16},{"tool":"smooth","x":128,"z":0}]' >"$tmp/invalid.json"
if "$exe" edit "$tmp/site" "$tmp/invalid.json" --save "$tmp/refused" >"$tmp/log" 2>&1; then exit 1; fi
grep -Fqx 'park: InvalidEditBounds' "$tmp/log"
[[ ! -e $tmp/refused ]]
"$exe" run "$tmp/site" 0 --save "$tmp/unchanged"
cmp "$tmp/site" "$tmp/unchanged"
echo 'PASS dynamic landscape publication and rollback'
