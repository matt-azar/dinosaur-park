#!/usr/bin/env sh
# All source exports and packages are local. No uploader is invoked.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 -B "$here/../tools/standalone/release.py" "$@"
