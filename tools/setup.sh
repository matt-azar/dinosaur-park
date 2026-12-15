#!/usr/bin/env bash
# Gets a fresh machine (a new cloud thread, a CI runner) ready to run and test the game.
#
#   tools/setup.sh [--meshopt] [--speech] [--all] [--no-import]
#
#   (always)     Godot 4.7 on PATH as `godot`, Zig (pinned) and the game's native
#                library built for this machine (native/build.sh), then the project imported
#   --no-native  skip Zig and the native library (the game does not start without the
#                library: only for a machine that gets bin/ another way)
#   --meshopt    meshoptimizer built for the model tools (tools/environment, tools/rigging)
#   --speech     the Kokoro text-to-speech model files in tools/speech/cache/
#   --all        both of the above
#   --no-import  skip `godot --headless --import`
#
# Everything downloaded or built is kept in a cache, so the next thread copies it
# instead of fetching it again: $DINOPARK_CACHE, else /mnt/project-files/tool-cache/
# when the project's shared folder is there (cloud threads), else ~/.cache/dinopark.
# Safe to run again: each step is skipped when it is already done.
#
# For the model tools it writes ~/.config/dinopark/env (MESHOPT_LIBRARY); the
# script prints the line to source it.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD

# Zig extraction and the meshoptimizer build never overlap.
work_dir=
trap 'if [[ -n $work_dir ]]; then rm -rf -- "$work_dir"; fi' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

GODOT_VERSION=4.7-stable
GODOT_ZIP=Godot_v${GODOT_VERSION}_linux.x86_64.zip
GODOT_URL=https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/${GODOT_ZIP}
MESHOPT_COMMIT=a225a57   # the commit tools/environment/README.md was tested with
# Zig for native/ (docs/native.md), from the Zig project's own PyPI package:
# ziglang.org is blocked from cloud threads, PyPI is not. Keep in step with
# ZIG_VERSION in native/build.sh.
ZIG_VERSION=0.17.1
ZIG_WHEEL_x86_64=ziglang-0.17.1-py3-none-manylinux_2_12_x86_64.manylinux2010_x86_64.musllinux_1_1_x86_64.whl
ZIG_SHA_x86_64=ea6cc5d87b033cf0aedfbc8f9549a908cae6c50ac31f1698188fa48a74524b54
ZIG_URL_x86_64=https://files.pythonhosted.org/packages/59/e3/2a34676370a11c36b7cd04ffb2439c1089c0530cf4b01408c77cf7f8d9c3/$ZIG_WHEEL_x86_64
ZIG_WHEEL_aarch64=ziglang-0.17.1-py3-none-manylinux_2_17_aarch64.manylinux2014_aarch64.musllinux_1_1_aarch64.whl
ZIG_SHA_aarch64=b7c5f02fccd40f89b999ee16a1f5ddced56e6182370f8affe494bcf8a28cf07e
ZIG_URL_aarch64=https://files.pythonhosted.org/packages/91/72/bb7c4f098ba3e535fa2ebefd9f26327ba63fb0672562959255cb5dd37aff/$ZIG_WHEEL_aarch64

MESHOPT=0; SPEECH=0; IMPORT=1; NATIVE=1
for a in "$@"; do
	case $a in
		--meshopt) MESHOPT=1 ;;
		--speech) SPEECH=1 ;;
		--all) MESHOPT=1; SPEECH=1 ;;
		--no-import) IMPORT=0 ;;
		--no-native) NATIVE=0 ;;
		-h|--help) sed -n '2,22p' "$0"; exit 0 ;;
		*) echo "setup: unknown option $a" >&2; exit 64 ;;
	esac
done

if [ -n "${DINOPARK_CACHE:-}" ]; then
	CACHE=$DINOPARK_CACHE
elif [ -d /mnt/project-files/ ] && [ -w /mnt/project-files/ ]; then
	CACHE=/mnt/project-files/tool-cache
else
	CACHE=$HOME/.cache/dinopark
