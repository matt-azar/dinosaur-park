#!/bin/sh
# Compile disposable Linux tracing tools outside the checkout.
set -eu
dest=${1:?Pass the output directory}
src=$(dirname "$0")
mkdir -p "$dest"
xml=$(pkg-config --variable=pkgdatadir wayland-protocols)/stable/presentation-time/presentation-time.xml
wayland-scanner client-header "$xml" "$dest/presentation-time.h"
wayland-scanner private-code "$xml" "$dest/presentation-time.c"
cc -std=gnu11 -O2 -Wall -Wextra -Wno-unused-parameter -fPIC -shared -I"$dest" \
    "$src/probe.c" "$dest/presentation-time.c" -o "$dest/probe.so" \
    $(pkg-config --cflags --libs wayland-client sdl3) -ldl
cc -std=gnu11 -O2 -Wall -Wextra -mavx2 "$src/pressure.c" -o "$dest/pressure"
