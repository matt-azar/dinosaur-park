#!/usr/bin/env bash
# Exercise current, future, rejected and resumed commands in separate hosts.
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
    echo "Usage: tests/commands.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"$exe" new 12345 128 --save "$tmp/park" >/dev/null
cat >"$tmp/list.json" <<'JSON'
[
  {"tick":22, "action":{"marker":100}},
  {"tick":3, "action":{"edit":[{"tool":"path","x":64,"z":7}]}},
  {"tick":3, "action":{"remove":{"kind":"guest","index":7,"generation":1}}},
  {"tick":3, "action":{"marker":-5}},
  {"tick":0, "action":{"marker":1}},
  {"tick":13, "action":{"edit":[{"tool":"remove_path","x":64,"z":7}]}}
]
JSON
"$exe" commands "$tmp/park" "$tmp/list.json" 30 --save "$tmp/full" >"$tmp/events"
"$exe" commands "$tmp/park" "$tmp/list.json" 2 --threads 8 --save "$tmp/mid" >"$tmp/resumed"
"$exe" inspect "$tmp/mid" | grep -F 'COMMANDS pending=5 next_id=7'
"$exe" verify "$tmp/mid" >/dev/null
"$exe" events "$tmp/mid" 28 --threads 4 --save "$tmp/later" >>"$tmp/resumed"
cmp "$tmp/full" "$tmp/later"
cmp "$tmp/events" "$tmp/resumed"
grep -F '"kind":"rejected","id":3' "$tmp/events" | grep -F 'StaleHandle'
grep -F '"kind":"marker","id":4' "$tmp/events"
"$exe" cell "$tmp/later" 64 7 | grep 'path=0 .*graph=3'
if "$exe" commands "$tmp/mid" "$tmp/list.json" 0 --save "$tmp/refused" >"$tmp/log" 2>&1; then exit 1; fi
grep -Fqx 'park: InvalidCommandTick' "$tmp/log"
[[ ! -e "$tmp/refused" ]]
if [[ -n $viewer ]]; then
    "$viewer" --check "$tmp/mid" --save "$tmp/drawn"
    "$exe" run "$tmp/mid" 15 --save "$tmp/stepped" >/dev/null
    cmp "$tmp/stepped" "$tmp/drawn"
fi
echo "PASS command order, rejections, event continuity and exact checkpoints"
