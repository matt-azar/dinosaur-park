#!/usr/bin/env bash
# Select the hybrid laptop GPU and prefer the library shipped with this copy.
set -e
here="$(dirname "$(readlink -f "$0")")"
source "$here/pick_gpu.sh"
export LD_LIBRARY_PATH="$here${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$here/DinosaurPark.x86_64" "$@"
