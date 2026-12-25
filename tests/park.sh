#!/usr/bin/env bash
# A regular, paid opening. One budget, no campaigns or grants. Optional
# output goes into a *new* directory so this never replaces a player's park.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
here=$(cd "$(dirname "$0")" && pwd)
exe=${PARK_EXE:-$here/../tools/run.sh}
if [[ $# == 0 ]]; then
    out=$(mktemp -d)
    trap 'rm -rf -- "$out"' EXIT
elif [[ $# == 1 ]]; then
    out=$1
    mkdir -- "$out"
else
    echo "Usage: tests/park.sh [NEW_DIRECTORY]" >&2
    exit 2
fi
plan=$here/../data/examples/park.json
"$exe" new 12345 128 --save "$out/start.save"
"$exe" commands "$out/start.save" "$plan" 41200 --threads 1 --save "$out/park.save" >"$out/events.jsonl"
if grep -E '"kind":"(rejected|hatch_failed|granted|borrowed)"' "$out/events.jsonl"; then exit 1; fi
"$exe" commands "$out/start.save" "$plan" 1100 --threads 4 --save "$out/digs.save" >"$out/resumed"
"$exe" events "$out/digs.save" 15600 --threads 4 --save "$out/raptor.save" >>"$out/resumed"
"$exe" events "$out/raptor.save" 24500 --threads 4 --save "$out/end.save" >>"$out/resumed"
cmp "$out/events.jsonl" "$out/resumed"
cmp "$out/park.save" "$out/end.save"
"$exe" research "$out/raptor.save" | grep -E 'species=deinonychus .*genome=0\.[5-9].* hatch=ready'
"$exe" research "$out/park.save" >"$out/research"
grep -F 'teams=3 away=0 completed=10' "$out/research"
grep -F 'STUDY id=embryo_thescelosaurus done=true' "$out/research"
"$exe" goals "$out/park.save" | grep -F 'id=species3 done=true'
"$exe" visitors "$out/park.save" | grep -E '^TOTAL .*admissions=[1-9].*purchases=[1-9]'
"$exe" finance "$out/park.save" >"$out/books"
grep -E '^LIFETIME .*tickets=[1-9].*food=[1-9].*salaries=-[1-9].*research=-[1-9].*rewards=[1-9]' "$out/books"
"$exe" verify "$out/park.save"

# Branch from a busy lab. The survey and second project must pause when
# their buildings disappear. The first project keeps running.
cat >"$out/interrupt.json" <<'JSON'
[
  {"tick":1100,"action":{"demolish":6}},
  {"tick":1100,"action":{"demolish":7}},
  {"tick":1100,"action":{"incubate":{"species":"deinonychus"}}},
  {"tick":1350,"action":{"build":{"type":"fossil_lab","x":60,"z":13,"rotation":2}}},
  {"tick":1350,"action":{"build":{"type":"rd_workshop","x":65,"z":14,"rotation":2}}}
]
JSON
"$exe" commands "$out/digs.save" "$out/interrupt.json" 240 --save "$out/paused.save" >"$out/branch"
grep -F 'InsufficientGenome' "$out/branch"
"$exe" events "$out/paused.save" 400 --save "$out/rebuilt.save" >>"$out/branch"
[[ $(grep -c '"kind":"rejected"' "$out/branch") == 1 ]]
for file in digs paused rebuilt; do
    "$exe" research "$out/$file.save" | grep -E '^(STUDY id=survey_kestrel|PROJECT id=engineering) ' >"$out/$file.jobs"
done
cmp "$out/digs.jobs" "$out/paused.jobs"
paste "$out/paused.jobs" "$out/rebuilt.jobs" | awk -F 'left=' '{if ($2+0 <= $3+0) exit 1} END {if (NR != 2) exit 1}'
echo 'PASS normal opening, two research releases, service income and interrupted work'
