#!/usr/bin/env bash
# Build and launch the Dinosaur Park 0.5.0 Godot frontend (godot/).
# See docs/handoffs/godot-trial.md and docs/handoffs/godot-host.md.
#
# Examples:
#   tools/godot.sh                         # Open the Title Screen
#   tools/godot.sh --showcase              # Open the cached Showcase park directly
#   tools/godot.sh --tracy --showcase      # With Tracy profiler zones (docs/profiling.md)
#   tools/godot.sh --quality high --noon --showcase
#   tools/godot.sh --quality ultra --morning --benchmark 8 --warmup 2
#   tools/godot.sh --xvfb --shots DIR --views VIEWS.json
#   tools/godot.sh --headless --no-build --mute --inputdiff OUT.tsv
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
root="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="${DINOPARK_TRIAL_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/trial}"

usage() {
	cat <<'HELP'
Usage: tools/godot.sh [OPTIONS] [-- HOST_ARGS...]

Builds the Zig GDExtension host library (zig build godot), prepares the
Debug park CLI, Showcase save, model pack, and Godot import cache under
DINOPARK_TRIAL_DIR (default: ~/.cache/dinopark/trial), then launches godot/.
With no save or mode flag, opens the Title Screen with --showcase pointing at
the cached Showcase park.

Options:
  --showcase                            Open the cached Showcase save directly
  --reserve                             Open a cached Nature Reserve save directly
  --ground 040|031                      Ground shader style (sets DINOPARK_GROUND and --ground)
  --rendercount                         Print kind_report() JSON and frame stats, then quit
  --room ID                             Enter interior room ID (e.g. park_hq, restaurant)
  --office                              Enter park_hq and sit at the office CRT computer
  --quality|--preset low|medium|high|ultra|0..3  Graphics preset
  --morning                             Fix light at 7:17 AM (0.08)
  --noon                                Fix light at 10:48 AM (0.30)
  --evening                             Fix light at 8:43 PM (0.92)
  --light-time T                        Fix light at day fraction T (0..1)
  --size WxH                            Window resolution (default: 1280x720)
  --fixed-size                          Lock the window to --size
  --fixed-fps N                         Godot steps every frame by 1/N s, however long
                                        it took (the fixed benchmark, docs/profiling.md)
  --save FILE                           Park save to open (default: Title Screen)
  --models FILE                         Model pack to load (default: trial models.dp)
  --profile DIR                         Profile directory (default: the game's own,
                                        <Godot user data>/profile, as a player's copy)
  --xvfb                                Run under Xvfb with software OpenGL
  --headless                            Run with godot --headless (no X11/Xvfb)
  --mute                                Silence audio output
  --inputdiff FILE                      Run G2a inputdiff check and write TSV
  --session-check DIR                   Run G2b session checkpoint check in DIR
  --flow-check                          Run interactive title/play/save/Continue/quit check
  --m3-check                            Run M3 checks (kind_report, far trees, lights, rooms)
  --tracy                               Build the host with Tracy profiler zones (docs/profiling.md)
  --quick                               Debug host library: builds in seconds, runs slower (docs/build-speed.md)
  --no-build                            Skip building ParkHost and park CLI
  --rebuild                             Rebuild CLI, showcase, models.dp, and import
  --verbose                             Enable periodic diagnostic output
  -h, --help                            Show this help

Additional flags (such as --benchmark SECONDS, --warmup SECONDS,
--camera X,Y,Z,D,YAW,PITCH, --fov DEG, --shots DIR, --views FILE, --threads N)
are passed to host.gd.
HELP
}

need_arg() {
	if [[ $# -lt 2 ]]; then
		echo "Missing value for $1" >&2
		exit 2
	fi
}

map_quality() {
	case "${1,,}" in
		low|0) echo 0 ;;
		medium|1) echo 1 ;;
		high|2) echo 2 ;;
		ultra|3) echo 3 ;;
		*) echo "tools/godot.sh: unknown quality preset: $1" >&2; exit 2 ;;
	esac
}

width=1280
height=720
xvfb=0
headless=0
no_build=0
quick=0
tracy=false
case "${DINOPARK_TRACY:-0}" in 0|false|no|off|"") ;; *) tracy=true ;; esac
rebuild=0
fixed_size=0
mute=0
use_showcase=0
use_reserve=0
has_save=0
has_shots=0
has_benchmark=0
has_inputdiff=0
has_session_check=0
has_flow_check=0
has_m3_check=0
has_rendercount=0
save=""
models=""
profile=""
temp_profile=""
host_args=()
godot_args=()
after_dash=0

