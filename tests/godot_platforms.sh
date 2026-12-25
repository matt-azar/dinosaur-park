#!/usr/bin/env bash
# Gate G5 verification for Dinosaur Park 0.5.0 Godot desktop builds.
#
#   tests/godot_platforms.sh [--packages-dir DIR] [--skip-package]
#
# 1. Verifies all 5 GDExtension binaries in godot/bin/ have valid binary
#    headers (ELF x86_64/aarch64, PE32+ x86_64 DLL, Mach-O x86_64/arm64 dylib)
#    and export `dinopark_host_init`.
# 2. Verifies exported Linux, Windows, and macOS zip packages (< 900 MB unpacked)
#    contain executable, .pck, GDExtension library, models.dp, starter.save,
#    showcase.save, LICENSES.txt, environment textures, audio, dave, and staff.
# 3. Unpacks DinosaurPark-godot-linux.zip into a clean directory OUTSIDE the
#    repo and runs `./DinosaurPark.sh -- --mute --flow_check` under Xvfb with
#    NO checkout flags (proving auto-discovery, New Park, play, save, quit,
#    relaunch, Continue, digest match, zero errors/leaks).
# 4. Verifies cross-frontend save portability: the save written by the packaged
#    Linux Godot app passes `park verify` and `./view --check`.
set -euo pipefail
turn="$(dirname "$(readlink -f "$0")")/../tools/turn.sh"
[[ -n ${DINOPARK_HAS_TURN:-} || ! -x $turn ]] || exec "$turn" bash "$0" "$@"

export PATH="$HOME/.local/bin:$PATH"
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
W="${DINOPARK_TRIAL_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/dinopark/trial}"
PKG_DIR=""
SKIP_PACKAGE=0
TEMP_PKG_DIR=""
RUN_DIR=""

cleanup() {
	[ -n "$TEMP_PKG_DIR" ] && rm -rf -- "$TEMP_PKG_DIR"
	[ -n "$RUN_DIR" ] && rm -rf -- "$RUN_DIR"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

while [ $# -gt 0 ]; do
	case "$1" in
		--packages-dir)
			[ $# -ge 2 ] && [ -n "$2" ] || { echo "tests/godot_platforms.sh: --packages-dir needs a directory" >&2; exit 2; }
			PKG_DIR="$2"
			shift 2
			;;
		--skip-package)
			SKIP_PACKAGE=1
			shift
			;;
		-h|--help)
			sed -n '2,16p' "$0"
			exit 0
			;;
		*)
			echo "tests/godot_platforms.sh: unknown option $1" >&2
			exit 2
			;;
	esac
done

echo "==> G5.1: verifying 5 GDExtension binaries and dinopark_host_init exports"
python3 - "$ROOT/godot/bin" <<'PY'
import pathlib, struct, sys

bin_dir = pathlib.Path(sys.argv[1])
specs = [
    ("libdinopark_host.linux.x86_64.so", "elf64_x86_64"),
    ("libdinopark_host.linux.arm64.so", "elf64_aarch64"),
    ("dinopark_host.windows.x86_64.dll", "pe32+_x86_64"),
    ("libdinopark_host.macos.x86_64.dylib", "macho64_x86_64"),
    ("libdinopark_host.macos.arm64.dylib", "macho64_arm64"),
]

