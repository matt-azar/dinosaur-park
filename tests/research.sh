#!/usr/bin/env bash
# Seed 12345 matches the Ashfall run in the reference game.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
here=$(cd "$(dirname "$0")" && pwd)
exe=${PARK_EXE:-$here/../tools/run.sh}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
plan=$here/../data/examples/research.json
"$exe" new 12345 128 --save "$tmp/start" >/dev/null
"$exe" commands "$tmp/start" "$plan" 21951 --threads 1 --save "$tmp/end" >"$tmp/all"
if grep -F '"kind":"rejected"' "$tmp/all"; then exit 1; fi

# Interrupt two projects, two teams and a survey together. Interrupt a
# partially decoded fossil, a later dig, embryology and a paid egg.
"$exe" commands "$tmp/start" "$plan" 1100 --threads 4 --save "$tmp/1100" >"$tmp/split"
last=1100
for tick in 3175 6200 15001 21600 21951; do
    "$exe" events "$tmp/$last" "$((tick-last))" --threads 4 --save "$tmp/$tick" >>"$tmp/split"
    last=$tick
done
cmp "$tmp/end" "$tmp/21951"
cmp "$tmp/all" "$tmp/split"
"$exe" research "$tmp/1100" >"$tmp/active"
grep -F 'teams=2 away=2' "$tmp/active"
grep -E '^PROJECT id=(guest_services|engineering) done=false left=[1-9]' "$tmp/active" | grep -c '^PROJECT' | grep -qx 2
"$exe" research "$tmp/end" >"$tmp/progress"
grep -F 'SITE id=kestrel open=true' "$tmp/progress"
grep -F 'GENOME species=deinonychus fossils=0 genome=1.000000 hatch=ready' "$tmp/progress"
grep -F 'STUDY id=embryo_deinonychus done=true' "$tmp/progress"
grep -F '"tick":6231,"kind":"genome_ready"' "$tmp/all"
grep -F '"tick":9935,"kind":"genome_complete"' "$tmp/all"
"$exe" finance "$tmp/end" | grep -F 'research=-58000 fossil_sales=11100'
"$exe" verify "$tmp/end" | grep -F 'dinosaurs=1'

# Reject locked actions without charging. The second dig team can
# return after reload, and the new genome alone cannot bypass embryology.
cat >"$tmp/blocked.json" <<'JSON'
[
  {"tick":0,"action":{"expedition":"kestrel"}},
  {"tick":0,"action":{"study":"embryo_deinonychus"}},
  {"tick":0,"action":{"project":"catering"}},
  {"tick":0,"action":{"build":{"type":"restaurant","x":60,"z":13}}},
  {"tick":0,"action":{"study":"survey_kestrel"}},
  {"tick":0,"action":{"expedition":"ashfall"}},
  {"tick":0,"action":{"expedition":"ashfall"}},
  {"tick":0,"action":{"expedition":"ashfall"}}
]
JSON
"$exe" commands "$tmp/start" "$tmp/blocked.json" 1 --save "$tmp/paid" >"$tmp/blocked"
for reason in SurveyRequired InsufficientGenome ResearchPrerequisite DevelopmentRequired FossilLabRequired NoDigTeamAvailable; do
    grep -Fq "\"detail\":\"$reason\"" "$tmp/blocked"
done
"$exe" finance "$tmp/paid" | grep -F 'cash=242000'
echo '[{"tick":6300,"action":{"incubate":{"species":"deinonychus"}}}]' >"$tmp/early"
"$exe" commands "$tmp/6200" "$tmp/early" 100 | grep -F 'EmbryologyRequired'
echo "PASS research, simultaneous projects, lab, genome, sale and release"
