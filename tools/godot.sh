#!/usr/bin/env bash
# Build and launch the Dinosaur Park 0.5.0 Godot frontend trial (godot/).
# See docs/handoffs/godot-trial.md.
#
# Examples:
#   tools/godot.sh --quality high --noon
#   tools/godot.sh --quality ultra --morning --benchmark 8 --warmup 2
#   tools/godot.sh --quality low --benchmark 8 --warmup 2
#   tools/godot.sh --xvfb --shots DIR --views VIEWS.json
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
root="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="${DINOPARK_TRIAL_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/trial}"

usage() {
	cat <<'HELP'
Usage: tools/godot.sh [OPTIONS] [-- HOST_ARGS...]

Builds the Zig GDExtension host library (zig build godot), prepares the
ReleaseSafe CLI, Showcase save, model pack, and Godot import cache under
DINOPARK_TRIAL_DIR (default: ~/.cache/dinopark/trial), then launches godot/.

Options:
  --quality low|medium|high|ultra|0..3  Graphics preset
  --morning                             Fix light at 7:17 AM (0.08)
  --noon                                Fix light at 10:48 AM (0.30)
  --evening                             Fix light at 8:43 PM (0.92)
  --light-time T                        Fix light at day fraction T (0..1)
  --size WxH                            Window resolution (default: 1280x720)
  --save FILE                           Park save to open (default: trial showcase)
  --models FILE                         Model pack to load (default: trial models.dp)
  --profile DIR                         Profile directory (default: trial profile)
  --xvfb                                Run under Xvfb with software OpenGL
  --rebuild                             Rebuild CLI, showcase, models.dp, and import
  -h, --help                            Show this help

Additional flags (such as --benchmark SECONDS, --warmup SECONDS, --camera X,Y,Z,D,YAW,PITCH,
--fov DEG, --shots DIR, --views FILE, --threads N, --verbose) are passed to host.gd.
HELP
}

width=1280
height=720
xvfb=0
rebuild=0
fixed_size=0
save=""
models=""
profile=""
host_args=()
after_dash=0

map_quality() {
	case "${1,,}" in
		low|0) echo 0 ;;
		medium|1) echo 1 ;;
		high|2) echo 2 ;;
		ultra|3) echo 3 ;;
		*) echo "tools/godot.sh: unknown quality preset: $1" >&2; exit 2 ;;
	esac
}

while [ $# -gt 0 ]; do
	if [ $after_dash -eq 1 ]; then
		host_args+=("$1")
		shift
		continue
	fi
	case "$1" in
		--) after_dash=1; shift ;;
		-h|--help) usage; exit 0 ;;
		--xvfb) xvfb=1; shift ;;
		--fixed-size|--fixed_size) fixed_size=1; shift ;;
		--benchmark|--shots) fixed_size=1; host_args+=("$1" "$2"); shift 2 ;;
		--rebuild) rebuild=1; shift ;;
		--morning) host_args+=(--light_time 0.08); shift ;;
		--noon) host_args+=(--light_time 0.30); shift ;;
		--evening) host_args+=(--light_time 0.92); shift ;;
		--light-time|--light_time)
			host_args+=(--light_time "$2"); shift 2 ;;
		--quality)
			host_args+=(--quality "$(map_quality "$2")"); shift 2 ;;
		--size)
			if [[ "$2" =~ ^([0-9]+)x([0-9]+)$ ]]; then
				width="${BASH_REMATCH[1]}"
				height="${BASH_REMATCH[2]}"
			else
				echo "tools/godot.sh: expected WxH for --size, got: $2" >&2
				exit 2
			fi
			shift 2 ;;
		--save) save="$2"; shift 2 ;;
		--models) models="$2"; shift 2 ;;
		--profile) profile="$2"; shift 2 ;;
		*) host_args+=("$1"); shift ;;
	esac
done

mkdir -p "$W"
[ -n "$save" ] || save="$W/showcase.save"
[ -n "$models" ] || models="$W/models.dp"
[ -n "$profile" ] || profile="$W/profile"
mkdir -p "$profile"

if [ $xvfb -eq 1 ]; then
	export DINOPARK_GPU=integrated
	# shellcheck source=tools/desktop/pick_gpu.sh
	source "$root/tools/desktop/pick_gpu.sh"
else
	# shellcheck source=tools/desktop/pick_gpu.sh
	source "$root/tools/desktop/pick_gpu.sh"
fi

if ! command -v godot >/dev/null 2>&1; then
	echo "tools/godot.sh: godot not found on PATH" >&2
	exit 1
fi
if ! command -v zig >/dev/null 2>&1; then
	echo "tools/godot.sh: zig not found on PATH" >&2
	exit 1
fi

echo "tools/godot.sh: building Godot host library..." >&2
(cd "$root" && zig build godot)

need_cli=0
if [ $rebuild -eq 1 ] || [ ! -x "$W/bin/park" ]; then
	need_cli=1
elif [ -n "$(find "$root/build.zig" "$root/build.zig.zon" "$root/src" "$root/data" -type f -newer "$W/bin/park" -print -quit)" ]; then
	need_cli=1
fi
if [ $need_cli -eq 1 ]; then
	echo "tools/godot.sh: installing ReleaseSafe park CLI into $W..." >&2
	(cd "$root" && zig build install -Doptimize=ReleaseSafe --prefix "$W")
fi

if [ "$save" = "$W/showcase.save" ]; then
	if [ $rebuild -eq 1 ] || [ ! -s "$save" ] || [ "$W/bin/park" -nt "$save" ]; then
		echo "tools/godot.sh: generating Showcase save..." >&2
		rm -f "$save" && (cd "$root" && "$W/bin/park" showcase --save "$save")
	fi
fi

if [ "$models" = "$W/models.dp" ]; then
	if [ $rebuild -eq 1 ] || [ ! -s "$models" ]; then
		echo "tools/godot.sh: packing models.dp..." >&2
		(cd "$root" && PARK_EXE="$W/bin/park" "$root/tools/models.sh" "$models")
	fi
fi

stamp="$root/godot/.godot/play_imported"
if [ $rebuild -eq 1 ] || [ ! -f "$stamp" ] || [ -n "$(find "$root/godot" \( -path "$root/godot/.godot" -o -path "$root/godot/bin" \) -prune -o -type f -newer "$stamp" -print -quit)" ]; then
	echo "tools/godot.sh: importing Godot project..." >&2
	if ! env -u __NV_PRIME_RENDER_OFFLOAD -u __GLX_VENDOR_LIBRARY_NAME godot --headless --path "$root/godot" --import; then
		echo "tools/godot.sh: retrying Godot import after initial cache bootstrap..." >&2
		env -u __NV_PRIME_RENDER_OFFLOAD -u __GLX_VENDOR_LIBRARY_NAME godot --headless --path "$root/godot" --import
	fi
	mkdir -p "$root/godot/.godot"
	touch "$stamp"
fi

if [ $fixed_size -eq 1 ]; then
	host_args+=(--fixed_size "${width}x${height}")
fi

cmd=(godot --path "$root/godot" --rendering-driver opengl3 --resolution "${width}x${height}" --
	--root "$root" --save "$save" --models "$models" --profile "$profile" "${host_args[@]}")

if [ $xvfb -eq 1 ]; then
	exec xvfb-run -a -s "-screen 0 ${width}x${height}x24" "${cmd[@]}"
fi
exec "${cmd[@]}"
