#!/usr/bin/env bash
# Checks that the title's shader warm-up (godot/scripts/shader_stage.gd)
# leaves nothing to compile in play, from empty shader caches:
#   1. Title Screen until the warm-up is done (--title_warm_quit).
#   2. Showcase at day: benchmark route in orbit view and walk mode.
#   3. Showcase at night (--evening), orbit view.
#   4. Showcase indoors (--room park_hq).
# Fails on any `[compile]` line (godot/scripts/compile_watch.gd) or script
# error. Uses its own Godot and Mesa cache folders, never the player's.
# Software rendering in the cloud takes about 10 minutes.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "$(readlink -f "$0")")/.."

quality=medium
skip_build=0
while [[ $# -gt 0 ]]; do
	case "$1" in
	--quality) quality="$2"; shift 2 ;;
	--skip-build) skip_build=1; shift ;;
	-h | --help)
		echo "Usage: tests/godot_shader_warm.sh [--quality low|medium|high|ultra] [--skip-build]"
		exit 0
		;;
	*) echo "Unknown option: $1" >&2; exit 2 ;;
	esac
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/data" "$work/mesa"
export XDG_DATA_HOME="$work/data"
export MESA_SHADER_CACHE_DIR="$work/mesa"

# The first run builds as ./play does (ReleaseFast host, park CLI, models,
# Showcase) unless --skip-build; the rest reuse it.
build=()
if [[ $skip_build -eq 1 ]]; then
	build=(--no-build)
fi

run() {
	local name="$1"
	shift
	local log="$work/$name.log"
	if ! timeout 1800 tools/godot.sh "${build[@]}" --xvfb --mute --size 640x360 --fixed-size --quality "$quality" "$@" >"$log" 2>&1; then
		echo "FAIL: $name exited with an error" >&2
		tail -20 "$log" >&2
		exit 1
	fi
	if grep -a "SCRIPT ERROR\|Parse Error" "$log" >&2; then
		echo "FAIL: $name: script errors" >&2
		exit 1
	fi
	if grep -a "^\[compile\]" "$log" >&2; then
		echo "FAIL: $name: shaders compiled in play" >&2
		exit 1
	fi
	grep -a "^\[warm\] title stage\|^\[loading\]" "$log" || true
	echo "ok: $name"
}

run title -- --title_warm_quit
build=(--no-build)
grep -aq "^\[warm\] title stage" "$work/title.log" || { echo "FAIL: the title warm-up did not finish" >&2; exit 1; }
# The route (orbit views and walk mode) at the preset in use; it sets day.
run day --showcase -- --benchmark_quick --benchmark current
# A plain benchmark keeps the fixed evening light.
run night --showcase --evening -- --benchmark 6 --warmup 2
run indoors --showcase --room park_hq -- --benchmark 6 --warmup 2
echo "SHADER_WARM PASS ($quality)"
