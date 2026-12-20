#!/usr/bin/env bash
# Generate the trees: leaf cards from the painted sources, then the GLB, its mid and low
# levels and the atlas.
#   tools/trees/run.sh [OUT_DIR]          default $TREES_WORK/out
#   tools/trees/run.sh --install          write them over assets/standalone/environment/
# Needs node, npm, uv, meshoptimizer (tools/setup.sh --meshopt) and the preinstalled
# Playwright Chromium. See README.md. Rebake the far trees after installing:
#   uv run --with numpy --with pillow --with scipy python tools/landscape/forest.py
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
export TREES_WORK=${TREES_WORK:-/tmp/trees}
install=0
if [ "${1:-}" = --install ]; then install=1; shift; fi
out=${1:-$TREES_WORK/out}
[ -f "$HOME/.config/dinopark/env" ] && . "$HOME/.config/dinopark/env"
mkdir -p "$TREES_WORK/orig" "$out"
cp "$here"/*.html "$here"/trees.js "$TREES_WORK/"
if [ ! -d "$TREES_WORK/node_modules/@dgreenheck/ez-tree" ]; then
	(cd "$TREES_WORK" && npm init -y >/dev/null && npm install --silent @dgreenheck/ez-tree@1.1.0 three@0.187.0)
fi
# The color match compares against the fal atlases these trees replace (dev d2b7ff76).
for n in conifer_a conifer_b broadleaf_a; do
	[ -f "$TREES_WORK/orig/$n.png" ] || git -C "$root" show "d2b7ff76:assets/standalone/environment/$n.png" > "$TREES_WORK/orig/$n.png"
done
py() { uv run -q --with numpy --with pillow --with scipy python -I "$@"; }
py "$here/key.py" broad small needle fern
py "$here/grade.py" broad small needle fern
(cd "$root" && py "$here/match.py" broad small needle fern)
(cd "$TREES_WORK" && python3 -m http.server 8765 >/dev/null 2>&1 & echo $! > "$TREES_WORK/server.pid")
trap 'kill "$(cat "$TREES_WORK/server.pid")" 2>/dev/null || true' EXIT
sleep 1
node "$here/export.js" "http://localhost:8765/export.html?t=fig,podocarp,araucaria" "$TREES_WORK/geo.json"
py "$here/glb.py" "$TREES_WORK/geo.json" "$out" fig=broadleaf_a podocarp=conifer_a araucaria=conifer_b
node "$here/shot.js" "http://localhost:8765/view.html?t=fig,podocarp,araucaria" "$out/row.png"
node "$here/shot.js" "http://localhost:8765/view.html?t=fig,podocarp,araucaria&view=close&i=0&fov=60" "$out/close.png"
if [ $install = 1 ]; then
	for n in broadleaf_a conifer_a conifer_b; do cp "$out/$n.glb" "$out/${n}_mid.glb" "$out/${n}_low.glb" "$out/$n.png" "$root/assets/standalone/environment/"; done
	echo "Installed. Now rebake the far trees with tools/landscape/forest.py."
else
	echo "Wrote $out. tools/trees/run.sh --install puts them in the game."
fi
