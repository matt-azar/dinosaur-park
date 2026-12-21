#!/usr/bin/env bash
# Cross-compiles the Dinosaur Park 0.5.0 Godot GDExtension (src/godot.zig)
# for desktop platforms into godot/bin/. Modeled on 0.3.1 native/build.sh.
#
#   tools/godot-native.sh [--safe DIR] [linux|linux-arm|windows|macos|desktop|all]...
#                                                                (default: linux)
#
#   linux      libdinopark_host.linux.x86_64.so      (x86_64-linux-gnu.2.31)
#   linux-arm  libdinopark_host.linux.arm64.so       (aarch64-linux-gnu.2.31)
#   windows    dinopark_host.windows.x86_64.dll      (x86_64-windows-gnu)
#   macos      libdinopark_host.macos.x86_64.dylib   (x86_64-macos.11.0)
#              libdinopark_host.macos.arm64.dylib    (aarch64-macos.11.0)
#   web        libdinopark_host.web.wasm32.wasm      (wasm32-emscripten side module,
#              single-threaded, see docs/handoffs/godot-web.md)
#   desktop    linux, linux-arm, windows, macos
#
# x86-64 libraries are built for x86_64_v2 (SSE4.2, POPCNT), not baseline.
# Without --safe, builds -O ReleaseFast -fstrip into godot/bin/.
# With --safe DIR, builds -O ReleaseSafe into DIR (refusing godot/bin/).
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
ZIG_VERSION=0.17.1

if [ -n "${ZIG:-}" ]; then
	:
elif command -v zig >/dev/null 2>&1 && [ "$(zig version)" = "$ZIG_VERSION" ]; then
	ZIG=zig
elif [ -x "$HOME/.local/opt/zig-$ZIG_VERSION/zig" ]; then
	ZIG="$HOME/.local/opt/zig-$ZIG_VERSION/zig"
else
	echo "tools/godot-native.sh: Zig $ZIG_VERSION is required (run tools/setup.sh)" >&2
	exit 1
fi

SAFE_DIR=""
ARGS=()
while [ $# -gt 0 ]; do
	case "$1" in
		--safe)
			[ $# -ge 2 ] && [ -n "$2" ] || { echo "tools/godot-native.sh: --safe needs a non-empty directory" >&2; exit 64; }
			SAFE_DIR="$2"
			shift 2
			;;
		-h|--help)
			sed -n '2,18p' "$0"
			exit 0
			;;
		--)
			shift
			break
			;;
		*)
			ARGS+=("$1")
			shift
			;;
	esac
done
ARGS+=("$@")

if [ -n "$SAFE_DIR" ]; then
	DEST="$(realpath -m -- "$SAFE_DIR")"
	BIN="$(realpath -m -- "$ROOT/godot/bin")"
	if [ "$DEST" = "$BIN" ]; then
		echo "tools/godot-native.sh: --safe refuses to overwrite godot/bin/" >&2
		exit 64
	fi
	OPT=(-O ReleaseSafe)
else
	DEST="$ROOT/godot/bin"
	OPT=(-O ReleaseFast -fstrip)
fi

targets=("${ARGS[@]}")
[ ${#targets[@]} -eq 0 ] && targets=(linux)
want=()
for t in "${targets[@]}"; do
	case "$t" in
		linux|linux-arm|windows|macos|web) want+=("$t") ;;
		desktop|all) want+=(linux linux-arm windows macos) ;;
		*) echo "tools/godot-native.sh: unknown target $t" >&2; exit 64 ;;
	esac
done

mkdir -p "$DEST"
stage="$(mktemp -d "$DEST/.build.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Prepare compact Ogg Vorbis C sources (pinned Xiph libogg/libvorbis) and sdl wrapper.
SDL_COMPACT="$stage/sdl_compact.zig"
cp "$ROOT/src/web/sdl.zig" "$SDL_COMPACT"
printf '\npub const park_compact_audio = true;\n' >> "$SDL_COMPACT"

VORBIS_ARGS=()
desktop_wanted=0
for t in "${want[@]}"; do [ "$t" = web ] || desktop_wanted=1; done
# The browser reads prepared WAV sound effects and music (no voices), so
# only desktop libraries link the Xiph decoder.
if [ $desktop_wanted -eq 1 ]; then
VORBIS_DIR="$stage/vorbis"
mkdir -p "$VORBIS_DIR"
python3 - "$ROOT/tools/desktop" "$VORBIS_DIR" "$stage/vorbis_licenses.txt" "$stage/vorbis_args.nul" <<'PY'
from pathlib import Path
import sys
sys.path.insert(0, sys.argv[1])
import vorbis
args = vorbis.prepare(Path(sys.argv[2]), Path(sys.argv[3]))
with open(sys.argv[4], "wb") as out:
    for a in args:
        out.write(str(a).encode("utf-8") + b"\0")
