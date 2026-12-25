#!/usr/bin/env bash
# Check staff duties, dispatch, transit, tours and changes to occupied routes.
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
    echo "Usage: tests/operations.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"$exe" new 12345 128 --mode sandbox --save "$tmp/island" >/dev/null
"$exe" commands "$tmp/island" "$here/../data/examples/operations.json" 1100 --save "$tmp/start" >"$tmp/build"
# This run exercises boarding and reloading a medical buggy. The example
# clinic normally has pedestrian access only, so move it to the road.
plan=$tmp/plan
python3 - "$here/../data/examples/dispatch.json" >"$plan" <<'PYTHON'
import json, sys
with open(sys.argv[1]) as source:
    calls = json.load(source)
json.dump([
    {"tick": 1100, "action": {"edit": [{"tool": "path", "x": 83, "z": 16, "depth": 4}]}},
    {"tick": 1100, "action": {"relocate": {"id": 19, "x": 84, "z": 18, "rotation": 3}}},
] + calls, sys.stdout)
PYTHON
"$exe" commands "$tmp/start" "$plan" 17461 --threads 1 --save "$tmp/end" >"$tmp/full"
"$exe" commands "$tmp/start" "$plan" 250 --threads 1 --save "$tmp/1350" >"$tmp/both"
# Maintenance, care, ambulance, bus, safari and shift changes.
# Interrupt real boardings. Demand, traffic and the opening time of a gate
# can all change the pickup tick without changing the dispatch contract.
read -r medic bus_tick ride < <(python3 - "$tmp/full" <<'PYTHON'
import json, sys
with open(sys.argv[1]) as log:
    events = [json.loads(line) for line in log]
def pickup(*names):
    return next(e["tick"] for e in events
                if e["kind"] == "boarded" and e["detail"] in names and e["tick"] > 2000)
print(pickup("medic"), pickup("passengers", "commuter"),
      next(e["tick"] + 1 for e in events if e["kind"] == "tour_started" and e["tick"] >= 2000))
PYTHON
)
last=1350
mapfile -t checkpoints < <(printf '%s\n' 1590 "$medic" "$bus_tick" "$ride" 7301 18561 | sort -nu)
for tick in "${checkpoints[@]}"; do
    "$exe" verify "$tmp/$last" | grep -F 'checkpoint round trip'
    "$exe" operations "$tmp/$last" >"$tmp/$last.work"
    "$exe" events "$tmp/$last" $((tick - last)) --threads 8 --save "$tmp/$tick" >>"$tmp/both"
    last=$tick
done
cmp "$tmp/full" "$tmp/both"
cmp "$tmp/end" "$tmp/18561"
"$exe" verify "$tmp/end"
"$exe" operations "$tmp/end" >"$tmp/work"
"$exe" visitors "$tmp/end" >"$tmp/visits"
"$exe" finance "$tmp/end" >"$tmp/accounts"

# Delete a destination in transit. The shaken-up schedule must still be
# saveable before the drivers see the change on the following tick.
printf '[{"tick":%s,"action":{"demolish":32}}]\n' "$bus_tick" >"$tmp/stop"
"$exe" commands "$tmp/$bus_tick" "$tmp/stop" 0 --save "$tmp/change" >"$tmp/bus"
"$exe" verify "$tmp/change" | grep -F 'checkpoint round trip'
"$exe" events "$tmp/change" 500 --save "$tmp/stop-end" >>"$tmp/bus"
"$exe" verify "$tmp/stop-end" | grep -F 'checkpoint round trip'
"$exe" operations "$tmp/stop-end" >"$tmp/no-bus"

# Change the price after boarding, then break the track. Reimburse the
# original fare in full, including when loading just after the edit.
"$exe" prices "$tmp/$ride" >"$tmp/prices"
cat >"$tmp/cut" <<JSON
[
  {"tick":$ride,"action":{"price":{"key":"tour_station","value":55}}},
  {"tick":$ride,"action":{"edit":[{"tool":"remove_track","x":44,"z":50}]}}
]
JSON
"$exe" visitors "$tmp/$ride" >"$tmp/onboard"
"$exe" commands "$tmp/$ride" "$tmp/cut" 0 --save "$tmp/cut-mid" >"$tmp/tour"
"$exe" verify "$tmp/cut-mid" | grep -F 'checkpoint round trip'
"$exe" events "$tmp/cut-mid" 1 --save "$tmp/cut-end" >>"$tmp/tour"
"$exe" verify "$tmp/cut-end" | grep -F 'checkpoint round trip'
"$exe" visitors "$tmp/cut-end" >"$tmp/back"
"$exe" finance "$tmp/cut-end" >"$tmp/refunds"
python3 - "$tmp" "$ride" "$here/../data/game.json" "$medic" "$bus_tick" <<'PY'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
def rows(name, tag):
    for line in (root / name).read_text().splitlines():
        kind, *fields = line.split()
        if kind == tag:
            yield dict(field.split("=", 1) for field in fields)

