#!/usr/bin/env bash
# Exercise the packaged sound paths without opening the user's speakers.
set -euo pipefail
cd "$(dirname "$0")/../../.."
sdk=$(src/viewer/setup.sh)
export PARK_AUDIO="$PWD/assets" SDL_AUDIO_DRIVER=dummy
zig test --test-filter 'sound:' -lc -L "$sdk/lib" -rpath "$sdk/lib" -lSDL3 \
    --dep park --dep content --dep sdl -Mroot=src/unit.zig \
    -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig -Msdl="$sdk/sdl.zig"