cleanup() {
	if [[ -n "$temp_profile" ]]; then
		rm -rf -- "$temp_profile"
	fi
}
trap cleanup EXIT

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
		--headless) headless=1; shift ;;
		--no-build|--no_build) no_build=1; shift ;;
		--tracy) tracy=true; shift ;;
		--quick) quick=1; shift ;;
		--rebuild) rebuild=1; shift ;;
		--showcase) use_showcase=1; shift ;;
		--reserve) use_reserve=1; shift ;;
		--ground)
			need_arg "$@"
			case "${2,,}" in
				040|0) host_args+=(--ground 040); export DINOPARK_GROUND=040 ;;
				031|1) host_args+=(--ground 031); export DINOPARK_GROUND=031 ;;
				*) echo "tools/godot.sh: expected 040 or 031 for --ground, got: $2" >&2; exit 2 ;;
			esac
			shift 2 ;;
		--rendercount) has_rendercount=1; host_args+=(--rendercount); shift ;;
		--room)
			need_arg "$@"; host_args+=(--room "$2"); shift 2 ;;
		--office) host_args+=(--office); shift ;;
		--fixed-size|--fixed_size) fixed_size=1; shift ;;
		--fixed-fps|--fixed_fps)
			need_arg "$@"; godot_args+=(--fixed-fps "$2"); shift 2 ;;
		--mute) mute=1; host_args+=(--mute); shift ;;
		--verbose) host_args+=(--verbose); shift ;;
		--morning) host_args+=(--light_time 0.08); shift ;;
		--noon) host_args+=(--light_time 0.30); shift ;;
		--evening) host_args+=(--light_time 0.92); shift ;;
		--light-time|--light_time)
			need_arg "$@"; host_args+=(--light_time "$2"); shift 2 ;;
		--quality|--preset)
			need_arg "$@"; host_args+=(--quality "$(map_quality "$2")"); shift 2 ;;
		--camera)
			need_arg "$@"; host_args+=(--camera "$2"); shift 2 ;;
		--fov)
			need_arg "$@"; host_args+=(--fov "$2"); shift 2 ;;
		--views)
			need_arg "$@"; host_args+=(--views "$2"); shift 2 ;;
		--warmup)
			need_arg "$@"; host_args+=(--warmup "$2"); shift 2 ;;
		--threads)
			need_arg "$@"; host_args+=(--threads "$2"); shift 2 ;;
		--benchmark)
			need_arg "$@"; fixed_size=1; has_benchmark=1; host_args+=(--benchmark "$2"); shift 2 ;;
		--benchmark-quick|--benchmark_quick)
			fixed_size=1; has_benchmark=1; host_args+=(--benchmark_quick --benchmark 1); shift ;;
		--shots)
			need_arg "$@"; fixed_size=1; has_shots=1; host_args+=(--shots "$2"); shift 2 ;;
		--inputdiff)
			need_arg "$@"; has_inputdiff=1; host_args+=(--inputdiff "$2"); shift 2 ;;
		--session-check|--session_check)
			need_arg "$@"; has_session_check=1; host_args+=(--session_check "$2"); shift 2 ;;
		--flow-check|--flow_check)
			has_flow_check=1; host_args+=(--flow_check); shift ;;
		--m3-check|--m3_check)
			has_m3_check=1; host_args+=(--m3_check); shift ;;
		--size)
			need_arg "$@"
			if [[ "$2" =~ ^([0-9]+)x([0-9]+)$ ]]; then
				width="${BASH_REMATCH[1]}"
				height="${BASH_REMATCH[2]}"
			else
				echo "tools/godot.sh: expected WxH for --size, got: $2" >&2
				exit 2
			fi
			shift 2 ;;
		--save) need_arg "$@"; save="$2"; has_save=1; shift 2 ;;
		--models) need_arg "$@"; models="$2"; shift 2 ;;
		--profile) need_arg "$@"; profile="$2"; shift 2 ;;
		*) host_args+=("$1"); shift ;;
	esac
done

mkdir -p "$W"
showcase_path="$W/showcase.save"
reserve_path="$W/reserve.save"
need_showcase=0
need_reserve=0

if [ $has_save -eq 0 ]; then
	if [ $use_reserve -eq 1 ]; then
		save="$reserve_path"
		need_reserve=1
	elif [ $use_showcase -eq 1 ] || [ $has_shots -eq 1 ] || [ $has_benchmark -eq 1 ] || [ $has_session_check -eq 1 ] || [ $has_m3_check -eq 1 ] || [ $has_rendercount -eq 1 ]; then
		save="$showcase_path"
		need_showcase=1
	elif [ $has_inputdiff -eq 1 ]; then
		save=""
	else
		# Default launch and --flow-check open the Title Screen with --showcase set.
		save=""
		need_showcase=1
	fi
