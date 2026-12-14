#!/usr/bin/env bash
# Linux download. Godot reads its pack beside the executable.
set -e
here="$(dirname "$(readlink -f "$0")")"
source "$here/pick_gpu.sh"
exec "$here/DinosaurPark.x86_64" "$@"
