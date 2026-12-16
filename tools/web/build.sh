#!/bin/sh
# Builds the browser version: export/web/ (the page and its files) and
# export/dinosaur-park-web.zip (the same, ready to upload to itch.io).
# The browser version has no voices (Matt, 2026-12-13): the preset leaves the
# clips out (assets/speech/*/*) and keeps their index, whose words are shown.
# Its showcase is assets/parks/showcase.json, the desktop's (a Medium park, SaveSystem.showcase_file).
# Needs Godot 4.7 with its web export template for extensions
# (web_dlink_nothreads_release.zip: the preset has Extensions Support on, so the
# native library, bin/libdinopark.web.wasm32.wasm, is loaded as a side module;
# docs/native.md). Zig builds that library here first (native/build.sh web).
# Usage: tools/web/build.sh [path to godot]
set -e
cd "$(dirname "$0")/../.."
GODOT="${1:-godot}"
rm -rf export/web export/dinosaur-park-web.zip
mkdir -p export/web
touch export/.gdignore   # Godot must not import what is exported
native/build.sh web
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --script tools/licenses.gd -- export/web/LICENSES.txt
"$GODOT" --headless --path . --export-release Web export/web/index.html
# Game flags in the address: index.html?args=--demo%20--speed=4
sed -i 's|const GODOT_CONFIG = {"args":\[\]|const __a = new URLSearchParams(location.search).get("args"); const GODOT_CONFIG = {"args": __a ? ["--"].concat(__a.split(" ")) : []|' export/web/index.html
grep -q '__a' export/web/index.html || echo "warning: could not add ?args= to index.html" >&2
# itch.io: no file over 200 MB, 500 MB in all, at most 1,000 files.
big=$(find export/web -type f -size +190M)
[ -z "$big" ] || echo "warning: near itch.io's 200 MB a file: $big" >&2
(cd export/web && zip -q -r ../dinosaur-park-web.zip .)
ls -la export/web export/dinosaur-park-web.zip
echo "To try it here: python3 -m http.server 8123 --directory export/web, then open http://localhost:8123"