for name, kind in specs:
    path = bin_dir / name
    if not path.is_file() or path.stat().st_size == 0:
        sys.exit(f"FAIL: missing {path}")
    data = path.read_bytes()
    if kind.startswith("elf64_"):
        assert data[:4] == b"\x7fELF" and data[4] == 2 and data[5] == 1, f"{name}: bad ELF64 header"
        e_machine = struct.unpack_from("<H", data, 18)[0]
        want = 62 if kind == "elf64_x86_64" else 183
        assert e_machine == want, f"{name}: expected e_machine {want}, got {e_machine}"
    elif kind == "pe32+_x86_64":
        assert data[:2] == b"MZ", f"{name}: bad MZ header"
        pe_off = struct.unpack_from("<I", data, 0x3C)[0]
        assert data[pe_off:pe_off+4] == b"PE\0\0", f"{name}: bad PE signature"
        machine = struct.unpack_from("<H", data, pe_off + 4)[0]
        opt_magic = struct.unpack_from("<H", data, pe_off + 24)[0]
        assert machine == 0x8664 and opt_magic == 0x20B, f"{name}: expected PE32+ x86_64"
    elif kind.startswith("macho64_"):
        magic, cputype, _, _, ncmds = struct.unpack_from("<IIIII", data, 0)
        assert magic == 0xFEEDFACF, f"{name}: bad Mach-O 64 magic {magic:#x}"
        want = 0x01000007 if "x86_64" in kind else 0x0100000C
        assert cputype == want, f"{name}: expected cputype {want:#x}, got {cputype:#x}"
        off = 32
        found_export = False
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack_from("<II", data, off)
            if cmd == 0x2:  # LC_SYMTAB
                symoff, nsyms, stroff, _ = struct.unpack_from("<IIII", data, off + 8)
                for i in range(nsyms):
                    n_strx, n_type = struct.unpack_from("<IB", data, symoff + i * 16)
                    if (n_type & 0x01) != 0 and (n_type & 0x0E) == 0x0E:  # N_EXT | N_SECT
                        end = data.index(b"\0", stroff + n_strx)
                        if data[stroff + n_strx:end] == b"_dinopark_host_init":
                            found_export = True
                            break
            off += cmdsize
        assert found_export, f"{name}: _dinopark_host_init not exported in LC_SYMTAB"
    else:
        assert b"dinopark_host_init" in data, f"{name}: missing dinopark_host_init"
    print(f"OK {name:38s} {kind:14s} {len(data):8d} bytes (dinopark_host_init exported)")
PY

for so in libdinopark_host.linux.x86_64.so libdinopark_host.linux.arm64.so; do
	nm -D "$ROOT/godot/bin/$so" | grep ' T dinopark_host_init$' >/dev/null || { echo "FAIL: $so missing exported dinopark_host_init" >&2; exit 1; }
done
objdump -p "$ROOT/godot/bin/dinopark_host.windows.x86_64.dll" | awk '/\[Ordinal\/Name Pointer\] Table/,/^$/' | grep 'dinopark_host_init$' >/dev/null || { echo "FAIL: Windows DLL missing Export Table entry dinopark_host_init" >&2; exit 1; }
echo "G5.1 PASS (5 GDExtensions verified)"

if [ -z "$PKG_DIR" ]; then
	TEMP_PKG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-g5-pkgs.XXXXXX")"
	PKG_DIR="$TEMP_PKG_DIR"
fi

if [ "$SKIP_PACKAGE" -eq 0 ]; then
	echo "==> G5.2: exporting Linux, Windows, and macOS desktop packages"
	bash "$ROOT/tools/godot-desktop.sh" --out "$PKG_DIR" --skip-native all
fi

echo "==> G5.3: inspecting exported desktop zip layouts and sizes (< 900 MB unpacked)"
python3 - "$PKG_DIR" <<'PY'
import pathlib, sys, zipfile

pkg_dir = pathlib.Path(sys.argv[1])
limit = 900_000_000
common = [
    "models.dp",
    "showcase.save",
    "starter.save",
    "LICENSES.txt",
    "credits.txt",
    "BUILD.txt",
    "assets/environment/forest_views.png",
    "assets/environment/forest_normals.jpg",
]
checks = {
    "DinosaurPark-godot-linux.zip": ["DinosaurPark.x86_64", "DinosaurPark.pck", "DinosaurPark.sh", "pick_gpu.sh", "libdinopark_host.linux.x86_64.so"],
    "DinosaurPark-godot-windows.zip": ["DinosaurPark.exe", "DinosaurPark.pck", "dinopark_host.windows.x86_64.dll"],
    "DinosaurPark-godot-macos.zip": [],
}

