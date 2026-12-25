#!/usr/bin/env bash
# Start with a generated island. Exercise construction, a pending egg,
# admitted species, relocation and access using separate host processes.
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
    echo "Usage: tests/construction.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"$exe" new 12345 128 --mode sandbox --save "$tmp/empty" >/dev/null
plan=$here/../data/examples/open.json
"$exe" commands "$tmp/empty" "$plan" 1000 --save "$tmp/park" >"$tmp/full"
if grep -E '"kind":"(rejected|hatch_failed)"' "$tmp/full"; then exit 1; fi
grep -F '"tick":615,"kind":"park_opened"' "$tmp/full"
[[ $(grep -c '"kind":"hatched"' "$tmp/full") == 2 ]]
"$exe" verify "$tmp/park" | grep -F 'dinosaurs=2'
"$exe" commands "$tmp/empty" "$plan" 55 --threads 4 --save "$tmp/mid" >"$tmp/split"
"$exe" verify "$tmp/mid" >/dev/null
"$exe" buildings "$tmp/mid" >"$tmp/inspector"
grep -F 'egg=edmontosaurus hatch=495' "$tmp/inspector"
grep -F 'type=food_stand' "$tmp/inspector" | grep -F 'complete=false'
"$exe" events "$tmp/mid" 945 --threads 8 --save "$tmp/resumed" >>"$tmp/split"
cmp "$tmp/park" "$tmp/resumed"
cmp "$tmp/full" "$tmp/split"
"$exe" buildings "$tmp/park" >"$tmp/inspector"
grep -F 'count=12 open=true next_id=13 gates=1600,-1 feeder_sides=4' "$tmp/inspector"
grep -F 'type=restroom' "$tmp/inspector" | grep -F 'connected=true'
# A hatchery has two slots. A paid hatchling can wait
# through a save, a blocked release and another incubation for free.
cat >"$tmp/nursery.json" <<'JSON'
[
  {"tick":1000,"action":{"incubate":{"species":"edmontosaurus"}}},
  {"tick":1000,"action":{"incubate":{"species":"edmontosaurus"}}},
  {"tick":1000,"action":{"incubate":{"species":"edmontosaurus"}}},
  {"tick":1450,"action":{"release_hatchling":{"species":"edmontosaurus","x":0,"z":0}}},
  {"tick":1450,"action":{"incubate":{"species":"thescelosaurus"}}},
  {"tick":1451,"action":{"release_hatchling":{"species":"edmontosaurus","x":74,"z":38}}},
  {"tick":1452,"action":{"sell_hatchling":{"species":"edmontosaurus"}}},
  {"tick":1452,"action":{"sell_hatchling":{"species":"edmontosaurus"}}}
]
JSON
"$exe" commands "$tmp/park" "$tmp/nursery.json" 453 --save "$tmp/direct" >"$tmp/log"
"$exe" commands "$tmp/park" "$tmp/nursery.json" 1 --save "$tmp/pair" >"$tmp/again"
"$exe" events "$tmp/pair" 449 --save "$tmp/waiting" >>"$tmp/again"
"$exe" buildings "$tmp/waiting" >"$tmp/inspector"
grep -Fx 'READY species=edmontosaurus count=2' "$tmp/inspector"
grep -F 'egg=thescelosaurus hatch=1900 target=deferred' "$tmp/inspector"
"$exe" events "$tmp/waiting" 3 --save "$tmp/reloaded" >>"$tmp/again"
cmp "$tmp/direct" "$tmp/reloaded"
cmp "$tmp/log" "$tmp/again"
[[ $(grep -c '"kind":"rejected"' "$tmp/log") == 3 ]]
grep -F 'HatcheryBusy' "$tmp/log"
grep -F 'NoHatchlingReady' "$tmp/log"
grep -F '"kind":"hatchling_released"' "$tmp/log"
[[ $(grep -c '"detail":"incubation"' "$tmp/log") == 3 ]]
[[ $(grep -c '"value":600,"detail":"sales"' "$tmp/log") == 1 ]]
"$exe" verify "$tmp/reloaded" | grep -F 'dinosaurs=3'

cat >"$tmp/change" <<'JSON'
[
  {"tick":1000,"action":{"open":false}},
  {"tick":1001,"action":{"relocate":{"id":6,"x":62,"z":17,"rotation":1}}},
  {"tick":1002,"action":{"demolish":11}},
  {"tick":1003,"action":{"demolish":11}},
  {"tick":1004,"action":{"open":true}}
]
JSON
"$exe" commands "$tmp/park" "$tmp/change" 4 --save "$tmp/changed" >"$tmp/events"
[[ $(grep -c '"kind":"rejected"' "$tmp/events") == 1 ]]
grep -F 'NoSuchBuilding' "$tmp/events"
"$exe" verify "$tmp/changed" >/dev/null
"$exe" buildings "$tmp/changed" >"$tmp/inspector"
grep -F 'count=11 open=true next_id=13' "$tmp/inspector"
grep -F 'id=6 type=food_stand x=62 z=17 rotation=1' "$tmp/inspector"
if [[ -n $viewer ]]; then
    "$viewer" --build-test "$tmp/empty" --save "$tmp/interactive"
    echo '[{"tick":0,"action":{"build":{"type":"park_hq","x":63,"z":6}}}]' >"$tmp/hq"
    "$exe" commands "$tmp/empty" "$tmp/hq" 45 --save "$tmp/cli" >/dev/null
    cmp "$tmp/cli" "$tmp/interactive"
    "$viewer" --check "$tmp/park" --save "$tmp/drawn"
    "$exe" run "$tmp/park" 15 --save "$tmp/stepped" >/dev/null
    cmp "$tmp/stepped" "$tmp/drawn"
fi
echo "PASS construction, incubation, opening, live access and deterministic restart"
