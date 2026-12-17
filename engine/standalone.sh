#!/usr/bin/env sh
# All source exports and packages are local. No uploader is invoked.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ "${1:-}" = version ]; then
    shift
    exec python3 -B "$here/../tools/standalone/build_version.py" "$@"
fi
exec python3 -B "$here/../tools/standalone/release.py" "$@"
