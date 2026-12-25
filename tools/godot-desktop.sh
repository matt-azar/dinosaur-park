#!/usr/bin/env bash
# Exports Dinosaur Park 0.5.0 Godot desktop archives (Linux, Windows, macOS).
# There is no upload or publish path (Rule 5). Keeps tools/desktop.sh and
# tools/web.sh untouched.
#
#   tools/godot-desktop.sh [--out DIR] [--skip-native] [linux|windows|macos|all]...
#
# Default output: ${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/godot-packages
# Uses Godot 4.7.stable desktop release templates in
# ~/.local/share/godot/export_templates/4.7.stable/.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

export PATH="$HOME/.local/bin:$PATH"
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="${DINOPARK_TRIAL_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/trial}"
OUT="${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/godot-packages"
GODOT="${GODOT:-godot}"
SKIP_NATIVE=0
TMPL_DIR="$HOME/.local/share/godot/export_templates/4.7.stable"
TMPL_URL="https://github.com/godotengine/godot/releases/download/4.7-stable/Godot_v4.7-stable_export_templates.tpz"
LIMIT_BYTES=900000000

ARGS=()
while [ $# -gt 0 ]; do
	case "$1" in
		--out)
			[ $# -ge 2 ] || { echo "tools/godot-desktop.sh: --out needs a directory" >&2; exit 64; }
			OUT="$2"
			shift 2
			;;
		--skip-native)
			SKIP_NATIVE=1
			shift
			;;
		-h|--help)
			sed -n '2,10p' "$0"
			exit 0
			;;
		*)
			ARGS+=("$1")
			shift
			;;
	esac
done

[ ${#ARGS[@]} -eq 0 ] && ARGS=(all)
want=()
native_targets=()
for t in "${ARGS[@]}"; do
	case "$t" in
		linux) want+=(linux); native_targets+=(linux) ;;
		windows) want+=(windows); native_targets+=(windows) ;;
		macos) want+=(macos); native_targets+=(macos) ;;
		all) want+=(linux windows macos); native_targets+=(linux windows macos) ;;
		*) echo "tools/godot-desktop.sh: unknown target $t" >&2; exit 64 ;;
	esac
done

ensure_templates() {
	local missing=0
	for f in linux_release.x86_64 windows_release_x86_64.exe macos.zip version.txt; do
		[ -s "$TMPL_DIR/$f" ] || missing=1
	done
	if [ "$missing" -eq 0 ]; then
		return 0
	fi
	mkdir -p "$TMPL_DIR"
	local tpz
	tpz="$(mktemp "${TMPDIR:-/tmp}/godot-4.7-templates.XXXXXX.tpz")"
	echo "godot-desktop: downloading Godot 4.7 desktop templates..."
	if ! (
		curl --proto '=https' --fail --location --retry 2 --connect-timeout 15 --max-time 600 -o "$tpz" "$TMPL_URL" &&
		unzip -oj "$tpz" \
			"templates/linux_release.x86_64" \
			"templates/windows_release_x86_64.exe" \
			"templates/macos.zip" \
			"templates/version.txt" \
			-d "$TMPL_DIR"
	); then
		rm -f -- "$tpz"
		exit 1
	fi
	rm -f -- "$tpz"
	chmod +x "$TMPL_DIR/linux_release.x86_64"
}

check_size() {
	local label="$1" bytes="$2"
	echo "godot-desktop: $label unpacked = $bytes bytes ($((bytes / 1024 / 1024)) MiB)"
	if [ "$bytes" -gt "$LIMIT_BYTES" ]; then
		echo "tools/godot-desktop.sh: $label exceeds 900 MB unpacked limit ($bytes bytes)" >&2
		exit 1
	fi
}

ensure_templates

if [ "$SKIP_NATIVE" -eq 0 ]; then
	bash "$ROOT/tools/godot-native.sh" "${native_targets[@]}"
fi

mkdir -p "$OUT" "$ROOT/godot/export"
OUT="$(cd "$OUT" && pwd)"
touch "$ROOT/godot/export/.gdignore"

