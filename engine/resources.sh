#!/usr/bin/env bash
# Pack the standalone game's resources, including attribution, from this tree.
set -eu
if [[ $# != 1 ]]; then
    echo "Usage: $0 NEW_FILE | --check" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
dest=$1
exe=${PARK_EXE:-$here/run.sh}
[[ $exe == /* ]] || exe="$PWD/$exe"
[[ $dest == /* ]] || dest="$PWD/$dest"
cd "$root"
files=(
    engine/data/game.json
    assets/licenses/credits.txt assets/models/{CREDITS.md,*.glb,*.hits,*.png}
    assets/fonts/*/{*.ttf,OFL.txt} assets/sounds/*.ogg
)
if [[ $1 != --check ]]; then
    exec "$exe" pack "$dest" "$root" "${files[@]}"
fi

# Compare all project files independently of the pack code. This mode alone
# needs Python. Exercise the CLI with a new destination and a different order.
python3 -B engine/data/export.py --check
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
"$exe" pack "$work/one" "$root" "${files[@]}"
"$exe" pack "$work/two" "$root" "${files[@]:1}" "${files[0]}"
cmp "$work/one" "$work/two"
"$exe" catalog "$work/one" >"$work/packed"
"$exe" catalog default >"$work/default"
"$exe" catalog engine/data/game.json >"$work/source"
cmp "$work/packed" "$work/default"
cmp "$work/packed" "$work/source"
"$exe" assets "$work/one" > "$work/list"
python3 - "$work/list" "${files[@]}" <<'PY'
from hashlib import sha256
from pathlib import Path
import sys

lines = Path(sys.argv[1]).read_text().splitlines()
for name, line in zip(sorted(sys.argv[2:]), lines, strict=True):
    entry = dict(field.split("=", 1) for field in line.split()[1:])
    data = Path(name).read_bytes()
    if (entry["name"], int(entry["bytes"]), entry["sha256"]) != (name, len(data), sha256(data).hexdigest()):
        raise SystemExit(f"Pack mismatch for {name}")
print(f"PASS verified {len(lines)} source files")
PY
