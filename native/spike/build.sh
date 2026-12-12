#!/bin/sh
# Builds the spike's C++ kernel for Linux and the web, then runs
# the comparison on the desktop and, with `web`, in headless Chromium.
# The Zig half moved to native/src (the game's real library, native/build.sh,
# docs/native.md) on 2026-12-12; the spike project now checks only the C++.
# Needs: godot 4.7, uv, a godot-cpp checkout (GODOT_CPP), and for the web an
# activated emsdk (emcc on PATH; the engine's own build used 4.0.20) and
# Godot's web_dlink_nothreads_release.zip export template.
# Usage: native/spike/build.sh [web]
set -e
cd "$(dirname "$0")"
: "${GODOT_CPP:?set GODOT_CPP to a godot-cpp checkout}"
export GODOT_CPP
mkdir -p project/bin

(cd cpp && uv run -q --with scons scons -j4 platform=linux target=template_release api_version=4.7)
godot --headless --path project --import >/dev/null 2>&1 || true
godot --headless --path project 2>&1 | grep SPIKE

if [ "$1" = web ]; then
	(cd cpp && uv run -q --with scons scons -j4 platform=web target=template_release threads=no api_version=4.7)
	rm -rf /tmp/kernel-spike-web && mkdir -p /tmp/kernel-spike-web
	godot --headless --path project --export-release Web /tmp/kernel-spike-web/index.html >/dev/null 2>&1
	node web.js /tmp/kernel-spike-web "SPIKE (PASS|FAIL)" 90 | grep -E "SPIKE|Build configuration|TIMEOUT"
fi
