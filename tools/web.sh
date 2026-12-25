#!/usr/bin/env sh
# Prepare the local browser edition and its static upload archive.
set -eu
turn="$(dirname "$(readlink -f "$0")")/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
exec python3 -B "$(dirname "$0")/standalone/web/package.py" "$@"