fi
mkdir -p "$CACHE/" "$HOME/.local/bin" "$HOME/.local/lib" "$HOME/.config/dinopark"
say() { printf '\033[1msetup:\033[0m %s\n' "$*"; }
t0=$(date +%s)

# --- Godot -------------------------------------------------------------------
# 4.7, any patch: official "4.7.stable..." and Arch's "4.7.2.stable...".
# Not 4.6, 4.8, or 4.70.
godot_ok() {
	local v
	v=$("$1" --version 2>/dev/null | head -1) || return 1
	printf '%s\n' "$v" | grep -qE '^4\.7(\.[0-9]+)?\.stable'
}
# Setup's own install wins when it is already a good 4.7. A distro godot
# earlier on PATH (Arch's 4.7.2 at /usr/bin) used to fail the old check, and
# after install it was still the one found, because ~/.local/bin was already
# on PATH further along, so setup stopped with "godot did not install".
if [ -x "$HOME/.local/bin/godot" ] && godot_ok "$HOME/.local/bin/godot"; then
	export PATH=$HOME/.local/bin:$PATH
fi
if command -v godot >/dev/null 2>&1 && godot_ok "$(command -v godot)"; then
	say "Godot $(godot --version | head -1) ($(command -v godot))"
else
	if [ ! -s "$CACHE/$GODOT_ZIP" ]; then
		say "downloading $GODOT_ZIP"
		curl -fsSL --retry 4 --retry-delay 3 -o "$CACHE/$GODOT_ZIP.part" "$GODOT_URL"
		mv "$CACHE/$GODOT_ZIP.part" "$CACHE/$GODOT_ZIP"
	else
		say "Godot from the cache ($CACHE)"
	fi
	dest=$HOME/.local/opt/godot-$GODOT_VERSION
	mkdir -p "$dest"
	unzip -oq "$CACHE/$GODOT_ZIP" -d "$dest"
	chmod +x "$dest"/Godot_v*
	ln -sf "$dest/${GODOT_ZIP%.zip}" "$HOME/.local/bin/godot"
	export PATH=$HOME/.local/bin:$PATH
	godot_ok "$(command -v godot)" || { echo "setup: godot did not install" >&2; exit 1; }
	say "installed $(godot --version | head -1) at ~/.local/bin/godot"
fi
# `dinopark` keeps pointing at the first checkout that set it up (Matt's own), so a
# second clone for another agent does not take the command over; a broken link
# (a moved checkout) is replaced.
[ -e "$HOME/.local/bin/dinopark" ] || ln -sf "$ROOT/play" "$HOME/.local/bin/dinopark"

# --- Zig and the native library ---------------------------------------------
if [ $NATIVE = 1 ]; then
	zdir=$HOME/.local/opt/zig-$ZIG_VERSION
	if [ -x "$zdir/zig" ] && [ "$("$zdir/zig" version)" = "$ZIG_VERSION" ]; then
		say "Zig $ZIG_VERSION is installed"
	else
		arch=$(uname -m)
		wheel_var=ZIG_WHEEL_$arch; sha_var=ZIG_SHA_$arch; url_var=ZIG_URL_$arch
		if [ "$(uname -s)" != Linux ] || [ -z "${!wheel_var:-}" ]; then
			say "no pinned Zig for $(uname -s) $arch: native/build.sh will use uv (uv run --with ziglang==$ZIG_VERSION)"
		else
			wheel=$CACHE/${!wheel_var}
			if [ ! -s "$wheel" ]; then
				say "downloading Zig $ZIG_VERSION (about 100 MB)"
				curl -fsSL --retry 4 --retry-delay 3 -o "$wheel.part" "${!url_var}"
				mv "$wheel.part" "$wheel"
			else
				say "Zig from the cache"
			fi
			echo "${!sha_var}  $wheel" | sha256sum -c --quiet - || { rm -f "$wheel"; echo "setup: the Zig download does not match its checksum" >&2; exit 1; }
			work_dir=$(mktemp -d)
			unzip -q "$wheel" 'ziglang/*' -d "$work_dir"
			rm -rf "$zdir"; mkdir -p "$(dirname "$zdir")"
			mv "$work_dir/ziglang" "$zdir"
			rmdir "$work_dir"
			work_dir=
			chmod +x "$zdir/zig"
			say "installed Zig $("$zdir/zig" version) at $zdir"
		fi
	fi
	[ -x "$zdir/zig" ] && ln -sf "$zdir/zig" "$HOME/.local/bin/zig"
	case "$(uname -s)-$(uname -m)" in
		Linux-x86_64) native/build.sh linux ;;
		Linux-aarch64) native/build.sh linux-arm ;;
		Darwin-*) native/build.sh macos ;;
		*) say "no native target for this machine: the game needs its library (docs/native.md), build it by hand with native/build.sh" ;;
	esac
