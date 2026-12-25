#!/usr/bin/env bash
# End-to-end M2 gate verification for the Dinosaur Park 0.5.0 Godot host:
#   G2a:       Input diff parity (zig build test-inputdiff vs Godot host)
#   G2b:       SDL vs Godot deterministic session checkpoint hashes
#   Flow check: Interactive title, new park, play, save, Continue, quit
#   M3 check:  kind_report, far trees, lights, chunked terrain, rooms, office CRT
#
# Never exports or overrides XDG_CONFIG_HOME outside game/Godot subprocesses.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "$(readlink -f "$0")")/.."
root="$PWD"

usage() {
	cat <<'HELP'
Usage: tests/godot_host.sh [OPTIONS]

Runs the Dinosaur Park 0.5.0 M2 Godot host verification gates.

Options:
  --skip-build  Reuse existing ParkHost library, CLI, Showcase save, and models.dp
  --g2a-only    Run only G2a (inputdiff parity)
  --g2b-only    Run only G2b (SDL vs Godot session checkpoint hashes)
  --flow-only   Run only the interactive flow check
  --m3-only     Run only the M3 check (kind_report, far trees, lights, rooms)
  --m4-only     Run only the M4 quick 6-shot benchmark smoke check
  -h, --help    Show this help
HELP
}

skip_build=0
g2a_only=0
g2b_only=0
flow_only=0
m3_only=0
m4_only=0

while [[ $# -gt 0 ]]; do
	case "$1" in
		--skip-build) skip_build=1; shift ;;
		--g2a-only) g2a_only=1; shift ;;
		--g2b-only) g2b_only=1; shift ;;
		--flow-only) flow_only=1; shift ;;
		--m3-only) m3_only=1; shift ;;
		--m4-only) m4_only=1; shift ;;
		-h|--help) usage; exit 0 ;;
		*) echo "tests/godot_host.sh: unknown option: $1" >&2; exit 2 ;;
	esac
done

run_g2a=1
run_g2b=1
run_flow=1
run_m3=1
run_m4=0
if [[ $g2a_only -eq 1 || $g2b_only -eq 1 || $flow_only -eq 1 || $m3_only -eq 1 || $m4_only -eq 1 ]]; then
	run_g2a=$g2a_only
	run_g2b=$g2b_only
	run_flow=$flow_only
	run_m3=$m3_only
	run_m4=$m4_only
fi

CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
W="${DINOPARK_TRIAL_DIR:-$CACHE_HOME/dinopark/trial}"
ENGINE_DIR="${PARK_BUILD_DIR:-$CACHE_HOME/dinopark/engine}"
SAVE="$W/showcase.save"
MODELS="$W/models.dp"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-godot-host.XXXXXX")"
trap 'rm -rf -- "$WORK"' EXIT
mkdir -p "$WORK/tmp" "$WORK/home" "$WORK/config" "$WORK/data" \
	"$WORK/sdl-check-profile" "$WORK/sdl-window-profile" \
	"$WORK/godot-profile" "$WORK/flow-profile" "$WORK/m3-profile"

if ! command -v godot >/dev/null 2>&1; then
	echo "tests/godot_host.sh: godot not found on PATH" >&2
	exit 1
fi
if ! command -v zig >/dev/null 2>&1; then
	echo "tests/godot_host.sh: zig not found on PATH" >&2
	exit 1
fi

assert_no_godot_errors() {
	local log_file=$1 label=$2
	if grep -nE '(^|[[:space:]])(ERROR:|SCRIPT ERROR:)|leaked at exit' "$log_file" >&2; then
		echo "$label FAIL: Godot reported errors or leaks above" >&2
		exit 1
	fi
}

mkdir -p "$W"
if [[ $skip_build -eq 0 ]]; then
	echo "==> Building Godot host library (zig build godot)"
	zig build godot

	if [[ $run_g2b -eq 1 || $run_flow -eq 1 || $run_m3 -eq 1 || $run_m4 -eq 1 ]]; then
		need_cli=0
		if [[ ! -x "$W/bin/park" ]]; then
			need_cli=1
		elif [[ -n "$(find "$root/build.zig" "$root/build.zig.zon" "$root/src" "$root/data" -type f -newer "$W/bin/park" -print -quit)" ]]; then
			need_cli=1
		fi
		if [[ $need_cli -eq 1 ]]; then
			echo "==> Installing ReleaseSafe park CLI into $W"
			zig build install -Doptimize=ReleaseSafe --prefix "$W"
		fi
		if [[ ! -s "$SAVE" || "$W/bin/park" -nt "$SAVE" ]]; then
			echo "==> Generating Showcase save at $SAVE"
			rm -f "$SAVE"
			"$W/bin/park" showcase --save "$SAVE"
		fi
		if [[ ! -s "$MODELS" ]]; then
			echo "==> Packing model pack at $MODELS"
			PARK_EXE="$W/bin/park" "$root/tools/models.sh" "$MODELS"
		fi
	fi