stage_root="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-godot-desktop.XXXXXX")"
# The boot plate carries the full version tag (v0.5.0-dev+g<commit>) in a dev
# export, the committed one only the version (tools/godot-splash.py).
cp "$ROOT/godot/boot.png" "$stage_root/boot.committed.png"
trap 'cp "$stage_root/boot.committed.png" "$ROOT/godot/boot.png"; rm -rf -- "$stage_root"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if python3 -c 'import PIL' 2>/dev/null; then
	python3 "$ROOT/tools/godot-splash.py" --commit
else
	uv run --with pillow python3 "$ROOT/tools/godot-splash.py" --commit
fi

if ! "$GODOT" --headless --path "$ROOT/godot" --import >"$stage_root/import.log" 2>&1; then
	tail -n 40 "$stage_root/import.log" >&2
	echo "tools/godot-desktop.sh: godot --import failed ($stage_root/import.log)" >&2
	exit 1
fi

shared="$stage_root/shared"
mkdir -p "$shared/assets/dave" "$shared/assets/staff" "$shared/assets/environment"

# Reuse cached models.dp / showcase.save / starter.save or generate starter.save via park CLI.
if [ ! -s "$W/models.dp" ] || [ ! -s "$W/showcase.save" ]; then
	echo "tools/godot-desktop.sh: missing $W/models.dp or $W/showcase.save (run tools/godot.sh first)" >&2
	exit 1
fi
cp "$W/models.dp" "$shared/models.dp"
cp "$W/showcase.save" "$shared/showcase.save"
if [ -s "$W/starter.save" ]; then
	cp "$W/starter.save" "$shared/starter.save"
elif [ -x "$W/bin/park" ]; then
	"$W/bin/park" starter --save "$shared/starter.save" >&2
	"$W/bin/park" verify "$shared/starter.save" >/dev/null
else
	echo "tools/godot-desktop.sh: missing $W/starter.save and $W/bin/park" >&2
	exit 1
fi

