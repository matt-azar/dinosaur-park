#!/usr/bin/env bash
# Prepare standalone development. Optional art and speech dependencies
# are only needed to regenerate their respective sources.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD

# Zig extraction and the meshoptimizer build never overlap.
work_dir=
trap 'if [[ -n $work_dir ]]; then rm -rf -- "$work_dir"; fi' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

MESHOPT_COMMIT=a225a57   # the commit tools/environment/README.md was tested with
ZIG_VERSION=0.17.1
ZIG_WHEEL_x86_64=ziglang-0.17.1-py3-none-manylinux_2_12_x86_64.manylinux2010_x86_64.musllinux_1_1_x86_64.whl
ZIG_SHA_x86_64=ea6cc5d87b033cf0aedfbc8f9549a908cae6c50ac31f1698188fa48a74524b54
ZIG_URL_x86_64=https://files.pythonhosted.org/packages/59/e3/2a34676370a11c36b7cd04ffb2439c1089c0530cf4b01408c77cf7f8d9c3/$ZIG_WHEEL_x86_64
ZIG_WHEEL_aarch64=ziglang-0.17.1-py3-none-manylinux_2_17_aarch64.manylinux2014_aarch64.musllinux_1_1_aarch64.whl
ZIG_SHA_aarch64=b7c5f02fccd40f89b999ee16a1f5ddced56e6182370f8affe494bcf8a28cf07e
ZIG_URL_aarch64=https://files.pythonhosted.org/packages/91/72/bb7c4f098ba3e535fa2ebefd9f26327ba63fb0672562959255cb5dd37aff/$ZIG_WHEEL_aarch64

MESHOPT=0; SPEECH=0
for a in "$@"; do
	case $a in
		--meshopt) MESHOPT=1 ;;
		--speech) SPEECH=1 ;;
		--all) MESHOPT=1; SPEECH=1 ;;
		-h|--help) echo "Usage: tools/setup.sh [--meshopt] [--speech] [--all]"; exit 0 ;;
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


if [[ $(zig version 2>/dev/null || true) != "$ZIG_VERSION" ]]; then
	zdir=$HOME/.local/opt/zig-$ZIG_VERSION
	if [ -x "$zdir/zig" ] && [ "$("$zdir/zig" version)" = "$ZIG_VERSION" ]; then
		say "Zig $ZIG_VERSION is installed"
	else
		arch=$(uname -m)
		wheel_var=ZIG_WHEEL_$arch; sha_var=ZIG_SHA_$arch; url_var=ZIG_URL_$arch
		if [ "$(uname -s)" != Linux ] || [ -z "${!wheel_var:-}" ]; then
			echo "Install Zig $ZIG_VERSION for $(uname -s) $arch" >&2; exit 1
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
			[[ ! -e $zdir ]] || { echo "Unexpected compiler directory $zdir" >&2; exit 1; }; mkdir -p "$(dirname "$zdir")"
			mv "$work_dir/ziglang" "$zdir"
			rmdir "$work_dir"
			work_dir=
			chmod +x "$zdir/zig"
			say "installed Zig $("$zdir/zig" version) at $zdir"
		fi
	fi
	[ -x "$zdir/zig" ] && ln -sf "$zdir/zig" "$HOME/.local/bin/zig"
    export PATH="$HOME/.local/bin:$PATH"
fi
[[ $(zig version) == "$ZIG_VERSION" ]]
ln -sf "$ROOT/play" "$HOME/.local/bin/dinopark"
ln -sf "$ROOT/view" "$HOME/.local/bin/dinopark-view"
say "Checking the standalone catalog and Zig compiler"
python3 -B data/export.py --check
# Build caches stay on local disk: the shared project folder cannot run
# the configure step Zig builds there (AccessDenied).
(zig build test-core --cache-dir "$HOME/.cache/dinopark/core-cache")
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

say "ready in $(( $(date +%s) - t0 )) s. Cache: $CACHE"
[ $MESHOPT = 1 ] && say "for the model tools: source ~/.config/dinopark/env"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) say "add ~/.local/bin to PATH: export PATH=\$HOME/.local/bin:\$PATH" ;; esac
exit 0