def events(name):
    result = [json.loads(line) for line in (root / name).read_text().splitlines()]
    for event in result:
        # A release can find an animal walking over the spot at that tick
        # (the player is told to wait). Where animals happen to be is not
        # what this test checks.
        if event["kind"] in {"rejected", "hatch_failed"} and event.get("detail") == "HatchSiteOccupied":
            continue
        assert event["kind"] not in {"rejected", "overflow", "hatch_failed"}, event
    return result

def seats(name, role):
    return sum(int(p["seats"]) for p in rows(name, "POST") if p["role"] == role)

events("build")
run = events("full")
buses = events("bus")
tours = events("tour")
totals = next(rows("work", "TOTAL"))
roster = next(rows("work", "OPERATIONS"))
assert (roster["posts"], roster["lodge"], roster["hotel"], roster["vehicles"]) == ("18", "12", "6", "9")
assert len(list(rows("work", "POST"))) == 19 # includes the clinic medic
for key in ("changes", "commuters", "patrols", "tended", "surveys", "guards",
            "inspections", "repaired", "care", "treated", "resolved", "stops", "tours", "bus_staff"):
    assert int(totals[key]) > 0, key
assert int(totals["boardings"]) > int(totals["bus_staff"])
# A fully staffed park can prevent every litter drop. If there were any,
# each one is either still on a path or has been swept up.
dropped = int(next(rows("visits", "TOTAL"))["littered"])
assert int(totals["swept"]) + int(next(rows("visits", "VISITORS"))["litter"]) == dropped
# A blocked security cart can hand the case to a guard on foot.
assert totals["expired"] == "0"
assert int(totals["blocked"]) == sum(e["kind"] == "trip_blocked" for e in run)
for call in run:
    if call["kind"] == "urgent" and call["detail"] == "security":
        assert any(e["kind"] == "work_done" and e["detail"] == "security" and
                   e["value"] == call["value"] for e in run)
services = next(rows("work", "SERVICES"))
assert int(services["mowed"]) > 0
assert int(services["outings"]) == sum(e["kind"] == "staff_outing" and e["detail"] in {"visit", "stroll"} for e in run) > 0
assert 0 < int(services["outing_sales"]) <= int(next(rows("visits", "TOTAL"))["spent"])
rates = json.loads(Path(sys.argv[3]).read_text())["settings"]
# When wildlife damages an enclosure, the workshop also bills the
# catalog fence rate. Count completed patches independently of the ledger.
maintenance = next(rows("work", "MAINTENANCE"))
mended = sum(e["kind"] == "work_done" and e["detail"] == "mend" for e in run)
assert int(maintenance["mended"]) == mended
charges = (int(totals["repaired"]) * rates["fix_cost"] +
           int(totals["care"]) * rates["treat_cost"] + mended * rates["repair_cost"])
assert int(totals["work_cost"]) == -int(next(rows("accounts", "LIFETIME"))["staff_work"]) == charges
orders = {e["value"]: e["detail"] for e in run if e["kind"] == "requested"}
assert set(orders.values()) == {"repair", "inspect", "care", "medical", "security"}
for order, task in orders.items():
    assert sum(e["kind"] == "work_done" and e["value"] == order and e["detail"] == task for e in run) == 1
assert {o["task"] for o in rows("1350.work", "ORDER")} == {"repair", "inspect"}
assert any(o["task"] == "care" for o in rows("1590.work", "ORDER"))
assert seats(sys.argv[4] + ".work", "medic") == 2
aboard = seats(sys.argv[5] + ".work", "bus")
assert aboard > 0 and seats("no-bus", "bus") == 0
assert sum(e["value"] for e in buses if e["kind"] == "alighted" and e["detail"] == "interrupted") == aboard
riders = [p for p in rows("onboard", "PARTY") if p["phase"] == "riding" and p["service"] == "tour"]
price = int(next(p["value"] for p in rows("prices", "PRICE") if p["key"] == "tour_station"))
assert seats(sys.argv[2] + ".work", "tour") == sum(int(p["size"]) for p in riders) > 0
returned = {p["id"]: p for p in rows("back", "PARTY")}
fares = [price * int(p["size"]) for p in riders]
assert sorted(e["value"] for e in tours if e["kind"] == "tour_refunded") == sorted(fares)
for p, amount in zip(riders, fares):
    assert int(returned[p["id"]]["purse"]) - int(p["purse"]) == amount
fare = sum(fares)
assert -int(next(rows("refunds", "LIFETIME"))["compensation"]) == fare
print(f'PASS operations shifts={totals["changes"]} tours={totals["tours"]} boardings={totals["boardings"]} jobs={len(orders)} refund={fare}')
PY
if [[ -n $viewer ]]; then
    "$viewer" --staff-test "$tmp/$medic" --save "$tmp/staff"
    cmp "$tmp/$medic" "$tmp/staff"
    "$viewer" --visitors-test "$tmp/$ride" --save "$tmp/passengers"
    cmp "$tmp/$ride" "$tmp/passengers"
fi
echo 'PASS staffed park and interrupted journeys'
