#!/usr/bin/env sh
# Build or check a standalone archive without running a game engine or uploader.
set -eu
exec python3 -B "$(dirname "$0")/desktop/package.py" "$@"