cp "$ROOT/assets/dave/"*.bin "$shared/assets/dave/"
cp "$ROOT/assets/staff/"*.json "$shared/assets/staff/"
cp "$ROOT/assets/environment/forest_views.png" "$shared/assets/environment/"
cp "$ROOT/assets/environment/forest_normals.jpg" "$shared/assets/environment/"
mkdir -p "$shared/assets/environment/ground"
cp "$ROOT"/assets/environment/ground/*.png "$shared/assets/environment/ground/"
if [ -f "$ROOT/assets/licenses/credits.txt" ]; then
	cp "$ROOT/assets/licenses/credits.txt" "$shared/LICENSES.txt"
fi
# The title's Credits page. The full notices stay in LICENSES.txt.
cp "$ROOT/assets/licenses/credits-page.txt" "$shared/credits.txt"
# Godot's MIT license must ship with every export. COPYRIGHT.txt adds the
# notices of the third-party code built into the engine (FreeType, ENet...).
printf '\n## Godot Engine 4.7\n\n' >> "$shared/LICENSES.txt"
cat "$ROOT/assets/licenses/godot/LICENSE.txt" >> "$shared/LICENSES.txt"
printf '\n## Godot Engine third-party notices\n\n' >> "$shared/LICENSES.txt"
cat "$ROOT/assets/licenses/godot/COPYRIGHT.txt" >> "$shared/LICENSES.txt"

echo "godot-desktop: preparing compact Ogg Vorbis audio..."
python3 "$ROOT/tools/sound/prepare.py" "$ROOT/assets" "$shared/assets" --compact-audio
mkdir -p "$stage_root/vorbis_lic"
python3 - "$ROOT/tools/desktop" "$stage_root/vorbis_lic" "$shared/LICENSES.txt" <<'PY'
from pathlib import Path
import sys
sys.path.insert(0, sys.argv[1])
import vorbis
vorbis.prepare(Path(sys.argv[2]), Path(sys.argv[3]))
PY

version="$(bash "$ROOT/tools/standalone.sh" version 2>/dev/null || echo '0.5.0-dev')"
date_iso="$(date -u +%Y-%m-%d)"

copy_shared() {
	local dst="$1"
	cp -a "$shared/." "$dst/"
}

export_one() {
	local plat="$1"
	local preset="" zip_name=""
	case "$plat" in
		linux)
			preset="Linux"
			zip_name="DinosaurPark-godot-linux.zip"
			local dir="$stage_root/linux"
			mkdir -p "$dir"
			echo "godot-desktop: exporting $preset..."
			"$GODOT" --headless --path "$ROOT/godot" --export-release "$preset" "$dir/DinosaurPark.x86_64" >"$stage_root/linux.log" 2>&1 \
				|| { tail -n 40 "$stage_root/linux.log" >&2; exit 1; }
			copy_shared "$dir"
			install -m 755 "$ROOT/tools/desktop/DinosaurPark.sh" "$dir/"
			install -m 644 "$ROOT/tools/desktop/pick_gpu.sh" "$dir/"
			cat > "$dir/.itch.toml" <<'EOF'
[[actions]]
name = "play"
path = "DinosaurPark.sh"
EOF
			printf '%s (Godot)\nlinux x86_64 %s\nAudio: Ogg Vorbis (libogg-1.3.6, libvorbis-1.3.7)\nKeep these files together. Start DinosaurPark.sh.\n' "$version" "$date_iso" > "$dir/BUILD.txt"
			local bytes
			bytes="$(du -sb "$dir" | cut -f1)"
			check_size "$plat" "$bytes"
			rm -f -- "$OUT/$zip_name" "$OUT/$zip_name.sha256"
			(cd "$dir" && zip -qry -1 "$OUT/$zip_name" .)
			;;
		windows)
			preset="Windows"
			zip_name="DinosaurPark-godot-windows.zip"
			local dir="$stage_root/windows"
			mkdir -p "$dir"
			echo "godot-desktop: exporting $preset..."
			"$GODOT" --headless --path "$ROOT/godot" --export-release "$preset" "$dir/DinosaurPark.exe" >"$stage_root/windows.log" 2>&1 \
				|| { tail -n 40 "$stage_root/windows.log" >&2; exit 1; }
			copy_shared "$dir"
			cat > "$dir/.itch.toml" <<'EOF'
[[actions]]
name = "play"
path = "DinosaurPark.exe"
EOF
			printf '%s (Godot)\nwindows x86_64 %s\nAudio: Ogg Vorbis (libogg-1.3.6, libvorbis-1.3.7)\nKeep these files together. Start DinosaurPark.exe.\n' "$version" "$date_iso" > "$dir/BUILD.txt"
			local bytes
			bytes="$(du -sb "$dir" | cut -f1)"
			check_size "$plat" "$bytes"
			rm -f -- "$OUT/$zip_name" "$OUT/$zip_name.sha256"
			(cd "$dir" && zip -qry -1 "$OUT/$zip_name" .)
			;;
		macos)
			preset="macOS"
			zip_name="DinosaurPark-godot-macos.zip"
			local mac_zip="$stage_root/$zip_name"
			echo "godot-desktop: exporting $preset..."
			"$GODOT" --headless --path "$ROOT/godot" --export-release "$preset" "$mac_zip" >"$stage_root/macos.log" 2>&1 \
				|| { tail -n 40 "$stage_root/macos.log" >&2; exit 1; }
			# Append runtime assets beside the .app bundle so Godot's ad-hoc signature stays intact.
			local mac_extra="$stage_root/macos_extra"
			mkdir -p "$mac_extra"
			copy_shared "$mac_extra"
			printf '%s (Godot)\nmacos universal %s\nAudio: Ogg Vorbis (libogg-1.3.6, libvorbis-1.3.7)\nKeep these files beside the app bundle.\n' "$version" "$date_iso" > "$mac_extra/BUILD.txt"
			(cd "$mac_extra" && zip -qry -1 "$mac_zip" .)
			local bytes
			bytes="$(python3 -c 'import sys, zipfile; print(sum(i.file_size for i in zipfile.ZipFile(sys.argv[1]).infolist()))' "$mac_zip")"
			check_size "$plat" "$bytes"
			rm -f -- "$OUT/$zip_name" "$OUT/$zip_name.sha256"
			mv "$mac_zip" "$OUT/$zip_name"
			;;
	esac
	(cd "$OUT" && sha256sum "$zip_name" > "$zip_name.sha256")
	echo "godot-desktop: $OUT/$zip_name ($(stat -c %s "$OUT/$zip_name") bytes)"
}

for plat in "${want[@]}"; do
	export_one "$plat"
done