elif [ "$save" = "$showcase_path" ]; then
	need_showcase=1
elif [ "$save" = "$reserve_path" ]; then
	need_reserve=1
fi

if [ $has_inputdiff -eq 1 ] && [ $mute -eq 0 ]; then
	host_args+=(--mute)
fi

if [ $need_showcase -eq 1 ]; then
	host_args+=(--showcase "$showcase_path")
fi

[ -n "$models" ] || models="$W/models.dp"
# Without --profile the game keeps saves where a player's copy does, in
# Godot's user data folder (host.gd), and copies in saves from the older
# trial and viewer profiles the first time (docs/saves-folder.md).
if [ -z "$profile" ] && [ $has_flow_check -eq 1 ]; then
	temp_profile="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-flow-profile.XXXXXX")"
	profile="$temp_profile"
fi
profile_args=()
if [ -n "$profile" ]; then
	mkdir -p "$profile"
	profile_args=(--profile "$profile")
fi

# Strip caller-exported PRIME/software-GL overrides for --xvfb and --headless
# so they cannot break headless startup or force NVIDIA GL under Xvfb.
prime_unset=(-u __NV_PRIME_RENDER_OFFLOAD -u __NV_PRIME_RENDER_OFFLOAD_PROVIDER -u __GLX_VENDOR_LIBRARY_NAME -u __VK_LAYER_NV_optimus -u LIBGL_ALWAYS_SOFTWARE)
if [ $xvfb -eq 1 ] || [ $headless -eq 1 ]; then
	unset __NV_PRIME_RENDER_OFFLOAD __NV_PRIME_RENDER_OFFLOAD_PROVIDER __GLX_VENDOR_LIBRARY_NAME __VK_LAYER_NV_optimus LIBGL_ALWAYS_SOFTWARE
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
if [ $no_build -eq 0 ] && ! command -v zig >/dev/null 2>&1; then
	echo "tools/godot.sh: zig not found on PATH" >&2
	exit 1
fi

if [ $no_build -eq 0 ]; then
	# Optimized like the shipped packages (tools/godot-native.sh): a Debug
	# library made every terrain edit and the whole Zig frame several times
	# slower. DINOPARK_OPTIMIZE=Debug or ReleaseSafe for a checked build;
	# --quick is Debug (seconds to build, see docs/build-speed.md).
	optimize="${DINOPARK_OPTIMIZE:-ReleaseFast}"
	[ $quick -eq 0 ] || optimize=Debug
	# Without debug info LLVM takes about a fifth less time. Tracy and
	# DINOPARK_SYMBOLS=1 keep it (names in profiles and crash backtraces).
	strip=true
	case "${DINOPARK_SYMBOLS:-0}" in 0|false|no|off|"") ;; *) strip=false ;; esac
	[ "$tracy" = false ] || strip=false
	[ "$optimize" != Debug ] || strip=false
	echo "tools/godot.sh: building Godot host library ($optimize)..." >&2
	t_build=$(date +%s)
	(cd "$root" && zig build godot -Doptimize="$optimize" -Dtracy="$tracy" -Dstrip="$strip")

	need_cli=0
	if [ $rebuild -eq 1 ] || [ ! -x "$W/bin/park" ]; then
		need_cli=1
	elif [ -n "$(find "$root/build.zig" "$root/build.zig.zon" "$root/src" "$root/data" -type f -newer "$W/bin/park" -print -quit)" ]; then
		need_cli=1
	fi
	if [ $need_cli -eq 1 ]; then
		# Debug: it only writes the showcase and packs models (identical
		# files), and builds in seconds where ReleaseSafe took minutes.
		cli_optimize="${DINOPARK_CLI_OPTIMIZE:-Debug}"
		echo "tools/godot.sh: installing $cli_optimize park CLI into $W..." >&2
		(cd "$root" && zig build install -Doptimize="$cli_optimize" --prefix "$W")
	fi
	echo "tools/godot.sh: Zig builds took $(( $(date +%s) - t_build )) s" >&2
fi

if [ $need_showcase -eq 1 ]; then
	regen_showcase=0
	if [ $rebuild -eq 1 ] || [ ! -s "$showcase_path" ]; then
		regen_showcase=1
	elif [ $no_build -eq 0 ] && [ -x "$W/bin/park" ] && [ "$W/bin/park" -nt "$showcase_path" ]; then
		regen_showcase=1
	fi
	if [ $regen_showcase -eq 1 ]; then
		if [ ! -x "$W/bin/park" ]; then
			echo "tools/godot.sh: missing $W/bin/park to generate $showcase_path (omit --no-build)" >&2
			exit 1
		fi
		echo "tools/godot.sh: generating Showcase save..." >&2
		rm -f "$showcase_path" && (cd "$root" && "$W/bin/park" showcase --save "$showcase_path")
	fi
