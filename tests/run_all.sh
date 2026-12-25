#!/usr/bin/env bash
# Headless regression suite. The independent viewer job handles graphics.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
cd "$(dirname "$0")/.."
run_suite() {
    tools/agents/status.sh --check-claims
    python3 -B -m unittest discover -s data -p 'test_*.py'
    tests/engine.sh
}
case "${1:-}" in
    '') run_suite ;;
    -q|--quiet)
        # Keep the log unless the suite passes, so a stopped run can still be read.
        log=$(mktemp "${TMPDIR:-/tmp}/dinopark-suite.XXXXXX")
        echo "Full log: $log" >&2
        bash tests/run_all.sh >"$log" 2>&1 || { cat "$log" >&2; exit 1; }
        tail -1 "$log"
        rm -f "$log" ;;
    *) echo "Usage: tests/run_all.sh [-q]" >&2; exit 2 ;;
esac