elif [[ $run_g2b -eq 1 || $run_flow -eq 1 || $run_m3 -eq 1 || $run_m4 -eq 1 ]]; then
	if [[ ! -s "$SAVE" ]]; then
		echo "tests/godot_host.sh: missing $SAVE (omit --skip-build)" >&2
		exit 1
	fi
	if [[ ! -s "$MODELS" ]]; then
		echo "tests/godot_host.sh: missing $MODELS (omit --skip-build)" >&2
		exit 1
	fi
fi

# Common isolated env for subprocesses (never exported globally).
godot_env=(
	"HOME=$WORK/home"
	"XDG_CONFIG_HOME=$WORK/config"
	"XDG_DATA_HOME=$WORK/data"
	"XDG_CACHE_HOME=$CACHE_HOME"
	"DINOPARK_TRIAL_DIR=$W"
	"TMPDIR=$WORK/tmp"
)

prime_unset=(
	-u __NV_PRIME_RENDER_OFFLOAD
	-u __NV_PRIME_RENDER_OFFLOAD_PROVIDER
	-u __GLX_VENDOR_LIBRARY_NAME
	-u __VK_LAYER_NV_optimus
	-u LIBGL_ALWAYS_SOFTWARE
)

if [[ $run_g2a -eq 1 ]]; then
	echo "==> G2a: input diff parity (Zig vs Godot host)"
	# The engine's side comes in eight parts (src/integration/input_diff_test.zig),
	# each with every eighth state, so both tables are compared sorted.
	rm -f .zig-cache/inputdiff/zig*.tsv
	tests/unit.py "input diff"
	for n in 1 2 3 4 5 6 7 8; do
		if [[ ! -s .zig-cache/inputdiff/zig-$n.tsv ]]; then
			echo "G2A FAIL: missing .zig-cache/inputdiff/zig-$n.tsv" >&2
			exit 1
		fi
	done
	LC_ALL=C sort .zig-cache/inputdiff/zig-[1-8].tsv >"$WORK/zig-inputdiff.tsv"
	# Staging the reserve, camp and mission states builds a second simulation
	# on the main thread, which overflows the default 8 MB stack (item-150).
	(ulimit -s 262144 && env "${godot_env[@]}" \
		"$root/tools/godot.sh" --headless --no-build --mute \
		--inputdiff "$WORK/godot-inputdiff.tsv") 2>&1 | tee "$WORK/g2a.log"
	if [[ ! -s "$WORK/godot-inputdiff.tsv" ]]; then
		echo "G2A FAIL: missing $WORK/godot-inputdiff.tsv" >&2
		exit 1
	fi
	zig_lines=$(wc -l < "$WORK/zig-inputdiff.tsv")
	godot_lines=$(wc -l < "$WORK/godot-inputdiff.tsv")
	if [[ $zig_lines -lt 3000 ]]; then
		echo "G2A FAIL: expected >= 3000 lines from the engine, got $zig_lines" >&2
		exit 1
	fi
	if [[ $godot_lines -lt 3000 ]]; then
		echo "G2A FAIL: expected >= 3000 lines in godot-inputdiff.tsv, got $godot_lines" >&2
		exit 1
	fi
	if ! diff -u "$WORK/zig-inputdiff.tsv" <(LC_ALL=C sort "$WORK/godot-inputdiff.tsv") > "$WORK/g2a.diff"; then
		echo "G2A FAIL: inputdiff mismatch between Zig and Godot host:" >&2
		cat "$WORK/g2a.diff" >&2
		exit 1
	fi
	echo "G2A PASS ($godot_lines cases, exact match)"
fi