for name, reqs in checks.items():
    zp = pkg_dir / name
    if not zp.is_file():
        sys.exit(f"FAIL: missing {zp}")
    with zipfile.ZipFile(zp) as zf:
        infos = zf.infolist()
        names = {i.filename.lstrip("./") for i in infos}
        unpacked = sum(i.file_size for i in infos)
        if unpacked > limit:
            sys.exit(f"FAIL: {name} unpacked {unpacked} > {limit}")
        for c in common:
            assert c in names, f"{name}: missing {c}"
        assert any(n.startswith("assets/dave/") and n.endswith(".bin") for n in names), f"{name}: missing dave bin"
        assert any(n.startswith("assets/staff/") and n.endswith(".json") for n in names), f"{name}: missing staff json"
        assert any(n.startswith("assets/sounds/") and n.endswith(".ogg") for n in names), f"{name}: missing sounds .ogg"
        assert any(n.startswith("assets/speech/") and n.endswith(".ogg") for n in names), f"{name}: missing speech .ogg"
        assert "assets/speech/index.json" in names, f"{name}: missing assets/speech/index.json"
        lic = zf.read("LICENSES.txt").decode("utf-8", errors="replace")
        for needle in ("## libogg-", "## libvorbis-", "## Godot Engine 4.7", "## Motion capture"):
            assert needle in lic, f"{name}: LICENSES.txt missing {needle}"
        if name.endswith("macos.zip"):
            assert any(n.endswith(".app/Contents/MacOS/Dinosaur Park") or n.endswith(".app/Contents/MacOS/DinosaurPark") for n in names), f"{name}: missing macOS app binary"
            assert any("libdinopark_host.macos.x86_64.dylib" in n for n in names), f"{name}: missing macOS x86_64 dylib"
            assert any("libdinopark_host.macos.arm64.dylib" in n for n in names), f"{name}: missing macOS arm64 dylib"
        else:
            for r in reqs:
                assert r in names, f"{name}: missing {r}"
        print(f"OK {name:34s} zip={zp.stat().st_size:9d}  unpacked={unpacked:9d} ({unpacked/1048576:.1f} MiB)")
PY

if ! command -v wine >/dev/null 2>&1 && ! command -v wine64 >/dev/null 2>&1; then
	echo "NOTE: wine is not installed on $(hostname); Windows package verified by PE32+ header, DLL export, and zip layout."
fi
echo "NOTE: macOS runtime execution requires a Mac; macOS package verified by Mach-O headers, dylib exports, and universal .app zip layout."

echo "==> G5.4: unpacking Linux zip outside repo and running --flow_check (auto-discovery)"
RUN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dinopark-g5-run.XXXXXX")"
unzip -q "$PKG_DIR/DinosaurPark-godot-linux.zip" -d "$RUN_DIR/app"
chmod +x "$RUN_DIR/app/DinosaurPark.x86_64" "$RUN_DIR/app/DinosaurPark.sh"
mkdir -p "$RUN_DIR/home" "$RUN_DIR/data" "$RUN_DIR/config" "$RUN_DIR/cache" "$RUN_DIR/profile" "$RUN_DIR/tmp"
FLOW_LOG="$RUN_DIR/flow.log"

(
	cd "$RUN_DIR/app"
	env -i \
		PATH="$PATH" \
		HOME="$RUN_DIR/home" \
		DISPLAY="${DISPLAY:-}" \
		XDG_DATA_HOME="$RUN_DIR/data" \
		XDG_CONFIG_HOME="$RUN_DIR/config" \
		XDG_CACHE_HOME="$RUN_DIR/cache" \
		PARK_PROFILE="$RUN_DIR/profile" \
		TMPDIR="$RUN_DIR/tmp" \
		timeout 180 xvfb-run -a -s "-screen 0 1280x720x24" \
		./DinosaurPark.sh --audio-driver Dummy -- --mute --flow_check --profile "$RUN_DIR/profile"
) >"$FLOW_LOG" 2>&1 || { cat "$FLOW_LOG" >&2; exit 1; }

cat "$FLOW_LOG"
grep -q '^FLOW_CHECK PASS ' "$FLOW_LOG" || { echo "FAIL: packaged Linux app did not report FLOW_CHECK PASS" >&2; exit 1; }
if grep -E '^(ERROR:|SCRIPT ERROR:)|ObjectDB instances leaked|resources still in use at exit|Failed to load' "$FLOW_LOG"; then
	echo "FAIL: packaged Linux app logged errors or leaks" >&2
	exit 1
fi
echo "G5.4 PASS (packaged Linux app outside repo, zero errors/leaks)"

