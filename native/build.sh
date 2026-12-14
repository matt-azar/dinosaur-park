#!/usr/bin/env bash
# Builds the game's native library (native/src, Zig) into bin/ and writes
# bin/dinopark.gdextension for the libraries that are there. See docs/native.md.
#
#   native/build.sh [linux|linux-arm|windows|macos|web|desktop|all]...   (default: linux)
#
#   linux      bin/libdinopark.linux.x86_64.so
#   linux-arm  bin/libdinopark.linux.arm64.so
#   windows    bin/dinopark.windows.x86_64.dll
#   macos      bin/libdinopark.macos.x86_64.dylib and .arm64.dylib
#   web        bin/libdinopark.web.wasm32.wasm (an Emscripten side module, made by
#              Zig alone: no emsdk; the web export needs Extensions Support)
#   desktop    linux, linux-arm, windows, macos
#   all        desktop and web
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

targets=("$@")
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

mkdir -p bin
lib() { # zig target, output file, extra flags
	local target=$1 out=$2; shift 2
	rm -f "bin/$out"   # a failed build must not leave the last one looking new
	# LLD warns that -shared on wasm is "not yet stable"; it is what Emscripten itself uses.
	$ZIG build-lib -dynamic -fPIC -fstrip -O ReleaseFast -target "$target" "$@" \
		native/src/main.zig -femit-bin="bin/$out" 2>&1 \
		| grep -v -e 'not yet stable' -e 'unexpected LLD stderr' -e '^$' || true
	[ -s "bin/$out" ] || { echo "native/build.sh: $out was not built" >&2; exit 1; }
	rm -f "bin/${out%.*}.pdb" "bin/${out%.*}.lib" bin/main.lib bin/main.pdb "bin/$out.o"
	printf 'native: %-36s %7d bytes\n' "bin/$out" "$(stat -c %s "bin/$out" 2>/dev/null || stat -f %z "bin/$out")"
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

# The extension file lists only what is built. The game needs the library of
# the machine it runs on: without it, it stops at startup (scripts/util/native.gd).
{
	echo '; Written by native/build.sh. Not in git: bin/ is built, see docs/native.md.'
	echo '[configuration]'
	echo 'entry_symbol = "dinopark_native_init"'
	echo 'compatibility_minimum = "4.7"'
	echo 'reloadable = false'
	echo
	echo '[libraries]'
	for pair in linux.x86_64:libdinopark.linux.x86_64.so linux.arm64:libdinopark.linux.arm64.so \
		windows.x86_64:dinopark.windows.x86_64.dll macos.x86_64:libdinopark.macos.x86_64.dylib \
		macos.arm64:libdinopark.macos.arm64.dylib web.wasm32:libdinopark.web.wasm32.wasm; do
		[ -s "bin/${pair#*:}" ] && echo "${pair%%:*} = \"res://bin/${pair#*:}\""
	done
} > bin/dinopark.gdextension
echo "native: bin/dinopark.gdextension"