fi

# --- meshoptimizer ----------------------------------------------------------
if [ $MESHOPT = 1 ]; then
	lib=$CACHE/libmeshoptimizer-$MESHOPT_COMMIT.so
	if [ ! -s "$lib" ]; then
		say "building meshoptimizer $MESHOPT_COMMIT"
		work_dir=$(mktemp -d)
		git clone -q https://github.com/zeux/meshoptimizer.git "$work_dir/meshoptimizer"
		git -C "$work_dir/meshoptimizer" checkout -q "$MESHOPT_COMMIT"
		g++ -O2 -shared -fPIC "$work_dir"/meshoptimizer/src/*.cpp -o "$lib.part"
		mv "$lib.part" "$lib"
		rm -rf "$work_dir"
		work_dir=
	else
		say "meshoptimizer from the cache"
	fi
	cp "$lib" "$HOME/.local/lib/libmeshoptimizer.so"
	echo "export MESHOPT_LIBRARY=$HOME/.local/lib/libmeshoptimizer.so" > "$HOME/.config/dinopark/env"
fi

# --- Kokoro (spoken lines) --------------------------------------------------
if [ $SPEECH = 1 ]; then
	have=1
	for f in kokoro-v1.0.onnx voices-v1.0.bin; do [ -s "tools/speech/cache/$f" ] || have=0; done
	if [ $have = 1 ]; then
		say "Kokoro model files are in tools/speech/cache"
	else
		mkdir -p tools/speech/cache "$CACHE/kokoro"
		if [ -s "$CACHE/kokoro/kokoro-v1.0.onnx" ] && [ -s "$CACHE/kokoro/voices-v1.0.bin" ]; then
			say "Kokoro model files from the cache"
		else
			say "downloading the Kokoro model files (about 354 MB)"
			uv run --python 3.12 --with kokoro-onnx==0.6.1 --with numpy --with scipy --with soundfile \
				python tools/speech/build.py --download
			cp tools/speech/cache/kokoro-v1.0.onnx tools/speech/cache/voices-v1.0.bin "$CACHE/kokoro/"
		fi
		cp -n "$CACHE"/kokoro/* tools/speech/cache/
	fi
fi

# --- import -----------------------------------------------------------------
if [ $IMPORT = 1 ]; then
	say "importing the project (first time: a few minutes)"
	log=$(mktemp)
	if ! godot --headless --path . --import >"$log" 2>&1; then
		tail -30 "$log"; echo "setup: the import failed (log: $log)" >&2; exit 1
	fi
	if grep -q "SCRIPT ERROR\|Parse Error" "$log"; then
		grep -m5 -A2 "SCRIPT ERROR\|Parse Error" "$log"
		echo "setup: the import found script errors (log: $log)" >&2; exit 1
	fi
	mkdir -p .godot && touch .godot/play_imported
fi

say "ready in $(( $(date +%s) - t0 )) s. Cache: $CACHE"
[ $MESHOPT = 1 ] && say "for the model tools: source ~/.config/dinopark/env"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) say "add ~/.local/bin to PATH: export PATH=\$HOME/.local/bin:\$PATH" ;; esac
exit 0