echo "==> G5.5: verifying save portability across packaged Godot, park CLI, and ./view --check"
DPS_FILE="$(find "$RUN_DIR/profile" -name '*.dps' -type f | head -n 1 || true)"
if [ -z "$DPS_FILE" ] || [ ! -s "$DPS_FILE" ]; then
	echo "FAIL: no .dps save slot produced in $RUN_DIR/profile during --flow_check" >&2
	exit 1
fi
echo "Found interactive save slot: $DPS_FILE ($(stat -c %s "$DPS_FILE") bytes)"
mkdir -p "$RUN_DIR/session"
(
	cd "$RUN_DIR/app"
	env -i \
		PATH="$PATH" \
		HOME="$RUN_DIR/home" \
		DISPLAY="${DISPLAY:-}" \
		XDG_DATA_HOME="$RUN_DIR/data" \
		XDG_CONFIG_HOME="$RUN_DIR/config" \
		XDG_CACHE_HOME="$RUN_DIR/cache" \
		PARK_PROFILE="$RUN_DIR/profile" \
		TMPDIR="$RUN_DIR/tmp" \
		timeout 180 xvfb-run -a -s "-screen 0 1280x720x24" \
		./DinosaurPark.sh --audio-driver Dummy -- --mute --save "$RUN_DIR/app/showcase.save" --session_check "$RUN_DIR/session" --profile "$RUN_DIR/profile"
) >"$RUN_DIR/session.log" 2>&1 || { cat "$RUN_DIR/session.log" >&2; exit 1; }
SAVE_FILE="$RUN_DIR/session/check.save"
if [ ! -s "$SAVE_FILE" ]; then
	SAVE_FILE="$(find "$RUN_DIR/session" -name '*.save' -type f | head -n 1 || true)"
fi
if [ -z "$SAVE_FILE" ] || [ ! -s "$SAVE_FILE" ]; then
	cat "$RUN_DIR/session.log" >&2
	echo "FAIL: no .save file produced in $RUN_DIR/session" >&2
	exit 1
fi
echo "Using packaged save: $SAVE_FILE"
if [ -x "$W/bin/park" ]; then
	"$W/bin/park" verify "$SAVE_FILE"
else
	zig build run -- verify "$SAVE_FILE"
fi
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
ENGINE_DIR="${PARK_BUILD_DIR:-$CACHE_HOME/dinopark/engine}"
mkdir -p "$RUN_DIR/sdl-profile"
if [ -x "$ENGINE_DIR/bin/park-view" ]; then
	SDK_DIR="$(bash "$ROOT/src/viewer/setup.sh" --software)"
	(
		# shellcheck source=/dev/null
		source "$SDK_DIR/software.sh"
		env -u __NV_PRIME_RENDER_OFFLOAD -u __NV_PRIME_RENDER_OFFLOAD_PROVIDER \
			-u __GLX_VENDOR_LIBRARY_NAME -u __VK_LAYER_NV_optimus -u LIBGL_ALWAYS_SOFTWARE \
			PARK_PROFILE="$RUN_DIR/sdl-profile" TMPDIR="$RUN_DIR/tmp" DINOPARK_GPU=integrated \
			timeout 120 "$ENGINE_DIR/bin/park-view" --check "$SAVE_FILE" --models "$W/models.dp" --mute --save "$RUN_DIR/sdl-roundtrip.save"
	)
else
	env -u __NV_PRIME_RENDER_OFFLOAD -u __NV_PRIME_RENDER_OFFLOAD_PROVIDER \
		-u __GLX_VENDOR_LIBRARY_NAME -u __VK_LAYER_NV_optimus -u LIBGL_ALWAYS_SOFTWARE \
		PARK_BUILD_DIR="$ENGINE_DIR" PARK_PROFILE="$RUN_DIR/sdl-profile" TMPDIR="$RUN_DIR/tmp" DINOPARK_GPU=integrated \
		timeout 300 bash "$ROOT/view" --check "$SAVE_FILE" --models "$W/models.dp" --mute --save "$RUN_DIR/sdl-roundtrip.save"
fi
if [ -x "$W/bin/park" ]; then
	"$W/bin/park" verify "$RUN_DIR/sdl-roundtrip.save"
else
	zig build run -- verify "$RUN_DIR/sdl-roundtrip.save"
fi
echo "G5.5 PASS (save moves cleanly between packaged Godot, park verify, and ./view --check)"
echo "G5 ALL CHECKS PASSED"