if [[ $run_g2b -eq 1 ]]; then
	echo "==> G2b: SDL vs Godot deterministic session checkpoint hashes"
	if [[ ! -x "$root/view" ]]; then
		echo "G2B FAIL: missing executable $root/view" >&2
		exit 1
	fi
	if ! command -v xvfb-run >/dev/null 2>&1; then
		echo "G2B FAIL: xvfb-run not found on PATH" >&2
		exit 1
	fi

	env "${prime_unset[@]}" \
		"HOME=$WORK/home" "XDG_CONFIG_HOME=$WORK/config" "XDG_DATA_HOME=$WORK/data" \
		"XDG_CACHE_HOME=$CACHE_HOME" "PARK_BUILD_DIR=$ENGINE_DIR" \
		"PARK_PROFILE=$WORK/sdl-check-profile" "TMPDIR=$WORK/tmp" "DINOPARK_GPU=integrated" \
		"$root/view" --check "$SAVE" --models "$MODELS" --mute --save "$WORK/sdl-check.save"

	env "${prime_unset[@]}" \
		"HOME=$WORK/home" "XDG_CONFIG_HOME=$WORK/config" "XDG_DATA_HOME=$WORK/data" \
		"XDG_CACHE_HOME=$CACHE_HOME" "PARK_BUILD_DIR=$ENGINE_DIR" \
		"PARK_PROFILE=$WORK/sdl-window-profile" "TMPDIR=$WORK/tmp" "DINOPARK_GPU=integrated" \
		xvfb-run -a -s "-screen 0 1280x720x24" \
		"$root/view" --window-test "$SAVE" --models "$MODELS" --mute --save "$WORK/sdl-window.save"

	if [[ ! -s "$WORK/sdl-check.save" ]]; then
		echo "G2B FAIL: missing $WORK/sdl-check.save" >&2
		exit 1
	fi
	if [[ ! -s "$WORK/sdl-window.save" ]]; then
		echo "G2B FAIL: missing $WORK/sdl-window.save" >&2
		exit 1
	fi

	mkdir -p "$WORK/godot-check-profile" "$WORK/godot-window-profile"

	env "${godot_env[@]}" \
		"$root/tools/godot.sh" --xvfb --no-build --mute \
		--save "$SAVE" --models "$MODELS" \
		--profile "$WORK/godot-check-profile" --session-check "$WORK" -- --session_check_mode check 2>&1 | tee "$WORK/g2b-check.log"

	if ! grep -q "G2B PASS" "$WORK/g2b-check.log"; then
		echo "G2B FAIL: 'G2B PASS' not found in G2b check log" >&2
		exit 1
	fi
	assert_no_godot_errors "$WORK/g2b-check.log" "G2B check"

	env "${godot_env[@]}" \
		"$root/tools/godot.sh" --xvfb --no-build --mute \
		--save "$SAVE" --models "$MODELS" \
		--profile "$WORK/godot-window-profile" --session-check "$WORK" -- --session_check_mode window 2>&1 | tee "$WORK/g2b-window.log"

	if ! grep -q "G2B PASS" "$WORK/g2b-window.log"; then
		echo "G2B FAIL: 'G2B PASS' not found in G2b window log" >&2
		exit 1
	fi
	assert_no_godot_errors "$WORK/g2b-window.log" "G2B window"
	echo "G2B PASS (SDL and Godot checkpoint digests match)"
fi

if [[ $run_flow -eq 1 ]]; then
	echo "==> Flow check: interactive title/new park/play/save/Continue/quit"
	if ! command -v xvfb-run >/dev/null 2>&1; then
		echo "FLOW_CHECK FAIL: xvfb-run not found on PATH" >&2
		exit 1
	fi
	env "${godot_env[@]}" \
		"$root/tools/godot.sh" --xvfb --no-build --mute \
		--profile "$WORK/flow-profile" --flow-check 2>&1 | tee "$WORK/flow.log"

	if ! grep -q "FLOW_CHECK PASS" "$WORK/flow.log"; then
		echo "FLOW_CHECK FAIL: 'FLOW_CHECK PASS' not found in flow log" >&2
		exit 1
	fi
	assert_no_godot_errors "$WORK/flow.log" "FLOW_CHECK"
	echo "FLOW_CHECK PASS (no errors or leaks)"
fi

if [[ $run_m3 -eq 1 ]]; then
	echo "==> M3 check: kind_report, far trees, lights, chunked terrain, rooms, office CRT"
	if ! command -v xvfb-run >/dev/null 2>&1; then
		echo "M3_CHECK FAIL: xvfb-run not found on PATH" >&2
		exit 1
	fi
	env "${godot_env[@]}" \
		"$root/tools/godot.sh" --xvfb --no-build --mute \
		--save "$SAVE" --models "$MODELS" \
		--profile "$WORK/m3-profile" --m3-check 2>&1 | tee "$WORK/m3.log"

	if ! grep -q "M3_CHECK PASS" "$WORK/m3.log"; then
		echo "M3_CHECK FAIL: 'M3_CHECK PASS' not found in M3 log" >&2
		exit 1
	fi
	assert_no_godot_errors "$WORK/m3.log" "M3_CHECK"
	echo "M3_CHECK PASS (no errors or leaks)"
fi

if [[ $run_m4 -eq 1 ]]; then
	echo "==> M4 check: 6-shot benchmark route (quick)"
	if ! command -v xvfb-run >/dev/null 2>&1; then
		echo "M4_BENCH FAIL: xvfb-run not found on PATH" >&2
		exit 1
	fi
	env "${godot_env[@]}" \
		"$root/tools/godot.sh" --xvfb --no-build --mute \
		--save "$SAVE" --models "$MODELS" \
		--profile "$WORK/m3-profile" --benchmark-quick -- --nohud 2>&1 | tee "$WORK/m4.log"

	if ! grep -q "M4_BENCH_PASS" "$WORK/m4.log"; then
		echo "M4_BENCH FAIL: 'M4_BENCH_PASS' not found in M4 log" >&2
		exit 1
	fi
	assert_no_godot_errors "$WORK/m4.log" "M4_BENCH"
	echo "M4_BENCH PASS (no errors or leaks)"
fi
