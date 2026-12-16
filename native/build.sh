#!/usr/bin/env bash
# Builds the game's native library (native/src, Zig) and writes
# dinopark.gdextension for the libraries that are there. See docs/native.md.
#
#   native/build.sh [--safe DIR] [linux|linux-arm|windows|macos|web|desktop|all]...
#                                                                (default: linux)
#
#   linux      libdinopark.linux.x86_64.so
#   linux-arm  libdinopark.linux.arm64.so
#   windows    dinopark.windows.x86_64.dll
#   macos      libdinopark.macos.x86_64.dylib and .arm64.dylib
#   web        libdinopark.web.wasm32.wasm (an Emscripten side module, made by
#              Zig alone: no emsdk; the web export needs Extensions Support)
#   desktop    linux, linux-arm, windows, macos
#   all        desktop and web
#
# Without --safe the build is -O ReleaseFast and the files go in bin/. That is
# the library ./play, the exports and the desktop and web builds load. Zig's
# asserts are not checked in that build.
#
#   --safe DIR   -O ReleaseSafe, written only into DIR (the same file names).
#                DIR must not be bin/: this never replaces the shipped library.
#                The test runner passes its own project copy (tools/test/run_all.sh).
#
# Every target is cross-built from any machine in a few seconds. Zig is the
# pinned version tools/setup.sh installs (ZIG_VERSION below); with none on PATH
# it falls back to `uv run --with ziglang==...`.
# After a build that adds bin/dinopark.gdextension for the first time, Godot
# must import the project once (`godot --headless --path . --import`) to pick it up.
set -euo pipefail
cd "$(dirname "$0")/.."
ZIG_VERSION=0.17.1

if [ -n "${ZIG:-}" ]; then
	:
elif command -v zig >/dev/null 2>&1 && [ "$(zig version)" = "$ZIG_VERSION" ]; then
	ZIG=zig
elif [ -x "$HOME/.local/opt/zig-$ZIG_VERSION/zig" ]; then
	ZIG=$HOME/.local/opt/zig-$ZIG_VERSION/zig
else
	ZIG="uv run -q --with ziglang==$ZIG_VERSION python -m ziglang"
fi
export ZIG_LOCAL_CACHE_DIR=${ZIG_LOCAL_CACHE_DIR:-$PWD/native/.zig-cache}

# ReleaseFast into bin/, unless --safe names another directory.
SAFE_DIR=
ARGS=()
while [ $# -gt 0 ]; do
	case $1 in
		--safe)
			[ $# -ge 2 ] || { echo "native/build.sh: --safe needs a directory that is not bin/" >&2; exit 64; }
			SAFE_DIR=$2
			shift 2
			;;
		--) shift; break ;;
		*) ARGS+=("$1"); shift ;;
	esac
done
ARGS+=("$@")

if [ -n "$SAFE_DIR" ]; then
	DEST=$(realpath -m -- "$SAFE_DIR")
	BIN=$(realpath -m -- "$PWD/bin")
	if [ "$DEST" = "$BIN" ]; then
		echo "native/build.sh: --safe refuses to write bin/ (that library stays ReleaseFast)" >&2
		exit 64
	fi
	OPT=(-O ReleaseSafe)   # asserts checked; the panic text names the invariant
else
	DEST=$PWD/bin
	OPT=(-O ReleaseFast -fstrip)
fi

targets=("${ARGS[@]}")
[ ${#targets[@]} = 0 ] && targets=(linux)
want=()
for t in "${targets[@]}"; do
	case $t in
		linux|linux-arm|windows|macos|web) want+=("$t") ;;
		desktop) want+=(linux linux-arm windows macos) ;;
		all) want+=(linux linux-arm windows macos web) ;;
		*) echo "native/build.sh: unknown target $t" >&2; exit 64 ;;
	esac
done

mkdir -p "$DEST"
# Godot can start while another agent is building. Stage on the destination
# filesystem so each rename is atomic, including on a separate test volume.
stage=$(mktemp -d "$DEST/.build.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# Resolve a relative compiler before changing directories for Windows.
if [ -x "$ZIG" ]; then
	compiler=("$ZIG")
else
	read -ra compiler <<< "$ZIG"
fi
case "${compiler[0]}" in
	/*) ;;
	*/*) compiler[0]=$PWD/${compiler[0]} ;;
esac
lib() { # zig target, output file, extra flags
	local target=$1 out=$2 work=$PWD source_file=native/src/main.zig; shift 2
	[ ! -e "$stage/$out" ] || return 0
	# The Windows linker also writes main.lib and main.pdb in its cwd.
	if [ "$target" = x86_64-windows-gnu ]; then
		work=$stage
		source_file=$PWD/$source_file
	fi
	# Suppress the expected wasm linker warning. A silent successful build
	# must return zero, and pipefail must preserve Zig's status on an error.
	(cd "$work" && "${compiler[@]}" build-lib -dynamic -fPIC "${OPT[@]}" -target "$target" "$@" \
		"$source_file" -femit-bin="$stage/$out") 2>&1 \
		| sed -e '/not yet stable/d' -e '/unexpected LLD stderr/d' -e '/^$/d'
	[ -s "$stage/$out" ] || { echo "native/build.sh: $out was not built" >&2; exit 1; }
}
for t in "${want[@]}"; do
	case $t in
		linux) lib x86_64-linux libdinopark.linux.x86_64.so ;;
		linux-arm) lib aarch64-linux libdinopark.linux.arm64.so ;;
		windows) lib x86_64-windows-gnu dinopark.windows.x86_64.dll ;;
		macos)
			# macOS 11 at the least, as the exported app (Godot 4.7 asks for 11 on
			# Intel, 13 on Apple Silicon). Zig's default would be its newest, 15.
			lib x86_64-macos.11.0 libdinopark.macos.x86_64.dylib
			lib aarch64-macos.11.0 libdinopark.macos.arm64.dylib ;;
		web) lib wasm32-freestanding libdinopark.web.wasm32.wasm ;;
	esac
done

# Lock this directory only while publishing. Two concurrent builds of
# different targets must both appear in the last extension file.
exec 9<"$DEST"
if command -v flock >/dev/null; then
	flock 9
else
	# macOS ships without the flock command.
	python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
fi
publish=()
{
	echo '; Written by native/build.sh. Not in git: the library is built, see docs/native.md.'
	echo '[configuration]'
	echo 'entry_symbol = "dinopark_native_init"'
	echo 'compatibility_minimum = "4.7"'
	echo 'reloadable = false'
	echo
	echo '[libraries]'
	for pair in linux.x86_64:libdinopark.linux.x86_64.so linux.arm64:libdinopark.linux.arm64.so \
		windows.x86_64:dinopark.windows.x86_64.dll macos.x86_64:libdinopark.macos.x86_64.dylib \
		macos.arm64:libdinopark.macos.arm64.dylib web.wasm32:libdinopark.web.wasm32.wasm; do
		out=${pair#*:}
		if [ -s "$stage/$out" ]; then
			publish+=("$out")
		elif [ ! -s "$DEST/$out" ]; then
			continue
		fi
		echo "${pair%%:*} = \"res://bin/$out\""
	done
} > "$stage/dinopark.gdextension"
for out in "${publish[@]}"; do
	mv -f "$stage/$out" "$DEST/$out"
	printf 'native: %-36s %7d bytes\n' "$DEST/$out" "$(stat -c %s "$DEST/$out" 2>/dev/null || stat -f %z "$DEST/$out")"
done
mv -f "$stage/dinopark.gdextension" "$DEST/dinopark.gdextension"
echo "native: $DEST/dinopark.gdextension"