PY
readarray -d '' VORBIS_ARGS < "$stage/vorbis_args.nul"
fi

build_lib() {
	local triple="$1" out="$2" work="$ROOT"
	[ ! -e "$stage/$out" ] || return 0
	# Keep Windows linker .lib/.pdb side effects inside $stage.
	if [ "$triple" = "x86_64-windows-gnu" ]; then
		work="$stage"
	fi
	# x86-64 builds need SSE4.2 and POPCNT (x86_64_v2: Intel since 2009,
	# AMD since 2011). Matt, 2026-12-20: ticks 1.18x (park) to 1.35x
	# (reserve) faster than baseline x86-64, same digests.
	local cpu=() extra=() sdl_mod="$SDL_COMPACT" c_args=("${VORBIS_ARGS[@]}")
	case "$triple" in x86_64-*) cpu=(-mcpu x86_64_v2) ;; esac
	if [ "$triple" = wasm32-emscripten ]; then
		# A side module of Godot's web export: libc is the engine's own
		# (imports resolved when the engine loads the library), so Zig gets a
		# paths file with C headers and no libraries to link. Keep
		# libdinopark_host off the engine's worker threads: one thread.
		extra=(--libc "$stage/emscripten-libc.txt" -fsingle-threaded)
		sdl_mod="$ROOT/src/web/sdl.zig"
		c_args=()
		local zlib
		zlib="$("$ZIG" env | sed -n 's/^ *\.lib_dir = "\(.*\)",$/\1/p')"
		mkdir -p "$stage/emscripten-crt"
		printf 'include_dir=%s\nsys_include_dir=%s\ncrt_dir=%s\nmsvc_lib_dir=\nkernel32_lib_dir=\ngcc_dir=\ndarwin_sdk_dir=\n' \
			"$zlib/libc/include/wasm-wasi-musl" "$zlib/libc/include/wasm-wasi-musl" "$stage/emscripten-crt" > "$stage/emscripten-libc.txt"
	fi
	echo "godot-native: building $out ($triple${cpu[*]:+, ${cpu[*]}})..."
	(
		cd "$work" && "$ZIG" build-lib -dynamic -fPIC "${OPT[@]}" -target "$triple" "${cpu[@]}" \
			"$ROOT/src/ui/clay/layout.c" ${c_args[@]+"${c_args[@]}"} \
			--dep content --dep park --dep sdl \
			-Mroot="$ROOT/src/godot.zig" \
			-Mcontent="$ROOT/data/root.zig" \
			-Mpark="$ROOT/src/kernels/standalone.zig" \
			-Msdl="$sdl_mod" \
			-lc ${extra[@]+"${extra[@]}"} \
			-femit-bin="$stage/$out"
	)
	[ -s "$stage/$out" ] || { echo "tools/godot-native.sh: $out was not built" >&2; exit 1; }
}

for t in "${want[@]}"; do
	case "$t" in
		linux)
			build_lib x86_64-linux-gnu.2.31 libdinopark_host.linux.x86_64.so
			;;
		web)
			build_lib wasm32-emscripten libdinopark_host.web.wasm32.wasm
			;;
		linux-arm)
			build_lib aarch64-linux-gnu.2.31 libdinopark_host.linux.arm64.so
			;;
		windows)
			build_lib x86_64-windows-gnu dinopark_host.windows.x86_64.dll
			;;
		macos)
			build_lib x86_64-macos.11.0 libdinopark_host.macos.x86_64.dylib
			build_lib aarch64-macos.11.0 libdinopark_host.macos.arm64.dylib
			;;
	esac
done

exec 9<"$DEST"
if command -v flock >/dev/null 2>&1; then
	flock 9
else
	python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
fi

for out in \
	libdinopark_host.linux.x86_64.so \
	libdinopark_host.linux.arm64.so \
	dinopark_host.windows.x86_64.dll \
	libdinopark_host.macos.x86_64.dylib \
	libdinopark_host.macos.arm64.dylib \
	libdinopark_host.web.wasm32.wasm; do
	if [ -s "$stage/$out" ]; then
		mv -f "$stage/$out" "$DEST/$out"
		printf 'godot-native: %-40s %8d bytes\n' "$DEST/$out" "$(stat -c %s "$DEST/$out" 2>/dev/null || stat -f %z "$DEST/$out")"
	fi
done
