#!/usr/bin/env bash
# Headless regression suite. The independent viewer job handles graphics.
set -euo pipefail
cd "$(dirname "$0")/../.."
run_suite() {
    tools/agents/status.sh --check-claims
    python3 -B -m unittest discover -s engine/data -p 'test_*.py'
    tools/test/engine.sh
}
case "${1:-}" in
    '') run_suite ;;
    -q|--quiet)
        log=$(mktemp)
        trap 'rm -f "$log"' EXIT
        bash tools/test/run_all.sh >"$log" 2>&1 || { cat "$log" >&2; exit 1; }
        tail -1 "$log" ;;
    *) echo "Usage: tools/test/run_all.sh [-q]" >&2; exit 2 ;;
esac
