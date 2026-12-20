#!/usr/bin/env bash
# Generate the trial trees: leaf cards from the painted sources, then GLB + atlas pairs.
#   tools/trees/run.sh [OUT_DIR]          default $TREES_WORK/out
# Needs node, npm, uv and the preinstalled Playwright Chromium. See README.md.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
export TREES_WORK=${TREES_WORK:-/tmp/trees}
out=${1:-$TREES_WORK/out}
mkdir -p "$TREES_WORK/orig" "$out"
cp "$here"/*.html "$here"/trees.js "$TREES_WORK/"
if [ ! -d "$TREES_WORK/node_modules/@dgreenheck/ez-tree" ]; then
	(cd "$TREES_WORK" && npm init -y >/dev/null && npm install --silent @dgreenheck/ez-tree@1.1.0 three@0.187.0)
fi
# The color match compares against the installed atlases. Keep the originals.
for n in conifer_a broadleaf_a; do
	[ -f "$TREES_WORK/orig/$n.png" ] || git -C "$root" show "HEAD:assets/standalone/environment/$n.png" > "$TREES_WORK/orig/$n.png"
done
py() { uv run -q --with numpy --with pillow --with scipy python -I "$@"; }
py "$here/key.py" broad small needle fern
py "$here/grade.py" broad small needle fern
(cd "$root" && py "$here/match.py" broad small needle fern)
(cd "$TREES_WORK" && python3 -m http.server 8765 >/dev/null 2>&1 & echo $! > "$TREES_WORK/server.pid")
trap 'kill "$(cat "$TREES_WORK/server.pid")" 2>/dev/null || true' EXIT
sleep 1
node "$here/export.js" "http://localhost:8765/export.html?t=fig,podocarp,smallleaf" "$TREES_WORK/geo.json"
py "$here/glb.py" "$TREES_WORK/geo.json" "$out" fig=broadleaf_a podocarp=conifer_a
node "$here/shot.js" "http://localhost:8765/view.html?t=fig,podocarp,smallleaf" "$out/row.png"
node "$here/shot.js" "http://localhost:8765/view.html?t=fig,podocarp,smallleaf&view=close&i=0&fov=60" "$out/close.png"
echo "Wrote $out. To try in the game, copy the GLB and PNG pairs over assets/standalone/environment/ (do not commit)."
