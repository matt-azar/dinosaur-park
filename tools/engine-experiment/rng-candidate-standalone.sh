#!/usr/bin/env bash
# Called by rng-candidate.sh inside its disposable build directory.
set -euo pipefail
for name in control candidate; do
    bin="$name/$pkg/zig-out/bin"
    "$bin/park" new 12345 128 --save "$name/island" >/dev/null
    plan="$name/engine/examples/research.json"
    if [[ -f "$name/data/examples/research.json" ]]; then plan="$name/data/examples/research.json"; fi
    "$bin/park" commands "$name/island" "$plan" 21951 --threads 4 --save "$name/released" >"$name.jsonl"
    "$bin/park" verify "$name/released" | grep -F 'dinosaurs=1'
    "$bin/park-view" --check control/released --models none --threads 4 --save "$name/rendered"
done
cmp control.jsonl candidate.jsonl
cmp control/released candidate/released
control/$pkg/zig-out/bin/park run control/released 15 --threads 1 --save reference
cmp reference control/rendered
cmp reference candidate/rendered
sha256sum reference control.jsonl control/released
echo 'PASS standalone simulator and viewer'
