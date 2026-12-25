#!/usr/bin/env bash
# Exports the browser edition of Dinosaur Park 0.5.0: Godot's web export
# (Compatibility renderer, WebGL 2) loading the Zig game as a WebAssembly
# side module, plus the game's files copied into the engine's file system
# by godot/web/shell.html. See docs/handoffs/godot-web.md.
#
#   tools/godot-web.sh [--out DIR] [--skip-native]
#
# Writes DIR/site/ (serve it over HTTP, index.html at its root) and
# DIR/DinosaurPark-web.zip with its .sha256. No upload: butler pushes the zip
# only when Matt says so. Default DIR: ${XDG_CACHE_HOME:-~/.cache}/dinopark/godot-web
#
# Needs Godot 4.7's web_dlink_nothreads_release.zip in
# ~/.local/share/godot/export_templates/4.7.stable/ (tools/setup.sh's tool
# cache keeps one), the trial models.dp and showcase.save that tools/godot.sh
# prepares, uv (or Python with numpy and Pillow), and libsndfile for the WAV
# sounds.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

export PATH="$HOME/.local/bin:$PATH"
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="${DINOPARK_TRIAL_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/trial}"
OUT="${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/godot-web"
GODOT="${GODOT:-godot}"
SKIP_NATIVE=0
TMPL="$HOME/.local/share/godot/export_templates/4.7.stable/web_dlink_nothreads_release.zip"
WEB_INITIAL_PAGES=2048  # 128 MB, see below

while [ $# -gt 0 ]; do
	case "$1" in
		--out)
			[ $# -ge 2 ] || { echo "tools/godot-web.sh: --out needs a directory" >&2; exit 64; }
			OUT="$2"
			shift 2
			;;
		--skip-native) SKIP_NATIVE=1; shift ;;
		-h|--help) sed -n '2,18p' "$0"; exit 0 ;;
		*) echo "tools/godot-web.sh: unknown option $1" >&2; exit 64 ;;
	esac
done

if [ ! -s "$TMPL" ]; then
	for cache in "${DINOPARK_CACHE:-}" /mnt/project-files/tool-cache "$HOME/.cache/dinopark"; do
		if [ -n "$cache" ] && [ -s "$cache/web_dlink_nothreads_release.zip" ]; then
			mkdir -p "$(dirname "$TMPL")"
			cp "$cache/web_dlink_nothreads_release.zip" "$TMPL"
			break
		fi
	done
fi
[ -s "$TMPL" ] || { echo "tools/godot-web.sh: missing $TMPL (from Godot 4.7's export templates)" >&2; exit 1; }
if [ ! -s "$W/models.dp" ] || [ ! -s "$W/showcase.save" ]; then
	echo "tools/godot-web.sh: missing $W/models.dp or $W/showcase.save (run tools/godot.sh first)" >&2
	exit 1
fi

stage_root="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-godot-web.XXXXXX")"
cp "$ROOT/godot/boot.png" "$stage_root/boot.committed.png"
trap 'cp "$stage_root/boot.committed.png" "$ROOT/godot/boot.png"; rm -rf -- "$stage_root"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# The browser's own copy of the model pack, before the long builds, so a pack
# over itch.io's 200 MB a file stops here.
if python3 -c 'import numpy, PIL' 2>/dev/null; then
	python3 -B "$ROOT/tools/web_pack.py" "$W/models.dp" "$stage_root/models.dp"
else
	uv run --with numpy --with pillow python3 -B "$ROOT/tools/web_pack.py" "$W/models.dp" "$stage_root/models.dp"
fi
if [ "$(stat -c %s "$stage_root/models.dp")" -gt 200000000 ]; then
	echo "tools/godot-web.sh: the browser's models.dp is over itch.io's 200 MB a file" >&2
	exit 1
fi

if [ "$SKIP_NATIVE" -eq 0 ]; then
	bash "$ROOT/tools/godot-native.sh" web
fi
[ -s "$ROOT/godot/bin/libdinopark_host.web.wasm32.wasm" ] || { echo "tools/godot-web.sh: run tools/godot-native.sh web" >&2; exit 1; }

mkdir -p "$OUT" "$ROOT/godot/export"
OUT="$(cd "$OUT" && pwd)"
touch "$ROOT/godot/export/.gdignore"

if python3 -c 'import PIL' 2>/dev/null; then
	python3 "$ROOT/tools/godot-splash.py" --commit
else
	uv run --with pillow python3 "$ROOT/tools/godot-splash.py" --commit
fi
if ! "$GODOT" --headless --path "$ROOT/godot" --import >"$stage_root/import.log" 2>&1; then
	tail -n 40 "$stage_root/import.log" >&2
	echo "tools/godot-web.sh: godot --import failed" >&2
	exit 1
fi

site="$stage_root/site"
files="$site/files"
mkdir -p "$files/assets/dave" "$files/assets/staff" "$files/assets/environment/ground"
echo "godot-web: exporting..."
if ! "$GODOT" --headless --path "$ROOT/godot" --export-release Web "$site/index.html" >"$stage_root/export.log" 2>&1; then
	tail -n 40 "$stage_root/export.log" >&2
	echo "tools/godot-web.sh: web export failed" >&2
	exit 1
fi
[ -s "$site/index.html" ] && [ -s "$site/libdinopark_host.web.wasm32.wasm" ] || {
	tail -n 40 "$stage_root/export.log" >&2
	echo "tools/godot-web.sh: the export is missing index.html or the game library" >&2
	exit 1
}

