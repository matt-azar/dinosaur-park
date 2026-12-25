#!/usr/bin/env bash
# Compare the entire trip at a busy park, including a restart while parties
# are in queues, using facilities, riding, walking and leaving.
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
    echo "Usage: tests/visitors.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
plan=$here/../data/examples/attractions.json
"$exe" new 12345 128 --mode sandbox --save "$tmp/start" >/dev/null
"$exe" commands "$tmp/start" "$plan" 23105 --threads 1 --save "$tmp/end" >"$tmp/full"
"$exe" commands "$tmp/start" "$plan" 7405 --threads 1 --save "$tmp/mid" >"$tmp/both"
"$exe" verify "$tmp/mid" | grep -F 'checkpoint round trip'
"$exe" events "$tmp/mid" 15700 --threads 8 --save "$tmp/restart" >>"$tmp/both"
cmp "$tmp/full" "$tmp/both"
cmp "$tmp/end" "$tmp/restart"
"$exe" visitors "$tmp/mid" >"$tmp/busy"
"$exe" visitors "$tmp/end" >"$tmp/visits"
"$exe" finance "$tmp/end" >"$tmp/accounts"
# Closing prevents new admissions. Overnight bookings are honored.
echo '[{"tick":23105,"action":{"open":false}}]' >"$tmp/close.json"
"$exe" commands "$tmp/end" "$tmp/close.json" 48000 --threads 4 --save "$tmp/closed" >"$tmp/after"
"$exe" verify "$tmp/closed" | grep -F 'checkpoint round trip'
"$exe" visitors "$tmp/closed" >"$tmp/empty"
python3 - "$tmp" <<'PY'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
def read(file, tag):
    for line in (root / file).read_text().splitlines():
        name, *fields = line.split()
        if name == tag:
            yield dict(field.split("=", 1) for field in fields)

def count(file, tag, key):
    return int(next(read(file, tag))[key])

visits = next(read("visits", "TOTAL"))
accounts = next(read("accounts", "LIFETIME"))
for key in ("admissions", "departures", "views", "services", "purchases", "stays",
            "tours", "queued", "interrupted", "resumed"):
    assert int(visits[key]) > 0, key
# Guest litter starts above 30 visitors plus 80 per cleaner.
if int(visits["peak"]) <= 30:
    assert int(visits["littered"]) == 0
for key in ("tickets", "food", "souvenirs", "tours", "museum", "resort"):
    assert int(accounts[key]) > 0, key
spending = sum(int(accounts[k]) for k in ("food", "souvenirs", "tours", "museum", "resort"))
assert int(visits["spent"]) == spending == sum(int(v["income"]) for v in read("visits", "VENUE"))
assert int(visits["tickets"]) == int(accounts["tickets"])
parties = list(read("visits", "PARTY"))
guests = list(read("visits", "GUEST"))
active = int(visits["admissions"]) - int(visits["departures"])
assert len(guests) == active == sum(int(p["size"]) for p in parties)
assert len({g["slot"] for g in guests}) == active
assert all(0 <= float(g["rating"]) <= 1 for g in guests)
assert all(0 <= int(p["purse"]) <= int(p["budget"]) for p in parties)
# Boardings take place throughout the trip. A mid-ride save and a
# mid-service save exercise the same path through the paid reservation.
phases = {p["phase"] for p in read("busy", "PARTY")}
assert "walking" in phases and phases & {"serving", "riding"}
assert any(event["kind"] == "service" and event["detail"] == "tour"
           for event in map(json.loads, (root / "full").read_text().splitlines()))
assert count("empty", "VISITORS", "guests") == count("empty", "VISITORS", "rooms") == 0
assert count("empty", "TOTAL", "departures") == int(visits["admissions"])
assert count("empty", "TOTAL", "escorted") == 0
for file in ("full", "after"):
    for line in (root / file).read_text().splitlines():
        event = json.loads(line)
        assert event["kind"] not in {"rejected", "overflow", "hatch_failed"}, event
        assert file != "after" or event["kind"] != "admitted"
print(f'PASS visits admitted={visits["admissions"]} active={active} spending={spending} rooms released')
PY
if [[ -n $viewer ]]; then
    "$viewer" --visitors-test "$tmp/mid" --save "$tmp/panel"
    cmp "$tmp/mid" "$tmp/panel"
    "$viewer" --visitors-test "$tmp/closed" --save "$tmp/no_guests"
    cmp "$tmp/closed" "$tmp/no_guests"
fi
echo 'PASS visitor decisions and restart'
