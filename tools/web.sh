#!/usr/bin/env sh
# Prepare the local browser edition and its static upload archive.
set -eu
exec python3 -B "$(dirname "$0")/standalone/web/package.py" "$@"
