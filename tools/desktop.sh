#!/usr/bin/env sh
# Build or check a standalone archive without running a game engine or uploader.
set -eu
turn="$(dirname "$(readlink -f "$0")")/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
exec python3 -B "$(dirname "$0")/desktop/package.py" "$@"