# The engine places the game library's 43 MB of built-in data in the
# memory it starts with, before its allocator runs (Emscripten loads
# preloaded side modules that way), and the official template starts with
# 32 MB. Raise the engine's initial memory; it still grows to 2 GB.
python3 - "$site/index.wasm" "$WEB_INITIAL_PAGES" <<'PY'
import sys
def leb(b, i):
    r = s = 0
    while True:
        x = b[i]; i += 1; r |= (x & 0x7f) << s; s += 7
        if x < 0x80: return r, i
def enc(v):
    out = bytearray()
    while True:
        x = v & 0x7f; v >>= 7
        if v: out.append(x | 0x80)
        else: out.append(x); return bytes(out)
path, pages = sys.argv[1], int(sys.argv[2])
b = open(path, "rb").read()
i = 8
while i < len(b):
    start = i; sid = b[i]; i += 1
    size, body = leb(b, i); end = body + size
    if sid == 5:
        count, k = leb(b, body)
        assert count == 1
        flags = b[k]; k += 1
        low, k = leb(b, k)
        high = None
        if flags & 1: high, k = leb(b, k)
        assert k == end and low <= pages and (high is None or pages <= high), (low, high)
        payload = enc(1) + bytes([flags]) + enc(pages) + (enc(high) if high is not None else b"")
        b = b[:start] + bytes([5]) + enc(len(payload)) + payload + b[end:]
        open(path, "wb").write(b)
        print(f"godot-web: engine memory starts at {pages * 64 // 1024} MB (was {low * 64 // 1024} MB)")
        break
    i = end
else:
    sys.exit("tools/godot-web.sh: no memory section in index.wasm")
PY

# The game's own files, read by the Zig game and host.gd from /dinopark.
cp "$stage_root/models.dp" "$W/showcase.save" "$files/"
if [ -s "$W/starter.save" ]; then
	cp "$W/starter.save" "$files/starter.save"
elif [ -x "$W/bin/park" ]; then
	"$W/bin/park" starter --save "$files/starter.save" >&2
	"$W/bin/park" verify "$files/starter.save" >/dev/null
fi
cp "$ROOT/assets/dave/"*.bin "$files/assets/dave/"
cp "$ROOT/assets/staff/"*.json "$files/assets/staff/"
cp "$ROOT/assets/environment/forest_views.png" "$ROOT/assets/environment/forest_normals.jpg" "$files/assets/environment/"
cp "$ROOT"/assets/environment/ground/*.png "$files/assets/environment/ground/"
echo "godot-web: preparing sounds and music (no voices)..."
python3 "$ROOT/tools/sound/prepare.py" "$ROOT/assets" "$files/assets" --without-speech >/dev/null
{
	[ -f "$ROOT/assets/licenses/credits.txt" ] && cat "$ROOT/assets/licenses/credits.txt"
	# Godot's MIT license and its third-party notices ship with every export.
	printf '\n## Godot Engine 4.7\n\n'
	cat "$ROOT/assets/licenses/godot/LICENSE.txt"
	printf '\n## Godot Engine third-party notices\n\n'
	cat "$ROOT/assets/licenses/godot/COPYRIGHT.txt"
} > "$site/LICENSES.txt"
# The title's Credits page. The full notices stay in LICENSES.txt.
cp "$ROOT/assets/licenses/credits-page.txt" "$files/credits.txt"

python3 - "$site" <<'PY'
import json, os, sys
from pathlib import Path
site = Path(sys.argv[1])
root = site / "files"
entries = []
for path in sorted(root.rglob("*")):
    if path.is_file():
        rel = path.relative_to(root).as_posix()
        entries.append({"url": f"files/{rel}", "path": rel, "size": path.stat().st_size})
(site / "dinopark-files.json").write_text(json.dumps({"files": entries}, indent=0) + "\n")
# itch.io's rules for an HTML game: at most 1,000 files, 500 MB extracted,
# 200 MB a file and 240 characters a path.
all_files = [p for p in site.rglob("*") if p.is_file()]
total = sum(p.stat().st_size for p in all_files)
largest = max(all_files, key=lambda p: p.stat().st_size)
longest = max(len(p.relative_to(site).as_posix()) for p in all_files)
print(f"godot-web: {len(all_files)} files, {total / 1e6:.1f} MB, largest {largest.name} {largest.stat().st_size / 1e6:.1f} MB, longest path {longest}")
problems = []
if len(all_files) > 1000: problems.append("more than 1,000 files")
if total > 500_000_000: problems.append("more than 500 MB")
if largest.stat().st_size > 200_000_000: problems.append(f"{largest.name} is over 200 MB")
if longest > 240: problems.append("a path is over 240 characters")
if problems:
    sys.exit("tools/godot-web.sh: over itch.io's limits: " + ", ".join(problems))
PY

rm -rf -- "$OUT/site"
mv "$site" "$OUT/site"
rm -f -- "$OUT/DinosaurPark-web.zip" "$OUT/DinosaurPark-web.zip.sha256"
(cd "$OUT/site" && zip -qry -6 "$OUT/DinosaurPark-web.zip" .)
(cd "$OUT" && sha256sum DinosaurPark-web.zip > DinosaurPark-web.zip.sha256)
echo "godot-web: $OUT/site and $OUT/DinosaurPark-web.zip ($(stat -c %s "$OUT/DinosaurPark-web.zip") bytes)"
