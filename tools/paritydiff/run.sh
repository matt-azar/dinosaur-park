#!/usr/bin/env bash
# Shared runner for Dinosaur Park 0.3.1 vs Zig paritydiff checks.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
FIX=tests/fixtures/paritydiff
CACHE=.zig-cache/paritydiff
mkdir -p "$CACHE"

usage() {
  cat <<'EOF'
Usage:
  tools/paritydiff/run.sh --area AREA [--park-exe PATH]
  tools/paritydiff/run.sh --scenario FILE [--park-exe PATH]
  tools/paritydiff/run.sh --calibrate REF_DIR [--scenario FILE]
  tools/paritydiff/run.sh --report [--html FILE]
EOF
}

PARK_EXE=${PARK_EXE:-$ROOT/zig-out/bin/park}
AREA=""
SCENARIO=""
CALIBRATE=""
REPORT=0
HTML=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --area) AREA=$2; shift 2 ;;
    --scenario) SCENARIO=$2; shift 2 ;;
    --calibrate) CALIBRATE=$2; shift 2 ;;
    --park-exe) PARK_EXE=$2; shift 2 ;;
    --report) REPORT=1; shift ;;
    --html) HTML=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage >&2; exit 2 ;;
  esac
done

run_one_zig() {
  local scen=$1
  local info area sid park seeds stats
  read -r area sid park seeds stats < <(python3 -B -c "
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
d = json.loads(p.read_text())
seeds = ','.join(str(s) for s in d.get('seeds', [101]))
stats = ','.join(d.get('stats', ['mean','p10','p50','p90','total','final']))
print(p.parent.parent.name, d['id'], d['park'], seeds, stats)
" "$scen")
  local save="$FIX/parks/${park}.save"
  local ref_sum="$FIX/$area/godot-0.3.1/${sid}.tsv"
  local zig_sum="$CACHE/${area}-${sid}-zig.tsv"
  local args=()
  IFS=',' read -ra seed_arr <<< "$seeds"
  for s in "${seed_arr[@]}"; do
    local raw="$CACHE/${area}-${sid}-s${s}.tsv"
    "$PARK_EXE" trace "$save" "$scen" --seed "$s" --threads 1 > "$raw"
    args+=("${s}:${raw}")
  done
  python3 -B tools/paritydiff/compare.py summarize --stats "$stats" --out "$zig_sum" "${args[@]}"
  if [[ -f "$ref_sum" ]]; then
    python3 -B tools/paritydiff/compare.py compare --scenario "$area/$sid" --ref "$ref_sum" --zig "$zig_sum"
  else
    echo "no 0.3.1 fixture at $ref_sum (recorded Zig summary at $zig_sum)"
  fi
}

if [[ -n "$CALIBRATE" ]]; then
  targets=()
  if [[ -n "$SCENARIO" ]]; then
    targets+=("$SCENARIO")
  else
    mapfile -t targets < <(find "$FIX" -path '*/scenarios/*.json' | sort)
  fi
  jobs=${PARITYDIFF_JOBS:-$(nproc)}
  for scen in "${targets[@]}"; do
    read -r area sid stats < <(python3 -B -c "
import json, sys
from pathlib import Path
p = Path(sys.argv[1]); d = json.loads(p.read_text())
print(p.parent.parent.name, d['id'], ','.join(d.get('stats', ['mean','p10','p50','p90','total','final'])))
" "$scen")
    args=()
    pids=()
    for s in $(seq 101 116); do
      raw="$CACHE/aa-${area}-${sid}-s${s}.tsv"
      args+=("${s}:${raw}")
      if [[ -s "$raw" ]]; then
        echo "reusing cached $raw"
        continue
      fi
      python3 -B tools/paritydiff/godot.py "$CALIBRATE" --scenario "$scen" --seed "$s" --out "$raw" --timeout 600 &
      pids+=($!)
      if [[ ${#pids[@]} -ge $jobs ]]; then
        wait "${pids[0]}"
        pids=("${pids[@]:1}")
      fi
    done
    for pid in "${pids[@]}"; do
      wait "$pid"
    done
    full="$CACHE/aa-${area}-${sid}-full.tsv"
    python3 -B tools/paritydiff/compare.py summarize --stats "$stats" --out "$full" "${args[@]}"
    python3 -B tools/paritydiff/compare.py aa --scenario "$area/$sid" --summary "$full"
  done
  exit 0
fi

if [[ -n "$SCENARIO" ]]; then
  run_one_zig "$SCENARIO"
elif [[ -n "$AREA" ]]; then
  shopt -s nullglob
  files=("$FIX/$AREA/scenarios/"*.json)
  if [[ ${#files[@]} -eq 0 ]]; then
    echo "no scenarios for area $AREA" >&2; exit 1
  fi
  for scen in "${files[@]}"; do
    run_one_zig "$scen"
  done
fi

if [[ $REPORT -eq 1 ]]; then
  if [[ -n "$HTML" ]]; then
    python3 -B tools/paritydiff/report.py --html "$HTML"
  else
    python3 -B tools/paritydiff/report.py
  fi
elif [[ -z "$AREA" && -z "$SCENARIO" && -z "$CALIBRATE" ]]; then
  usage; exit 2
fi
