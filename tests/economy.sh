#!/usr/bin/env bash
# A park manager, a temporary hatchery and a loan across a day boundary.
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
    echo "Usage: tests/economy.sh [--viewer]" >&2
    exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# The orders build at the landing: level it, as a player's island never is.
"$exe" new 12345 128 --mode sandbox --landing level --save "$tmp/empty" >/dev/null
cat >"$tmp/orders" <<'JSON'
[
  {"tick":0,"action":{"build":{"type":"park_hq","x":63,"z":6}}},
  {"tick":0,"action":{"price":{"key":"entrance","value":325}}},
  {"tick":0,"action":{"price":{"key":"child","value":0.25}}},
  {"tick":0,"action":{"price":{"key":"souvenir_shop/plush","value":45}}},
  {"tick":0,"action":{"borrow":10000}},
  {"tick":45,"action":{"build":{"type":"hatchery","x":63,"z":15}}},
  {"tick":100,"action":{"borrow":250000}},
  {"tick":101,"action":{"repay":1000}},
  {"tick":600,"action":{"demolish":2}},
  {"tick":7200,"action":{"repay":9000}},
  {"tick":7201,"action":{"repay":1}}
]
JSON
"$exe" commands "$tmp/empty" "$tmp/orders" 7201 --save "$tmp/full" >"$tmp/events"
"$exe" commands "$tmp/empty" "$tmp/orders" 7199 --threads 4 --save "$tmp/mid" >"$tmp/split"
"$exe" verify "$tmp/mid" >/dev/null
"$exe" finance "$tmp/mid" >"$tmp/report"
grep -F 'day=1 cash=254000 debt=9000' "$tmp/report"
"$exe" events "$tmp/mid" 2 --threads 2 --save "$tmp/later" >>"$tmp/split"
cmp "$tmp/events" "$tmp/split"
cmp "$tmp/later" "$tmp/full"
grep -F '"kind":"rejected"' "$tmp/events" | grep -F 'CreditLimit'
grep -F '"kind":"rejected"' "$tmp/events" | grep -F 'InvalidRepayment'
grep -F '"kind":"statement"' "$tmp/events" | grep -F '"value":-810'
"$exe" verify "$tmp/later" >/dev/null
"$exe" finance "$tmp/later" >"$tmp/report"
grep -F 'day=2 cash=244100 debt=0 available=250000 fee=325 last_profit=-810' "$tmp/report"
grep -F 'DAY day=1 cash=253100 debt=9000' "$tmp/report" | grep -F 'interest=-90'
"$exe" prices "$tmp/later" >"$tmp/prices"
grep -F 'fee=325 child=81 senior=244' "$tmp/prices"
grep -F 'key=souvenir_shop/plush value=45 usual=50 fair=' "$tmp/prices"
if [[ -n $viewer ]]; then
    cat >"$tmp/panel" <<'JSON'
[
  {"tick":0,"action":{"price":{"key":"entrance","value":305}}},
  {"tick":0,"action":{"price":{"key":"child","value":0.75}}},
  {"tick":0,"action":{"borrow":10000}},
  {"tick":0,"action":{"repay":10000}}
]
JSON
    "$viewer" --finance-test "$tmp/empty" --save "$tmp/drawn"
    "$exe" commands "$tmp/empty" "$tmp/panel" 0 --save "$tmp/headless" >/dev/null
    cmp "$tmp/headless" "$tmp/drawn"
fi
echo 'PASS prices, debt, day close, operating costs, cash balance and replay'
