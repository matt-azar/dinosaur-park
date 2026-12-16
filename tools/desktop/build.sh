#!/usr/bin/env bash
# Builds the desktop game into export/desktop/: linux/ (x86_64), windows/
# (x86_64) and DinosaurPark-macos.zip (a universal app, ad hoc signed), and with
# --push uploads them to itch.io with butler. See docs/desktop-build.md.
#
#   tools/desktop/build.sh [--push] [--only linux|windows|macos] [path to godot]
#
# Needs Godot 4.7's desktop export templates in
# ~/.local/share/godot/export_templates/<godot --version, up to "stable">/ and,
# for --push, butler signed in (butler login). The itch page is ITCH_TARGET
# (Matt's, squigg-game/dinosaur-park); the channels linux, windows and mac give
# each upload its platform. The browser version there is a separate upload
# (tools/web/build.sh) that butler never touches.
set -euo pipefail
cd "$(dirname "$0")/../.."
ITCH_TARGET=${ITCH_TARGET:-squigg-game/dinosaur-park}
push=0
only=(linux windows macos)
GODOT=godot
while [ $# -gt 0 ]; do
	case $1 in
		--push) push=1 ;;
		--only) only=("$2"); shift ;;
		*) GODOT=$1 ;;
	esac
	shift
done

native/build.sh linux windows macos
mkdir -p export/desktop
touch export/.gdignore   # Godot must not import what is exported
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . --script tools/licenses.gd -- export/desktop/LICENSES.txt
for p in "${only[@]}"; do
	case $p in
		linux) preset=Linux; out=export/desktop/linux/DinosaurPark.x86_64 ;;
		windows) preset=Windows; out=export/desktop/windows/DinosaurPark.exe ;;
		macos) preset=macOS; out=export/desktop/DinosaurPark-macos.zip ;;
		*) echo "tools/desktop/build.sh: unknown platform $p" >&2; exit 64 ;;
	esac
	case $p in macos) rm -f "$out" ;; *) rm -rf "$(dirname "$out")" ;; esac
	mkdir -p "$(dirname "$out")"
	"$GODOT" --headless --path . --export-release "$preset" "$out" >"export/desktop/$p.log" 2>&1 \
		|| { grep -E "ERROR|error" "export/desktop/$p.log" >&2; echo "The $preset export failed (export/desktop/$p.log)." >&2; exit 1; }
	if [ "$p" = macos ]; then
		# Keep the notice beside the signed app, outside its bundle.
		zip -qj "$out" export/desktop/LICENSES.txt
	else
		cp export/desktop/LICENSES.txt "$(dirname "$out")/"
	fi
	if [ "$p" = linux ]; then
		dir=$(dirname "$out")
		install -m 755 tools/desktop/DinosaurPark.sh "$dir/"
		install -m 644 tools/desktop/pick_gpu.sh "$dir/"
		cat > "$dir/.itch.toml" <<'EOF'
[[actions]]
name = "play"
path = "DinosaurPark.sh"
EOF
	fi
	echo "desktop: $preset -> $out"
done
du -sh export/desktop/linux export/desktop/windows export/desktop/DinosaurPark-macos.zip 2>/dev/null || true
# itch.io takes at most 1 GB a file (Matt, 2026-12-13). The Mac app unpacked is
# the largest build: warn from 900 MB, counted as butler counts it.
for d in export/desktop/linux export/desktop/windows; do
	[ -d "$d" ] && [ "$(du -sb "$d" | cut -f1)" -gt 900000000 ] && echo "warning: $d is near itch.io's 1 GB limit" >&2
done
if [ -f export/desktop/DinosaurPark-macos.zip ]; then
	mac=$(unzip -l export/desktop/DinosaurPark-macos.zip | tail -1 | awk '{print $1}')
	[ "$mac" -gt 900000000 ] && echo "warning: the Mac app is $mac bytes unpacked, near itch.io's 1 GB limit" >&2
fi

if [ "$push" = 1 ]; then
	version="$(date +%Y.%m.%d)-$(git rev-parse --short HEAD)"
	for p in "${only[@]}"; do
		case $p in
			linux) src=export/desktop/linux; channel=linux ;;
			windows) src=export/desktop/windows; channel=windows ;;
			macos) src=export/desktop/DinosaurPark-macos.zip; channel=mac ;;
		esac
		butler push "$src" "$ITCH_TARGET:$channel" --userversion "$version"
	done
	butler status "$ITCH_TARGET"
fi