fi

if [ $need_reserve -eq 1 ]; then
	regen_reserve=0
	if [ $rebuild -eq 1 ] || [ ! -s "$reserve_path" ]; then
		regen_reserve=1
	elif [ $no_build -eq 0 ] && [ -x "$W/bin/park" ] && [ "$W/bin/park" -nt "$reserve_path" ]; then
		regen_reserve=1
	fi
	if [ $regen_reserve -eq 1 ]; then
		if [ ! -x "$W/bin/park" ]; then
			echo "tools/godot.sh: missing $W/bin/park to generate $reserve_path (omit --no-build)" >&2
			exit 1
		fi
		echo "tools/godot.sh: generating Reserve save..." >&2
		rm -f "$reserve_path" && (cd "$root" && "$W/bin/park" new 12345 256 --mode reserve --save "$reserve_path")
	fi
fi

if [ "$models" = "$W/models.dp" ]; then
	# Without --no-build, repack when a source model or map is newer than the
	# pack, or what picks them (data/models.py stage reads data/game.json's
	# species models and building index) or the packing script changed.
	stale=0
	if [ $no_build -eq 0 ] && [ -s "$models" ] && [ -n "$(find "$root/assets" "$root/data/game.json" "$root/data/models.py" "$root/tools/models.sh" -type f -newer "$models" -print -quit)" ]; then
		stale=1
	fi
	if [ $rebuild -eq 1 ] || [ $stale -eq 1 ] || [ ! -s "$models" ]; then
		if [ $has_inputdiff -eq 1 ] && [ $no_build -eq 1 ] && [ ! -s "$models" ]; then
			models=""
		elif [ ! -x "$W/bin/park" ]; then
			echo "tools/godot.sh: missing $W/bin/park to pack $models (omit --no-build)" >&2
			exit 1
		else
			echo "tools/godot.sh: packing models.dp..." >&2
			# The pack writer refuses an existing file: write a new one, then swap.
			rm -f "$models.new"
			(cd "$root" && PARK_EXE="$W/bin/park" "$root/tools/models.sh" "$models.new")
			mv -f "$models.new" "$models"
		fi
	fi
fi

stamp="$root/godot/.godot/play_imported"
if [ $rebuild -eq 1 ] || [ ! -f "$stamp" ] || [ -n "$(find "$root/godot" \( -path "$root/godot/.godot" -o -path "$root/godot/bin" \) -prune -o -type f -newer "$stamp" -print -quit)" ]; then
	echo "tools/godot.sh: importing Godot project..." >&2
	if ! env "${prime_unset[@]}" godot --headless --path "$root/godot" --import; then
		echo "tools/godot.sh: retrying Godot import after initial cache bootstrap..." >&2
		env "${prime_unset[@]}" godot --headless --path "$root/godot" --import
	fi
	mkdir -p "$root/godot/.godot"
	touch "$stamp"
fi

if [ $fixed_size -eq 1 ]; then
	host_args+=(--fixed_size "${width}x${height}")
fi

if [ $headless -eq 1 ]; then
	cmd=(env "${prime_unset[@]}" godot --headless --path "$root/godot" "${godot_args[@]}" --
		--root "$root" --save "$save" --models "$models" "${profile_args[@]}" "${host_args[@]}")
elif [ $xvfb -eq 1 ]; then
	cmd=(env "${prime_unset[@]}" godot --path "$root/godot" --rendering-driver opengl3 --resolution "${width}x${height}" "${godot_args[@]}" --
		--root "$root" --save "$save" --models "$models" "${profile_args[@]}" "${host_args[@]}")
else
	cmd=(godot --path "$root/godot" --rendering-driver opengl3 --resolution "${width}x${height}" "${godot_args[@]}" --
		--root "$root" --save "$save" --models "$models" "${profile_args[@]}" "${host_args[@]}")
fi

if [ -n "$temp_profile" ]; then
	if [ $headless -eq 0 ] && [ $xvfb -eq 1 ]; then
		xvfb-run -a -s "-screen 0 ${width}x${height}x24" "${cmd[@]}"
	else
		"${cmd[@]}"
	fi
	exit $?
fi

if [ $headless -eq 0 ] && [ $xvfb -eq 1 ]; then
	exec xvfb-run -a -s "-screen 0 ${width}x${height}x24" "${cmd[@]}"
fi
exec "${cmd[@]}"
