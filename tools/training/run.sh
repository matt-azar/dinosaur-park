#!/usr/bin/env bash
# Runs the pack trainer with its own Python: run.sh train|watch NAME [OPTIONS].
# See README.md in this folder.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../turn.sh"
[[ ${1:-} != train ]] || [[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
case ${1:-} in train|watch) script=$1; shift ;; *) sed -n '2,3s/^# //p' "$0" >&2; exit 2 ;; esac
export PATH="$HOME/.local/bin:$PATH"
command -v uv >/dev/null || { echo "Install uv first: https://docs.astral.sh/uv/" >&2; exit 1; }
# The arenas already fill the processor.
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-4}"
exec uv run --quiet --no-project --python '>=3.11' --with numpy --with torch python "$here/$script.py" "$@"
