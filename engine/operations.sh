#!/usr/bin/env bash
# Check staff duties, dispatch, transit, tours and changes to occupied routes.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
exe=${PARK_EXE:-$here/run.sh}
viewer=
if [[ ${1:-} == --viewer ]]; then
    viewer=${PARK_VIEW_EXE:-$here/view.sh}
    shift
fi
if [[ $# != 0 ]]; then
    echo "Usage: engine/operations.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"$exe" new 12345 128 --save "$tmp/island" >/dev/null
"$exe" commands "$tmp/island" "$here/examples/operations.json" 1100 --save "$tmp/start" >"$tmp/build"
plan=$here/examples/dispatch.json
"$exe" commands "$tmp/start" "$plan" 17461 --threads 1 --save "$tmp/end" >"$tmp/full"
"$exe" commands "$tmp/start" "$plan" 350 --threads 1 --save "$tmp/1450" >"$tmp/both"
# Maintenance, care, ambulance, bus, safari and shift changes.
last=1450
for tick in 1590 2310 2890 3320 7301 18561; do
    "$exe" verify "$tmp/$last" | grep -F 'checkpoint round trip'
    "$exe" operations "$tmp/$last" >"$tmp/$last.work"
    "$exe" events "$tmp/$last" $((tick - last)) --threads 8 --save "$tmp/$tick" >>"$tmp/both"
    last=$tick
done
cmp "$tmp/full" "$tmp/both"
cmp "$tmp/end" "$tmp/18561"
"$exe" verify "$tmp/end"
"$exe" operations "$tmp/end" >"$tmp/work"
"$exe" finance "$tmp/end" >"$tmp/accounts"

# Delete a destination in transit. The shaken-up schedule must still be
# saveable before the drivers see the change on the following tick.
echo '[{"tick":2890,"action":{"demolish":32}}]' >"$tmp/stop"
"$exe" commands "$tmp/2890" "$tmp/stop" 0 --save "$tmp/change" >"$tmp/bus"
"$exe" verify "$tmp/change" | grep -F 'checkpoint round trip'
"$exe" events "$tmp/change" 500 --save "$tmp/stop-end" >>"$tmp/bus"
"$exe" verify "$tmp/stop-end" | grep -F 'checkpoint round trip'
"$exe" operations "$tmp/stop-end" >"$tmp/no-bus"

# Change the price after boarding, then break the track. Reimburse the
# original fare in full, including when loading just after the edit.
cat >"$tmp/cut" <<'JSON'
[
  {"tick":3320,"action":{"price":{"key":"tour_station","value":55}}},
  {"tick":3320,"action":{"edit":[{"tool":"remove_track","x":44,"z":50}]}}
]
JSON
"$exe" visitors "$tmp/3320" >"$tmp/onboard"
"$exe" commands "$tmp/3320" "$tmp/cut" 0 --save "$tmp/cut-mid" >"$tmp/tour"
"$exe" verify "$tmp/cut-mid" | grep -F 'checkpoint round trip'
"$exe" events "$tmp/cut-mid" 1 --save "$tmp/cut-end" >>"$tmp/tour"
"$exe" verify "$tmp/cut-end" | grep -F 'checkpoint round trip'
"$exe" visitors "$tmp/cut-end" >"$tmp/back"
"$exe" finance "$tmp/cut-end" >"$tmp/refunds"
python3 - "$tmp" <<'PY'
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
for key in ("changes", "commuters", "patrols", "swept", "tended", "surveys", "guards",
            "inspections", "repaired", "care", "treated", "resolved", "stops", "tours", "bus_staff"):
    assert int(totals[key]) > 0, key
assert int(totals["boardings"]) > int(totals["bus_staff"])
assert totals["blocked"] == "0"
assert int(totals["work_cost"]) == -int(next(rows("accounts", "LIFETIME"))["staff_work"]) == 175
orders = {e["value"]: e["detail"] for e in run if e["kind"] == "requested"}
assert set(orders.values()) == {"repair", "inspect", "care", "medical", "security"}
for order, task in orders.items():
    assert sum(e["kind"] == "work_done" and e["value"] == order and e["detail"] == task for e in run) == 1
assert {o["task"] for o in rows("1450.work", "ORDER")} == {"repair", "inspect"}
assert next(rows("1590.work", "ORDER"))["task"] == "care"
assert seats("2310.work", "medic") == 2
aboard = seats("2890.work", "bus")
assert aboard > 0 and seats("no-bus", "bus") == 0
assert sum(e["value"] for e in buses if e["kind"] == "alighted" and e["detail"] == "interrupted") == aboard
party = next(p for p in rows("onboard", "PARTY") if p["phase"] == "riding" and p["service"] == "tour")
returned = next(p for p in rows("back", "PARTY") if p["id"] == party["id"])
fare = 40 * int(party["size"])
assert seats("3320.work", "tour") == int(party["size"]) > 0
assert [e["value"] for e in tours if e["kind"] == "tour_refunded"] == [fare]
assert int(returned["purse"]) - int(party["purse"]) == fare
assert -int(next(rows("refunds", "LIFETIME"))["compensation"]) == fare
print(f'PASS operations shifts={totals["changes"]} tours={totals["tours"]} boardings={totals["boardings"]} jobs={len(orders)} refund={fare}')
PY
if [[ -n $viewer ]]; then
    "$viewer" --staff-test "$tmp/2310" --save "$tmp/staff"
    cmp "$tmp/2310" "$tmp/staff"
    "$viewer" --visitors-test "$tmp/3320" --save "$tmp/passengers"
    cmp "$tmp/3320" "$tmp/passengers"
fi
echo 'PASS staffed park and interrupted journeys'
