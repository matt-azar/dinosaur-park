#!/bin/sh
# Builds the browser version: export/web/ (the page and its files) and
# export/dinosaur-park-web.zip (the same, ready to upload to itch.io).
# Needs Godot 4.7 with its web export templates (web_nothreads_release.zip).
# Usage: tools/web/build.sh [path to godot]
set -e
cd "$(dirname "$0")/../.."
GODOT="${1:-godot}"
rm -rf export/web export/dinosaur-park-web.zip
mkdir -p export/web
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release Web export/web/index.html
# Game flags in the address: index.html?args=--demo%20--speed=4
sed -i 's|const GODOT_CONFIG = {"args":\[\]|const __a = new URLSearchParams(location.search).get("args"); const GODOT_CONFIG = {"args": __a ? ["--"].concat(__a.split(" ")) : []|' export/web/index.html
grep -q '__a' export/web/index.html || echo "warning: could not add ?args= to index.html" >&2
(cd export/web && zip -q -r ../dinosaur-park-web.zip .)
ls -la export/web export/dinosaur-park-web.zip
echo "To try it here: python3 -m http.server 8123 --directory export/web, then open http://localhost:8123"
