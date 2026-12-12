#!/bin/sh
# Builds the browser version: export/web/ (the page and its files) and
# export/dinosaur-park-web.zip (the same, ready to upload to itch.io).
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
native/build.sh web
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release Web export/web/index.html
# Game flags in the address: index.html?args=--demo%20--speed=4
sed -i 's|const GODOT_CONFIG = {"args":\[\]|const __a = new URLSearchParams(location.search).get("args"); const GODOT_CONFIG = {"args": __a ? ["--"].concat(__a.split(" ")) : []|' export/web/index.html
# The spoken clips go in a pack of their own (no file may be over 200 MB on itch.io);
# the page fetches it before the game starts and Speech.mount() loads it.
"$GODOT" --headless --path . --script tools/web/pack_speech.gd -- export/web/speech.pck
sed -i 's|^const engine = new Engine(GODOT_CONFIG);|const engine = new Engine(GODOT_CONFIG); const __start = engine.startGame.bind(engine); engine.startGame = (o) => engine.preloadFile("speech.pck", "speech.pck").then(() => __start(o), () => __start(o));|' export/web/index.html
grep -q '__start' export/web/index.html || echo "warning: could not add speech.pck to index.html" >&2
grep -q '__a' export/web/index.html || echo "warning: could not add ?args= to index.html" >&2
(cd export/web && zip -q -r ../dinosaur-park-web.zip .)
ls -la export/web export/dinosaur-park-web.zip
echo "To try it here: python3 -m http.server 8123 --directory export/web, then open http://localhost:8123"
