#!/usr/bin/env bash
# A year in the same park as park.sh. Make a branch with the same layout and
# weather but no campaign, and restart while customers and repairs are active.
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
    echo "Usage: tests/year.sh [NEW_DIRECTORY]" >&2
    exit 2
fi
plan=$here/../data/examples/year.json
"$exe" new 12345 128 --save "$out/start.save"
"$exe" commands "$out/start.save" "$here/../data/examples/park.json" 41200 --threads 1 --save "$out/open.save" >"$out/spring"
"$exe" commands "$out/open.save" "$plan" 131600 --threads 1 --save "$out/year.save" >"$out/events"
# A release can find an animal on the spot at that tick, as in operations.sh.
# The plan tries four times to restore the road, since a vehicle can stand on
# it at any one tick. Later tries find nothing to change.
if grep -E '"kind":"(rejected|hatch_failed|granted)"' "$out/spring" "$out/events" | grep -v HatchSiteOccupied |
    grep -vE '"tick":(84600|86400|88200|90000),"kind":"rejected".*"(OccupiedByResident|MissingTransport)"'; then exit 1; fi
# Both branches use the same purchased lots, visitor prices and staffing.
grep -v '"marketing":' "$plan" >"$out/organic.json"
"$exe" commands "$out/open.save" "$out/organic.json" 43200 --threads 4 --save "$out/organic.save" >"$out/organic"
"$exe" commands "$out/open.save" "$plan" 43200 --threads 4 --save "$out/campaign.save" >"$out/second"
"$exe" cell "$out/campaign.save" 81 21 | grep -E 'path=1 road=1 .*bridge=[1-9]'
"$exe" cell "$out/campaign.save" 81 31 | grep -F 'road=0'
# Tick 148000 lies after the lightning strike and before the mend finishes.
"$exe" events "$out/campaign.save" 63600 --threads 2 --save "$out/storm.save" >>"$out/second"
"$exe" events "$out/storm.save" 24800 --threads 4 --save "$out/resumed.save" >>"$out/second"
cmp "$out/events" "$out/second"
cmp "$out/year.save" "$out/resumed.save"
"$exe" cell "$out/year.save" 81 31 | grep -F 'road=1'
"$exe" verify "$out/year.save"
for stage in open campaign organic year; do
    for report in finance operations visitors wildlife; do
        "$exe" "$report" "$out/$stage.save" >"$out/$stage.$report"
    done
done
python3 - "$out" <<'PY' | tee "$out/result"
import json, sys
from pathlib import Path
from collections import Counter
p=Path(sys.argv[1])
def events(name):
    return [json.loads(line) for line in (p/name).read_text().splitlines()]
def rows(name, kind):
    for line in (p/name).read_text().splitlines():
        if line.startswith(kind+' '):
            yield dict(x.split('=',1) for x in line.split() if '=' in x)
def row(name, kind):
    return next(rows(name,kind))
def n(r,key):
    return int(r.get(key,0))
def summary(stage):
    v=row(stage+'.visitors','TOTAL')
    money=row(stage+'.finance','LIFETIME')
    reasons=Counter(e['detail'] for e in events({'campaign':'second','organic':'organic','open':'spring'}[stage])
                    if e['kind']=='departed' and e['tick']<=84400)
    print(stage,'admitted',v['admissions'],'spent',v['spent'],'income',money['income'],'advertising',-n(money,'marketing'),'feedback',reasons.most_common(3))
for stage in ('open','campaign','organic'): summary(stage)
run=events('events')
def first(kind,detail=None,after=-1):
    return next(e['tick'] for e in run if e['tick']>after and e['kind']==kind and (detail is None or e['detail']==detail))
assert first('park_closed')<first('park_opened')
restored=[e['tick'] for e in run if e['tick'] in (84600,86400,88200,90000) and e['kind']=='applied' and e['detail']=='edit']
assert len(restored)==1, restored
assert not any(e['kind']=='admitted' and 57000<=e['tick']<60000 for e in run)
# Animals can also challenge a fence. Trace the lightning strike itself
# instead of treating the year's first damage as a weather event.
storm=first('storm_started')
strikes={e['tick'] for e in run if e['kind']=='lightning'}
damage=next(e['tick'] for e in run if e['kind']=='fence_damaged' and e['tick'] in strikes and e['tick']>storm)
repair=first('work_done','mend',damage)
assert first('season','Dry')<storm<damage<148000<repair<first('season','Wet')
assert any(e['kind']=='admitted' and e['tick']>first('storm_passed') for e in run)
f=row('year.finance','FINANCE')
life=row('year.finance','LIFETIME')
days=list(rows('year.finance','DAY'))
v=row('year.visitors','VISITORS')
visits=row('year.visitors','TOTAL')
work=row('year.operations','TOTAL')
assert len(days)==24 and sum(n(x,'net') for x in days)==n(life,'net')==n(f,'cash')-250000
assert n(f,'debt')==n(life,'borrowed')+n(life,'repaid') and n(life,'grants')==0
assert n(life,'salaries')<0 and n(life,'tickets')==n(visits,'tickets')
assert n(visits,'admissions')-n(visits,'departures')==n(v,'guests')>0
assert n(v,'species')>=2 and n(work,'care') and n(work,'repaired') and n(work,'expired')==0
assert n(work,'work_cost')==-n(life,'staff_work') and n(work,'changes')>0
assert all(q['phase']!='stranded' and n(q,'through')>172800-7200 for q in rows('year.visitors','PARTY'))
herd=[line for line in (p/'year.wildlife').read_text().splitlines() if line.startswith('dinosaur ')]
assert len(herd)>=2 and all(" sick false escaped false " in line for line in herd)
print('Year ends with',v['species'],'species,',v['guests'],'guests,',visits['admissions'],'admissions.',work['care'],'treatments and',work['repaired'],'repairs.')
print('Storm damage at',damage,'mended at',repair,'after a reload at 148000.')
print('Operating profit',life['profit'],'cash',f['cash'],'debt',f['debt'],'interest',life['interest'])
print('PASS 24 days, both seasons, a closed park, a restored road, a storm repair and identical events and saves')
PY
