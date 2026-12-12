#!/usr/bin/env bash
# Gets a fresh machine (a new cloud thread, a CI runner) ready to run and test the game.
#
#   tools/setup.sh [--meshopt] [--speech] [--all] [--no-import]
#
#   (always)     Godot 4.7 on PATH as `godot`, then the project imported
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

GODOT_VERSION=4.7-stable
GODOT_ZIP=Godot_v${GODOT_VERSION}_linux.x86_64.zip
GODOT_URL=https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/${GODOT_ZIP}
MESHOPT_COMMIT=a225a57   # the commit tools/environment/README.md was tested with

MESHOPT=0; SPEECH=0; IMPORT=1
for a in "$@"; do
	case $a in
		--meshopt) MESHOPT=1 ;;
		--speech) SPEECH=1 ;;
		--all) MESHOPT=1; SPEECH=1 ;;
		--no-import) IMPORT=0 ;;
		-h|--help) sed -n '2,19p' "$0"; exit 0 ;;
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
want_godot() {
	command -v godot >/dev/null 2>&1 && godot --version 2>/dev/null | grep -q "^4\.7\.stable"
}
if want_godot; then
	say "Godot $(godot --version | head -1) is on PATH"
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
	case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH=$HOME/.local/bin:$PATH ;; esac
	want_godot || { echo "setup: godot did not install" >&2; exit 1; }
	say "installed $(godot --version | head -1) at ~/.local/bin/godot"
fi
ln -sf "$ROOT/play" "$HOME/.local/bin/dinopark"

# --- meshoptimizer ----------------------------------------------------------
if [ $MESHOPT = 1 ]; then
	lib=$CACHE/libmeshoptimizer-$MESHOPT_COMMIT.so
	if [ ! -s "$lib" ]; then
		say "building meshoptimizer $MESHOPT_COMMIT"
		src=$(mktemp -d)
		git clone -q https://github.com/zeux/meshoptimizer.git "$src/meshoptimizer"
		git -C "$src/meshoptimizer" checkout -q "$MESHOPT_COMMIT"
		g++ -O2 -shared -fPIC "$src"/meshoptimizer/src/*.cpp -o "$lib.part"
		mv "$lib.part" "$lib"
		rm -rf "$src"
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
